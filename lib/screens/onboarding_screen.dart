import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import '../theme/app_tokens.dart';
import 'shell_screen.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _pageController = PageController();
  final TextEditingController _nameController = TextEditingController();
  int _currentPage = 0;

  @override
  void dispose() {
    _pageController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _completeOnboarding() async {
    HapticFeedback.mediumImpact();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('onboarded', true);
    final name = _nameController.text.trim();
    if (name.isNotEmpty) {
      await prefs.setString('userName', name);
    }

    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        transitionDuration: AppTokens.durationBase,
        pageBuilder: (context, animation, secondaryAnimation) => const ShellScreen(),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return FadeTransition(opacity: animation, child: child);
        },
      ),
    );
  }

  void _nextPage() {
    if (_currentPage < 2) {
      HapticFeedback.selectionClick();
      _pageController.nextPage(
        duration: AppTokens.durationBase,
        curve: AppTokens.curveDefault,
      );
    } else {
      _completeOnboarding();
    }
  }

  void _prevPage() {
    if (_currentPage > 0) {
      HapticFeedback.selectionClick();
      _pageController.previousPage(
        duration: AppTokens.durationBase,
        curve: AppTokens.curveDefault,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        child: Column(
          children: [
            // Top Bar with "Skip" Pill
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 12.0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  GestureDetector(
                    onTap: _completeOnboarding,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: AppColors.live,
                        borderRadius: AppTokens.pillBorderRadius,
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.live.withValues(alpha: 0.3),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Text(
                        'Skip',
                        style: AppText.labelBold.copyWith(color: AppColors.ink, fontSize: 13),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // PageView with 3 slides
            Expanded(
              child: PageView(
                controller: _pageController,
                onPageChanged: (page) => setState(() => _currentPage = page),
                children: [
                  _buildSlide(
                    headline: 'Smarter water\nstarts here',
                    subtitle: 'Real-time telemetry and level monitoring across Ground, Rain, and Recycle tanks.',
                    illustration: const _TanksIllustration(),
                  ),
                  _buildSlide(
                    headline: 'Auto when you want it,\nmanual when you need it',
                    subtitle: 'Hardware-verified concurrency safeguards ensure only one pump operates at a time.',
                    illustration: const _ToggleIllustration(),
                  ),
                  _buildSlide(
                    headline: 'Never run dry,\nprotect every drop',
                    subtitle: 'Automatic failover and low-cutoff thresholds keep your home and garden supplied.',
                    illustration: const _ProtectionIllustration(),
                    extraWidget: _buildNameInput(),
                  ),
                ],
              ),
            ),

            // Bottom Navigation & Pager Bar
            Padding(
              padding: const EdgeInsets.fromLTRB(24.0, 12.0, 24.0, 24.0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // Dot to Dash Pager Indicator
                  Row(
                    children: List.generate(3, (index) {
                      final isActive = index == _currentPage;
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        curve: AppTokens.curveDefault,
                        margin: const EdgeInsets.only(right: 6.0),
                        width: isActive ? 24.0 : 8.0,
                        height: 8.0,
                        decoration: BoxDecoration(
                          color: isActive ? AppColors.primary : AppColors.hairline,
                          borderRadius: BorderRadius.circular(4.0),
                        ),
                      );
                    }),
                  ),

                  // Bottom Action Capsule
                  Container(
                    height: 52,
                    padding: const EdgeInsets.all(4.0),
                    decoration: BoxDecoration(
                      color: AppColors.ink,
                      borderRadius: BorderRadius.circular(26.0),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.ink.withValues(alpha: 0.2),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Back Arrow (only when not on slide 1)
                        if (_currentPage > 0)
                          IconButton(
                            onPressed: _prevPage,
                            icon: const Icon(Icons.arrow_back_rounded, color: Colors.white, size: 20),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            constraints: const BoxConstraints(),
                          )
                        else
                          const SizedBox(width: 8),

                        // Forward Arrow / Get Started
                        GestureDetector(
                          onTap: _nextPage,
                          child: AnimatedContainer(
                            duration: AppTokens.durationFast,
                            padding: EdgeInsets.symmetric(
                              horizontal: _currentPage == 2 ? 18.0 : 12.0,
                              vertical: 10.0,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.primary,
                              borderRadius: BorderRadius.circular(22.0),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (_currentPage == 2) ...[
                                  Text(
                                    'Get Started',
                                    style: AppText.labelBold.copyWith(color: Colors.white, fontSize: 13),
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                Icon(
                                  _currentPage == 2 ? Icons.check_rounded : Icons.arrow_forward_rounded,
                                  color: Colors.white,
                                  size: 18,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSlide({
    required String headline,
    required String subtitle,
    required Widget illustration,
    Widget? extraWidget,
  }) {
    final lines = headline.split('\n');
    final firstLine = lines.isNotEmpty ? lines[0] : '';
    final remainingLines = lines.length > 1 ? lines.sublist(1).join('\n') : '';

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 12),
          // Center Vector Illustration
          SizedBox(
            height: 240,
            child: Center(child: illustration),
          ),
          const SizedBox(height: 24),

          // High-Impact Headline
          Text(
            firstLine,
            style: AppText.display.copyWith(fontSize: 32, height: 1.1),
          ),
          if (remainingLines.isNotEmpty)
            Text(
              remainingLines,
              style: AppText.display.copyWith(
                fontSize: 32,
                height: 1.1,
                color: AppColors.inkSoft,
              ),
            ),

          const SizedBox(height: 12),
          Text(
            subtitle,
            style: AppText.bodySoft.copyWith(fontSize: 15, height: 1.45),
          ),

          if (extraWidget != null) ...[
            const SizedBox(height: 20),
            extraWidget,
          ],
        ],
      ),
    );
  }

  Widget _buildNameInput() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16.0),
        border: Border.all(color: AppColors.hairline),
        boxShadow: AppTokens.softShadow,
      ),
      child: TextField(
        controller: _nameController,
        decoration: InputDecoration(
          border: InputBorder.none,
          hintText: 'What is your name? (Optional)',
          hintStyle: AppText.bodySoft.copyWith(color: AppColors.inkFaint),
          icon: const Icon(Icons.person_outline_rounded, color: AppColors.inkSoft, size: 20),
        ),
        style: AppText.body,
      ),
    );
  }
}

/// Slide 1 Custom Vector Illustration: 3 animated glass tanks
class _TanksIllustration extends StatelessWidget {
  const _TanksIllustration();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      height: 220,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppTokens.cardBorderRadius,
        boxShadow: AppTokens.softShadow,
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _buildMiniTank(AppColors.ground, 0.78, 'Ground'),
              _buildMiniTank(AppColors.rain, 0.95, 'Rain'),
              _buildMiniTank(AppColors.recycle, 0.45, 'Recycle'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMiniTank(Color color, double level, String label) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 68,
          height: 110,
          decoration: BoxDecoration(
            color: AppColors.canvas,
            borderRadius: BorderRadius.circular(18.0),
            border: Border.all(color: AppColors.hairline, width: 1.5),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16.5),
            child: Stack(
              alignment: Alignment.bottomCenter,
              children: [
                FractionallySizedBox(
                  heightFactor: level,
                  child: Container(
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.85),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(label, style: AppText.labelBold.copyWith(fontSize: 11)),
      ],
    );
  }
}

/// Slide 2 Custom Vector Illustration: Fluid Auto/Manual Master Switch
class _ToggleIllustration extends StatelessWidget {
  const _ToggleIllustration();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      height: 220,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppTokens.cardBorderRadius,
        boxShadow: AppTokens.softShadow,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 220,
            height: 60,
            padding: const EdgeInsets.all(6.0),
            decoration: BoxDecoration(
              color: AppColors.surfaceMuted,
              borderRadius: BorderRadius.circular(30.0),
            ),
            child: Stack(
              children: [
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: 104,
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(24.0),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.3),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.auto_awesome_rounded, color: Colors.white, size: 16),
                        const SizedBox(width: 6),
                        Text('AUTO', style: AppText.labelBold.copyWith(color: Colors.white)),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  right: 18,
                  top: 14,
                  child: Row(
                    children: [
                      const Icon(Icons.touch_app_rounded, color: AppColors.inkSoft, size: 16),
                      const SizedBox(width: 6),
                      Text('MANUAL', style: AppText.label.copyWith(color: AppColors.inkSoft)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.primaryTint,
              borderRadius: AppTokens.pillBorderRadius,
            ),
            child: Text(
              'Zero Relay Conflicts Guaranteed',
              style: AppText.labelBold.copyWith(color: AppColors.primary, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

/// Slide 3 Custom Vector Illustration: Automatic Protection & Failover
class _ProtectionIllustration extends StatelessWidget {
  const _ProtectionIllustration();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      height: 220,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppTokens.cardBorderRadius,
        boxShadow: AppTokens.softShadow,
      ),
      child: Center(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 64,
                  height: 90,
                  decoration: BoxDecoration(
                    color: AppColors.surfaceMuted,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.warning),
                  ),
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: Container(
                      height: 12,
                      decoration: const BoxDecoration(
                        color: AppColors.warning,
                        borderRadius: BorderRadius.vertical(bottom: Radius.circular(14)),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.warning,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text('LOW 8%', style: AppText.labelBold.copyWith(fontSize: 10, color: AppColors.ink)),
                ),
              ],
            ),
            const SizedBox(width: 16),
            const Icon(Icons.arrow_forward_rounded, color: AppColors.primary, size: 28),
            const SizedBox(width: 16),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 64,
                  height: 90,
                  decoration: BoxDecoration(
                    color: AppColors.surfaceMuted,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.rain),
                  ),
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: Container(
                      height: 70,
                      decoration: const BoxDecoration(
                        color: AppColors.rain,
                        borderRadius: BorderRadius.vertical(bottom: Radius.circular(14)),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.live,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text('ACTIVE 100%', style: AppText.labelBold.copyWith(fontSize: 10, color: AppColors.ink)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
