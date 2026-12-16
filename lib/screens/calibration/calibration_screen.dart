import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/device_state.dart';
import '../../providers/device_provider.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/status_chip.dart';
import '../calibration_wizard_screen.dart';

class CalibrationScreen extends StatefulWidget {
  final TankId? initialTank;

  const CalibrationScreen({super.key, this.initialTank});

  @override
  State<CalibrationScreen> createState() => _CalibrationScreenState();
}

class _CalibrationScreenState extends State<CalibrationScreen> {
  late Set<TankId> _selectedTanks;
  bool _isOperating = false;
  String? _operationMessage;
  List<CalTankResult> _lastResults = [];
  String? _lastError;

  // Manual & Height editing state
  TankId _editingTank = TankId.ground;
  final TextEditingController _heightController = TextEditingController();
  final TextEditingController _manualEmptyController = TextEditingController();
  final TextEditingController _manualFullController = TextEditingController();

  // Verification state
  TankId _verifyTank = TankId.ground;
  final TextEditingController _rulerHeightController = TextEditingController();
  double? _verifyDifferenceCm;
  double? _verifyDifferencePct;
  String? _verifyVerdict;
  Color? _verifyVerdictColor;
  List<Map<String, dynamic>> _verificationLog = [];

  static const String _prefsVerifyLogKey = 'calibration_verification_log_v2';

  @override
  void initState() {
    super.initState();
    _selectedTanks = widget.initialTank != null
        ? {widget.initialTank!}
        : {TankId.ground, TankId.rain, TankId.recycle};
    _editingTank = widget.initialTank ?? TankId.ground;
    _verifyTank = widget.initialTank ?? TankId.ground;
    _loadVerificationLog();
  }

  @override
  void dispose() {
    _heightController.dispose();
    _manualEmptyController.dispose();
    _manualFullController.dispose();
    _rulerHeightController.dispose();
    super.dispose();
  }

