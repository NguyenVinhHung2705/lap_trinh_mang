import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/network/server_client.dart';
import '../../../../shared/network/tcp_auth.dart';
import '../../../../shared/theme/app_colors.dart';
import '../providers/auth_providers.dart';

class AccountManagementScreen extends ConsumerStatefulWidget {
  const AccountManagementScreen({super.key});

  @override
  ConsumerState<AccountManagementScreen> createState() => _AccountManagementScreenState();
}

class _AccountManagementScreenState extends ConsumerState<AccountManagementScreen> {
  List<Map<String, dynamic>> _users = [];
  bool _loading = true;
  String? _error;
  Timer? _refreshTimer;
  bool _requestInFlight = false;
  bool _reauthenticating = false;
  String _query = '';
  String _roleFilter = 'ALL';
  String _presenceFilter = 'ALL';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    _refreshTimer = Timer.periodic(const Duration(minutes: 1), (_) => _load());
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (_requestInFlight) return;
    _requestInFlight = true;
    if (mounted) setState(() { _loading = _users.isEmpty; _error = null; });
    try {
      final caller = ref.read(currentUserIdProvider);
      dynamic data;
      try {
        data = await ServerClient.instance.rpc(
          'admin_list_users',
          params: {'callerUid': caller},
        );
      } on PostgrestException catch (error) {
        final isUnauthenticated = error.code == 'UNAUTHENTICATED' ||
            error.message.toUpperCase().contains('UNAUTHENTICATED') ||
            error.message.contains('Phiên đăng nhập không hợp lệ');
        if (!isUnauthenticated || _reauthenticating) rethrow;
        _reauthenticating = true;
        try {
          await TcpAuthClient.instance.reauthenticateCurrentSession();
        } finally {
          _reauthenticating = false;
        }
        data = await ServerClient.instance.rpc(
          'admin_list_users',
          params: {'callerUid': caller},
        );
      }
      if (mounted) {
        setState(() {
          _users = (data as List)
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _loading = false; });
    } finally {
      _requestInFlight = false;
    }
  }

  List<Map<String, dynamic>> get _filteredUsers {
    final query = _query.trim().toLowerCase();
    return _users.where((user) {
      final text = '${user['display_name'] ?? ''} ${user['email'] ?? ''} ${user['phone_number'] ?? ''}'.toLowerCase();
      final role = user['role']?.toString().toUpperCase() ?? 'USER';
      final presence = user['presence_status']?.toString() ?? 'offline';
      return (query.isEmpty || text.contains(query)) &&
          (_roleFilter == 'ALL' || role == _roleFilter) &&
          (_presenceFilter == 'ALL' || presence == _presenceFilter);
    }).toList();
  }

  int _count(String status) => _users.where((u) => u['presence_status'] == status).length;

  ({Color color, String label}) _presence(Map<String, dynamic> user) {
    final status = user['presence_status']?.toString();
    if (status == 'online') return (color: AppColors.statusSuccess, label: 'Đang online');
    if (status == 'idle') return (color: AppColors.statusWarning, label: 'Tạm vắng trên 5 phút');
    return (color: AppColors.textSecondary, label: 'Offline');
  }

