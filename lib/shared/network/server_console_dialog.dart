import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import 'server_client.dart';

/// Nút & hộp thoại nhỏ giúp theo dõi trực tiếp log Command giữa Client và Dart Server.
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
                  color: connected ? AppColors.statusSuccess : AppColors.statusWarning,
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

class ServerConsoleDialog extends StatefulWidget {
  const ServerConsoleDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (_) => const ServerConsoleDialog(),
    );
  }

  @override
  State<ServerConsoleDialog> createState() => _ServerConsoleDialogState();
}

class _ServerConsoleDialogState extends State<ServerConsoleDialog> {
  late final TextEditingController _urlController;

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController(
      text: ServerClient.instance.currentServerUrl,
    );
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final client = ServerClient.instance;
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      backgroundColor: const Color(0xFF0F172A),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: SizedBox(
        width: 400,
        height: 480,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.dns_rounded, color: Color(0xFF34D399), size: 20),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Client - Server Command Log',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline, color: Colors.white70, size: 18),
                    tooltip: 'Xóa log',
                    onPressed: client.clearLogs,
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white70, size: 18),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 8),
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
                        hintText: 'ws://localhost:8080/ws',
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
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    ),
                    onPressed: () => client.updateServerUrl(_urlController.text),
                    child: const Text('Kết nối', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Expanded(
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF020617),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFF1E293B)),
                  ),
                  child: ValueListenableBuilder<List<String>>(
                    valueListenable: client.commandLogs,
                    builder: (context, logs, _) {
                      if (logs.isEmpty) {
                        return const Center(
                          child: Text(
                            'Chưa có command nào được gửi.',
                            style: TextStyle(color: Colors.white54, fontSize: 12),
                          ),
                        );
                      }
                      return ListView.builder(
                        reverse: true,
                        itemCount: logs.length,
                        itemBuilder: (context, index) {
                          final line = logs[logs.length - 1 - index];
                          final color = line.contains('ERROR')
                              ? const Color(0xFFF87171)
                              : line.contains('CMD:')
                                  ? const Color(0xFF38BDF8)
                                  : line.contains('RES:') || line.contains('WELCOME')
                                      ? const Color(0xFF4ADE80)
                                      : const Color(0xFFE2E8F0);
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Text(
                              line,
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 11,
                                color: color,
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
