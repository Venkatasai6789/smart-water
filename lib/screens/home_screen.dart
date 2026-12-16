import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/device_state.dart';
import '../models/event.dart';
import '../providers/device_provider.dart';
import '../state/event_store.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import '../theme/app_tokens.dart';
import '../widgets/home/home_state.dart';
import '../widgets/widgets.dart';
import 'calibration/calibration_screen.dart';
import 'debug_state_screen.dart';
import 'home/usage_detail_screen.dart';
import 'notifications_screen.dart';
import 'tank_detail_screen.dart';

class HomeScreen extends StatefulWidget {
  final VoidCallback? onNotificationsTap;
  final VoidCallback? onUsageDetailTap;

  const HomeScreen({
    super.key,
    this.onNotificationsTap,
    this.onUsageDetailTap,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String _selectedFilter = 'All'; // All | Daily | Garden
  String _userName = '';
  String? _pendingQuickAction;
  TankId? _pendingPumpTank;
  Timer? _staleCheckTimer;
  ConnectionStateMode? _lastPolledConnection;

  @override
  void initState() {
    super.initState();
    _loadUserName();
    _staleCheckTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final provider = context.read<DeviceProvider>();
      final hs = _buildHomeState(provider);
      final current = hs.connectionStatus;
      if (_lastPolledConnection != null && current != _lastPolledConnection) {
        setState(() {
          _lastPolledConnection = current;
        });
      } else {
        _lastPolledConnection = current;
      }
    });
  }

  @override
  void dispose() {
    _staleCheckTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadUserName() async {
    final prefs = await SharedPreferences.getInstance();
    final name = prefs.getString('userName')?.trim();
    if (name != null && name.isNotEmpty && mounted) {
      setState(() => _userName = name);
    }
  }

  HomeState _buildHomeState(DeviceProvider provider) {
    ConnectionStatus? connStatus;
    try {
      final dyn = (provider as dynamic).connectionStatus;
      if (dyn is ConnectionStatus) connStatus = dyn;
    } catch (_) {}

    DateTime? lastSeenOverride;
    try {
      final dynLast = (provider as dynamic).lastStateAt;
      if (dynLast is DateTime) lastSeenOverride = dynLast;
    } catch (_) {}

    bool loaded = provider.isLoaded;
    try {
      final dynHas = (provider as dynamic).hasState;
      if (dynHas is bool) loaded = dynHas;
    } catch (_) {}

    return HomeState.from(
      rawState: provider.state,
      isLoaded: loaded,
      connectionStatus: connStatus,
      lastSeenOverride: lastSeenOverride,
    );
  }

  Future<void> _handleRefresh() async {
    final provider = context.read<DeviceProvider>();
    bool refreshed = false;
    try {
      await provider.refreshMetadata();
      refreshed = true;
    } catch (_) {}

    try {
      await (provider.service as dynamic).fetchState();
      refreshed = true;
    } on NoSuchMethodError {
      if (!refreshed) {
        await Future.delayed(const Duration(milliseconds: 300));
      }
    } catch (_) {}

    if (!mounted) return;
    if (refreshed) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('State refreshed from device.'),
          duration: Duration(seconds: 1),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _navigateToTankDetail(TankId id) {
    Navigator.of(context).push(
      PageRouteBuilder(
        transitionDuration: AppTokens.durationHero,
        pageBuilder: (context, animation, secondaryAnimation) =>
            TankDetailScreen(tankId: id),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return FadeTransition(
            opacity: animation,
            child: child,
          );
        },
      ),
    );
  }

  void _openNotifications(BuildContext context) {
    if (widget.onNotificationsTap != null) {
      widget.onNotificationsTap!();
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const NotificationsScreen(),
      ),
    );
  }

