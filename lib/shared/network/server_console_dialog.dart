import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_colors.dart';
import 'server_client.dart';

/// Nút trạng thái gọn ở góc app (dùng trên mobile hoặc khi thu gọn Split Panel).
class ServerStatusPill extends StatelessWidget {
  final VoidCallback? onTap;

  const ServerStatusPill({super.key, this.onTap});

  @override
  Widget build(BuildContext context) {
    final client = ServerClient.instance;
    return ValueListenableBuilder<bool>(
      valueListenable: client.isWsConnected,
      builder: (context, connected, _) {
        return Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap ?? () => ServerConsoleDialog.show(context),
            borderRadius: BorderRadius.circular(999),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFF0F172A).withOpacity(0.88),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color:
                      connected ? AppColors.statusSuccess : AppColors.statusWarning,
                  width: 1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.18),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.terminal,
                    size: 14,
                    color: connected
                        ? AppColors.statusSuccess
                        : AppColors.statusWarning,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    connected ? 'WS Server' : 'HTTP Server',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Khung Live Console chia đôi màn hình dành cho Web Desktop (>= 900px).
class ServerLiveSplitPanel extends StatelessWidget {
  final VoidCallback? onCollapse;

  const ServerLiveSplitPanel({super.key, this.onCollapse});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF334155)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.16),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: _ServerConsoleBody(
        compact: false,
        headerTrailing: onCollapse == null
            ? null
            : TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white70,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                ),
                onPressed: onCollapse,
                icon: const Icon(Icons.chevron_right, size: 16),
                label: const Text('Thu gọn', style: TextStyle(fontSize: 12)),
              ),
      ),
    );
  }
}

/// Hộp thoại xem Log khi mở trên màn hình nhỏ / điện thoại.
class ServerConsoleDialog extends StatelessWidget {
  const ServerConsoleDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (_) => const ServerConsoleDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      backgroundColor: const Color(0xFF0F172A),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: SizedBox(
        width: 420,
        height: 500,
        child: _ServerConsoleBody(
          compact: true,
          headerTrailing: IconButton(
            icon: const Icon(Icons.close, color: Colors.white70, size: 18),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
      ),
    );
  }
}

class _ServerConsoleBody extends StatefulWidget {
  final bool compact;
  final Widget? headerTrailing;

  const _ServerConsoleBody({
    required this.compact,
    this.headerTrailing,
  });

  @override
  State<_ServerConsoleBody> createState() => _ServerConsoleBodyState();
}

class _ServerConsoleBodyState extends State<_ServerConsoleBody> {
  late final TextEditingController _urlController;
  int _selectedTab = 0; // 0: Server Live (/logs-ws), 1: Client Outbox
  bool _copiedLogsUrl = false;

  @override
  void initState() {
    super.initState();
    final client = ServerClient.instance;
    _urlController = TextEditingController(text: client.currentServerUrl);
    client.acquireLogViewer();
    client.serverUrlNotifier.addListener(_syncUrlField);
  }

  void _syncUrlField() {
    final latest = ServerClient.instance.currentServerUrl;
    if (_urlController.text != latest) {
      _urlController.text = latest;
    }
  }