  Future<void> _loadVerificationLog() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsVerifyLogKey);
      if (raw != null) {
        final list = jsonDecode(raw) as List;
        setState(() {
          _verificationLog = list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
        });
      }
    } catch (_) {}
  }

  Future<void> _saveVerificationLog() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsVerifyLogKey, jsonEncode(_verificationLog));
    } catch (_) {}
  }

  String _mapErrorCode(String? code) {
    if (code == null || code.isEmpty) return 'Unknown error occurred.';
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
        return 'Zero the tank (Tare) first before capturing full or setting height.';
      case 'FULL_TOO_CLOSE':
        return 'Full level is too close to sensor (blind zone < 2.5 cm).';
      case 'HEIGHT_TOO_SMALL':
        return 'Water height is too small (minimum height is 3.0 cm).';
      case 'BAD_MASK':
        return 'Invalid tank selection mask.';
      case 'BAD_JSON':
        return 'Invalid calibration request payload. Please retry.';
      default:
        return 'Error: $code';
    }
  }

  Future<void> _turnPumpsOff(DeviceProvider provider) async {
    HapticFeedback.mediumImpact();
    await provider.setDailyMode(ChannelMode.off);
    await provider.setGardenMode(ChannelMode.off);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Daily and Garden channels switched to OFF.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _handleTare(DeviceProvider provider) async {
    if (_selectedTanks.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Select at least one tank to zero.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final state = provider.state;
    final bool anyPumpRunning = state.ds != 0 || state.gp;

    if (anyPumpRunning) {
      final shouldStop = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text('Pumps Running'),
          content: const Text(
            'Ultrasonic calibration requires quiet water surfaces and halted pumps. Would you like to stop all pumps now?',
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
        await _turnPumpsOff(provider);
      } else {
        return;
      }
    }

    if (!mounted) return;

    // Modal Confirmation Dialog
    final tankNames = _selectedTanks.map((t) => t.displayName).join(', ');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Confirm Tank Tare ($tankNames)'),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Tanks must be empty (or at your chosen zero level), with pumps off.',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            SizedBox(height: 12),
            Text(
              'The sensor will capture 21 ultrasonic readings over 2.5 seconds. The measured median distance will become the 0.0% empty baseline.',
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
            child: const Text('Zero Selected Tanks'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      _isOperating = true;
      _operationMessage = 'Sampling 21 ultrasonic readings (~2.5 s)...';
      _lastError = null;
    });
    HapticFeedback.selectionClick();

    final result = await provider.tare(_selectedTanks);

    if (!mounted) return;
    setState(() {
      _isOperating = false;
      _operationMessage = null;
      if (result.ok) {
        _lastResults = result.res;
        _lastError = null;
      } else {
        _lastError = _mapErrorCode(result.err);
      }
    });

    if (result.ok) {
      HapticFeedback.heavyImpact();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Successfully zeroed $tankNames! Level is now 0.0%.'),
          backgroundColor: AppColors.success,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } else {
      HapticFeedback.vibrate();
    }
  }

  Future<void> _handleCaptureFull(DeviceProvider provider) async {
    if (_selectedTanks.isEmpty) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Capture Full Level (100%)'),
        content: const Text(
          'Ensure selected tank(s) are filled to maximum safe water capacity (100%). Live distance will be captured as the full reference baseline.',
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
            child: const Text('Capture Full'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      _isOperating = true;
      _operationMessage = 'Sampling 21 readings for 100% full capacity...';
      _lastError = null;
    });

    final result = await provider.captureFull(_selectedTanks);

    if (!mounted) return;
    setState(() {
      _isOperating = false;
      _operationMessage = null;
      if (result.ok) {
        _lastResults = result.res;
        _lastError = null;
      } else {
        _lastError = _mapErrorCode(result.err);
      }
    });

    if (result.ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('100% full capacity level captured!'),
          backgroundColor: AppColors.success,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _handleSetHeight(DeviceProvider provider) async {
    final heightText = _heightController.text.trim();
    final height = double.tryParse(heightText);
    if (height == null || height < 3.0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Height must be a valid number of at least 3.0 cm.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final tankIndex = _editingTank.indexZeroBased;
    final empty = provider.state.cal.emptyCm[tankIndex];
    if (empty <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Zero (Tare) ${_editingTank.displayName} tank first before setting height.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (empty - height < 2.5) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Resulting full level (${(empty - height).toStringAsFixed(1)} cm) is too close to sensor (< 2.5 cm blind zone).'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() {
      _isOperating = true;
      _operationMessage = 'Saving tank height to board NVS...';
      _lastError = null;
    });

    final result = await provider.setHeight(_editingTank, height);

    if (!mounted) return;
    setState(() {
      _isOperating = false;
      _operationMessage = null;
      if (result.ok) {
        _lastResults = result.res;
        _lastError = null;
      } else {
        _lastError = _mapErrorCode(result.err);
      }
    });

    if (result.ok) {
      _heightController.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${_editingTank.displayName} tank height saved!'),
          backgroundColor: AppColors.success,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _handleManualCalibration(DeviceProvider provider) async {
    final emptyText = _manualEmptyController.text.trim();
    final fullText = _manualFullController.text.trim();
    final empty = double.tryParse(emptyText);
    final full = double.tryParse(fullText);

    if (empty == null || full == null || full < 2.5 || empty <= full || (empty - full) < 3.0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Empty must be greater than Full by at least 3.0 cm, and Full >= 2.5 cm.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() {
      _isOperating = true;
      _operationMessage = 'Saving manual calibration values...';
      _lastError = null;
    });

    final result = await provider.setCalibration(
      _editingTank,
      empty,
      full,
    );

    if (!mounted) return;
    setState(() {
      _isOperating = false;
      _operationMessage = null;
      if (result.ok) {
        _lastResults = result.res;
        _lastError = null;
      } else {
        _lastError = _mapErrorCode(result.err);
      }
    });

    if (result.ok) {
      _manualEmptyController.clear();
      _manualFullController.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${_editingTank.displayName} manual calibration saved!'),
          backgroundColor: AppColors.success,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _handleResetCalibration(DeviceProvider provider) async {
    if (_selectedTanks.isEmpty) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Reset Calibration?'),
        content: const Text(
          'Selected tank(s) will be set to UNCALIBRATED in NVS. The app will stop reporting percentage levels until calibrated again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            child: const Text('Reset to Uncalibrated', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      _isOperating = true;
      _operationMessage = 'Resetting calibration in NVS...';
      _lastError = null;
    });

    final result = await provider.resetCalibration(_selectedTanks);

    if (!mounted) return;
    setState(() {
      _isOperating = false;
      _operationMessage = null;
      _lastResults = [];
      if (!result.ok) {
        _lastError = _mapErrorCode(result.err);
      }
    });

    if (result.ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Calibration reset successfully.'),
          backgroundColor: AppColors.warning,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _handleSoilCapture(DeviceProvider provider, bool dry) async {
    setState(() {
      _isOperating = true;
      _operationMessage = dry
          ? 'Capturing DRY soil baseline in air...'
          : 'Capturing WET soil baseline in water...';
      _lastError = null;
    });

    final result = await provider.captureSoil(dry);

    if (!mounted) return;
    setState(() {
      _isOperating = false;
      _operationMessage = null;
      if (!result.ok) {
        _lastError = _mapErrorCode(result.err);
      }
    });

    if (result.ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(dry ? 'Dry soil baseline captured!' : 'Wet soil baseline captured!'),
          backgroundColor: AppColors.success,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _verifyMeasurement(DeviceState state) {
    final rulerText = _rulerHeightController.text.trim();
    final rulerHeight = double.tryParse(rulerText);
    if (rulerHeight == null || rulerHeight < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a valid non-negative ruler height in cm.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final tankIndex = _verifyTank.indexZeroBased;
    final tankCal = state.cal.forTank(tankIndex);
    final floatLevel = state.lv.length > tankIndex ? state.lv[tankIndex] : null;

    if (!tankCal.ok || floatLevel == null || tankCal.heightCm <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${_verifyTank.displayName} tank is not calibrated yet.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final expectedHeight = (floatLevel * tankCal.heightCm) / 100.0;
    final diffCm = (expectedHeight - rulerHeight).abs();
    final diffPct = (diffCm / tankCal.heightCm) * 100.0;

    String verdict;
    Color color;
    if (diffCm <= 0.5) {
      verdict = 'Accurate (±${diffCm.toStringAsFixed(1)} cm - Green)';
      color = AppColors.success;
    } else if (diffCm <= 1.0) {
      verdict = 'Acceptable (±${diffCm.toStringAsFixed(1)} cm - Amber)';
      color = AppColors.warning;
    } else {
      verdict = 'Inaccurate (> 1.0 cm - Red)';
      color = AppColors.danger;
    }

    setState(() {
      _verifyDifferenceCm = diffCm;
      _verifyDifferencePct = diffPct;
      _verifyVerdict = verdict;
      _verifyVerdictColor = color;

      _verificationLog.insert(0, {
        'tank': _verifyTank.displayName,
        'rulerCm': rulerHeight,
        'expectedCm': expectedHeight,
        'diffCm': diffCm,
        'diffPct': diffPct,
        'verdict': verdict,
        'date': DateFormat('MM/dd HH:mm').format(DateTime.now()),
      });
      if (_verificationLog.length > 10) {
        _verificationLog = _verificationLog.sublist(0, 10);
      }
    });

    _saveVerificationLog();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DeviceProvider>();
    final state = provider.state;
    final cal = state.cal;
    final isOffline = !provider.isConnected;
    final bool anyPumpRunning = state.ds != 0 || state.gp;

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        title: Text('Sensor Calibration', style: AppText.title),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.school_outlined),
            tooltip: 'Guided Wizard',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => CalibrationWizardScreen(
                    tankId: _selectedTanks.isNotEmpty ? _selectedTanks.first : TankId.ground,
                  ),
                ),
              );
            },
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
            // 1. Warnings / Status Banners
            if (isOffline) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.ink,
                  borderRadius: AppTokens.cardBorderRadius,
                ),
                child: Row(
                  children: [
                    const Icon(Icons.cloud_off_rounded, color: AppColors.warning, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Device offline. Calibration controls disabled.',
                        style: AppText.labelBold.copyWith(color: Colors.white, fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ] else if (anyPumpRunning) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF4EC),
                  borderRadius: AppTokens.cardBorderRadius,
                  border: Border.all(color: AppColors.warning.withValues(alpha: 0.5)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.warning_amber_rounded, color: AppColors.warning, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Pumps are active. Water surface must be calm before taring.',
                        style: AppText.labelBold.copyWith(color: AppColors.ink, fontSize: 12),
                      ),
                    ),
                    TextButton(
                      onPressed: () => _turnPumpsOff(provider),
                      child: const Text('Turn Off', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],

            // 2. Tank Selection Filter Chips (Multi-Select)
            Text('Target Tanks', style: AppText.title),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilterChip(
                  label: const Text('All Tanks'),
                  selected: _selectedTanks.length == 3,
                  onSelected: (selected) {
                    setState(() {
                      if (selected) {
                        _selectedTanks = {TankId.ground, TankId.rain, TankId.recycle};
                      } else {
                        _selectedTanks = {};
                      }
                    });
                  },
                ),
                ...TankId.values.map((tank) {
                  final isSelected = _selectedTanks.contains(tank);
                  return FilterChip(
                    label: Text(tank.displayName),
                    selected: isSelected,
                    selectedColor: AppColors.forTank(tank).withValues(alpha: 0.25),
                    onSelected: (selected) {
                      setState(() {
                        if (selected) {
                          _selectedTanks.add(tank);
                        } else {
                          _selectedTanks.remove(tank);
                        }
                      });
                    },
                  );
                }),
              ],
            ),

            const SizedBox(height: 20),

            // 3. Live Diagnostics Table / Cards
            Text('Live Sensor Telemetry', style: AppText.title),
            const SizedBox(height: 10),
            ...TankId.values.map((t) => _buildTankTelemetryCard(state, cal, t)),

            const SizedBox(height: 24),

            // 4. Primary Tare (Zero) Action Card
            _buildTareCard(provider, isOffline, anyPumpRunning),

            const SizedBox(height: 24),

            // 5. Result Card (if any results returned)
            if (_isOperating) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: AppTokens.cardBorderRadius,
                  boxShadow: AppTokens.softShadow,
                ),
                child: Column(
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: 12),
                    Text(
                      _operationMessage ?? 'Processing...',
                      style: AppText.labelBold.copyWith(fontSize: 13),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
            ] else if (_lastError != null) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFECEB),
                  borderRadius: AppTokens.cardBorderRadius,
                  border: Border.all(color: AppColors.danger.withValues(alpha: 0.5)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline_rounded, color: AppColors.danger),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _lastError!,
                        style: AppText.labelBold.copyWith(color: AppColors.danger, fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
            ] else if (_lastResults.isNotEmpty) ...[
              _buildResultCard(),
              const SizedBox(height: 20),
            ],

            // 6. Tank Height & Full Calibration
            _buildHeightAndFullCard(provider, isOffline),

            const SizedBox(height: 24),

            // 7. Manual Values (Advanced, Collapsible)
            _buildManualValuesCard(provider, isOffline),

            const SizedBox(height: 24),

            // 8. Ruler Verification Card
            _buildVerifyCard(state),

            const SizedBox(height: 24),

            // 9. Soil Sensor Calibration
            _buildSoilCard(provider, state, isOffline),

            const SizedBox(height: 32),

            // 10. Reset Calibration Button
            Center(
              child: TextButton.icon(
                onPressed: (isOffline || _selectedTanks.isEmpty)
                    ? null
                    : () => _handleResetCalibration(provider),
                icon: const Icon(Icons.restore_rounded, color: AppColors.danger),
                label: Text(
                  'Reset Selected Tanks Calibration',
                  style: TextStyle(color: (isOffline || _selectedTanks.isEmpty) ? AppColors.inkFaint : AppColors.danger),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTankTelemetryCard(DeviceState state, Calibration cal, TankId tank) {
    final idx = tank.indexZeroBased;
    final tankCal = cal.forTank(idx);
    final distance = state.distanceForTank(tank);
    final floatLevel = state.lv.length > idx ? state.lv[idx] : null;
    final status = state.tankStatus(tank);
    final color = AppColors.forTank(tank);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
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
              Row(
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${tank.displayName} Tank',
                    style: AppText.labelBold.copyWith(fontSize: 15),
                  ),
                ],
              ),
              StatusChip(
                status: status == TankStatus.uncal
                    ? StatusChipType.uncalibrated
                    : (status == TankStatus.fault
                        ? StatusChipType.fault
                        : (status == TankStatus.low
                            ? StatusChipType.low
                            : StatusChipType.idle)),
                customLabel: status.label,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _buildTelemetryCell(
                  'Raw Distance',
                  distance != null ? '${distance.toStringAsFixed(1)} cm' : '-- cm',
                ),
              ),
              Expanded(
                child: _buildTelemetryCell(
                  'Float Level',
                  floatLevel != null
                      ? '${floatLevel.toStringAsFixed(1)}%'
                      : (status == TankStatus.uncal ? 'Not Calibrated' : '--'),
                ),
              ),
              Expanded(
                child: _buildTelemetryCell(
                  'Empty Ref',
                  tankCal.emptyCm > 0 ? '${tankCal.emptyCm.toStringAsFixed(1)} cm' : 'Unset',
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _buildTelemetryCell(
                  'Full Ref',
                  tankCal.fullCm > 0 ? '${tankCal.fullCm.toStringAsFixed(1)} cm' : 'Unset',
                ),
              ),
              Expanded(
                child: _buildTelemetryCell(
                  'Height',
                  tankCal.heightCm > 0 ? '${tankCal.heightCm.toStringAsFixed(1)} cm' : 'Unset',
                ),
              ),
              Expanded(
                child: _buildTelemetryCell(
                  'Spread',
                  tankCal.spreadCm > 0 ? '±${tankCal.spreadCm.toStringAsFixed(2)} cm' : '--',
                ),
              ),
            ],
          ),
          if (tankCal.isLowResolution) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF4EC),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  const Icon(Icons.info_outline, size: 14, color: AppColors.warning),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Low resolution: reads in steps of about ${tankCal.resPct.toStringAsFixed(1)}%',
                      style: AppText.label.copyWith(fontSize: 11, color: AppColors.inkSoft),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTelemetryCell(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppText.label.copyWith(fontSize: 11, color: AppColors.inkSoft)),
        const SizedBox(height: 2),
        Text(value, style: AppText.labelBold.copyWith(fontSize: 13)),
      ],
    );
  }

  Widget _buildTareCard(DeviceProvider provider, bool isOffline, bool anyPumpRunning) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppTokens.cardBorderRadius,
        boxShadow: AppTokens.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.exposure_zero_rounded, color: AppColors.primary, size: 24),
              const SizedBox(width: 8),
              Text('Zero Baseline (Tare)', style: AppText.title),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Zeros out empty prototype tanks. Ensures 0.0% empty reading when empty.',
            style: AppText.bodySoft.copyWith(fontSize: 13),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: (isOffline || _selectedTanks.isEmpty)
                ? null
                : () => _handleTare(provider),
            icon: const Icon(Icons.speed_rounded),
            label: Text(
              _selectedTanks.length == 3
                  ? 'Zero All Tanks (Tare)'
                  : 'Zero Selected (${_selectedTanks.length}) Tank(s)',
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              minimumSize: const Size(double.infinity, 50),
              shape: RoundedRectangleBorder(borderRadius: AppTokens.pillBorderRadius),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResultCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFE8F5E9),
        borderRadius: AppTokens.cardBorderRadius,
        border: Border.all(color: AppColors.success.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.check_circle_rounded, color: AppColors.success, size: 20),
              const SizedBox(width: 8),
              Text('Calibration Result', style: AppText.title.copyWith(color: AppColors.success, fontSize: 15)),
            ],
          ),
          const SizedBox(height: 10),
          ..._lastResults.map((r) {
            final tank = TankId.values[r.tank.clamp(0, 2)];
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4.0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(tank.displayName, style: AppText.labelBold),
                  Text(
                    'Empty: ${r.emptyCm.toStringAsFixed(1)} cm • Spread: ±${r.spreadCm.toStringAsFixed(2)} cm • Level: ${r.levelNow.toStringAsFixed(1)}%',
                    style: AppText.label.copyWith(fontSize: 12),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildHeightAndFullCard(DeviceProvider provider, bool isOffline) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppTokens.cardBorderRadius,
        boxShadow: AppTokens.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Set Tank Height or Capture Full', style: AppText.title),
          const SizedBox(height: 6),
          Text(
            'Option A: Enter water height (cm) from bottom to 100% full. Option B: Fill tank and capture full level.',
            style: AppText.bodySoft.copyWith(fontSize: 12),
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<TankId>(
            initialValue: _editingTank,
            decoration: InputDecoration(
              labelText: 'Target Tank for Height',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            ),
            items: TankId.values.map((t) {
              return DropdownMenuItem(value: t, child: Text(t.displayName));
            }).toList(),
            onChanged: (val) {
              if (val != null) setState(() => _editingTank = val);
            },
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _heightController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Water Height (cm)',
                    hintText: 'e.g. 15.0',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              ElevatedButton(
                onPressed: isOffline ? null : () => _handleSetHeight(provider),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.ink,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(110, 48),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text('Save Height'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Divider(),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Full Tank Capture (100%)', style: AppText.labelBold),
                    Text('Capture when tank is filled', style: AppText.label.copyWith(fontSize: 11, color: AppColors.inkSoft)),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: (isOffline || _selectedTanks.isEmpty)
                    ? null
                    : () => _handleCaptureFull(provider),
                icon: const Icon(Icons.water_drop_rounded, size: 16),
                label: const Text('Capture Full'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildManualValuesCard(DeviceProvider provider, bool isOffline) {
    return Material(
      color: AppColors.surface,
      borderRadius: AppTokens.cardBorderRadius,
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        title: Text('Manual Calibration Values (Advanced)', style: AppText.labelBold),
        subtitle: Text('Directly input empty and full distances', style: AppText.label.copyWith(fontSize: 11, color: AppColors.inkSoft)),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _manualEmptyController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Empty Dist (cm)',
                    hintText: 'e.g. 20.0',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _manualFullController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Full Dist (cm)',
                    hintText: 'e.g. 3.5',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: isOffline ? null : () => _handleManualCalibration(provider),
              child: Text('Save Manual Values for ${_editingTank.displayName}'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVerifyCard(DeviceState state) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppTokens.cardBorderRadius,
        boxShadow: AppTokens.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.rule_rounded, color: AppColors.primary, size: 22),
              const SizedBox(width: 8),
              Text('Measurement Verification', style: AppText.title),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Measure actual water height in cm with a ruler. The app compares it with ultrasonic readings.',
            style: AppText.bodySoft.copyWith(fontSize: 12),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<TankId>(
                  initialValue: _verifyTank,
                  decoration: InputDecoration(
                    labelText: 'Tank',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  ),
                  items: TankId.values.map((t) {
                    return DropdownMenuItem(value: t, child: Text(t.displayName));
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) setState(() => _verifyTank = val);
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _rulerHeightController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Ruler (cm)',
                    hintText: 'e.g. 8.5',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () => _verifyMeasurement(state),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.ink,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: const Text('Verify Against Ruler'),
            ),
          ),
          if (_verifyVerdict != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _verifyVerdictColor?.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: _verifyVerdictColor ?? AppColors.hairline),
              ),
              child: Row(
                children: [
                  Icon(
                    _verifyDifferenceCm != null && _verifyDifferenceCm! <= 1.0
                        ? Icons.check_circle_rounded
                        : Icons.error_outline_rounded,
                    color: _verifyVerdictColor,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Verdict: $_verifyVerdict (${_verifyDifferencePct?.toStringAsFixed(1)}% error)',
                      style: AppText.labelBold.copyWith(color: _verifyVerdictColor),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (_verificationLog.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text('Recent Verification Log', style: AppText.labelBold),
            const SizedBox(height: 6),
            ..._verificationLog.take(3).map((item) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 2.0),
                child: Text(
                  '${item['date']} - ${item['tank']}: Ruler ${item['rulerCm']}cm, Exp ${item['expectedCm']?.toStringAsFixed(1)}cm (${item['verdict']})',
                  style: AppText.label.copyWith(fontSize: 11, color: AppColors.inkSoft),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  Widget _buildSoilCard(DeviceProvider provider, DeviceState state, bool isOffline) {
    final soilCal = state.soilCal;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppTokens.cardBorderRadius,
        boxShadow: AppTokens.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.grass_rounded, color: AppColors.primary, size: 22),
              const SizedBox(width: 8),
              Text('Soil Moisture Sensor', style: AppText.title),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Raw ADC reading: ${state.soilRaw} • Status: ${state.soilStatus}',
            style: AppText.bodySoft.copyWith(fontSize: 12),
          ),
          const SizedBox(height: 6),
          Text(
            'Dry baseline (air): ${soilCal.dry} • Wet baseline (water): ${soilCal.wet}',
            style: AppText.label.copyWith(fontSize: 11, color: AppColors.inkSoft),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: isOffline ? null : () => _handleSoilCapture(provider, true),
                  child: const Text('Capture DRY (in air)'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton(
                  onPressed: isOffline ? null : () => _handleSoilCapture(provider, false),
                  child: const Text('Capture WET (in water)'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
