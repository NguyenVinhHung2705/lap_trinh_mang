import '../../../shared/network/server_client.dart';

import '../data/adapters/pantry_adapter.dart';
import '../data/models/shopping_item.dart';
import '../data/models/shopping_list.dart';
import '../data/shopping_repository.dart';

/// Synchronization preview data for UI verification before committing.
class ShoppingSyncPreview {
  const ShoppingSyncPreview({
    required this.list,
    required this.readyItems,
    required this.incompleteItems,
    required this.unboughtItems,
    required this.alreadySyncedItems,
  });

  final ShoppingList list;
  final List<ShoppingItem> readyItems;
  final List<ShoppingItem> incompleteItems;
  final List<ShoppingItem> unboughtItems;
  final List<ShoppingItem> alreadySyncedItems;

  bool get hasItemsToSync => readyItems.isNotEmpty;
  bool get hasIncompleteItems => incompleteItems.isNotEmpty;
  int get totalEligible => readyItems.length;
}

/// Result summary returned after completing synchronization.
class ShoppingSyncResult {
  const ShoppingSyncResult({
    required this.listId,
    required this.syncedCount,
    required this.retainedCount,
    required this.isListCompleted,
    required this.syncedItems,
    this.message,
  });

  final String listId;
  final int syncedCount;
  final int retainedCount;
  final bool isListCompleted;
  final List<ShoppingItem> syncedItems;
  final String? message;
}

/// Domain service implementing pantry synchronization (`MOD-02-08` / FR-16).
///
/// Invariants:
/// 1. Only imports items with confirmed actual bought quantity (`so_luong_da_mua > 0`).
/// 2. Requires non-null expiry date and valid user-owned storage location.
/// 3. Creates `lo_thuc_pham` and ledger movement `bien_dong_kho`
///    (`loai_bien_dong = 'IN'`, `so_luong_nhap > 0`, `so_luong_xuat = 0`).
/// 4. Idempotency (TC-M02-08): Re-syncing an already-synced item never creates duplicate IN records.
/// 5. Preservation: Unbought items are retained without losing future demand.
class ShoppingSyncService {
  ShoppingSyncService({
    required ShoppingRepository shoppingRepository,
    PantryReader? pantryReader,
    PantrySyncWriter? pantrySyncWriter,
    Future<void> Function(String userId, List<NewPantryBatchPayload> batches)?
        onLocalPantryImport,
    SupabaseClient? supabase,
  })  : _repository = shoppingRepository,
        _pantrySyncWriter = pantrySyncWriter,
        _onLocalPantryImport = onLocalPantryImport,
        _customSupabase = supabase;

  final ShoppingRepository _repository;
  final PantrySyncWriter? _pantrySyncWriter;
  final Future<void> Function(
    String userId,
    List<NewPantryBatchPayload> batches,
  )? _onLocalPantryImport;
  final SupabaseClient? _customSupabase;
  SupabaseClient get _supabase =>
      _customSupabase ?? ServerClient.instance;

  bool _isMockUser(String userId) =>
      userId.isEmpty ||
      userId.startsWith('mock_') ||
      userId.startsWith('guest_') ||
      userId == 'test_user_id';

  /// Generates preview of items before executing sync (`MOD-02-07` / `MOD-02-08`).
  Future<ShoppingSyncPreview> previewSync({
    required String userId,
    required String listId,
  }) async {
    final list = await _repository.getShoppingList(
      userId: userId,
      listId: listId,
    );
    if (list == null) throw const ShoppingNotFoundException();

    final allItems = await _repository.getItems(
      userId: userId,
      listId: listId,
    );

    final readyItems = <ShoppingItem>[];
    final incompleteItems = <ShoppingItem>[];
    final unboughtItems = <ShoppingItem>[];
    final alreadySyncedItems = <ShoppingItem>[];

    for (final item in allItems) {
      if (item.isSynced) {
        alreadySyncedItems.add(item);
      } else if (!item.isBought) {
        unboughtItems.add(item);
      } else if (item.isReadyForSync) {
        readyItems.add(item);
      } else {
        incompleteItems.add(item);
      }
    }

    return ShoppingSyncPreview(
      list: list,
      readyItems: readyItems,
      incompleteItems: incompleteItems,
      unboughtItems: unboughtItems,
      alreadySyncedItems: alreadySyncedItems,
    );
  }

