import 'package:flutter/material.dart';
import '../models/enums.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import '../theme/app_tokens.dart';
import '../widgets/widgets.dart';
import 'debug_state_screen.dart';

class WidgetGalleryScreen extends StatefulWidget {
  const WidgetGalleryScreen({super.key});

  @override
  State<WidgetGalleryScreen> createState() => _WidgetGalleryScreenState();
}

class _WidgetGalleryScreenState extends State<WidgetGalleryScreen> {
  // Interactive control states
  double _tankLevel = 0.78;
  TankHealth _tankHealth = TankHealth.ok;
  bool _isRunning = true;
  bool _isSending = false;
  bool _isLocked = false;
  int _soilMoisture = 35;
  bool _soilUnknown = false;
  OperatingMode _operatingMode = OperatingMode.daily;
  ControlMode _controlMode = ControlMode.auto;
  int _activeNavTab = 0;
  String? _selectedQuickAction = 'Daily Auto';
  bool _estopTriggered = false;
  bool _showAlert = true;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        title: const Text('Widget Gallery'),
        actions: [
          IconButton(
            icon: const Icon(Icons.bug_report_outlined),
            tooltip: 'Live Device State Debugger',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const DebugStateScreen()),
              );
            },
          ),
          IconButton(
            icon: Icon(_isRunning ? Icons.pause_circle_outline : Icons.play_circle_outline),
            tooltip: _isRunning ? 'Pause pumps' : 'Run pumps',
            onPressed: () => setState(() => _isRunning = !_isRunning),
          ),
        ],
      ),
      body: Stack(
        children: [
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              AppTokens.screenPadding,
              AppTokens.screenPadding,
              AppTokens.screenPadding,
              120, // Padding for bottom floating nav
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Global Alert
                if (_estopTriggered)
                  AlertBanner(
                    severity: AlertSeverity.danger,
                    message: 'Emergency stop latched! All pumps halted.',
                    actionLabel: 'Reset',
                    onAction: () => setState(() => _estopTriggered = false),
                    visible: _estopTriggered,
                  )
                else if (_showAlert)
                  AlertBanner(
                    severity: AlertSeverity.warning,
                    message: 'Ground tank level below 15%. Standby for Rain.',
                    onDismiss: () => setState(() => _showAlert = false),
                    visible: _showAlert,
                  ),

                const SizedBox(height: AppTokens.space16),

                // INTERACTIVE DEBUG CONTROLS DRAWER
                _buildSectionHeader('Interactive Simulator Controls'),
                const SizedBox(height: AppTokens.space8),
                _buildSimulatorControls(),

                const SizedBox(height: AppTokens.space24),

                // SECTION A: 3 COMPACT TANKS & PIPE FLOWS
                _buildSectionHeader('A. Compact Water Tanks & Flow Manifold'),
                const SizedBox(height: AppTokens.space12),
                _buildTanksAndFlowSection(),

                const SizedBox(height: AppTokens.space24),

                // SECTION B: LARGE DETAIL TANK
                _buildSectionHeader('B. Large Detail Water Tank'),
                const SizedBox(height: AppTokens.space12),
                _buildLargeTankSection(),

                const SizedBox(height: AppTokens.space24),

                // SECTION C: STATUS CHIPS
                _buildSectionHeader('C. Status Chips'),
                const SizedBox(height: AppTokens.space12),
                _buildStatusChipsSection(),

                const SizedBox(height: AppTokens.space24),

                // SECTION D: PUMP SWITCHES
                _buildSectionHeader('D. Tactile Pump Switches'),
                const SizedBox(height: AppTokens.space12),
                _buildPumpSwitchesSection(),

                const SizedBox(height: AppTokens.space24),

                // SECTION E: SEGMENTED PILLS
                _buildSectionHeader('E. Segmented Pill Selectors'),
                const SizedBox(height: AppTokens.space12),
                _buildSegmentedPillsSection(),

                const SizedBox(height: AppTokens.space24),

                // SECTION F: TICK GAUGE (SOIL MOISTURE)
                _buildSectionHeader('F. Radial Tick Gauge (Soil Moisture)'),
                const SizedBox(height: AppTokens.space12),
                _buildTickGaugeSection(),

                const SizedBox(height: AppTokens.space24),

                // SECTION G: QUICK ACTION TILES
                _buildSectionHeader('G. Quick Action Tiles (Scenes)'),
                const SizedBox(height: AppTokens.space12),
                _buildQuickActionSection(),

                const SizedBox(height: AppTokens.space24),

                // SECTION H: SLIDE TO CONFIRM (EMERGENCY STOP)
                _buildSectionHeader('H. Slide to Confirm (Safety Latch)'),
                const SizedBox(height: AppTokens.space12),
                _buildSlideToConfirmSection(),

                const SizedBox(height: AppTokens.space32),
              ],
            ),
          ),

          // SECTION I: FLOATING NAVIGATION BAR
          Positioned(
            left: 0,
            right: 0,
            bottom: 24,
            child: FloatingNav(
              currentIndex: _activeNavTab,
              onTap: (index) => setState(() => _activeNavTab = index),
              items: const [
                FloatingNavItem(icon: Icons.home_rounded, label: 'Home'),
                FloatingNavItem(icon: Icons.tune_rounded, label: 'Control'),
                FloatingNavItem(icon: Icons.memory_rounded, label: 'Device'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Text(title, style: AppText.title);
  }

  Widget _buildSimulatorControls() {
    return Container(
      padding: const EdgeInsets.all(AppTokens.space16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppTokens.cardBorderRadius,
        boxShadow: AppTokens.softShadow,
      ),
      child: Column(
        children: [
          Row(
            children: [
              Text('Level: ${(_tankLevel * 100).round()}%', style: AppText.labelBold),
              Expanded(
                child: Slider(
                  value: _tankLevel,
                  min: 0.0,
                  max: 1.0,
                  divisions: 100,
                  activeColor: AppColors.primary,
                  onChanged: (val) => setState(() => _tankLevel = val),
                ),
              ),
            ],
          ),
          Row(
            children: [
              Text('Soil: $_soilMoisture%', style: AppText.labelBold),
              Expanded(
                child: Slider(
                  value: _soilMoisture.toDouble(),
                  min: 0.0,
                  max: 100.0,
                  divisions: 100,
                  activeColor: AppColors.recycle,
                  onChanged: (val) => setState(() => _soilMoisture = val.round()),
                ),
              ),
            ],
          ),
          const Divider(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('State: OK'),
                selected: _tankHealth == TankHealth.ok,
                onSelected: (_) => setState(() => _tankHealth = TankHealth.ok),
              ),
              ChoiceChip(
                label: const Text('State: LOW'),
                selected: _tankHealth == TankHealth.low,
                onSelected: (_) => setState(() => _tankHealth = TankHealth.low),
              ),
              ChoiceChip(
                label: const Text('State: FAULT'),
                selected: _tankHealth == TankHealth.fault,
                onSelected: (_) => setState(() => _tankHealth = TankHealth.fault),
              ),
              ChoiceChip(
                label: const Text('UNCALIBRATED'),
                selected: _tankHealth == TankHealth.uncalibrated,
                onSelected: (_) => setState(() => _tankHealth = TankHealth.uncalibrated),
              ),
              FilterChip(
                label: const Text('Running'),
                selected: _isRunning,
                onSelected: (val) => setState(() => _isRunning = val),
              ),
              FilterChip(
                label: const Text('Sending'),
                selected: _isSending,
                onSelected: (val) => setState(() => _isSending = val),
              ),
              FilterChip(
                label: const Text('Locked'),
                selected: _isLocked,
                onSelected: (val) => setState(() => _isLocked = val),
              ),
              FilterChip(
                label: const Text('Soil Fault'),
                selected: _soilUnknown,
                onSelected: (val) => setState(() => _soilUnknown = val),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTanksAndFlowSection() {
    return Container(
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
              Text('Water Tanks', style: AppText.title),
              StatusChip(
                status: _isRunning ? StatusChipType.running : StatusChipType.idle,
                customLabel: _isRunning ? 'PUMP RUNNING' : 'ALL IDLE',
              ),
            ],
          ),
          const SizedBox(height: AppTokens.space20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              // Ground Tank
              Column(
                children: [
                  WaterTank(
                    level: _tankLevel,
                    color: AppColors.ground,
                    state: _tankHealth,
                    isRunning: _isRunning,
                    size: WaterTankSize.compact,
                  ),
                  const SizedBox(height: 8),
                  Text('Ground', style: AppText.labelBold),
                  const SizedBox(height: 4),
                  StatusChip(
                    status: _isRunning ? StatusChipType.running : StatusChipType.idle,
                  ),
                ],
              ),
              // Rain Tank
              Column(
                children: [
                  WaterTank(
                    level: (_tankLevel * 0.8).clamp(0.0, 1.0),
                    color: AppColors.rain,
                    state: TankHealth.ok,
                    isRunning: false,
                    size: WaterTankSize.compact,
                  ),
                  const SizedBox(height: 8),
                  Text('Rain', style: AppText.labelBold),
                  const SizedBox(height: 4),
                  const StatusChip(status: StatusChipType.idle),
                ],
              ),
              // Recycle Tank
              Column(
                children: [
                  WaterTank(
                    level: (_tankLevel * 0.45).clamp(0.0, 1.0),
                    color: AppColors.recycle,
                    state: TankHealth.ok,
                    isRunning: false,
                    size: WaterTankSize.compact,
                  ),
                  const SizedBox(height: 8),
                  Text('Recycle', style: AppText.labelBold),
                  const SizedBox(height: 4),
                  const StatusChip(status: StatusChipType.idle),
                ],
              ),
            ],
          ),
          const SizedBox(height: AppTokens.space12),

          // Flow pipes into manifold
          Row(
            children: [
              Expanded(
                child: PipeFlow(
                  color: AppColors.ground,
                  active: _isRunning,
                  direction: PipeDirection.angleLeftToCenter,
                ),
              ),
              Expanded(
                child: PipeFlow(
                  color: AppColors.rain,
                  active: false,
                  direction: PipeDirection.straightDown,
                ),
              ),
              Expanded(
                child: PipeFlow(
                  color: AppColors.recycle,
                  active: false,
                  direction: PipeDirection.angleRightToCenter,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.surfaceMuted,
              borderRadius: AppTokens.pillBorderRadius,
            ),
            child: Text(
              _isRunning ? 'Supplying: Ground' : 'No pump running',
              style: AppText.labelBold.copyWith(
                color: _isRunning ? AppColors.primary : AppColors.inkSoft,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLargeTankSection() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppTokens.space20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppTokens.cardBorderRadius,
        boxShadow: AppTokens.softShadow,
      ),
      child: Center(
        child: WaterTank(
          level: _tankLevel,
          color: AppColors.ground,
          state: _tankHealth,
          isRunning: _isRunning,
          size: WaterTankSize.large,
        ),
      ),
    );
  }

  Widget _buildStatusChipsSection() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppTokens.space16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppTokens.cardBorderRadius,
        boxShadow: AppTokens.softShadow,
      ),
      child: const Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          StatusChip(status: StatusChipType.running),
          StatusChip(status: StatusChipType.idle),
          StatusChip(status: StatusChipType.low),
          StatusChip(status: StatusChipType.fault),
          StatusChip(status: StatusChipType.uncalibrated),
        ],
      ),
    );
  }

  Widget _buildPumpSwitchesSection() {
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
              Text('Interactive Pump Switch', style: AppText.body),
              PumpSwitch(
                value: _isRunning,
                enabled: !_isLocked,
                isSending: _isSending,
                lockedReason: _isLocked ? 'Auto is ON. Manual switches locked.' : null,
                onChanged: (val) => setState(() => _isRunning = val),
              ),
            ],
          ),
          const Divider(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Locked Switch State', style: AppText.body),
              const PumpSwitch(
                value: false,
                enabled: false,
                lockedReason: 'Recycle is garden only.',
              ),
            ],
          ),
          const Divider(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Sending / Awaiting Echo', style: AppText.body),
              const PumpSwitch(
                value: true,
                isSending: true,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSegmentedPillsSection() {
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
          Text('Mode: ${_operatingMode.displayName}', style: AppText.label),
          const SizedBox(height: 8),
          SegmentedPill<OperatingMode>(
            value: _operatingMode,
            options: const [
              SegmentedPillOption(value: OperatingMode.off, label: 'Off'),
              SegmentedPillOption(value: OperatingMode.daily, label: 'Daily'),
              SegmentedPillOption(value: OperatingMode.garden, label: 'Garden'),
            ],
            onChanged: (val) => setState(() => _operatingMode = val),
          ),
          const SizedBox(height: 20),
          Text('Control: ${_controlMode.displayName}', style: AppText.label),
          const SizedBox(height: 8),
          SegmentedPill<ControlMode>(
            value: _controlMode,
            options: const [
              SegmentedPillOption(value: ControlMode.auto, label: 'Auto', icon: Icons.auto_awesome),
              SegmentedPillOption(value: ControlMode.manual, label: 'Manual', icon: Icons.touch_app),
            ],
            onChanged: (val) => setState(() => _controlMode = val),
          ),
        ],
      ),
    );
  }

  Widget _buildTickGaugeSection() {
    final status = _soilUnknown
        ? 'Soil sensor error'
        : (_soilMoisture <= 35 ? 'DRY • Garden Thirsty' : (_soilMoisture >= 55 ? 'WET • Garden Content' : 'OPTIMAL'));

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
              Text('Soil Moisture', style: AppText.title),
              StatusChip(
                status: _soilUnknown
                    ? StatusChipType.fault
                    : (_soilMoisture <= 35 ? StatusChipType.low : StatusChipType.idle),
                customLabel: _soilUnknown ? 'FAULT' : (_soilMoisture <= 35 ? 'DRY' : 'OK'),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.space16),
          TickGauge(
            value: _soilUnknown ? -1 : _soilMoisture,
            dryThreshold: 35,
            wetThreshold: 55,
            statusText: status,
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActionSection() {
    final actions = [
      {'title': 'Daily Auto', 'sub': 'Ground first', 'icon': Icons.home_outlined},
      {'title': 'Garden Auto', 'sub': 'Soil decides', 'icon': Icons.grass_outlined},
      {'title': 'Water Garden', 'sub': 'Recycle, now', 'icon': Icons.shower_outlined},
      {'title': 'Stop All', 'sub': 'Pumps off', 'icon': Icons.power_settings_new_outlined},
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: actions.map((act) {
          final isSelected = _selectedQuickAction == act['title'];
          return Padding(
            padding: const EdgeInsets.only(right: 12.0),
            child: QuickActionTile(
              title: act['title'] as String,
              subtitle: act['sub'] as String,
              icon: act['icon'] as IconData,
              active: isSelected,
              onTap: () => setState(() => _selectedQuickAction = act['title'] as String),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildSlideToConfirmSection() {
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
          SlideToConfirm(
            label: _estopTriggered ? 'Slide to release' : 'Slide to emergency stop',
            color: _estopTriggered ? AppColors.success : AppColors.danger,
            thumbIcon: _estopTriggered ? Icons.lock_open_rounded : Icons.keyboard_double_arrow_right_rounded,
            onConfirmed: () {
              setState(() {
                _estopTriggered = !_estopTriggered;
                if (_estopTriggered) {
                  _isRunning = false;
                }
              });
            },
          ),
        ],
      ),
    );
  }
}
