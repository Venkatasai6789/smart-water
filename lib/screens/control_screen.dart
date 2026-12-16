import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/device_provider.dart';
import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';
import '../widgets/control/control_header.dart';
import '../widgets/control/daily_supply_card.dart';
import '../widgets/control/emergency_stop_section.dart';
import '../widgets/control/garden_watering_card.dart';
import 'control/control_command_bridge.dart';
import 'control/control_state_data.dart';

class ControlScreen extends StatefulWidget {
  /// Optional static state override (primarily for widget tests).
  final ControlStateData? stateOverride;

  /// Optional state stream override (e.g. direct fake-server WebSocket stream).
  final Stream<ControlStateData>? stateStreamOverride;

  /// Optional transport override (e.g. mock or HTTP contract transport).
  final ControlTransport? transportOverride;

  const ControlScreen({
    super.key,
    this.stateOverride,
    this.stateStreamOverride,
    this.transportOverride,
  });

  @override
  State<ControlScreen> createState() => _ControlScreenState();
}

class _ControlScreenState extends State<ControlScreen> {
  StreamSubscription<ControlStateData>? _streamSub;
  ControlStateData? _streamState;

  bool _sendingDailyMode = false;
  bool _sendingDailyTank = false;
  bool _sendingGardenMode = false;
  bool _sendingGardenPump = false;
  bool _sendingStopPump = false;
  bool _sendingEstop = false;

  int? _pendingDailyTank;
  int? _switchingFromDs;
  String? _switchingMessage;
  Timer? _handoverTimer;

  @override
  void initState() {
    super.initState();
    _subscribeStream();
  }

