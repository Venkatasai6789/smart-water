import 'package:flutter/material.dart';
import '../../screens/hardware/hardware_manager.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text.dart';
import '../../theme/app_tokens.dart';

/// Hidden developer dialog to override the target ESP32 IP (default 192.168.4.1).
class HardwareIpDialog extends StatefulWidget {
  final HardwareManager manager;

  const HardwareIpDialog({
    super.key,
    required this.manager,
  });

  static Future<void> show(
    BuildContext context, {
    required HardwareManager manager,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => HardwareIpDialog(manager: manager),
    );
  }

  @override
  State<HardwareIpDialog> createState() => _HardwareIpDialogState();
}

class _HardwareIpDialogState extends State<HardwareIpDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.manager.deviceIp);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    await widget.manager.setDeviceIp(text);
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _resetDefault() async {
    _controller.text = HardwareManager.defaultDeviceIp;
    await widget.manager.setDeviceIp(HardwareManager.defaultDeviceIp);
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: AppTokens.cardBorderRadius),
      title: Text('Device IP Address', style: AppText.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Override the ESP32 SoftAP host (default ${HardwareManager.defaultDeviceIp}). Saved in SharedPreferences.',
            style: AppText.bodySoft.copyWith(fontSize: 13),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _controller,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(
              labelText: 'Device IP (or host:port)',
              hintText: HardwareManager.defaultDeviceIp,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 12,
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _resetDefault,
          child: const Text('Reset 192.168.4.1'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _save,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.ink,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: AppTokens.pillBorderRadius,
            ),
          ),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
