import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/enums.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import '../theme/app_tokens.dart';
import '../widgets/water_tank.dart';
import 'hardware/hardware_manager.dart';
import 'hardware/hardware_models.dart';

class CalibrationWizardScreen extends StatefulWidget {
  final TankId tankId;
  final bool isSoilWizard;
  final HardwareManager? hardwareManager;

  const CalibrationWizardScreen({
    super.key,
    this.tankId = TankId.ground,
    this.isSoilWizard = false,
    this.hardwareManager,
  });

  @override
  State<CalibrationWizardScreen> createState() =>
      _CalibrationWizardScreenState();
}

class _CalibrationWizardScreenState extends State<CalibrationWizardScreen> {
  HardwareManager get _manager =>
      widget.hardwareManager ?? HardwareManager.instance;

  int _currentStep = 1; // 1: Empty, 2: Full, 3: Check
  double? _capturedEmptyCm;
  double? _capturedFullCm;
  String? _validationError;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _manager.acquire();
  }

  @override
  void didUpdateWidget(covariant CalibrationWizardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.hardwareManager != widget.hardwareManager) {
      (oldWidget.hardwareManager ?? HardwareManager.instance).release();
      _manager.acquire();
    }
  }

  @override
  void dispose() {
    _manager.release();
    super.dispose();
  }

  double? _currentLiveDistance(HardwareStateData state) {
    final d = state.distanceForTank(widget.tankId.indexZeroBased);
    return d >= 0 ? d : null;
  }

  Future<bool> _onWillPop() async {
    if (_capturedEmptyCm == null && _capturedFullCm == null) {
      return true;
    }
    final shouldDiscard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard calibration?'),
        content: const Text('Captured measurements will be lost.'),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Continue editing'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            child: const Text('Discard', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    return shouldDiscard ?? false;
  }

  void _captureEmpty(double? liveDistance) {
    HapticFeedback.selectionClick();
    setState(() {
      _capturedEmptyCm = liveDistance ?? _manager.state.cfg.emptyCm[widget.tankId.indexZeroBased];
      _currentStep = 2;
      _validationError = null;
    });
  }

  void _captureFull(double? liveDistance) {
    HapticFeedback.selectionClick();
    final full = liveDistance ?? _manager.state.cfg.fullCm[widget.tankId.indexZeroBased];
    final empty = _capturedEmptyCm;
    if (empty == null) {
      setState(() {
        _validationError = 'Capture EMPTY distance first.';
      });
      return;
    }

    if (full < 2.5) {
      setState(() {
        _validationError = 'Full distance must be >= 2.5 cm (HC-SR04 blind zone).';
      });
      return;
    }

    if (empty - full < 3.0) {
      setState(() {
        _validationError = 'Empty must be at least 3.0 cm above full.';
      });
      return;
    }

    setState(() {
      _capturedFullCm = full;
      _currentStep = 3;
      _validationError = null;
    });
  }

  Future<void> _saveCalibration() async {
    final empty = _capturedEmptyCm;
    final full = _capturedFullCm;
    if (empty == null || full == null) {
      setState(() {
        _validationError = 'Capture both EMPTY and FULL distances before saving.';
      });
      return;
    }

    setState(() {
      _isSaving = true;
      _validationError = null;
    });
    HapticFeedback.heavyImpact();

    final err = await _manager.setTankLimits(
      tank: widget.tankId.indexZeroBased,
      empty: empty,
      full: full,
    );

    if (!mounted) return;
    setState(() => _isSaving = false);

    if (err == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${widget.tankId.displayName} tank calibration saved to NVS!',
          ),
          backgroundColor: AppColors.success,
          behavior: SnackBarBehavior.floating,
        ),
      );
      Navigator.of(context).pop();
    } else {
      setState(() => _validationError = err);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _manager,
      builder: (context, _) {
        final state = _manager.state;
        final liveDistance = _currentLiveDistance(state);
        final disabledReason = state.calibrationDisabledReason;

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, result) async {
            if (didPop) return;
            final shouldPop = await _onWillPop();
            if (shouldPop && context.mounted) {
              Navigator.of(context).pop();
            }
          },
          child: Scaffold(
            backgroundColor: AppColors.canvas,
            appBar: AppBar(
              title: Text('Calibrate ${widget.tankId.displayName} Tank'),
              centerTitle: true,
            ),
            body: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppTokens.screenPadding),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildStepHeader(),
                    const SizedBox(height: AppTokens.space24),

                    if (disabledReason != null) ...[
                      Container(
                        padding: const EdgeInsets.all(AppTokens.space12),
                        decoration: BoxDecoration(
                          color: AppColors.warning.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppColors.warning),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.lock_outline_rounded,
                              color: AppColors.warning,
                              size: 20,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                disabledReason,
                                style: AppText.labelBold.copyWith(
                                  color: AppColors.warning,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppTokens.space16),
                    ],

                    if (_validationError != null) ...[
                      Container(
                        padding: const EdgeInsets.all(AppTokens.space12),
                        decoration: BoxDecoration(
                          color: AppColors.danger.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppColors.danger),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.error_outline_rounded,
                              color: AppColors.danger,
                              size: 20,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _validationError!,
                                style: AppText.labelBold.copyWith(
                                  color: AppColors.danger,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppTokens.space16),
                    ],

                    if (_currentStep == 1) _buildStepEmpty(liveDistance),
                    if (_currentStep == 2) _buildStepFull(liveDistance),
                    if (_currentStep == 3)
                      _buildStepCheck(liveDistance, state.canCalibrate),

                    const SizedBox(height: AppTokens.space32),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildStepHeader() {
    return Row(
      children: [
        _buildStepIndicator(1, '1. Empty'),
        _buildStepDivider(1),
        _buildStepIndicator(2, '2. Full'),
        _buildStepDivider(2),
        _buildStepIndicator(3, '3. Check'),
      ],
    );
  }

  Widget _buildStepIndicator(int step, String label) {
    final isActive = _currentStep == step;
    final isDone = _currentStep > step;

    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: isActive
              ? AppColors.primary
              : (isDone ? AppColors.success : AppColors.surface),
          borderRadius: AppTokens.pillBorderRadius,
          border: Border.all(
            color: isActive ? AppColors.primary : AppColors.hairline,
          ),
          boxShadow: isActive
              ? [
                  BoxShadow(
                    color: AppColors.primary.withValues(alpha: 0.3),
                    blurRadius: 8,
                  ),
                ]
              : null,
        ),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4.0),
              child: Text(
                label,
                style: AppText.labelBold.copyWith(
                  color: isActive || isDone ? Colors.white : AppColors.inkSoft,
                  fontSize: 11,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStepDivider(int afterStep) {
    return Container(
      width: 12,
      height: 2,
      color: _currentStep > afterStep ? AppColors.success : AppColors.hairline,
      margin: const EdgeInsets.symmetric(horizontal: 4),
    );
  }

  Widget _buildStepEmpty(double? liveDistance) {
    final distanceLabel =
        liveDistance != null ? '${liveDistance.toStringAsFixed(1)} cm' : '-- cm';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppTokens.space24),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppTokens.cardBorderRadius,
        boxShadow: AppTokens.softShadow,
      ),
      child: Column(
        children: [
          const Icon(
            Icons.vertical_align_bottom_rounded,
            size: 48,
            color: AppColors.primary,
          ),
          const SizedBox(height: 16),
          Text('Step 1: Empty Measurement', style: AppText.title),
          const SizedBox(height: 8),
          Text(
            'Empty the tank completely (or hold a flat board at the tank bottom).',
            style: AppText.bodySoft,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          Text(
            distanceLabel,
            style: AppText.bigNumber.copyWith(color: AppColors.primary),
          ),
          Text('Live sensor distance (0% line)', style: AppText.label),
          const SizedBox(height: 28),
          ElevatedButton.icon(
            onPressed: () => _captureEmpty(liveDistance),
            icon: const Icon(Icons.camera_alt_outlined, size: 18),
            label: const Text('Capture EMPTY (0%)'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.ink,
              foregroundColor: Colors.white,
              minimumSize: const Size(double.infinity, 50),
              shape: RoundedRectangleBorder(
                borderRadius: AppTokens.pillBorderRadius,
              ),
              elevation: 0,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStepFull(double? liveDistance) {
    final distanceLabel =
        liveDistance != null ? '${liveDistance.toStringAsFixed(1)} cm' : '-- cm';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppTokens.space24),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppTokens.cardBorderRadius,
        boxShadow: AppTokens.softShadow,
      ),
      child: Column(
        children: [
          const Icon(
            Icons.vertical_align_top_rounded,
            size: 48,
            color: AppColors.primary,
          ),
          const SizedBox(height: 16),
          Text('Step 2: Full Measurement', style: AppText.title),
          const SizedBox(height: 8),
          Text(
            'Fill to the full line (or hold board at maximum safe water height).',
            style: AppText.bodySoft,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          Text(
            'Captured Empty: ${_capturedEmptyCm?.toStringAsFixed(1)} cm',
            style: AppText.labelBold,
          ),
          const SizedBox(height: 20),
          Text(
            distanceLabel,
            style: AppText.bigNumber.copyWith(color: AppColors.primary),
          ),
          Text('Live sensor distance (100% line)', style: AppText.label),
          const SizedBox(height: 28),
          ElevatedButton.icon(
            onPressed: () => _captureFull(liveDistance),
            icon: const Icon(Icons.camera_alt_outlined, size: 18),
            label: const Text('Capture FULL (100%)'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.ink,
              foregroundColor: Colors.white,
              minimumSize: const Size(double.infinity, 50),
              shape: RoundedRectangleBorder(
                borderRadius: AppTokens.pillBorderRadius,
              ),
              elevation: 0,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStepCheck(double? liveDistance, bool canCalibrate) {
    final empty = _capturedEmptyCm ?? 20.0;
    final full = _capturedFullCm ?? 2.0;
    final span = empty - full;
    final current = liveDistance ?? ((empty + full) / 2);
    final computedPct = span > 0
        ? ((empty - current) / span * 100).clamp(0.0, 100.0)
        : 0.0;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppTokens.space24),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppTokens.cardBorderRadius,
        boxShadow: AppTokens.softShadow,
      ),
      child: Column(
        children: [
          Text('Step 3: Verify & Save', style: AppText.title),
          const SizedBox(height: 8),
          Text(
            'Verify empty & full distances before saving to ESP32 flash.',
            style: AppText.bodySoft,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          WaterTank(
            level: computedPct / 100.0,
            color: AppColors.forTank(widget.tankId.name),
            state: TankHealth.ok,
            size: WaterTankSize.large,
          ),
          const SizedBox(height: 12),
          Text(
            'Calculated: ${computedPct.round()}% (${current.toStringAsFixed(1)} cm)',
            style: AppText.labelBold.copyWith(fontSize: 14),
          ),
          Text(
            'Empty: ${empty.toStringAsFixed(1)} cm • Full: ${full.toStringAsFixed(1)} cm',
            style: AppText.label,
          ),
          const SizedBox(height: 28),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => setState(() {
                    _currentStep = 1;
                    _capturedEmptyCm = null;
                    _capturedFullCm = null;
                    _validationError = null;
                  }),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 50),
                    shape: RoundedRectangleBorder(
                      borderRadius: AppTokens.pillBorderRadius,
                    ),
                  ),
                  child: const Text('Redo'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: ElevatedButton(
                  onPressed: (_isSaving || !canCalibrate) ? null : _saveCalibration,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 50),
                    shape: RoundedRectangleBorder(
                      borderRadius: AppTokens.pillBorderRadius,
                    ),
                    elevation: 0,
                  ),
                  child: _isSaving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Save to Flash'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
