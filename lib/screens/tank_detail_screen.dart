import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../models/device_state.dart';
import '../providers/device_provider.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import '../theme/app_tokens.dart';
import '../widgets/pump_switch.dart';
import '../widgets/status_chip.dart';
import '../widgets/tank_detail/tank_detail_data.dart';
import '../widgets/water_tank.dart';
import 'calibration/calibration_screen.dart';
import 'control_screen.dart';

class TankDetailScreen extends StatefulWidget {
  final TankId tankId;
  final VoidCallback? onOpenControl;

  const TankDetailScreen({
    super.key,
    required this.tankId,
    this.onOpenControl,
  });

  @override
  State<TankDetailScreen> createState() => _TankDetailScreenState();
}

class _TankDetailScreenState extends State<TankDetailScreen> {
  bool _isTaring = false;
  String? _tareMessage;
  CalTankResult? _tareResult;
  String? _tareError;

  String _formatTimer(int seconds) {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void _openControl(BuildContext context) {
    if (widget.onOpenControl != null) {
      widget.onOpenControl!();
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: AppColors.canvas,
          appBar: AppBar(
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
            title: Text('Control', style: AppText.title),
            centerTitle: true,
          ),
          body: const ControlScreen(),
        ),
      ),
    );
  }

  void _openCalibration(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CalibrationScreen(initialTank: widget.tankId),
      ),
    );
  }

  String _mapErrorCode(String? code) {
    if (code == null || code.isEmpty) return 'Calibration failed.';
    switch (code) {
      case 'UNSTABLE':
        return 'Water surface is moving. Wait a few seconds and retry.';
      case 'NO_ECHO':
        return 'No echo. Check sensor wiring and ensure sensor path is clear.';
      case 'OUT_OF_RANGE':
        return 'Distance out of range (valid range is 2.5 cm to 100 cm).';
      case 'BUSY_CAL':
        return 'Turn Daily and Garden Off first. Pumps must be stopped.';
      case 'NOT_TARED':
        return 'Zero the tank (Tare) first.';
      case 'FULL_TOO_CLOSE':
        return 'Full level is too close to sensor (< 2.5 cm).';
      case 'HEIGHT_TOO_SMALL':
        return 'Water height is too small (< 3.0 cm).';
      default:
        return 'Error: $code';
    }
  }

  Future<void> _handleTare(BuildContext context, DeviceProvider provider, TankDetailData data) async {
    final messenger = ScaffoldMessenger.of(context);
    final state = provider.state;
    final bool anyPumpRunning = state.ds != 0 || state.gp;

    if (anyPumpRunning) {
      final shouldStop = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text('Pumps Running'),
          content: const Text(
            'Water surface must be calm before zeroing. Stop all pumps now to proceed with taring?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
              child: const Text('Stop Pumps & Continue', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      );
      if (shouldStop == true) {
        await provider.setDailyMode(ChannelMode.off);
        await provider.setGardenMode(ChannelMode.off);
      } else {
        return;
      }
    }

    if (!context.mounted) return;

    // Modal Confirmation Dialog
    final distanceStr = data.distanceCm != null
        ? '${data.distanceCm!.toStringAsFixed(1)} cm'
        : 'Live Reading';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Confirm Tank Tare (${widget.tankId.displayName})'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Ensure ${widget.tankId.displayName} tank is empty (or at chosen zero baseline).',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            Text(
              'Current live distance: $distanceStr.\n\nSampling takes ~2.5 seconds (21 pings). This distance will be stored in NVS as 0.0% empty level.',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
            child: const Text('Zero Tank (Tare)'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      _isTaring = true;
      _tareMessage = 'Sampling 21 ultrasonic readings (~2.5 s)...';
      _tareError = null;
    });
    HapticFeedback.selectionClick();

    final result = await provider.tare({widget.tankId});

    if (!mounted) return;
    setState(() {
      _isTaring = false;
      _tareMessage = null;
      if (result.ok) {
        _tareResult = result.res.isNotEmpty ? result.res.first : null;
        _tareError = null;
      } else {
        _tareError = _mapErrorCode(result.err);
      }
    });

    if (result.ok) {
      HapticFeedback.heavyImpact();
      messenger.showSnackBar(
        SnackBar(
          content: Text('${widget.tankId.displayName} tank zeroed successfully! Level is now 0.0%.'),
          backgroundColor: AppColors.success,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } else {
      HapticFeedback.vibrate();
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DeviceProvider>();
    final state = provider.state;
    final data = TankDetailData.fromState(
      state,
      widget.tankId,
      connectionStatus: provider.connectionStatus,
    );
    final color = AppColors.forTank(widget.tankId.name);
    final double liveOpacity =
        data.isStale ? 0.50 : (data.isOffline ? 0.65 : 1.0);
    final cal = state.cal.forTank(widget.tankId.indexZeroBased);

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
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
        title: Text('${widget.tankId.displayName} Tank', style: AppText.title),
        centerTitle: true,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16.0),
            child: Center(
              child: Container(
                width: 40,
                height: 40,
                decoration: const BoxDecoration(
                  color: AppColors.surface,
                  shape: BoxShape.circle,
                  boxShadow: AppTokens.softShadow,
                ),
                child: PopupMenuButton<String>(
                  padding: EdgeInsets.zero,
                  icon: const Icon(
                    Icons.more_horiz_rounded,
                    color: AppColors.ink,
                  ),
                  tooltip: 'Options',
                  onSelected: (val) {
                    if (val == 'zero') {
                      _handleTare(context, provider, data);
                    } else if (val == 'calibrate') {
                      _openCalibration(context);
                    }
                  },
                  itemBuilder: (ctx) => [
                    PopupMenuItem(
                      value: 'zero',
                      child: Row(
                        children: [
                          const Icon(Icons.exposure_zero_rounded, size: 18, color: AppColors.ink),
                          const SizedBox(width: 10),
                          Text('Zero this tank (Tare)', style: AppText.label),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'calibrate',
                      child: Row(
                        children: [
                          const Icon(Icons.tune_rounded, size: 18, color: AppColors.ink),
                          const SizedBox(width: 10),
                          Text('Calibrate tank...', style: AppText.label),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.screenPadding,
          16.0,
          AppTokens.screenPadding,
          40.0,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 0. STALE / OFFLINE STATUS BANNER
            if (data.isOffline || data.isStale) ...[
              _ConnectionBanner(data: data),
              const SizedBox(height: AppTokens.space12),
            ],

            // 1. HERO CARD WITH LARGE WATER TANK
            Opacity(
              opacity: liveOpacity,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppTokens.space24),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: AppTokens.cardBorderRadius,
                  boxShadow: AppTokens.softShadow,
                ),
                child: Column(
                  children: [
                    WaterTank(
                      level: data.level != null ? (data.level! / 100.0) : null,
                      color: color,
                      state: data.waterTankHealth,
                      isRunning: data.isRunning,
                      size: WaterTankSize.large,
                      heroTag: 'tank_${widget.tankId.name}',
                    ),
                    const SizedBox(height: AppTokens.space16),
                    StatusChip(
                      status: data.chipType,
                      customLabel: data.chipLabel,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      data.caption,
                      style: AppText.bodySoft.copyWith(fontSize: 13),
                      textAlign: TextAlign.center,
                    ),
                    if (data.isRunning) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primaryTint,
                          borderRadius: AppTokens.pillBorderRadius,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.timer_outlined,
                              size: 14,
                              color: AppColors.primary,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'Active runtime: ${_formatTimer(data.runSec)}',
                                style: AppText.labelBold.copyWith(
                                  color: AppColors.primary,
                                  fontSize: 12,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),

            const SizedBox(height: AppTokens.space20),

            // 1.5 DEDICATED SENSOR BASELINE & TARE CARD
            Opacity(
              opacity: liveOpacity,
              child: _buildTareCard(context, provider, data, cal),
            ),

            const SizedBox(height: AppTokens.space24),

            // 2. 2x2 MODULAR DIAGNOSTICS & CONTROL GRID
            Text('Diagnostics & Specs', style: AppText.title),
            const SizedBox(height: AppTokens.space12),

            Opacity(
              opacity: liveOpacity,
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Card 1: PUMP CONTROL
                    Expanded(
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 156),
                        padding: const EdgeInsets.all(AppTokens.space16),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(24.0),
                          boxShadow: AppTokens.softShadow,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Container(
                                  width: 32,
                                  height: 32,
                                  decoration: BoxDecoration(
                                    color: color.withValues(alpha: 0.15),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    Icons.power_settings_new_rounded,
                                    size: 16,
                                    color: color,
                                  ),
                                ),
                                Text(
                                  data.isRunning ? 'ON' : 'OFF',
                                  style: AppText.labelBold.copyWith(
                                    color: data.isRunning
                                        ? AppColors.primary
                                        : AppColors.inkSoft,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Pump Switch',
                                  style: AppText.labelBold.copyWith(
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  data.isLocked
                                      ? (data.lockReason ?? 'Locked')
                                      : (widget.tankId == TankId.recycle
                                          ? 'Garden only • Tap to toggle'
                                          : 'Tap to toggle'),
                                  style: AppText.label.copyWith(
                                    fontSize: 11,
                                    color: data.isLocked
                                        ? AppColors.warning
                                        : AppColors.inkSoft,
                                  ),
                                  softWrap: true,
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Center(
                              child: PumpSwitch(
                                value: data.isRunning,
                                enabled: !data.isLocked,
                                isSending: TankDetailData.isSendingPump(
                                  provider,
                                  widget.tankId,
                                ),
                                lockedReason: data.lockReason,
                                onChanged: (val) async {
                                  final ok =
                                      await TankDetailData.sendPumpCommand(
                                    provider,
                                    widget.tankId,
                                    val,
                                  );
                                  if (!ok && context.mounted) {
                                    final msg =
                                        provider.consumeSnackbarMessage() ??
                                            'Device did not respond. Try again.';
                                    ScaffoldMessenger.of(context)
                                      ..hideCurrentSnackBar()
                                      ..showSnackBar(
                                        SnackBar(
                                          content: Text(msg),
                                          backgroundColor: AppColors.danger,
                                          behavior: SnackBarBehavior.floating,
                                        ),
                                      );
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),

                    // Card 2: LEVEL SENSOR
                    Expanded(
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 156),
                        padding: const EdgeInsets.all(AppTokens.space16),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(24.0),
                          boxShadow: AppTokens.softShadow,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Container(
                              width: 32,
                              height: 32,
                              decoration: const BoxDecoration(
                                color: AppColors.surfaceMuted,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.sensors_rounded,
                                size: 16,
                                color: AppColors.ink,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Level Sensor',
                                  style: AppText.labelBold.copyWith(
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  data.distanceText,
                                  style: AppText.bodySoft.copyWith(
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            StatusChip(
                              status: data.sensorChipType,
                              customLabel: data.sensorChipLabel,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

            Opacity(
              opacity: liveOpacity,
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Card 3: PRIORITY RULE
                    Expanded(
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 140),
                        padding: const EdgeInsets.all(AppTokens.space16),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(24.0),
                          boxShadow: AppTokens.softShadow,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 32,
                              height: 32,
                              decoration: const BoxDecoration(
                                color: AppColors.surfaceMuted,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.low_priority_rounded,
                                size: 16,
                                color: AppColors.ink,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Priority Rule',
                              style: AppText.labelBold.copyWith(fontSize: 13),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              data.priorityRuleText,
                              style: AppText.bodySoft.copyWith(fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),

                    // Card 4: PROTECTION LIMITS
                    Expanded(
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 140),
                        padding: const EdgeInsets.all(AppTokens.space16),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(24.0),
                          boxShadow: AppTokens.softShadow,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 32,
                              height: 32,
                              decoration: const BoxDecoration(
                                color: AppColors.surfaceMuted,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.security_rounded,
                                size: 16,
                                color: AppColors.ink,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Protection Limits',
                              style: AppText.labelBold.copyWith(fontSize: 13),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              data.protectionLimitsCutoffText,
                              style: AppText.bodySoft.copyWith(fontSize: 11),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              data.protectionLimitsMaxRunText,
                              style: AppText.bodySoft.copyWith(fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: AppTokens.space20),

            // 3. CURRENT MODE CONTEXT STRIP
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: AppColors.surfaceMuted,
                borderRadius: AppTokens.rowBorderRadius,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.info_outline,
                    size: 16,
                    color: AppColors.inkSoft,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        Text(
                          data.modeStripText,
                          style: AppText.labelBold.copyWith(fontSize: 13),
                        ),
                        InkWell(
                          onTap: () => _openControl(context),
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 2,
                              horizontal: 4,
                            ),
                            child: Text(
                              'Change in Control',
                              style: AppText.labelBold.copyWith(
                                color: AppColors.primary,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: AppTokens.space24),

            // 4. BOTTOM CALIBRATION BUTTON
            ElevatedButton.icon(
              onPressed: data.isOffline
                  ? null
                  : () => _openCalibration(context),
              icon: const Icon(Icons.tune_rounded, size: 18),
              label: Text('Calibrate ${widget.tankId.displayName} Tank'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.ink,
                foregroundColor: Colors.white,
                disabledBackgroundColor: AppColors.surfaceMuted,
                disabledForegroundColor: AppColors.inkFaint,
                minimumSize: const Size(double.infinity, 52),
                shape: RoundedRectangleBorder(
                  borderRadius: AppTokens.pillBorderRadius,
                ),
                elevation: 0,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTareCard(
    BuildContext context,
    DeviceProvider provider,
    TankDetailData data,
    TankCalibration cal,
  ) {
    final bool isStable = cal.spreadCm <= 0.6;
    final bool anyPumpRunning =
        data.isRunning || provider.state.ds != 0 || provider.state.gp;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppTokens.space20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppTokens.cardBorderRadius,
        boxShadow: AppTokens.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    const Icon(Icons.tune_rounded, color: AppColors.primary, size: 18),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Sensor Baseline & Tare',
                        style: AppText.labelBold.copyWith(fontSize: 13),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: isStable ? const Color(0xFFE8F5E9) : const Color(0xFFFFF4EC),
                  borderRadius: AppTokens.pillBorderRadius,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isStable ? Icons.check_circle_rounded : Icons.info_outline,
                      size: 11,
                      color: isStable ? AppColors.success : AppColors.warning,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      cal.spreadCm > 0
                          ? (isStable
                              ? '±${cal.spreadCm.toStringAsFixed(2)}cm'
                              : 'Noise')
                          : 'Monitoring',
                      style: AppText.label.copyWith(
                        fontSize: 10,
                        color: isStable ? AppColors.success : AppColors.warning,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Flexible(
                      child: Text(
                        data.distanceCm != null
                            ? data.distanceCm!.toStringAsFixed(1)
                            : 'Sensor offline',
                        style: AppText.title.copyWith(fontSize: 22),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (data.distanceCm != null) ...[
                      const SizedBox(width: 4),
                      Text('cm', style: AppText.label.copyWith(fontSize: 12, color: AppColors.inkSoft)),
                    ],
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    'Empty: ${cal.emptyCm > 0 ? "${cal.emptyCm.toStringAsFixed(1)}cm" : "Unset"}',
                    style: AppText.label.copyWith(fontSize: 11, color: AppColors.inkSoft),
                  ),
                  Text(
                    'Full: ${cal.fullCm > 0 ? "${cal.fullCm.toStringAsFixed(1)}cm" : "Unset"}',
                    style: AppText.label.copyWith(fontSize: 11, color: AppColors.inkSoft),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_isTaring) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.primaryTint,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _tareMessage ?? 'Sampling 21 readings...',
                      style: AppText.labelBold.copyWith(fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ] else if (_tareError != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFFECEB),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(Icons.error_outline_rounded, color: AppColors.danger, size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _tareError!,
                      style: AppText.labelBold.copyWith(color: AppColors.danger, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ] else if (_tareResult != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFE8F5E9),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(Icons.check_circle_rounded, color: AppColors.success, size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Zeroed: Empty at ${_tareResult!.emptyCm.toStringAsFixed(1)} cm • Spread ±${_tareResult!.spreadCm.toStringAsFixed(2)} cm • Level now 0.0%',
                      style: AppText.labelBold.copyWith(color: AppColors.success, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          ElevatedButton.icon(
            onPressed: data.isOffline
                ? null
                : () => _handleTare(context, provider, data),
            icon: const Icon(Icons.exposure_zero_rounded, size: 18),
            label: Text(
              anyPumpRunning
                  ? 'Stop Channels & Zero Tank (Tare)'
                  : 'Zero Tank (Tare)',
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: anyPumpRunning ? AppColors.warning : AppColors.primary,
              foregroundColor: anyPumpRunning ? AppColors.ink : Colors.white,
              minimumSize: const Size(double.infinity, 48),
              shape: RoundedRectangleBorder(borderRadius: AppTokens.pillBorderRadius),
              elevation: 0,
            ),
          ),
        ],
      ),
    );
  }
}

class _ConnectionBanner extends StatelessWidget {
  final TankDetailData data;

  const _ConnectionBanner({required this.data});

  @override
  Widget build(BuildContext context) {
    final bool offline = data.isOffline;
    final Color bg = offline
        ? AppColors.ink
        : AppColors.warning.withValues(alpha: 0.14);
    final Color fg = offline ? Colors.white : AppColors.ink;
    final IconData icon =
        offline ? Icons.cloud_off_rounded : Icons.schedule_rounded;

    final String message;
    if (offline) {
      message = data.lastUpdatedText != null
          ? 'Device offline • ${data.lastUpdatedText}'
          : 'Device offline';
    } else {
      message = data.lastUpdatedText ?? 'Last updated --:--:--';
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: AppTokens.rowBorderRadius,
      ),
      child: Row(
        children: [
          Icon(
            icon,
            size: 16,
            color: offline ? AppColors.warning : AppColors.warning,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: AppText.labelBold.copyWith(color: fg, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