  @override
  void didUpdateWidget(covariant ControlScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.stateStreamOverride != widget.stateStreamOverride) {
      _streamSub?.cancel();
      _streamSub = null;
      _streamState = null;
      _subscribeStream();
    }
  }

  void _subscribeStream() {
    final stream = widget.stateStreamOverride;
    if (stream == null) return;
    _streamSub = stream.listen((next) {
      if (!mounted) return;
      setState(() {
        _streamState = next;
        _reconcileSwitchingBanner(next);
      });
    });
  }

  @override
  void dispose() {
    _streamSub?.cancel();
    _handoverTimer?.cancel();
    super.dispose();
  }

  ControlStateData _resolveState(BuildContext context) {
    if (_streamState != null) return _streamState!;
    if (widget.stateOverride != null) return widget.stateOverride!;

    final provider = context.watch<DeviceProvider>();
    dynamic connStatus;
    try {
      connStatus = (provider as dynamic).connectionStatus;
    } catch (_) {}
    return ControlStateData.fromDynamic(
      provider.state,
      connectionStatus: connStatus,
    );
  }

  ControlTransport _resolveTransport(BuildContext context) {
    if (widget.transportOverride != null) {
      return widget.transportOverride!;
    }
    return ProviderControlTransport(context.read<DeviceProvider>());
  }

  void _reconcileSwitchingBanner(ControlStateData state) {
    if (_pendingDailyTank == null) return;
    final done = state.ds == _pendingDailyTank ||
        (_switchingFromDs != null &&
            state.ds != _switchingFromDs &&
            state.ds != 0) ||
        state.dm != 2 ||
        state.estop ||
        !state.online;
    if (done) {
      _handoverTimer?.cancel();
      _handoverTimer = null;
      _pendingDailyTank = null;
      _switchingFromDs = null;
      _switchingMessage = null;
    }
  }

  void _showErrorSnackbar(String errorCode) {
    if (!mounted) return;
    final message = ControlStateData.mapErrorCode(errorCode);
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: AppColors.danger,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  Future<void> _handleDailyMode(int mode) async {
    if (_sendingDailyMode) return;
    setState(() => _sendingDailyMode = true);
    try {
      final res = await _resolveTransport(context)
          .setDailyMode(mode)
          .timeout(
            const Duration(seconds: 3),
            onTimeout: () => ControlAckResult.failure('TIMEOUT'),
          );
      if (!mounted) return;
      if (!res.ok) {
        _showErrorSnackbar(res.errorCode);
      }
    } finally {
      if (mounted) {
        setState(() => _sendingDailyMode = false);
      }
    }
  }

  Future<void> _handleDailyTank(ControlStateData state, int tank) async {
    if (_sendingDailyTank) return;

    String? switchMsg;
    int? fromDs;
    if (state.ds == 1 && tank == 2) {
      switchMsg = 'Switching Ground to Rain...';
      fromDs = 1;
    } else if (state.ds == 2 && tank == 1) {
      switchMsg = 'Switching Rain to Ground...';
      fromDs = 2;
    }

    _handoverTimer?.cancel();
    setState(() {
      _sendingDailyTank = true;
      _pendingDailyTank = tank;
      _switchingFromDs = fromDs;
      _switchingMessage = switchMsg;
    });

    if (switchMsg != null) {
      _handoverTimer = Timer(const Duration(seconds: 3), () {
        if (!mounted) return;
        setState(() {
          _pendingDailyTank = null;
          _switchingFromDs = null;
          _switchingMessage = null;
        });
      });
    }

    try {
      final res = await _resolveTransport(context)
          .setDailyTank(tank)
          .timeout(
            const Duration(seconds: 3),
            onTimeout: () => ControlAckResult.failure('TIMEOUT'),
          );
      if (!mounted) return;
      if (!res.ok) {
        _handoverTimer?.cancel();
        _handoverTimer = null;
        setState(() {
          _pendingDailyTank = null;
          _switchingFromDs = null;
          _switchingMessage = null;
        });
        _showErrorSnackbar(res.errorCode);
      } else if (switchMsg == null) {
        setState(() {
          _pendingDailyTank = null;
          _switchingFromDs = null;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _sendingDailyTank = false);
      }
    }
  }

  Future<void> _handleGardenMode(int mode) async {
    if (_sendingGardenMode) return;
    setState(() => _sendingGardenMode = true);
    try {
      final res = await _resolveTransport(context)
          .setGardenMode(mode)
          .timeout(
            const Duration(seconds: 3),
            onTimeout: () => ControlAckResult.failure('TIMEOUT'),
          );
      if (!mounted) return;
      if (!res.ok) {
        _showErrorSnackbar(res.errorCode);
      }
    } finally {
      if (mounted) {
        setState(() => _sendingGardenMode = false);
      }
    }
  }

  Future<void> _handleGardenPump(bool on) async {
    if (_sendingGardenPump) return;
    setState(() => _sendingGardenPump = true);
    try {
      final res = await _resolveTransport(context)
          .setGardenPump(on)
          .timeout(
            const Duration(seconds: 3),
            onTimeout: () => ControlAckResult.failure('TIMEOUT'),
          );
      if (!mounted) return;
      if (!res.ok) {
        _showErrorSnackbar(res.errorCode);
      }
    } finally {
      if (mounted) {
        setState(() => _sendingGardenPump = false);
      }
    }
  }

  Future<void> _handleStopManualPumps(ControlStateData state) async {
    if (_sendingStopPump || !state.hasManualPumpRunning) return;
    setState(() => _sendingStopPump = true);
    try {
      final transport = _resolveTransport(context);
      final results = <ControlAckResult>[];
      if (state.dm == 2 && (state.ds != 0 || state.dt != 0)) {
        results.add(
          await transport.setDailyTank(0).timeout(
                const Duration(seconds: 3),
                onTimeout: () => ControlAckResult.failure('TIMEOUT'),
              ),
        );
      }
      if (state.gm == 2 && state.gp) {
        results.add(
          await transport.setGardenPump(false).timeout(
                const Duration(seconds: 3),
                onTimeout: () => ControlAckResult.failure('TIMEOUT'),
              ),
        );
      }
      if (!mounted) return;
      for (final res in results) {
        if (!res.ok) {
          _showErrorSnackbar(res.errorCode);
          break;
        }
      }
    } finally {
      if (mounted) {
        setState(() => _sendingStopPump = false);
      }
    }
  }

  Future<void> _handleEstop(bool on) async {
    if (_sendingEstop) return;
    setState(() => _sendingEstop = true);
    try {
      final res = await _resolveTransport(context)
          .setEstop(on)
          .timeout(
            const Duration(seconds: 3),
            onTimeout: () => ControlAckResult.failure('TIMEOUT'),
          );
      if (!mounted) return;
      if (!res.ok) {
        _showErrorSnackbar(res.errorCode);
      }
    } finally {
      if (mounted) {
        setState(() => _sendingEstop = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = _resolveState(context);

    // Reconcile switching banner synchronously if provider emitted new ds.
    if (_pendingDailyTank != null) {
      final done = state.ds == _pendingDailyTank ||
          (_switchingFromDs != null &&
              state.ds != _switchingFromDs &&
              state.ds != 0) ||
          state.dm != 2 ||
          state.estop ||
          !state.online;
      if (done) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          setState(() => _reconcileSwitchingBanner(state));
        });
      }
    }

    final double connectionOpacity =
        !state.online ? 0.72 : (state.isStale ? 0.80 : 1.0);

    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppTokens.screenPadding,
            12.0,
            AppTokens.screenPadding,
            120.0, // Clearance for floating nav dock
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. Header, Running Together Chip & Subtitle
              ControlHeader(state: state),

              const SizedBox(height: AppTokens.space20),

              // 2. Red Emergency Stop Banner + Release Button when latched
              if (state.estop) ...[
                EmergencyStopBanner(
                  isSendingEstop: _sendingEstop,
                  online: state.online,
                  onRelease: () => _handleEstop(false),
                ),
                const SizedBox(height: AppTokens.space20),
              ],

              // 3. Two independent Logic v2 channel cards
              Opacity(
                opacity: connectionOpacity,
                child: Column(
                  children: [
                    DailySupplyCard(
                      state: state,
                      isSendingMode: _sendingDailyMode,
                      isSendingTank: _sendingDailyTank,
                      pendingTank: _pendingDailyTank,
                      switchingMessage: _switchingMessage,
                      onModeChanged: _handleDailyMode,
                      onTankSelected: (tank) => _handleDailyTank(state, tank),
                    ),

                    const SizedBox(height: AppTokens.space20),

                    GardenWateringCard(
                      state: state,
                      isSendingMode: _sendingGardenMode,
                      isSendingPump: _sendingGardenPump,
                      onModeChanged: _handleGardenMode,
                      onPumpToggled: _handleGardenPump,
                    ),
                  ],
                ),
              ),

              const SizedBox(height: AppTokens.space20),

              // 4. Stop Pump (manual only) + Slide to Emergency Stop
              ControlBottomActions(
                state: state,
                isSendingStopPump: _sendingStopPump,
                isSendingEstop: _sendingEstop,
                onStopPump: () => _handleStopManualPumps(state),
                onEstopConfirmed: () => _handleEstop(true),
              ),

              const SizedBox(height: AppTokens.space32),
            ],
          ),
        ),
      ),
    );
  }
}
