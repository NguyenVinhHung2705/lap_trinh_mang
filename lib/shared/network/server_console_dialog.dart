import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import 'server_client.dart';

/// Nút trạng thái TCP Socket ở góc app (trên Android / màn hình hẹp).
class ServerStatusPill extends StatelessWidget {
  final VoidCallback? onTap;

  const ServerStatusPill({super.key, this.onTap});

  @override
  Widget build(BuildContext context) {
    final client = ServerClient.instance;
    return ValueListenableBuilder<bool>(
      valueListenable: client.isConnected,
      builder: (context, connected, _) {
        return Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap ?? () => ServerConsoleDialog.show(context),
            borderRadius: BorderRadius.circular(999),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFF0F172A).withOpacity(0.90),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: connected
                      ? AppColors.statusSuccess
                      : AppColors.statusWarning,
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
                    Icons.lan_outlined,
                    size: 14,
                    color: connected
                        ? AppColors.statusSuccess
                        : AppColors.statusWarning,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    connected ? 'TCP Socket' : 'Mất Socket',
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

/// Khung Live Console chia đôi màn hình dành cho Desktop (>= 900px).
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

/// Hộp thoại nhập IP:Port và xem trực tiếp gói tin TCP Socket trên Android.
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
      insetPadding: const EdgeInsets.all(14),
      backgroundColor: const Color(0xFF0F172A),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: SizedBox(
        width: 420,
        height: 520,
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
  late final TextEditingController _hostController;
  late final TextEditingController _portController;
  int _selectedTab = 0; // 0: Server Live Socket Logs, 1: Client Packet Log

  @override
  void initState() {
    super.initState();
    final client = ServerClient.instance;
    _hostController = TextEditingController(text: client.host);
    _portController = TextEditingController(text: client.port.toString());
    client.acquireLogViewer();
  }

  @override
  void dispose() {
    ServerClient.instance.releaseLogViewer();
    _hostController.dispose();
    _portController.dispose();
    super.dispose();
  }

  Future<void> _connectWithInput() async {
    final port = int.tryParse(_portController.text.trim()) ?? 9000;
    await ServerClient.instance.updateEndpoint(
      _hostController.text.trim(),
      port,
    );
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
            Row(
              children: [
                const Icon(Icons.lan_rounded, color: Color(0xFF34D399), size: 20),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'TCP Socket Client - Server Log',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: client.isConnected,
                  builder: (context, connected, _) {
                    final bg = connected
                        ? const Color(0xFF064E3B)
                        : const Color(0xFF78350F);
                    final fg = connected
                        ? const Color(0xFF6EE7B7)
                        : const Color(0xFFFCD34D);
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
                        connected ? 'TCP CONNECTED' : 'DISCONNECTED',
                        style: TextStyle(
                          color: fg,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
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
            const SizedBox(height: 6),
            ValueListenableBuilder<String>(
              valueListenable: client.serverInfoNotifier,
              builder: (context, info, _) {
                final text = info.isNotEmpty
                    ? 'Socket đang kết nối: $info'
                    : 'Đích mặc định: ${client.currentEndpoint} (Emulator: 10.0.2.2:9000)';
                return Text(
                  text,
                  style: const TextStyle(color: Colors.white70, fontSize: 11),
                );
              },
            ),
            const SizedBox(height: 8),

            // IP + Port input row
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _hostController,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                    decoration: InputDecoration(
                      isDense: true,
                      labelText: 'IP Server',
                      labelStyle:
                          const TextStyle(color: Colors.white54, fontSize: 11),
                      filled: true,
                      fillColor: const Color(0xFF1E293B),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _portController,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                    decoration: InputDecoration(
                      isDense: true,
                      labelText: 'Port',
                      labelStyle:
                          const TextStyle(color: Colors.white54, fontSize: 11),
                      filled: true,
                      fillColor: const Color(0xFF1E293B),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 11,
                    ),
                  ),
                  onPressed: _connectWithInput,
                  child: const Text('Kết nối', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
            const SizedBox(height: 8),

            // Tabs + Clear
            Row(
              children: [
                _TabChip(
                  label: 'Server Console',
                  selected: _selectedTab == 0,
                  onTap: () => setState(() => _selectedTab = 0),
                ),
                const SizedBox(width: 8),
                _TabChip(
                  label: 'Gói tin Client',
                  selected: _selectedTab == 1,
                  onTap: () => setState(() => _selectedTab = 1),
                ),
                const Spacer(),
                IconButton(
                  icon: const Icon(
                    Icons.refresh,
                    color: Colors.white70,
                    size: 18,
                  ),
                  tooltip: 'Kết nối lại TCP Socket',
                  onPressed: client.reconnectAndWatchLogs,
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
            const SizedBox(height: 6),

            // Log Console
            Expanded(
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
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
                              'Chưa nhận được log từ TCP Server.\nHãy chạy: dart run server/bin/server.dart (Port 9000).',
                        ),
                      )
                    : ValueListenableBuilder<List<String>>(
                        valueListenable: client.commandLogs,
                        builder: (context, logs, _) => _LogListView(
                          logs: logs,
                          emptyMessage: 'Chưa có gói tin nào được gửi đi.',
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
    if (line.contains('ERR') || line.contains('LOI')) {
      return const Color(0xFFF87171);
    }
    if (line.contains('GOI TIN NHAN') || line.contains('GUI: CMD|')) {
      return const Color(0xFF38BDF8);
    }
    if (line.contains('[SERVER XU LY]')) {
      return const Color(0xFFFBBF24);
    }
    if (line.contains('TRA KET QUA') ||
        line.contains('NHAN: RES|') ||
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
              fontSize: 11.5,
              height: 1.4,
              color: _colorForLine(line),
            ),
          ),
        );
      },
    );
  }
}
