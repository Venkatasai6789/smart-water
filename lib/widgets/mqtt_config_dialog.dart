import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../providers/device_provider.dart';
import '../services/mock_device_service.dart';
import '../services/mqtt_device_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import '../theme/app_tokens.dart';

class MqttConfigDialog extends StatefulWidget {
  const MqttConfigDialog({super.key});

  static Future<void> show(BuildContext context) {
    HapticFeedback.selectionClick();
    return showDialog<void>(
      context: context,
      builder: (_) => const MqttConfigDialog(),
    );
  }

  @override
  State<MqttConfigDialog> createState() => _MqttConfigDialogState();
}

class _MqttConfigDialogState extends State<MqttConfigDialog> {
  late bool _useMock;
  final _hostController = TextEditingController(text: 'broker.emqx.io');
  final _portController = TextEditingController(text: '8883');
  final _prefixController = TextEditingController(text: 'swm');
  final _userController = TextEditingController();
  final _passController = TextEditingController();

  @override
  void initState() {
    super.initState();
    final provider = context.read<DeviceProvider>();
    _useMock = provider.isMock;
    _loadSavedPrefs();
  }

  Future<void> _loadSavedPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _hostController.text = prefs.getString('mqtt_host') ?? 'broker.emqx.io';
      _portController.text = (prefs.getInt('mqtt_port') ?? 8883).toString();
      _prefixController.text = prefs.getString('mqtt_prefix') ?? 'swm';
      _userController.text = prefs.getString('mqtt_user') ?? '';
      _passController.text = prefs.getString('mqtt_pass') ?? '';
    });
  }

  @override
  void dispose() {
    _hostController.dispose();
    _portController.dispose();
    _prefixController.dispose();
    _userController.dispose();
    _passController.dispose();
    super.dispose();
  }

  Future<void> _applySettings() async {
    HapticFeedback.heavyImpact();
    final provider = context.read<DeviceProvider>();
    final prefs = await SharedPreferences.getInstance();

    await prefs.setBool('use_mock', _useMock);
    await prefs.setString('mqtt_host', _hostController.text.trim());
    await prefs.setInt('mqtt_port', int.tryParse(_portController.text.trim()) ?? 8883);
    await prefs.setString('mqtt_prefix', _prefixController.text.trim());
    await prefs.setString('mqtt_user', _userController.text.trim());
    await prefs.setString('mqtt_pass', _passController.text.trim());

    if (_useMock) {
      provider.switchService(MockDeviceService());
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Switched to Mock Physics Simulation Engine.'),
            behavior: SnackBarBehavior.floating,
            backgroundColor: AppColors.ink,
          ),
        );
      }
    } else {
      final mqtt = await MqttDeviceService.fromPreferences();
      provider.switchService(mqtt);
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Connecting to MQTT broker ${_hostController.text.trim()}...'),
            behavior: SnackBarBehavior.floating,
            backgroundColor: AppColors.ink,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: AppTokens.cardBorderRadius),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppTokens.space24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: const Center(
                    child: Icon(Icons.hub_outlined, color: AppColors.primary, size: 20),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Hardware Connection', style: AppText.title),
                      Text('Mock Engine vs. ESP32 MQTT', style: AppText.bodySoft.copyWith(fontSize: 12)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Mode Selector
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: AppColors.surfaceMuted,
                borderRadius: AppTokens.pillBorderRadius,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _useMock = true),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          color: _useMock ? Colors.white : Colors.transparent,
                          borderRadius: AppTokens.pillBorderRadius,
                          boxShadow: _useMock ? AppTokens.softShadow : null,
                        ),
                        child: Center(
                          child: Text(
                            'Mock Physics',
                            style: AppText.labelBold.copyWith(
                              fontSize: 12,
                              color: _useMock ? AppColors.ink : AppColors.inkSoft,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _useMock = false),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          color: !_useMock ? Colors.white : Colors.transparent,
                          borderRadius: AppTokens.pillBorderRadius,
                          boxShadow: !_useMock ? AppTokens.softShadow : null,
                        ),
                        child: Center(
                          child: Text(
                            'Live MQTT (TLS)',
                            style: AppText.labelBold.copyWith(
                              fontSize: 12,
                              color: !_useMock ? AppColors.ink : AppColors.inkSoft,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            if (!_useMock) ...[
              const SizedBox(height: 20),
              TextField(
                controller: _hostController,
                decoration: InputDecoration(
                  labelText: 'Broker Host',
                  hintText: 'e.g. broker.emqx.io',
                  labelStyle: AppText.bodySoft.copyWith(fontSize: 13),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _portController,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: 'Port (TLS 8883)',
                        labelStyle: AppText.bodySoft.copyWith(fontSize: 13),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _prefixController,
                      decoration: InputDecoration(
                        labelText: 'Prefix',
                        labelStyle: AppText.bodySoft.copyWith(fontSize: 13),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _userController,
                decoration: InputDecoration(
                  labelText: 'Username (optional)',
                  labelStyle: AppText.bodySoft.copyWith(fontSize: 13),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _passController,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: 'Password (optional)',
                  labelStyle: AppText.bodySoft.copyWith(fontSize: 13),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                ),
              ),
            ],

            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text('Cancel', style: AppText.bodySoft),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: _applySettings,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.ink,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: AppTokens.pillBorderRadius),
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  ),
                  child: const Text('Save & Apply'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