  /// Executes atomic synchronization to pantry.
  ///
  /// - Local/Mock mode: validates `isReadyForSync`, forwards batches to local
  ///   pantry writer/callback, updates items & list counters.
  /// - Supabase mode: invokes PostgreSQL RPC `sync_shopping_to_pantry` in a
  ///   single ACID transaction with `SELECT ... FOR UPDATE` row locks.
  Future<ShoppingSyncResult> completeAndSyncAtomic({
    required String userId,
    required String listId,
    bool completeListIfUnboughtRemain = false,
  }) async {
    if (_isMockUser(userId)) {
      final currentList = await _repository.getShoppingList(
        userId: userId,
        listId: listId,
      );
      if (currentList == null) {
        throw const ShoppingNotFoundException('Danh sách mua sắm không tồn tại.');
      }
      final items = await _repository.getItems(
        userId: userId,
        listId: listId,
      );

      // Partial sync policy (SHP-WF-002): only sync items that pass isReadyForSync
      final readyItems = items.where((it) => it.isReadyForSync).toList();
      if (readyItems.isEmpty) {
        final alreadySynced = items.where((it) => it.isSynced).toList();
        final shouldComplete = items.isNotEmpty && alreadySynced.length == items.length;
        if (shouldComplete && !currentList.isCompleted) {
          await _repository.updateShoppingList(
            userId: userId,
            list: currentList.copyWith(
              status: ShoppingListStatus.completed,
              completedAt: DateTime.now(),
              totalItems: items.length,
              boughtItems: items.length,
              syncedItems: items.length,
            ),
          );
        }
        return ShoppingSyncResult(
          listId: listId,
          syncedCount: 0,
          retainedCount: items.where((it) => !it.isSynced).length,
          isListCompleted: currentList.isCompleted || shouldComplete,
          syncedItems: alreadySynced,
          message: 'Tất cả các mục đủ điều kiện đã được đồng bộ trước đó (chống lặp).',
        );
      }

      final now = DateTime.now();
      final payloads = readyItems
          .map(
            (item) => NewPantryBatchPayload(
              foodId: item.foodId,
              foodName: item.foodName,
              unitName: item.unitName,
              locationId: item.locationId!,
              locationName: item.locationName ?? item.locationId!,
              categoryName: item.categoryName ?? 'Khác',
              importDate: item.importDate ?? now,
              expiryDate: item.expiryDate!,
              quantity: item.actualQuantity,
              shoppingItemId: item.id,
              shoppingListName: currentList.name,
            ),
          )
          .toList();

      if (_onLocalPantryImport != null) {
        await _onLocalPantryImport(userId, payloads);
      } else if (_pantrySyncWriter != null) {
        await _pantrySyncWriter.importBatches(
          userId: userId,
          batches: payloads,
        );
      }

      final syncedNow = <ShoppingItem>[];
      for (final item in readyItems) {
        final updated = item.copyWith(
          isSynced: true,
          syncedAt: now,
          importDate: item.importDate ?? now,
        );
        await _repository.updateItem(
          userId: userId,
          listId: listId,
          item: updated,
        );
        syncedNow.add(updated);
      }

      final remainingUnsynced =
          items.where((it) => !it.isSynced).length - syncedNow.length;
      final totalSyncedNow =
          items.where((it) => it.isSynced).length + syncedNow.length;
      final shouldComplete =
          remainingUnsynced <= 0 || completeListIfUnboughtRemain;

      await _repository.updateShoppingList(
        userId: userId,
        list: currentList.copyWith(
          status: shouldComplete
              ? ShoppingListStatus.completed
              : ShoppingListStatus.open,
          completedAt: shouldComplete ? now : currentList.completedAt,
          syncedItems: totalSyncedNow,
        ),
      );

      return ShoppingSyncResult(
        listId: listId,
        syncedCount: syncedNow.length,
        retainedCount: remainingUnsynced < 0 ? 0 : remainingUnsynced,
        isListCompleted: shouldComplete,
        syncedItems: syncedNow,
        message: 'Đã đồng bộ thành công ${syncedNow.length} mục vào kho.',
      );
    }

    // --- Real Supabase path: Single atomic PostgreSQL RPC transaction ---
    final itemsBefore = await _repository.getItems(
      userId: userId,
      listId: listId,
    );

    final rpcResult = await _supabase.rpc(
      'sync_shopping_to_pantry',
      params: {
        'p_user_id': userId,
        'p_list_id': listId,
        'p_complete_if_unbought': completeListIfUnboughtRemain,
      },
    );

    final data = rpcResult is Map
        ? Map<String, dynamic>.from(rpcResult)
        : <String, dynamic>{};

    final status = data['status'] as String? ?? 'SYNCED';
    final syncedCount = (data['synced_count'] as num?)?.toInt() ?? 0;
    final retainedCount = (data['retained_count'] as num?)?.toInt() ?? 0;
    final isListCompleted = data['is_list_completed'] as bool? ?? false;
    final syncedIdSet = ((data['synced_item_ids'] as List?) ?? const [])
        .map((e) => e.toString())
        .toSet();

    final syncedItems = itemsBefore
        .where((it) => syncedIdSet.contains(it.id))
        .map((it) => it.copyWith(isSynced: true, syncedAt: DateTime.now()))
        .toList();

    if (status == 'ALREADY_SYNCED' || syncedCount == 0) {
      return ShoppingSyncResult(
        listId: listId,
        syncedCount: 0,
        retainedCount: retainedCount,
        isListCompleted: isListCompleted,
        syncedItems: itemsBefore.where((it) => it.isSynced).toList(),
        message: 'Tất cả các mục đủ điều kiện đã được đồng bộ trước đó (chống lặp).',
      );
    }

    return ShoppingSyncResult(
      listId: listId,
      syncedCount: syncedCount,
      retainedCount: retainedCount,
      isListCompleted: isListCompleted,
      syncedItems: syncedItems,
      message: 'Đã đồng bộ thành công $syncedCount mục vào kho.',
    );
  }
}