  void _openUsageDetail(BuildContext context) {
    if (widget.onUsageDetailTap != null) {
      widget.onUsageDetailTap!();
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const UsageDetailScreen(),
      ),
    );
  }

  void _showErrorSnackBar(String message) {
    if (!mounted) return;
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

  bool _isCmdSuccess(dynamic res) {
    if (res is bool) return res;
    if (res is CmdResult) return res.ok;
    return res == true;
  }

  Future<bool> _sendDailyMode(DeviceProvider provider, ChannelMode mode) async {
    try {
      final result = await (provider as dynamic).setDailyMode(mode);
      return _isCmdSuccess(result);
    } on NoSuchMethodError {
      if (mode == ChannelMode.off) {
        return _isCmdSuccess(await (provider as dynamic).setMode(OperatingMode.off));
      }
      final modeOk = _isCmdSuccess(
        await (provider as dynamic).setMode(OperatingMode.daily),
      );
      if (!modeOk) return false;
      return _isCmdSuccess(
        await (provider as dynamic).setControl(
          mode == ChannelMode.auto ? ControlMode.auto : ControlMode.manual,
        ),
      );
    }
  }

  Future<bool> _sendGardenMode(DeviceProvider provider, ChannelMode mode) async {
    try {
      final result = await (provider as dynamic).setGardenMode(mode);
      return _isCmdSuccess(result);
    } on NoSuchMethodError {
      if (mode == ChannelMode.off) {
        return _isCmdSuccess(await (provider as dynamic).setMode(OperatingMode.off));
      }
      final modeOk = _isCmdSuccess(
        await (provider as dynamic).setMode(OperatingMode.garden),
      );
      if (!modeOk) return false;
      return _isCmdSuccess(
        await (provider as dynamic).setControl(
          mode == ChannelMode.auto ? ControlMode.auto : ControlMode.manual,
        ),
      );
    }
  }

  Future<bool> _sendGardenPump(DeviceProvider provider, bool on) async {
    try {
      final result = await (provider as dynamic).setGardenPump(on);
      return _isCmdSuccess(result);
    } on NoSuchMethodError {
      return _isCmdSuccess(
        await (provider as dynamic).setManualTank(on ? TankId.recycle : null),
      );
    }
  }

  Future<bool> _sendDailyTank(DeviceProvider provider, TankId? tank) async {
    try {
      final result = await (provider as dynamic).setDailyTank(tank);
      return _isCmdSuccess(result);
    } on TypeError {
      try {
        final result = await (provider as dynamic)
            .setDailyTank(tank?.contractValue ?? 0);
        return _isCmdSuccess(result);
      } catch (_) {
        return false;
      }
    } on NoSuchMethodError {
      return _isCmdSuccess(
        await (provider as dynamic).setManualTank(tank),
      );
    }
  }

  Future<void> _runQuickAction(
    String actionId,
    Future<bool> Function() command,
    String failureMessage,
  ) async {
    if (_pendingQuickAction != null) return;
    setState(() => _pendingQuickAction = actionId);

    bool ok = false;
    try {
      ok = await command();
    } catch (_) {
      ok = false;
    }

    if (!mounted) return;
    setState(() => _pendingQuickAction = null);

    if (!ok) {
      final providerMsg = context.read<DeviceProvider>().consumeSnackbarMessage();
      _showErrorSnackBar(providerMsg ?? failureMessage);
    }
  }

  Future<void> _togglePump(
    DeviceProvider provider,
    TankId tank,
    bool turnOn,
  ) async {
    if (_pendingPumpTank != null) return;
    setState(() => _pendingPumpTank = tank);

    bool ok = false;
    try {
      if (tank == TankId.recycle) {
        ok = await _sendGardenPump(provider, turnOn);
      } else {
        ok = await _sendDailyTank(provider, turnOn ? tank : null);
      }
    } catch (_) {
      ok = false;
    }

    if (!mounted) return;
    setState(() => _pendingPumpTank = null);

    if (!ok) {
      final providerMsg = provider.consumeSnackbarMessage();
      _showErrorSnackBar(
        providerMsg ?? 'Command failed or timed out for ${tank.displayName} pump.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DeviceProvider>();
    EventStore? providedEventStore;
    try {
      providedEventStore = context.watch<EventStore>();
    } catch (_) {
      providedEventStore = null;
    }

    final homeState = _buildHomeState(provider);
    _lastPolledConnection = homeState.connectionStatus;
    final banner = homeState.globalBanner;

    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _handleRefresh,
          color: AppColors.primary,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
              AppTokens.screenPadding,
              12.0,
              AppTokens.screenPadding,
              120.0, // Floating nav dock clearance
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. HEADER ROW: Avatar + Lime Live Pill + Bell Badge + Connection Dot
                if (providedEventStore != null)
                  _buildHeaderRow(homeState, providedEventStore.unreadCount)
                else
                  AnimatedBuilder(
                    animation: EventStore.instance,
                    builder: (context, _) => _buildHeaderRow(
                      homeState,
                      EventStore.instance.unreadCount,
                    ),
                  ),

                if (banner != null) ...[
                  const SizedBox(height: AppTokens.space12),
                  _buildGlobalBanner(banner),
                ],

                const SizedBox(height: AppTokens.space20),

                // 2. DISPLAY TITLE
                Text('Your Water\nOverview', style: AppText.display),

                const SizedBox(height: AppTokens.space16),

                // 3. SCOPE FILTER CHIPS: All | Daily | Garden
                _buildFilterChips(),

                const SizedBox(height: AppTokens.space20),

                // 4. HERO TANK MANIFOLD CARD
                if (!homeState.isLoaded)
                  const SkeletonHeroTankCard()
                else
                  _buildHeroTankCard(homeState),

                const SizedBox(height: AppTokens.space24),

                // 5. QUICK ACTIONS SECTION
                Text('Quick Actions', style: AppText.title),
                const SizedBox(height: AppTokens.space12),
                _buildQuickActions(provider, homeState),

                const SizedBox(height: AppTokens.space24),

                // 6. SOIL MOISTURE CARD (Hidden in Daily mode)
                if (_selectedFilter != 'Daily') ...[
                  if (!homeState.isLoaded)
                    const SkeletonSoilCard()
                  else
                    _buildSoilCard(homeState),
                  const SizedBox(height: AppTokens.space24),
                ],

                // 7. PUMPS MANAGEMENT LIST
                Text('Manage Pumps', style: AppText.title),
                const SizedBox(height: AppTokens.space12),
                if (!homeState.isLoaded)
                  const SkeletonListRows()
                else
                  _buildPumpsList(provider, homeState),

                const SizedBox(height: AppTokens.space24),

                // 8. TODAY'S USAGE ANALYTICS
                if (!homeState.isLoaded)
                  const SkeletonListRows()
                else
                  _buildUsageAnalytics(homeState),

                const SizedBox(height: AppTokens.space32),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeaderRow(HomeState homeState, int unreadCount) {
    final displayName = _userName.isNotEmpty ? _userName : 'there';
    final avatarChar = _userName.isNotEmpty ? _userName[0].toUpperCase() : 'W';
    final greetingText = homeState.isLoaded
        ? 'Hi, $displayName - ${homeState.greetingPumpsText}'
        : 'Hi, $displayName - Connecting...';

    final Color connectionDotColor;
    switch (homeState.connectionStatus) {
      case ConnectionStateMode.connected:
        connectionDotColor = AppColors.success;
        break;
      case ConnectionStateMode.stale:
        connectionDotColor = const Color(0xFFF59E0B); // Amber
        break;
      case ConnectionStateMode.disconnected:
        connectionDotColor = AppColors.danger;
        break;
    }

    return Row(
      children: [
        // User Avatar
        Container(
          width: 44,
          height: 44,
          decoration: const BoxDecoration(
            color: AppColors.surface,
            shape: BoxShape.circle,
            boxShadow: AppTokens.softShadow,
          ),
          child: Center(
            child: Text(
              avatarChar,
              style: AppText.title.copyWith(fontSize: 18, color: AppColors.primary),
            ),
          ),
        ),
        const SizedBox(width: 12),

        // Lime Live Greeting Pill
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.live,
              borderRadius: AppTokens.pillBorderRadius,
              boxShadow: [
                BoxShadow(
                  color: AppColors.live.withValues(alpha: 0.35),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    color: AppColors.ink,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    greetingText,
                    style: AppText.labelBold.copyWith(
                      color: AppColors.ink,
                      fontSize: 12,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 10),

        // Bell Button with Unread Count Badge
        Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: const BoxDecoration(
                color: AppColors.surface,
                shape: BoxShape.circle,
                boxShadow: AppTokens.softShadow,
              ),
              child: IconButton(
                icon: const Icon(
                  Icons.notifications_none_rounded,
                  size: 20,
                  color: AppColors.ink,
                ),
                tooltip: 'Notifications',
                onPressed: () => _openNotifications(context),
              ),
            ),
            if (unreadCount > 0)
              Positioned(
                right: -2,
                top: -2,
                child: Container(
                  key: const ValueKey('home_bell_badge'),
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                  constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                  decoration: BoxDecoration(
                    color: AppColors.danger,
                    borderRadius: AppTokens.pillBorderRadius,
                    border: Border.all(color: AppColors.surface, width: 1.5),
                  ),
                  child: Center(
                    child: Text(
                      unreadCount > 99 ? '99+' : '$unreadCount',
                      style: AppText.labelBold.copyWith(
                        color: Colors.white,
                        fontSize: 10,
                        height: 1.0,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(width: 8),

        // Debug Button with Connected/Stale/Disconnected Dot
        Container(
          width: 44,
          height: 44,
          decoration: const BoxDecoration(
            color: AppColors.surface,
            shape: BoxShape.circle,
            boxShadow: AppTokens.softShadow,
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              IconButton(
                icon: const Icon(
                  Icons.bug_report_outlined,
                  size: 20,
                  color: AppColors.ink,
                ),
                tooltip: 'Hardware Debugger',
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const DebugStateScreen()),
                  );
                },
              ),
              Positioned(
                right: 9,
                bottom: 9,
                child: Container(
                  key: const ValueKey('home_connection_dot'),
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: connectionDotColor,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.surface, width: 1),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildGlobalBanner(HomeBannerData banner) {
    Color bgColor;
    Color borderColor;
    Color iconColor;
    IconData icon;

    switch (banner.severity) {
      case HomeBannerSeverity.info:
        bgColor = AppColors.primaryTint;
        borderColor = AppColors.primary.withValues(alpha: 0.3);
        iconColor = AppColors.primary;
        icon = Icons.info_outline_rounded;
        break;
      case HomeBannerSeverity.warning:
        bgColor = const Color(0xFFFFF4EC);
        borderColor = AppColors.warning.withValues(alpha: 0.4);
        iconColor = AppColors.warning;
        icon = Icons.warning_amber_rounded;
        break;
      case HomeBannerSeverity.danger:
        bgColor = const Color(0xFFFFECEB);
        borderColor = AppColors.danger.withValues(alpha: 0.4);
        iconColor = AppColors.danger;
        icon = Icons.error_outline_rounded;
        break;
    }

    final bannerWidget = Container(
      key: const ValueKey('home_global_banner'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(16.0),
        border: Border.all(color: borderColor, width: 1.0),
      ),
      child: Row(
        children: [
          Icon(icon, color: iconColor, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              banner.message,
              style: AppText.labelBold.copyWith(
                color: AppColors.ink,
                fontSize: 13,
              ),
            ),
          ),
          if (banner.isCalibration) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.warning,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'Zero Now',
                style: AppText.labelBold.copyWith(color: AppColors.ink, fontSize: 11),
              ),
            ),
          ],
        ],
      ),
    );

    if (banner.isCalibration) {
      return GestureDetector(
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const CalibrationScreen()),
          );
        },
        behavior: HitTestBehavior.opaque,
        child: bannerWidget,
      );
    }

    return bannerWidget;
  }

  Widget _buildFilterChips() {
    final filters = ['All', 'Daily', 'Garden'];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: filters.map((f) {
          final isSelected = _selectedFilter == f;
          return Padding(
            padding: const EdgeInsets.only(right: 8.0),
            child: GestureDetector(
              onTap: () => setState(() => _selectedFilter = f),
              child: AnimatedContainer(
                duration: AppTokens.durationFast,
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                decoration: BoxDecoration(
                  color: isSelected ? AppColors.primaryTint : AppColors.surface,
                  borderRadius: AppTokens.pillBorderRadius,
                  border: Border.all(
                    color: isSelected ? AppColors.primary : AppColors.hairline,
                    width: 1.0,
                  ),
                  boxShadow: isSelected ? null : AppTokens.softShadow,
                ),
                child: Text(
                  f,
                  style: AppText.labelBold.copyWith(
                    color: isSelected ? AppColors.primary : AppColors.inkSoft,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildHeroTankCard(HomeState homeState) {
    final showGround = _selectedFilter != 'Garden';
    final showRain = _selectedFilter != 'Garden';
    final showRecycle = _selectedFilter != 'Daily';

    final isGreyed = homeState.isOfflineOrStale;
    final anyPumpRunning = homeState.runningPumpCount > 0;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppTokens.space20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppTokens.cardBorderRadius,
        boxShadow: AppTokens.softShadow,
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  'Water Tanks',
                  style: AppText.title,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: StatusChip(
                  status: anyPumpRunning
                      ? StatusChipType.running
                      : StatusChipType.idle,
                  customLabel: homeState.waterTanksModeChipText,
                ),
              ),
            ],
          ),
          if (isGreyed) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Last updated ${homeState.formatLastUpdated()}',
                style: AppText.label.copyWith(
                  color: AppColors.inkSoft,
                  fontSize: 11,
                ),
              ),
            ),
          ],
          const SizedBox(height: AppTokens.space20),

          Opacity(
            opacity: isGreyed ? 0.50 : 1.0,
            child: Column(
              children: [
                // Tanks row
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    if (showGround)
                      Expanded(
                        child: _buildTankColumn(
                          id: TankId.ground,
                          name: 'Ground',
                          level: homeState.ground,
                          health: homeState.groundHealth,
                          chipState: homeState.chipForTank(TankId.ground),
                          color: AppColors.ground,
                          isRunning: homeState.isPumpOn(TankId.ground),
                        ),
                      ),
                    if (showRain)
                      Expanded(
                        child: _buildTankColumn(
                          id: TankId.rain,
                          name: 'Rain',
                          level: homeState.rain,
                          health: homeState.rainHealth,
                          chipState: homeState.chipForTank(TankId.rain),
                          color: AppColors.rain,
                          isRunning: homeState.isPumpOn(TankId.rain),
                        ),
                      ),
                    if (showRecycle)
                      Expanded(
                        child: _buildTankColumn(
                          id: TankId.recycle,
                          name: 'Recycle',
                          level: homeState.recycle,
                          health: homeState.recycleHealth,
                          chipState: homeState.chipForTank(TankId.recycle),
                          color: AppColors.recycle,
                          isRunning: homeState.isPumpOn(TankId.recycle),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: AppTokens.space12),

                // Pipe flows into manifold
                Row(
                  children: [
                    if (showGround)
                      Expanded(
                        child: PipeFlow(
                          color: AppColors.ground,
                          active: homeState.isPipeFlowActive(TankId.ground),
                          direction: PipeDirection.angleLeftToCenter,
                        ),
                      ),
                    if (showRain)
                      Expanded(
                        child: PipeFlow(
                          color: AppColors.rain,
                          active: homeState.isPipeFlowActive(TankId.rain),
                          direction: showRecycle
                              ? PipeDirection.straightDown
                              : PipeDirection.angleRightToCenter,
                        ),
                      ),
                    if (showRecycle)
                      Expanded(
                        child: PipeFlow(
                          color: AppColors.recycle,
                          active: homeState.isPipeFlowActive(TankId.recycle),
                          direction: showGround
                              ? PipeDirection.angleRightToCenter
                              : PipeDirection.straightDown,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),

                // Supplying pill
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceMuted,
                    borderRadius: AppTokens.pillBorderRadius,
                  ),
                  child: Text(
                    homeState.supplyingText,
                    style: AppText.labelBold.copyWith(
                      color: anyPumpRunning
                          ? AppColors.primary
                          : AppColors.inkSoft,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTankColumn({
    required TankId id,
    required String name,
    required int? level,
    required TankHealth health,
    required TankChipState chipState,
    required Color color,
    required bool isRunning,
  }) {
    return GestureDetector(
      key: ValueKey('hero_tank_${id.name}'),
      onTap: () => _navigateToTankDetail(id),
      behavior: HitTestBehavior.opaque,
      child: Column(
        children: [
          WaterTank(
            level: level != null ? (level / 100.0) : null,
            color: color,
            state: health,
            isRunning: isRunning,
            size: WaterTankSize.compact,
            heroTag: 'tank_${id.name}',
          ),
          const SizedBox(height: 8),
          Text(name, style: AppText.labelBold),
          const SizedBox(height: 4),
          _buildTankChip(chipState),
        ],
      ),
    );
  }

  Widget _buildTankChip(TankChipState chipState) {
    switch (chipState) {
      case TankChipState.fault:
        return const StatusChip(
          status: StatusChipType.fault,
          customLabel: 'FAULT',
        );
      case TankChipState.full:
        return _buildColoredChip(
          label: 'FULL',
          backgroundColor: AppColors.success,
          textColor: Colors.white,
        );
      case TankChipState.running:
        return const StatusChip(
          status: StatusChipType.running,
          customLabel: 'RUNNING',
        );
      case TankChipState.low:
        return const StatusChip(
          status: StatusChipType.low,
          customLabel: 'LOW',
        );
      case TankChipState.uncal:
        return const StatusChip(
          status: StatusChipType.uncalibrated,
          customLabel: 'UNCAL',
        );
      case TankChipState.ok:
        return const SizedBox(height: 24);
    }
  }

  Widget _buildColoredChip({
    required String label,
    required Color backgroundColor,
    required Color textColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: AppTokens.pillBorderRadius,
      ),
      child: Text(
        label,
        style: AppText.labelBold.copyWith(
          color: textColor,
          fontSize: 11,
          letterSpacing: 0.3,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  Widget _buildQuickActions(DeviceProvider provider, HomeState homeState) {
    final isDailyAuto = homeState.dm == 1;
    final isGardenAuto = homeState.gm == 1;
    final isWateringGarden = homeState.gm == 2 && homeState.gp;
    final isStopped = homeState.dm == 0 && homeState.gm == 0;

    final baseEnabled =
        homeState.isLoaded && !homeState.isOfflineOrStale && !homeState.estop;

    final String? baseDisabledReason;
    if (!homeState.isLoaded) {
      baseDisabledReason = 'Loading device state...';
    } else if (homeState.estop) {
      baseDisabledReason = 'Emergency stop is active';
    } else if (homeState.isOfflineOrStale) {
      baseDisabledReason = 'Device offline';
    } else {
      baseDisabledReason = null;
    }

    final recycleFault = homeState.recycleHealth == TankHealth.fault ||
        homeState.recycleHealth == TankHealth.uncalibrated ||
        homeState.recycle == null;
    final recycleLow = homeState.recycleHealth == TankHealth.low ||
        (homeState.recycle != null &&
            homeState.recycle! < homeState.lowThreshold);

    final waterGardenEnabled = baseEnabled && !recycleFault && !recycleLow;
    final waterGardenDisabledReason = baseDisabledReason ??
        (recycleFault
            ? 'Tank sensor fault'
            : (recycleLow ? 'Tank low' : null));

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 12.0),
            child: QuickActionTile(
              icon: Icons.home_outlined,
              title: 'Daily Auto',
              subtitle: 'Ground first',
              active: isDailyAuto,
              isSending: _pendingQuickAction == 'daily_auto',
              enabled: baseEnabled,
              disabledReason: baseDisabledReason,
              onTap: () => _runQuickAction(
                'daily_auto',
                () => _sendDailyMode(provider, ChannelMode.auto),
                'Failed to enable Daily Auto.',
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12.0),
            child: QuickActionTile(
              icon: Icons.grass_outlined,
              title: 'Garden Auto',
              subtitle: 'Soil decides',
              active: isGardenAuto,
              isSending: _pendingQuickAction == 'garden_auto',
              enabled: baseEnabled,
              disabledReason: baseDisabledReason,
              onTap: () => _runQuickAction(
                'garden_auto',
                () => _sendGardenMode(provider, ChannelMode.auto),
                'Failed to enable Garden Auto.',
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12.0),
            child: QuickActionTile(
              icon: Icons.shower_outlined,
              title: 'Water Garden',
              subtitle: 'Recycle, now',
              active: isWateringGarden,
              isSending: _pendingQuickAction == 'water_garden',
              enabled: waterGardenEnabled,
              disabledReason: waterGardenDisabledReason,
              onTap: () => _runQuickAction(
                'water_garden',
                () async {
                  final modeOk =
                      await _sendGardenMode(provider, ChannelMode.manual);
                  if (!modeOk) return false;
                  return _sendGardenPump(provider, true);
                },
                'Failed to start Garden watering.',
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12.0),
            child: QuickActionTile(
              icon: Icons.power_settings_new_outlined,
              title: 'Stop All',
              subtitle: 'Pumps off',
              active: isStopped,
              isSending: _pendingQuickAction == 'stop_all',
              enabled: baseEnabled,
              disabledReason: baseDisabledReason,
              onTap: () => _runQuickAction(
                'stop_all',
                () async {
                  final dailyOk =
                      await _sendDailyMode(provider, ChannelMode.off);
                  final gardenOk =
                      await _sendGardenMode(provider, ChannelMode.off);
                  return dailyOk && gardenOk;
                },
                'Failed to stop all pumps.',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSoilCard(HomeState homeState) {
    final soilChip = homeState.soilChip;
    final isFault = soilChip == SoilChipState.fault;
    final isGreyed = homeState.isOfflineOrStale;

    Widget chipWidget;
    switch (soilChip) {
      case SoilChipState.dry:
        chipWidget = _buildColoredChip(
          label: 'DRY',
          backgroundColor: AppColors.warning,
          textColor: AppColors.ink,
        );
        break;
      case SoilChipState.ok:
        chipWidget = _buildColoredChip(
          label: 'OK',
          backgroundColor: AppColors.success,
          textColor: Colors.white,
        );
        break;
      case SoilChipState.wet:
        chipWidget = _buildColoredChip(
          label: 'WET',
          backgroundColor: AppColors.primary,
          textColor: Colors.white,
        );
        break;
      case SoilChipState.fault:
        chipWidget = const StatusChip(
          status: StatusChipType.fault,
          customLabel: 'FAULT',
        );
        break;
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppTokens.space20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppTokens.cardBorderRadius,
        boxShadow: AppTokens.softShadow,
      ),
      child: Opacity(
        opacity: isGreyed ? 0.50 : 1.0,
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    'Soil Moisture',
                    style: AppText.title,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                chipWidget,
              ],
            ),
            const SizedBox(height: AppTokens.space12),
            TickGauge(
              value: isFault ? -1 : (homeState.soil ?? -1),
              dryThreshold: homeState.soilDry,
              wetThreshold: homeState.soilWet,
              statusText: homeState.soilCaption,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPumpsList(DeviceProvider provider, HomeState homeState) {
    return Column(
      children: TankId.values.map((tank) {
        final lockReason = homeState.lockReason(tank);
        final isLocked = lockReason != null || homeState.isOfflineOrStale;
        final isRunning = homeState.isPumpOn(tank);
        final subtitleText = homeState.pumpRowSubtitle(tank);
        final color = AppColors.forTank(tank.name);

        return GestureDetector(
          onTap: () => _navigateToTankDetail(tank),
          behavior: HitTestBehavior.opaque,
          child: Container(
            margin: const EdgeInsets.only(bottom: 10.0),
            padding:
                const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
            decoration: BoxDecoration(
              color: AppColors.surfaceMuted,
              borderRadius: AppTokens.rowBorderRadius,
            ),
            child: Row(
              children: [
                // Tank icon
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Center(
                    child: Icon(
                      tank == TankId.ground
                          ? Icons.water
                          : (tank == TankId.rain
                              ? Icons.cloud_outlined
                              : Icons.eco_outlined),
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                ),
                const SizedBox(width: 14),

                // Title + Level / Lock Reason (wrapped, no ellipsis cut-off)
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${tank.displayName} Pump',
                        style: AppText.labelBold.copyWith(fontSize: 14),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitleText,
                        style: AppText.bodySoft.copyWith(
                          fontSize: 12,
                          color: isLocked ? AppColors.inkSoft : AppColors.ink,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),

                // Switch
                PumpSwitch(
                  value: isRunning,
                  enabled: !isLocked,
                  isSending: _pendingPumpTank == tank ||
                      provider.isSendingForTank(tank),
                  lockedReason: lockReason ??
                      (homeState.isOfflineOrStale ? 'Device offline' : null),
                  onChanged: (val) => _togglePump(provider, tank, val),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildUsageAnalytics(HomeState homeState) {
    final isGreyed = homeState.isOfflineOrStale;
    final usages = [
      {
        'name': 'Ground Tank Pump',
        'icon': Icons.water,
        'color': AppColors.ground,
        'time': HomeState.formatUsage(homeState.useGround),
      },
      {
        'name': 'Rain Tank Pump',
        'icon': Icons.cloud_outlined,
        'color': AppColors.rain,
        'time': HomeState.formatUsage(homeState.useRain),
      },
      {
        'name': 'Recycle Tank Pump',
        'icon': Icons.eco_outlined,
        'color': AppColors.recycle,
        'time': HomeState.formatUsage(homeState.useRecycle),
      },
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppTokens.space20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppTokens.cardBorderRadius,
        boxShadow: AppTokens.softShadow,
      ),
      child: Opacity(
        opacity: isGreyed ? 0.50 : 1.0,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    'Today\'s Usage',
                    style: AppText.title,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  key: const ValueKey('home_usage_detail_arrow'),
                  onTap: () => _openUsageDetail(context),
                  borderRadius: AppTokens.pillBorderRadius,
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: const BoxDecoration(
                      color: AppColors.ink,
                      shape: BoxShape.circle,
                    ),
                    child: const Center(
                      child: Icon(
                        Icons.north_east_rounded,
                        color: Colors.white,
                        size: 16,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              homeState.timeSynced
                  ? 'Runtime per tank today'
                  : 'Since boot (time not synced)',
              style: AppText.bodySoft.copyWith(
                fontSize: 13,
                color: homeState.timeSynced
                    ? AppColors.inkSoft
                    : AppColors.warning,
              ),
            ),
            const SizedBox(height: AppTokens.space16),
            ...usages.map((u) {
              return GestureDetector(
                onTap: () => _openUsageDetail(context),
                behavior: HitTestBehavior.opaque,
                child: Container(
                  margin: const EdgeInsets.only(bottom: 8.0),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14.0,
                    vertical: 10.0,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceMuted,
                    borderRadius: AppTokens.rowBorderRadius,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: (u['color'] as Color)
                                    .withValues(alpha: 0.15),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                u['icon'] as IconData,
                                size: 16,
                                color: u['color'] as Color,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                u['name'] as String,
                                style: AppText.labelBold,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            u['time'] as String,
                            style: AppText.bodySoft.copyWith(fontSize: 12),
                          ),
                          const SizedBox(width: 6),
                          const Icon(
                            Icons.chevron_right_rounded,
                            size: 16,
                            color: AppColors.inkSoft,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}
