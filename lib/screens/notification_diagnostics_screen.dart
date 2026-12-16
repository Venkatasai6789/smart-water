import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../providers/device_provider.dart';
import '../services/background_service.dart';
import '../services/notification_service.dart';
import '../state/event_store.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import '../theme/app_tokens.dart';

class NotificationDiagnosticsScreen extends StatefulWidget {
  final NotificationService? notificationService;
  final BackgroundService? backgroundService;

  const NotificationDiagnosticsScreen({
    super.key,
    this.notificationService,
    this.backgroundService,
  });

  @override
  State<NotificationDiagnosticsScreen> createState() =>
      _NotificationDiagnosticsScreenState();
}

class _NotificationDiagnosticsScreenState
    extends State<NotificationDiagnosticsScreen> {
  bool? _permissionEnabled;
  int? _channelImportance;
  bool? _batteryIgnoring;
  bool _loadingSystemState = true;
  bool _sendingBoardTest = false;
  String? _boardTestResult;

  String _boardTestCode = 'TANK_FULL';
  int _boardTestTank = 1; // 0=Ground, 1=Rain, 2=Recycle

  NotificationService get _notif =>
      widget.notificationService ?? NotificationService.instance;

  BackgroundService get _bg =>
      widget.backgroundService ?? BackgroundService.instance;

  @override
  void initState() {
    super.initState();
    _refreshSystemStatus();
  }

  Future<void> _refreshSystemStatus() async {
    setState(() => _loadingSystemState = true);
    final enabled = await _notif.areNotificationsEnabled();
    final importance = await _notif.getTankChannelImportance();
    final battery = await _bg.isIgnoringBatteryOptimizations();
    if (!mounted) return;
    setState(() {
      _permissionEnabled = enabled;
      _channelImportance = importance;
      _batteryIgnoring = battery;
      _loadingSystemState = false;
    });
  }

  String _importanceLabel(int? importance) {
    if (importance == null) return 'Unknown / Non-Android';
    switch (importance) {
      case 5:
        return 'MAX (5) - Urgent Pop-up';
      case 4:
        return 'HIGH (4) - Sound & Pop-up';
      case 3:
        return 'DEFAULT (3) - Normal';
      case 2:
        return 'LOW (2) - Silent';
      case 1:
        return 'MIN (1) - Hidden';
      case 0:
        return 'NONE (0) - Muted!';
      default:
        return 'Level $importance';
    }
  }

  Future<void> _sendLocalTest() async {
    HapticFeedback.selectionClick();
    final res = await _notif.sendLocalTestNotification();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res.ok
              ? 'Local test notification posted to shade!'
              : 'Notification failed: ${res.error ?? "Unknown error"}',
        ),
        backgroundColor: res.ok ? AppColors.success : AppColors.danger,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _injectSyntheticEvent({
    required String code,
    int? tank,
    int? to,
    int? v,
    String r = 'TEST',
  }) async {
    HapticFeedback.selectionClick();
    final ts = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final synthId = -((DateTime.now().millisecondsSinceEpoch % 100000) + 10);
    final evt = DeviceEvent(
      boot: 0,
      id: synthId,
      ts: ts,
      code: code,
      tank: tank,
      to: to,
      v: v,
      r: r,
    );
    await _notif.injectLocalTestEvent(evt);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Injected local $code alert through pipeline'),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _sendBoardNotifyTest(DeviceProvider provider) async {
    setState(() {
      _sendingBoardTest = true;
      _boardTestResult = null;
    });
    HapticFeedback.mediumImpact();

    final res = await provider.sendNotifyTest(
      code: _boardTestCode,
      tank: _boardTestTank,
      r: 'TEST',
    );

    if (!mounted) return;
    setState(() {
      _sendingBoardTest = false;
      _boardTestResult = res.ok
          ? 'Board accepted notifytest ($_boardTestCode, tank $_boardTestTank)'
          : 'Board test failed: ${res.errorCode}';
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DeviceProvider>();

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        backgroundColor: AppColors.canvas,
        elevation: 0,
        leading: Padding(
          padding: const EdgeInsets.only(left: 16.0),
          child: Center(
            child: Container(
              width: 40,
              height: 40,
              decoration: const BoxDecoration(
                color: AppColors.surface,
                shape: BoxShape.circle,
                boxShadow: AppTokens.softShadow,
              ),
              child: IconButton(
                padding: EdgeInsets.zero,
                icon: const Icon(
                  Icons.arrow_back_ios_new_rounded,
                  size: 16,
                  color: AppColors.ink,
                ),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ),
        ),
        title: Text('Notification Diagnostics', style: AppText.title),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: AppColors.ink),
            tooltip: 'Refresh status',
            onPressed: _refreshSystemStatus,
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: _notif,
        builder: (context, _) {
          final lastEvt = _notif.lastEventReceived;
          final lastPost = _notif.lastNotificationPosted;
          final lastErr = _notif.lastNotificationError;

          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              AppTokens.screenPadding,
              12,
              AppTokens.screenPadding,
              40,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 0. Wi-Fi Connection Constraint Note
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.primaryTint,
                    borderRadius: AppTokens.cardBorderRadius,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.wifi_rounded, color: AppColors.primary, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          NotificationService.settingsNotice,
                          style: AppText.bodySoft.copyWith(
                            fontSize: 12,
                            color: AppColors.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 16),

                // 1. SYSTEM HEALTH STATUS
                _buildCard(
                  title: 'System & Channel Status',
                  child: _loadingSystemState
                      ? const Center(child: Padding(
                          padding: EdgeInsets.all(16.0),
                          child: CircularProgressIndicator(),
                        ))
                      : Column(
                          children: [
                            _statusRow(
                              'Permission (POST_NOTIFICATIONS)',
                              _permissionEnabled == true ? 'Granted' : 'Denied',
                              isGood: _permissionEnabled == true,
                              trailing: _permissionEnabled != true
                                  ? TextButton(
                                      onPressed: () async {
                                        await _notif.requestSystemPermission();
                                        await _refreshSystemStatus();
                                      },
                                      child: const Text('Grant'),
                                    )
                                  : null,
                            ),
                            _statusRow(
                              'Channel (${NotificationChannels.tankAlertsId})',
                              _importanceLabel(_channelImportance),
                              isGood: _channelImportance == null || _channelImportance! >= 4,
                            ),
                            _statusRow(
                              'Foreground Service',
                              _bg.isRunning ? 'Running (dataSync)' : 'Stopped (UI Isolate Owns)',
                              isGood: true,
                            ),
                            _statusRow(
                              'Alert Dispatch Owner',
                              _notif.isForegroundServiceOwning
                                  ? 'Background Service Isolate'
                                  : 'Main UI Isolate',
                              isGood: true,
                            ),
                            _statusRow(
                              'Battery Optimization',
                              _batteryIgnoring == true ? 'Exempt (Reliable)' : 'Optimized (May Kill)',
                              isGood: _batteryIgnoring == true,
                              trailing: _batteryIgnoring == false
                                  ? TextButton(
                                      onPressed: () async {
                                        await _bg.requestIgnoreBatteryOptimization();
                                        await _refreshSystemStatus();
                                      },
                                      child: const Text('Exempt'),
                                    )
                                  : null,
                            ),
                            _statusRow(
                              'Device Link',
                              provider.connectionStatus.name.toUpperCase(),
                              isGood: provider.isConnected,
                            ),
                          ],
                        ),
                ),

                const SizedBox(height: 16),

                // 2. TELEMETRY & LOGGING
                _buildCard(
                  title: 'Last Event & Notification Trace',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Last Event Received:', style: AppText.labelBold.copyWith(fontSize: 12)),
                      const SizedBox(height: 4),
                      Text(
                        lastEvt != null
                            ? '[${lastEvt.boot}:${lastEvt.id}] ${lastEvt.code} — ${lastEvt.title} (${lastEvt.body})'
                            : 'None yet in this session',
                        style: AppText.bodySoft.copyWith(fontSize: 12),
                      ),
                      const Divider(height: 20),
                      Text('Last Notification Posted:', style: AppText.labelBold.copyWith(fontSize: 12)),
                      const SizedBox(height: 4),
                      Text(
                        lastPost ?? 'None posted yet',
                        style: AppText.bodySoft.copyWith(fontSize: 12),
                      ),
                      if (lastErr != null) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFECEB),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            'Last Error: $lastErr',
                            style: AppText.labelBold.copyWith(
                              color: AppColors.danger,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(height: 16),

                // 3. LOCAL SHADE TEST & PIPELINE INJECTION
                _buildCard(
                  title: 'Local Pipeline Tests',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ElevatedButton.icon(
                        onPressed: _sendLocalTest,
                        icon: const Icon(Icons.notifications_active_rounded, size: 18),
                        label: const Text('Send test notification'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(double.infinity, 48),
                          shape: RoundedRectangleBorder(
                            borderRadius: AppTokens.pillBorderRadius,
                          ),
                          elevation: 0,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'Inject synthetic event per alert type:',
                        style: AppText.labelBold.copyWith(fontSize: 12, color: AppColors.inkSoft),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _injectChip('TANK_FULL', () => _injectSyntheticEvent(code: 'TANK_FULL', tank: 1, v: 92)),
                          _injectChip('TANK_LOW', () => _injectSyntheticEvent(code: 'TANK_LOW', tank: 0, v: 8)),
                          _injectChip('DAILY_SWITCH LOW', () => _injectSyntheticEvent(code: 'DAILY_SWITCH', tank: 0, to: 1, v: 9, r: 'LOW')),
                          _injectChip('DAILY_SWITCH FAULT', () => _injectSyntheticEvent(code: 'DAILY_SWITCH', tank: 0, to: 1, r: 'FAULT')),
                          _injectChip('DAILY_SWITCH RECOVERED', () => _injectSyntheticEvent(code: 'DAILY_SWITCH', tank: 1, to: 0, r: 'RECOVERED')),
                          _injectChip('DAILY_NO_SOURCE', () => _injectSyntheticEvent(code: 'DAILY_NO_SOURCE', tank: -1, to: -1)),
                          _injectChip('DAILY_MANUAL_STOPPED', () => _injectSyntheticEvent(code: 'DAILY_MANUAL_STOPPED', tank: 0)),
                          _injectChip('RECYCLE_LOW_WAIT', () => _injectSyntheticEvent(code: 'RECYCLE_LOW_WAIT', tank: 2)),
                          _injectChip('SENSOR_FAULT', () => _injectSyntheticEvent(code: 'SENSOR_FAULT', tank: 0)),
                          _injectChip('GARDEN_TIMEOUT', () => _injectSyntheticEvent(code: 'GARDEN_TIMEOUT')),
                          _injectChip('ESTOP', () => _injectSyntheticEvent(code: 'ESTOP')),
                          _injectChip('LINK_LOST_MANUAL', () => _injectSyntheticEvent(code: 'LINK_LOST_MANUAL')),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 16),

                // 4. BOARD TEST SECTION
                _buildCard(
                  title: 'Board Test (Hardware / Fake Server)',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Sends {"cmd":"notifytest"} over WebSocket/HTTP to verify end-to-end delivery from the board.',
                        style: AppText.bodySoft.copyWith(fontSize: 12),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: DropdownButtonFormField<String>(
                              initialValue: _boardTestCode,
                              isExpanded: true,
                              decoration: InputDecoration(
                                labelText: 'Event Code',
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              ),
                              items: const [
                                DropdownMenuItem(value: 'TANK_FULL', child: Text('TANK_FULL', overflow: TextOverflow.ellipsis)),
                                DropdownMenuItem(value: 'TANK_LOW', child: Text('TANK_LOW', overflow: TextOverflow.ellipsis)),
                                DropdownMenuItem(value: 'SENSOR_FAULT', child: Text('SENSOR_FAULT', overflow: TextOverflow.ellipsis)),
                                DropdownMenuItem(value: 'ESTOP', child: Text('ESTOP', overflow: TextOverflow.ellipsis)),
                                DropdownMenuItem(value: 'GARDEN_TIMEOUT', child: Text('GARDEN_TIMEOUT', overflow: TextOverflow.ellipsis)),
                                DropdownMenuItem(value: 'DAILY_NO_SOURCE', child: Text('DAILY_NO_SOURCE', overflow: TextOverflow.ellipsis)),
                              ],
                              onChanged: (val) {
                                if (val != null) setState(() => _boardTestCode = val);
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: DropdownButtonFormField<int>(
                              initialValue: _boardTestTank,
                              isExpanded: true,
                              decoration: InputDecoration(
                                labelText: 'Tank',
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              ),
                              items: const [
                                DropdownMenuItem(value: 0, child: Text('Ground (0)', overflow: TextOverflow.ellipsis)),
                                DropdownMenuItem(value: 1, child: Text('Rain (1)', overflow: TextOverflow.ellipsis)),
                                DropdownMenuItem(value: 2, child: Text('Recycle (2)', overflow: TextOverflow.ellipsis)),
                              ],
                              onChanged: (val) {
                                if (val != null) setState(() => _boardTestTank = val);
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      ElevatedButton.icon(
                        onPressed: _sendingBoardTest
                            ? null
                            : () => _sendBoardNotifyTest(provider),
                        icon: _sendingBoardTest
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.memory_rounded, size: 18),
                        label: const Text('Trigger Board Test Event'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.ink,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(double.infinity, 48),
                          shape: RoundedRectangleBorder(
                            borderRadius: AppTokens.pillBorderRadius,
                          ),
                          elevation: 0,
                        ),
                      ),
                      if (_boardTestResult != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          _boardTestResult!,
                          style: AppText.labelBold.copyWith(fontSize: 12, color: AppColors.primary),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildCard({required String title, required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppTokens.cardBorderRadius,
        boxShadow: AppTokens.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: AppText.title.copyWith(fontSize: 16)),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  Widget _statusRow(String label, String value, {required bool isGood, Widget? trailing}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6.0),
      child: Row(
        children: [
          Icon(
            isGood ? Icons.check_circle_rounded : Icons.warning_amber_rounded,
            size: 18,
            color: isGood ? AppColors.success : AppColors.warning,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: AppText.label.copyWith(fontSize: 11, color: AppColors.inkSoft)),
                Text(value, style: AppText.labelBold.copyWith(fontSize: 13)),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }

  Widget _injectChip(String label, VoidCallback onTap) {
    return ActionChip(
      label: Text(label, style: AppText.label.copyWith(fontSize: 11)),
      onPressed: onTap,
      backgroundColor: AppColors.surfaceMuted,
      side: BorderSide.none,
      shape: RoundedRectangleBorder(borderRadius: AppTokens.pillBorderRadius),
    );
  }
}
