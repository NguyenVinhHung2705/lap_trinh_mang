import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/theme/app_colors.dart';
import '../../data/adapters/pantry_adapter.dart';
import '../../data/models/shopping_item.dart';
import '../providers/shopping_providers.dart';

/// Form screen for manual item creation and editing (MOD-02-02 / FR-10).
class AddEditShoppingItemScreen extends ConsumerStatefulWidget {
  const AddEditShoppingItemScreen({
    super.key,
    required this.userId,
    required this.listId,
    this.editingItem,
  });

  final String userId;
  final String listId;
  final ShoppingItem? editingItem;

  @override
  ConsumerState<AddEditShoppingItemScreen> createState() =>
      _AddEditShoppingItemScreenState();
}

class _AddEditShoppingItemScreenState
    extends ConsumerState<AddEditShoppingItemScreen> {
  final _formKey = GlobalKey<FormState>();

  late TextEditingController _foodNameController;
  late TextEditingController _quantityController;
  late TextEditingController _noteController;

  String? _selectedFoodId;
  String? _selectedCatalogFoodName;
  String? _selectedUnitId;
  String? _selectedUnitName;
  String? _selectedCategoryId;
  String? _selectedCategoryName;
  bool _isOtherFood = false;
  String _otherFoodName = '';
  String? _selectedFoodCategory;
  bool _isSubmitting = false;

  bool get _isEditing => widget.editingItem != null;

  @override
  void initState() {
    super.initState();
    final item = widget.editingItem;
    _foodNameController = TextEditingController(text: item?.foodName ?? '');
    _quantityController = TextEditingController(
      text: item != null ? item.plannedQuantity.toString() : '1',
    );
    _noteController = TextEditingController(text: item?.note ?? '');

    _selectedFoodId = item?.foodId;
    _selectedCatalogFoodName = item?.foodName;
    _selectedUnitId = item?.unitId ?? 'kg';
    _selectedUnitName = item?.unitName ?? 'kg';
    _selectedCategoryId = item?.categoryId;
    _selectedCategoryName = item?.categoryName;
    _isOtherFood = item != null;
    _otherFoodName = item?.foodName ?? '';
    _selectedFoodCategory = item?.categoryName;
  }

  @override
  void dispose() {
    _foodNameController.dispose();
    _quantityController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final foodsAsync = ref.watch(pantryFoodsProvider(widget.userId));
    final unitsAsync = ref.watch(measurementUnitsProvider);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(
          _isEditing ? 'Chỉnh sửa mục mua' : 'Thêm thực phẩm cần mua',
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            color: AppColors.textPrimary,
            fontSize: 18,
          ),
        ),
        backgroundColor: AppColors.surface,
        elevation: 0,
        iconTheme: const IconThemeData(color: AppColors.textPrimary),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Food catalog picker
              if (!_isEditing) ...[
                const Text(
                  'Chọn thực phẩm:',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                foodsAsync.when(
                  data: _buildFoodCatalogPicker,
                  loading: () => const LinearProgressIndicator(),
                  error: (_, __) => _otherFoodOnlyPicker(),
                ),
                const SizedBox(height: 16),
              ],

              // Food Name Input
              if (_isEditing || _isOtherFood)
                TextFormField(
                  controller: _foodNameController,
                  autofocus: _isOtherFood,
                  decoration: InputDecoration(
                    labelText: 'Tên thực phẩm *',
                    hintText: 'Ví dụ: Thịt bò, Cà chua, Sữa tươi...',
                    border: OutlineInputBorder(
                      borderRadius:
                          BorderRadius.circular(AppColors.radiusInput),
                    ),
                    filled: true,
                    fillColor: AppColors.surface,
                  ),
                  validator: (val) {
                    if (val == null || val.trim().isEmpty) {
                      return 'Vui lòng nhập tên thực phẩm';
                    }
                    return null;
                  },
                ),
              const SizedBox(height: 16),

              // Quantity & Unit Row
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Planned Quantity
                  Expanded(
                    flex: 3,
                    child: TextFormField(
                      controller: _quantityController,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      decoration: InputDecoration(
                        labelText: 'Số lượng cần *',
                        border: OutlineInputBorder(
                          borderRadius:
                              BorderRadius.circular(AppColors.radiusInput),
                        ),
                        filled: true,
                        fillColor: AppColors.surface,
                      ),
                      validator: (val) {
                        final parsed = double.tryParse(val ?? '');
                        if (parsed == null || parsed <= 0) {
                          return 'Phải > 0';
                        }
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 12),

                  // Unit Dropdown
                  Expanded(
                    flex: 3,
                    child: unitsAsync.when(
                      data: (units) {
                        if (units.isEmpty) {
                          return const Text('Chưa có đơn vị');
                        }
                        final resolvedUnit = units.firstWhere(
                          (u) => u.id == _selectedUnitId,
                          orElse: () => units.first,
                        );
                        return DropdownButtonFormField<String>(
                          value: resolvedUnit.id,
                          decoration: InputDecoration(
                            labelText: 'Đơn vị *',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(
                                  AppColors.radiusInput),
                            ),
                            filled: true,
                            fillColor: AppColors.surface,
                          ),
                          items: units.map((u) {
                            return DropdownMenuItem<String>(
                              value: u.id,
                              child: Text(
                                '${u.name} (${u.symbol})',
                                overflow: TextOverflow.ellipsis,
                              ),
                            );
                          }).toList(),
                          onChanged: (val) {
                            if (val != null) {
                              final unit = units.firstWhere((u) => u.id == val);
                              setState(() {
                                _selectedUnitId = unit.id;
                                _selectedUnitName = unit.symbol.isNotEmpty
                                    ? unit.symbol
                                    : unit.name;
                              });
                            }
                          },
                        );
                      },
                      loading: () => const CircularProgressIndicator(),
                      error: (_, __) => const Text('Lỗi tải đơn vị'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Note Input
              TextFormField(
                controller: _noteController,
                decoration: InputDecoration(
                  labelText: 'Ghi chú thêm (tùy chọn)',
                  hintText: 'Ví dụ: Mua loại ít đường, tươi...',
                  border: OutlineInputBorder(
                    borderRadius:
                        BorderRadius.circular(AppColors.radiusInput),
                  ),
                  filled: true,
                  fillColor: AppColors.surface,
                ),
              ),
              const SizedBox(height: 32),

              // Submit Button
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _isSubmitting ? null : _handleSubmit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.circular(AppColors.radiusInput),
                    ),
                  ),
                  child: _isSubmitting
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          _isEditing ? 'Lưu thay đổi' : 'Thêm vào danh sách',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFoodCatalogPicker(List<PantryFoodInfo> foods) {
    final categories = <String>{
      for (final food in foods) _foodCategory(food),
    }..removeWhere((category) => category.trim().isEmpty);

    if (_selectedFoodCategory == null) {
      return _buildPickerCard(
        children: categories.isEmpty
            ? [
                ListTile(
                  leading: const Icon(Icons.category_outlined),
                  title: const Text('Chưa có danh mục thực phẩm'),
                  subtitle: const Text('Chọn Khác để nhập thủ công'),
                  onTap: _chooseOtherFood,
                ),
              ]
            : categories
                .map(
                  (category) => ListTile(
                    dense: true,
                    leading: const Icon(Icons.category_outlined,
                        color: AppColors.primary),
                    title: Text(category),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => setState(
                        () => _selectedFoodCategory = category),
                  ),
                )
                .toList(),
      );
    }

    final categoryFoods = foods
        .where((food) => _foodCategory(food) == _selectedFoodCategory)
        .toList();

    return Column(
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() {
              _selectedFoodCategory = null;
              _selectedFoodId = null;
              _selectedCatalogFoodName = null;
            }),
            icon: const Icon(Icons.arrow_back, size: 18),
            label: Text('Đổi danh mục ($_selectedFoodCategory)'),
          ),
        ),
        _buildPickerCard(
          children: [
            ...categoryFoods.map((food) {
              final isChosen = !_isOtherFood && _selectedFoodId == food.id;
              return ListTile(
                dense: true,
                leading: Icon(
                  isChosen
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  color: isChosen
                      ? AppColors.primary
                      : AppColors.textSecondary,
                ),
                title: Text(food.name),
                selected: isChosen,
                selectedTileColor: AppColors.primaryTint,
                onTap: () {
                  setState(() {
                    if (_isOtherFood) {
                      _otherFoodName = _foodNameController.text.trim();
                    }
                    _isOtherFood = false;
                    _selectedFoodId = food.id;
                    _selectedCatalogFoodName = food.name;
                    _selectedCategoryId = food.categoryId;
                    _selectedCategoryName =
                        food.categoryName ?? _selectedFoodCategory;
                  });
                },
              );
            }),
            ListTile(
              dense: true,
              leading: Icon(
                _isOtherFood
                    ? Icons.radio_button_checked
                    : Icons.add_circle_outline,
                color: _isOtherFood
                    ? AppColors.primary
                    : AppColors.primaryDark,
              ),
              title: const Text('Khác',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text('Nhập tên thực phẩm thủ công'),
              selected: _isOtherFood,
              selectedTileColor: AppColors.primaryTint,
              onTap: _chooseOtherFood,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPickerCard({required List<Widget> children}) {
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: AppColors.border),
        borderRadius: BorderRadius.circular(AppColors.radiusInput),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 280),
        child: ListView(shrinkWrap: true, children: children),
      ),
    );
  }

  String _foodCategory(PantryFoodInfo food) {
    final category = food.categoryName?.trim();
    return category == null || category.isEmpty ? 'Chưa phân loại' : category;
  }

  Widget _otherFoodOnlyPicker() {
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: AppColors.surface,
      child: ListTile(
        leading: const Icon(Icons.add_circle_outline, color: AppColors.primary),
        title: const Text('Khác'),
        subtitle: const Text('Nhập tên thực phẩm thủ công'),
        onTap: _chooseOtherFood,
      ),
    );
  }

  Future<void> _chooseOtherFood() async {
    // Keep the temporary dialog value as a plain string. Disposing a local
    // TextEditingController immediately after showDialog returns can race
    // with the dialog route teardown on Android.
    var enteredName = _isOtherFood ? _foodNameController.text : _otherFoodName;
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Nhập tên thực phẩm'),
        content: TextField(
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Tên thực phẩm *',
            hintText: 'Ví dụ: Nấm kim châm',
          ),
          onChanged: (value) => enteredName = value,
          onSubmitted: (value) =>
              Navigator.of(dialogContext).pop(value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Hủy'),
          ),
          ElevatedButton(
            onPressed: () {
              final value = enteredName.trim();
              if (value.isNotEmpty) {
                Navigator.of(dialogContext).pop(value);
              }
            },
            child: const Text('Xác nhận'),
          ),
        ],
      ),
    );

    if (!mounted || name == null || name.trim().isEmpty) return;
    setState(() {
      _isOtherFood = true;
      _selectedFoodId = null;
      _selectedCatalogFoodName = null;
      _selectedCategoryId = null;
      _selectedCategoryName = null;
      _otherFoodName = name.trim();
      _foodNameController.text = name.trim();
    });
  }

  Future<void> _handleSubmit() async {
    if (_isSubmitting || !_formKey.currentState!.validate()) return;

    if (!_isEditing && !_isOtherFood &&
        (_selectedFoodId == null || _selectedFoodId!.isEmpty)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Vui lòng chọn một thực phẩm hoặc chọn Khác.')),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    final foodName = _isOtherFood
        ? _foodNameController.text.trim()
        : (_selectedCatalogFoodName ?? '').trim();
    final quantity = double.parse(_quantityController.text.trim());
    final note = _noteController.text.trim();
    final foodId = (_selectedFoodId != null && _selectedFoodId!.isNotEmpty)
        ? _selectedFoodId!
        : 'food_${foodName.toLowerCase().replaceAll(RegExp(r'\s+'), '_')}';
    final unitId = _selectedUnitId ?? 'kg';
    final unitName = _selectedUnitName ?? 'kg';

    try {
      if (_isEditing) {
        final updated = widget.editingItem!.copyWith(
          foodName: foodName,
          plannedQuantity: quantity,
          unitId: unitId,
          unitName: unitName,
          note: note.isNotEmpty ? note : null,
          clearNote: note.isEmpty,
        );
        await ref.read(shoppingRepositoryProvider).updateItem(
              userId: widget.userId,
              listId: widget.listId,
              item: updated,
            );
      } else {
        await ref.read(shoppingServiceProvider).addItemManual(
              userId: widget.userId,
              listId: widget.listId,
              foodId: foodId,
              foodName: foodName,
              unitId: unitId,
              unitName: unitName,
              plannedQuantity: quantity,
              categoryId: _selectedCategoryId,
              categoryName: _selectedCategoryName,
              note: note.isNotEmpty ? note : null,
            );
      }

      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_isEditing
                ? 'Đã cập nhật $foodName'
                : 'Đã thêm $foodName vào danh sách mua'),
            backgroundColor: AppColors.statusSuccess,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Lỗi: $e'),
            backgroundColor: AppColors.statusDanger,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }
}

