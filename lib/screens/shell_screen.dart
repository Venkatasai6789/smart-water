import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/device_state.dart';
import '../providers/device_provider.dart';
import '../services/background_service.dart';
import '../services/notification_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import '../theme/app_tokens.dart';
import '../widgets/widgets.dart';
import 'home_screen.dart';
import 'control_screen.dart';
import 'device_screen.dart';
import 'tank_detail_screen.dart';

class ShellScreen extends StatefulWidget {
  const ShellScreen({super.key});

  @override
  State<ShellScreen> createState() => _ShellScreenState();
}

class _ShellScreenState extends State<ShellScreen> with SingleTickerProviderStateMixin {
  int _activeTabIndex = 0;
  late AnimationController _tabTransitionController;
  late Animation<double> _slideAnimation;
  late Animation<double> _fadeAnimation;

  bool _batteryPromptScheduled = false;

  bool get _isTestEnv {
    try {
      return Platform.environment['FLUTTER_TEST'] == 'true' ||
          WidgetsBinding.instance.runtimeType.toString().contains('Test');
    } catch (_) {
      return false;
    }
  }

  @override
  void initState() {
    super.initState();
    _tabTransitionController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
    );

    _slideAnimation = Tween<double>(begin: 8.0, end: 0.0).animate(
      CurvedAnimation(parent: _tabTransitionController, curve: AppTokens.curveDefault),
    );

    _fadeAnimation = Tween<double>(begin: 0.6, end: 1.0).animate(
      CurvedAnimation(parent: _tabTransitionController, curve: Curves.easeIn),
    );

    _tabTransitionController.forward();

    if (!_isTestEnv) {
      NotificationService.instance.onNotificationTapped = (tankIndex) {
        if (!mounted || tankIndex == null) return;
        final tankId = TankId.fromEventTankIndex(tankIndex);
        if (tankId == null) return;
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => TankDetailScreen(tankId: tankId)),
        );
      };

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          NotificationService.instance.checkAndRequestPermission(context);
        }
      });
    }
  }

  void _onTabChanged(int index) {
    if (index == _activeTabIndex) return;
    setState(() => _activeTabIndex = index);
    _tabTransitionController.forward(from: 0.0);
  }

  @override
  void dispose() {
    _tabTransitionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DeviceProvider>();
    final state = provider.state;

    if (provider.isConnected && !provider.isMock && !_isTestEnv && !_batteryPromptScheduled) {
      _batteryPromptScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          BackgroundService.instance.maybeOfferBatteryOptimizationExemption(context);
        }
      });
    }

    // Snackbar error consumer
    final snackMessage = provider.consumeSnackbarMessage();
    if (snackMessage != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(snackMessage),
            backgroundColor: AppColors.danger,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        );
      });
    }

    final isOffline = !state.online;
    final alertInfo = _resolveGlobalAlert(state);

    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: Stack(
        children: [
          // 1. Tab Content Stack (Preserves scroll position per tab)
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _tabTransitionController,
              builder: (context, child) {
                return Opacity(
                  opacity: (isOffline ? 0.60 : 1.0) * _fadeAnimation.value,
                  child: Transform.translate(
                    offset: Offset(0, _slideAnimation.value),
                    child: IndexedStack(
                      index: _activeTabIndex,
                      children: const [
                        HomeScreen(),
                        ControlScreen(),
                        DeviceScreen(),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          // 2. Global Offline Status Strip (Top)
          if (isOffline)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  color: AppColors.ink,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(
                          color: AppColors.warning,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Device offline • Auto running locally • Last seen ${_formatLastSeen(state.lastSeen)}',
                        style: AppText.label.copyWith(color: Colors.white, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          // 3. Global Collapsible Alert Banner Area
          if (alertInfo != null && !isOffline)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: AlertBanner(
                  severity: alertInfo.severity,
                  message: alertInfo.message,
                  actionLabel: alertInfo.actionLabel,
                  onAction: alertInfo.onAction,
                ),
              ),
            ),

          // 4. Floating Capsule Navigation Dock
          Positioned(
            left: 0,
            right: 0,
            bottom: 16 + MediaQuery.of(context).padding.bottom,
            child: FloatingNav(
              currentIndex: _activeTabIndex,
              onTap: _onTabChanged,
              items: const [
                FloatingNavItem(icon: Icons.water_drop_outlined, label: 'Home'),
                FloatingNavItem(icon: Icons.tune_rounded, label: 'Control'),
                FloatingNavItem(icon: Icons.memory_rounded, label: 'Device'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  _AlertInfo? _resolveGlobalAlert(DeviceState state) {
    if (state.estop) {
      return _AlertInfo(
        severity: AlertSeverity.danger,
        message: 'Emergency stop latched! All pumps physically halted.',
        actionLabel: 'Control',
        onAction: () => _onTabChanged(1),
      );
    }

    if (state.groundHealth == TankHealth.fault ||
        state.rainHealth == TankHealth.fault ||
        state.recycleHealth == TankHealth.fault) {
      return const _AlertInfo(
        severity: AlertSeverity.danger,
        message: 'Ultrasonic sensor fault detected. Check wiring.',
      );
    }

    if (state.groundHealth == TankHealth.low && state.rainHealth == TankHealth.low) {
      return const _AlertInfo(
        severity: AlertSeverity.warning,
        message: 'Both Ground and Rain tanks are low. Daily supply paused.',
      );
    }

    return null;
  }

  String _formatLastSeen(DateTime? dt) {
    if (dt == null) return 'just now';
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    return '${diff.inHours}h ago';
  }
}

class _AlertInfo {
  final AlertSeverity severity;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _AlertInfo({
    required this.severity,
    required this.message,
    this.actionLabel,
    this.onAction,
  });
}