  @override
  void dispose() {
    ServerClient.instance.serverUrlNotifier.removeListener(_syncUrlField);
    ServerClient.instance.releaseLogViewer();
    _urlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final client = ServerClient.instance;
    return Material(
      color: const Color(0xFF0F172A),
      child: Padding(
        padding: EdgeInsets.all(widget.compact ? 14 : 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              children: [
                const Icon(Icons.dns_rounded, color: Color(0xFF34D399), size: 20),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Dart Command Server • Live Console',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                ValueListenableBuilder<String>(
                  valueListenable: client.serverLogStatus,
                  builder: (context, status, _) {
                    final isLive = status == 'live';
                    final isWaking = status == 'waking';
                    final bg = isLive
                        ? const Color(0xFF064E3B)
                        : (isWaking
                            ? const Color(0xFF78350F)
                            : const Color(0xFF334155));
                    final fg = isLive
                        ? const Color(0xFF6EE7B7)
                        : (isWaking
                            ? const Color(0xFFFCD34D)
                            : Colors.white70);
                    final label = isLive
                        ? 'LIVE (WebSocket)'
                        : (isWaking ? 'Đang kết nối...' : 'Offline');
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: fg.withOpacity(0.5)),
                      ),
                      child: Text(
                        label,
                        style: TextStyle(
                          color: fg,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    );
                  },
                ),
                if (widget.headerTrailing != null) ...[
                  const SizedBox(width: 4),
                  widget.headerTrailing!,
                ],
              ],
            ),
            const SizedBox(height: 10),

            // URL bar + actions
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _urlController,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: const Color(0xFF1E293B),
                      hintText: 'wss://smart-food-life-server.onrender.com/ws',
                      hintStyle: const TextStyle(color: Colors.white38),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                  onPressed: () => client.updateServerUrl(_urlController.text),
                  child: const Text('Kết nối', style: TextStyle(fontSize: 12)),
                ),
                const SizedBox(width: 4),
                IconButton(
                  icon: const Icon(
                    Icons.refresh,
                    color: Colors.white70,
                    size: 18,
                  ),
                  tooltip: 'Kết nối lại /logs-ws',
                  onPressed: () =>
                      client.startServerLogStream(forceReconnect: true),
                ),
                IconButton(
                  icon: const Icon(
                    Icons.delete_outline,
                    color: Colors.white70,
                    size: 18,
                  ),
                  tooltip: 'Xóa log hiển thị',
                  onPressed: () {
                    if (_selectedTab == 0) {
                      client.clearServerStreamLogs();
                    } else {
                      client.clearLogs();
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),

            // Mode Tabs + Copy /logs URL
            Row(
              children: [
                _TabChip(
                  label: 'Server Live (/logs-ws)',
                  selected: _selectedTab == 0,
                  onTap: () => setState(() => _selectedTab = 0),
                ),
                const SizedBox(width: 8),
                _TabChip(
                  label: 'Client Outbox',
                  selected: _selectedTab == 1,
                  onTap: () => setState(() => _selectedTab = 1),
                ),
                const Spacer(),
                if (!widget.compact)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: _copiedLogsUrl
                          ? const Color(0xFF4ADE80)
                          : const Color(0xFF38BDF8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                    ),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: client.logsHttpUrl));
                      setState(() => _copiedLogsUrl = true);
                      Future<void>.delayed(const Duration(seconds: 2), () {
                        if (mounted) setState(() => _copiedLogsUrl = false);
                      });
                    },
                    icon: Icon(
                      _copiedLogsUrl ? Icons.check : Icons.copy,
                      size: 14,
                    ),
                    label: Text(
                      _copiedLogsUrl ? 'Đã copy!' : 'Copy link /logs',
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),

            // Console Box
            Expanded(
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF020617),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFF1E293B)),
                ),
                child: _selectedTab == 0
                    ? ValueListenableBuilder<List<String>>(
                        valueListenable: client.serverStreamLogs,
                        builder: (context, logs, _) => _LogListView(
                          logs: logs,
                          emptyMessage:
                              'Đang chờ nhận log từ Dart Command Server (/logs-ws)...\n'
                              'Nếu dùng Render Free Tier mới mở lần đầu, vui lòng chờ 20–30 giây để Server thức dậy.',
                        ),
                      )
                    : ValueListenableBuilder<List<String>>(
                        valueListenable: client.commandLogs,
                        builder: (context, logs, _) => _LogListView(
                          logs: logs,
                          emptyMessage: 'Chưa có command nào được gửi từ Client.',
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TabChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _TabChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF1E293B) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected
                ? const Color(0xFF38BDF8)
                : const Color(0xFF334155),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : Colors.white60,
            fontSize: 12,
            fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
          ),
        ),
      ),
    );
  }
}

class _LogListView extends StatelessWidget {
  final List<String> logs;
  final String emptyMessage;

  const _LogListView({
    required this.logs,
    required this.emptyMessage,
  });

  static Color _colorForLine(String line) {
    if (line.contains('ERROR') || line.contains('INTERNAL_ERROR')) {
      return const Color(0xFFF87171);
    }
    if (line.contains('-> SERVER] CMD:') || line.contains('CMD:')) {
      return const Color(0xFF38BDF8);
    }
    if (line.contains('[SERVER -> DB]')) {
      return const Color(0xFFFBBF24);
    }
    if (line.contains('RES: OK') ||
        line.contains('RES: SUBSCRIBED') ||
        line.contains('RES:') ||
        line.contains('WELCOME')) {
      return const Color(0xFF4ADE80);
    }
    if (line.contains('[SERVER]')) {
      return const Color(0xFFC084FC);
    }
    return const Color(0xFFE2E8F0);
  }

  @override
  Widget build(BuildContext context) {
    if (logs.isEmpty) {
      return Center(
        child: Text(
          emptyMessage,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white54, fontSize: 12, height: 1.5),
        ),
      );
    }
    return ListView.builder(
      reverse: true,
      itemCount: logs.length,
      itemBuilder: (context, index) {
        final line = logs[logs.length - 1 - index];
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: SelectableText(
            line,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 12,
              height: 1.45,
              color: _colorForLine(line),
            ),
          ),
        );
      },
    );
  }
}