  Future<void> _edit([Map<String, dynamic>? user]) async {
    final email = TextEditingController(text: user?['email']?.toString() ?? '');
    final name = TextEditingController(text: user?['display_name']?.toString() ?? user?['displayName']?.toString() ?? '');
    final phone = TextEditingController(text: user?['phone_number']?.toString() ?? '');
    final password = TextEditingController();
    var role = user?['role']?.toString() ?? 'USER';
    final isNew = user == null;
    final result = await showDialog<bool>(context: context, builder: (context) => StatefulBuilder(builder: (context, setDialog) => AlertDialog(
      title: Text(isNew ? 'Thêm tài khoản' : 'Chỉnh sửa tài khoản'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: email, enabled: isNew, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email')),
        TextField(controller: name, decoration: const InputDecoration(labelText: 'Tên hiển thị')),
        TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Số điện thoại')),
        TextField(controller: password, obscureText: true, decoration: InputDecoration(labelText: isNew ? 'Mật khẩu' : 'Mật khẩu mới (tùy chọn)')),
        DropdownButtonFormField<String>(value: role, items: const [DropdownMenuItem(value: 'USER', child: Text('USER')), DropdownMenuItem(value: 'ADMIN', child: Text('ADMIN'))], onChanged: (v) => setDialog(() => role = v ?? 'USER'), decoration: const InputDecoration(labelText: 'Vai trò')),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Hủy')), FilledButton(onPressed: () async {
        try {
          if (email.text.trim().isEmpty || !email.text.contains('@')) {
            throw const FormatException('Vui lòng nhập email hợp lệ.');
          }
          if (name.text.trim().isEmpty) {
            throw const FormatException('Vui lòng nhập tên hiển thị.');
          }
          if (isNew && password.text.length < 6) {
            throw const FormatException('Mật khẩu mới phải có ít nhất 6 ký tự.');
          }
          final params = {'callerUid': ref.read(currentUserIdProvider), 'email': email.text.trim(), 'displayName': name.text.trim(), 'phoneNumber': phone.text.trim(), 'role': role, if (password.text.isNotEmpty) 'password': password.text};
          if (isNew) { await ServerClient.instance.rpc('admin_create_user', params: params); } else { await ServerClient.instance.rpc('admin_update_user', params: {...params, 'uid': user['uid']}); }
          if (context.mounted) Navigator.pop(context, true);
        } catch (e) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString()))); }
      }, child: const Text('Lưu'))],
    )));
    email.dispose(); name.dispose(); phone.dispose(); password.dispose();
    if (result == true) _load();
  }

  Future<void> _delete(Map<String, dynamic> user) async {
    final ok = await showDialog<bool>(context: context, builder: (context) => AlertDialog(title: const Text('Xóa tài khoản?'), content: Text('Xóa ${user['email']} và hồ sơ liên quan?'), actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Hủy')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Xóa'))]));
    if (ok != true) return;
    try { await ServerClient.instance.rpc('admin_delete_user', params: {'callerUid': ref.read(currentUserIdProvider), 'uid': user['uid']}); _load(); } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString()))); }
  }

  @override
  Widget build(BuildContext context) {
    final users = _filteredUsers;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Quản lý tài khoản'),
        actions: [
          IconButton(
            tooltip: 'Làm mới danh sách',
            onPressed: _requestInFlight ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(),
        icon: const Icon(Icons.person_add_outlined),
        label: const Text('Thêm user'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null && _users.isEmpty
              ? _ErrorState(message: _error!, onRetry: _load)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverToBoxAdapter(child: _buildToolbar()),
                      if (_requestInFlight)
                        const SliverToBoxAdapter(
                          child: LinearProgressIndicator(minHeight: 2),
                        ),
                      if (users.isEmpty)
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: _EmptyState(
                            hasFilter: _query.isNotEmpty ||
                                _roleFilter != 'ALL' ||
                                _presenceFilter != 'ALL',
                          ),
                        )
                      else
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
                          sliver: SliverList.builder(
                            itemCount: users.length,
                            itemBuilder: (context, index) => _UserCard(
                              user: users[index],
                              presence: _presence(users[index]),
                              onEdit: () => _edit(users[index]),
                              onDelete: () => _delete(users[index]),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
    );
  }

  Widget _buildToolbar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${_users.length} tài khoản',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
          ),
          const SizedBox(height: 12),
          TextField(
            onChanged: (value) => setState(() => _query = value),
            decoration: InputDecoration(
              hintText: 'Tìm theo tên, email hoặc số điện thoại',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Xóa tìm kiếm',
                      onPressed: () => setState(() => _query = ''),
                      icon: const Icon(Icons.clear),
                    ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _FilterChip(
                label: 'Tất cả',
                selected: _roleFilter == 'ALL',
                onSelected: () => setState(() => _roleFilter = 'ALL'),
              ),
              _FilterChip(
                label: 'USER',
                selected: _roleFilter == 'USER',
                onSelected: () => setState(() => _roleFilter = 'USER'),
              ),
              _FilterChip(
                label: 'ADMIN',
                selected: _roleFilter == 'ADMIN',
                onSelected: () => setState(() => _roleFilter = 'ADMIN'),
              ),
              PopupMenuButton<String>(
                onSelected: (value) => setState(() => _presenceFilter = value),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'ALL', child: Text('Mọi trạng thái')),
                  PopupMenuItem(value: 'online', child: Text('Đang online')),
                  PopupMenuItem(value: 'idle', child: Text('Tạm vắng')),
                  PopupMenuItem(value: 'offline', child: Text('Offline')),
                ],
                child: Chip(
                  avatar: const Icon(Icons.circle, size: 10),
                  label: Text(_presenceFilter == 'ALL'
                      ? 'Trạng thái'
                      : _presenceFilter == 'online'
                          ? 'Online'
                          : _presenceFilter == 'idle'
                              ? 'Tạm vắng'
                              : 'Offline'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Online ${_count('online')}  ·  Tạm vắng ${_count('idle')}  ·  Offline ${_count('offline')}',
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _UserCard extends StatelessWidget {
  const _UserCard({
    required this.user,
    required this.presence,
    required this.onEdit,
    required this.onDelete,
  });

  final Map<String, dynamic> user;
  final ({Color color, String label}) presence;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final role = user['role']?.toString().toUpperCase() ?? 'USER';
    final name = user['display_name']?.toString().trim();
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppColors.radiusCard),
        side: const BorderSide(color: AppColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                CircleAvatar(
                  backgroundColor: AppColors.primaryTint,
                  foregroundColor: AppColors.primaryDark,
                  child: Icon(role == 'ADMIN'
                      ? Icons.admin_panel_settings_outlined
                      : Icons.person_outline),
                ),
                Positioned(
                  right: -1,
                  bottom: -1,
                  child: Container(
                    width: 13,
                    height: 13,
                    decoration: BoxDecoration(
                      color: presence.color,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.surface, width: 2),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name == null || name.isEmpty ? '${user['email']}' : name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${user['email']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      _StatusBadge(label: presence.label, color: presence.color),
                      _StatusBadge(
                        label: role,
                        color: role == 'ADMIN'
                            ? AppColors.primaryDark
                            : AppColors.textSecondary,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'IP: ${user['last_ip'] ?? 'Chưa có'}\n${user['last_ip_location'] ?? 'Chưa có thông tin địa điểm'}',
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.35,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Thao tác tài khoản',
              onSelected: (value) => value == 'edit' ? onEdit() : onDelete(),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: Text('Chỉnh sửa')),
                PopupMenuItem(value: 'delete', child: Text('Xóa tài khoản')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(AppColors.radiusBadge),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: color,
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.selected, required this.onSelected});

  final String label;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) => FilterChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onSelected(),
        selectedColor: AppColors.primaryTint,
        checkmarkColor: AppColors.primaryDark,
        side: BorderSide(color: selected ? AppColors.primary : AppColors.border),
      );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.hasFilter});

  final bool hasFilter;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(hasFilter ? Icons.search_off : Icons.people_outline,
                  size: 48, color: AppColors.textSecondary),
              const SizedBox(height: 12),
              Text(
                hasFilter ? 'Không tìm thấy tài khoản phù hợp' : 'Chưa có tài khoản nào',
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      );
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, size: 44, color: AppColors.statusDanger),
              const SizedBox(height: 12),
              const Text('Không tải được danh sách tài khoản', textAlign: TextAlign.center),
              const SizedBox(height: 6),
              Text(message, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              const SizedBox(height: 16),
              FilledButton.icon(onPressed: () { onRetry(); }, icon: const Icon(Icons.refresh), label: const Text('Thử lại')),
            ],
          ),
        ),
      );
}
