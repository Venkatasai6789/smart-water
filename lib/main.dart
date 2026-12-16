import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'providers/device_provider.dart';
import 'screens/splash_screen.dart';
import 'screens/widget_gallery_screen.dart';
import 'services/background_service.dart';
import 'services/notification_service.dart';
import 'state/event_store.dart';
import 'theme/app_colors.dart';
import 'theme/app_text.dart';
import 'theme/app_tokens.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await EventStore.instance.init();
  await NotificationService.instance.init();
  await BackgroundService.instance.init();
  runApp(const SmartWaterApp());
}

class SmartWaterApp extends StatelessWidget {
  final DeviceProvider? deviceProvider;

  const SmartWaterApp({super.key, this.deviceProvider});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => deviceProvider ?? DeviceProvider()),
        ChangeNotifierProvider.value(value: EventStore.instance),
        ChangeNotifierProvider.value(value: NotificationService.instance),
        ChangeNotifierProvider.value(value: BackgroundService.instance),
      ],
      child: MaterialApp(
        title: 'Smart Water',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        home: const SplashScreen(), // Launches branded Splash -> ShellScreen
      ),
    );
  }
}

/// Verification Screen: Visual swatch grid, typography scale, and card tokens
class ThemePreviewScreen extends StatefulWidget {
  const ThemePreviewScreen({super.key});

  @override
  State<ThemePreviewScreen> createState() => _ThemePreviewScreenState();
}

class _ThemePreviewScreenState extends State<ThemePreviewScreen> {
  int _counter = 78;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppTokens.screenPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top Bar with Live Pill & Gallery button
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: const BoxDecoration(
                      color: AppColors.surface,
                      shape: BoxShape.circle,
                      boxShadow: AppTokens.softShadow,
                    ),
                    child: const Center(
                      child: Icon(Icons.water_drop_outlined, color: AppColors.primary, size: 24),
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const WidgetGalleryScreen()),
                      );
                    },
                    icon: const Icon(Icons.dashboard_customize_outlined, size: 16),
                    label: const Text('Widget Gallery'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.ink,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(borderRadius: AppTokens.pillBorderRadius),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    decoration: BoxDecoration(
                      color: AppColors.live,
                      borderRadius: AppTokens.pillBorderRadius,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                            color: AppColors.ink,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text('Hi, Diana • 1 pump running', style: AppText.labelBold),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppTokens.space24),

              // Title Section
              Text('Smart Water\nDesign System', style: AppText.display),
              const SizedBox(height: AppTokens.space8),
              Text(
                'Phase 1 & 2 token foundation verification harness.',
                style: AppText.bodySoft,
              ),
              const SizedBox(height: AppTokens.space24),

              // SECTION 1: COLOR PALETTE SWATCHES
              _buildSectionHeader('1. Color Palette Tokens'),
              const SizedBox(height: AppTokens.space12),
              _buildColorGrid(),

              const SizedBox(height: AppTokens.space24),

              // SECTION 2: TYPOGRAPHY
              _buildSectionHeader('2. Typography Scale (Plus Jakarta Sans)'),
              const SizedBox(height: AppTokens.space12),
              _buildTypographyCard(),

              const SizedBox(height: AppTokens.space24),

              // SECTION 3: CARDS & RADIUS TOKENS
              _buildSectionHeader('3. Surface, Radius & Shadow Tokens'),
              const SizedBox(height: AppTokens.space12),
              _buildSampleCard(),

              const SizedBox(height: AppTokens.space32),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Text(title, style: AppText.title);
  }

  Widget _buildColorGrid() {
    final swatches = [
      {'name': 'Canvas', 'hex': '#F2F3F5', 'color': AppColors.canvas, 'onDark': false},
      {'name': 'Surface', 'hex': '#FFFFFF', 'color': AppColors.surface, 'onDark': false},
      {'name': 'Muted', 'hex': '#EEF0F3', 'color': AppColors.surfaceMuted, 'onDark': false},
      {'name': 'Hairline', 'hex': '#E4E7EC', 'color': AppColors.hairline, 'onDark': false},
      {'name': 'Deep Ink', 'hex': '#0F1115', 'color': AppColors.ink, 'onDark': true},
      {'name': 'Slate Soft', 'hex': '#5A6270', 'color': AppColors.inkSoft, 'onDark': true},
      {'name': 'Fog Faint', 'hex': '#9AA1AE', 'color': AppColors.inkFaint, 'onDark': true},
      {'name': 'Primary Blue', 'hex': '#2B6BFF', 'color': AppColors.primary, 'onDark': true},
      {'name': 'Primary Tint', 'hex': '#E6EDFF', 'color': AppColors.primaryTint, 'onDark': false},
      {'name': 'Periwinkle', 'hex': '#A8BEFF', 'color': AppColors.periwinkle, 'onDark': false},
      {'name': 'Live Lime', 'hex': '#DDFB3C', 'color': AppColors.live, 'onDark': false},
      {'name': 'Ground Tank', 'hex': '#2B6BFF', 'color': AppColors.ground, 'onDark': true},
      {'name': 'Rain Tank', 'hex': '#2FB8F2', 'color': AppColors.rain, 'onDark': true},
      {'name': 'Recycle Tank', 'hex': '#14B8A0', 'color': AppColors.recycle, 'onDark': true},
      {'name': 'Warning Ember', 'hex': '#FF6B2C', 'color': AppColors.warning, 'onDark': false},
      {'name': 'Signal Red', 'hex': '#E5372E', 'color': AppColors.danger, 'onDark': true},
      {'name': 'Success Green', 'hex': '#1FA971', 'color': AppColors.success, 'onDark': true},
    ];

    return Wrap(
      spacing: AppTokens.space8,
      runSpacing: AppTokens.space8,
      children: swatches.map((item) {
        final color = item['color'] as Color;
        final onDark = item['onDark'] as bool;
        return Container(
          width: 105,
          padding: const EdgeInsets.all(AppTokens.space12),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.hairline, width: 1),
            boxShadow: AppTokens.softShadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item['name'] as String,
                style: AppText.labelBold.copyWith(
                  color: onDark ? Colors.white : AppColors.ink,
                  fontSize: 11,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 4),
              Text(
                item['hex'] as String,
                style: AppText.label.copyWith(
                  color: onDark ? Colors.white70 : AppColors.inkSoft,
                  fontSize: 10,
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _buildTypographyCard() {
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
          Text('Display 34 / w800', style: AppText.label),
          Text('Your Water Overview', style: AppText.display),
          const Divider(height: AppTokens.space24),

          Text('Big Number 48 / w800 (Tabular Figures)', style: AppText.label),
          Row(
            children: [
              Text('$_counter%', style: AppText.bigNumber.copyWith(color: AppColors.primary)),
              const SizedBox(width: AppTokens.space16),
              IconButton.filledTonal(
                onPressed: () => setState(() => _counter = (_counter + 1) % 101),
                icon: const Icon(Icons.add),
              ),
              const SizedBox(width: AppTokens.space8),
              Text('Zero digit jitter on update', style: AppText.bodySoft),
            ],
          ),
          const Divider(height: AppTokens.space24),

          Text('Card Title 20 / w700', style: AppText.label),
          Text('Ground Water Tank', style: AppText.title),
          const Divider(height: AppTokens.space24),

          Text('Body 15 / w500', style: AppText.label),
          Text('Supplies the household from Ground or Rain. Recycle is never used.', style: AppText.body),
          const Divider(height: AppTokens.space24),

          Text('Label 12 / w600 (+0.2 tracking)', style: AppText.label),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.primaryTint,
                  borderRadius: AppTokens.pillBorderRadius,
                ),
                child: Text('DAILY AUTO', style: AppText.labelBold.copyWith(color: AppColors.primary)),
              ),
              const SizedBox(width: AppTokens.space8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.surfaceMuted,
                  borderRadius: AppTokens.pillBorderRadius,
                ),
                child: Text('IDLE STANDBY', style: AppText.label),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSampleCard() {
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
              Text('Card Radius 28 + Soft Shadow', style: AppText.title),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.live,
                  borderRadius: AppTokens.pillBorderRadius,
                ),
                child: Text('LIVE', style: AppText.labelBold),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.space16),

          // Inner row: 20px radius on Cloud surfaceMuted
          Container(
            padding: const EdgeInsets.all(AppTokens.space16),
            decoration: BoxDecoration(
              color: AppColors.surfaceMuted,
              borderRadius: AppTokens.rowBorderRadius,
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppColors.ground,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Center(
                    child: Icon(Icons.water, color: Colors.white, size: 20),
                  ),
                ),
                const SizedBox(width: AppTokens.space12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Ground Tank', style: AppText.labelBold.copyWith(fontSize: 14)),
                      Text('78% • 1st Choice Daily', style: AppText.bodySoft.copyWith(fontSize: 12)),
                    ],
                  ),
                ),
                const Icon(Icons.arrow_forward_ios, size: 14, color: AppColors.inkSoft),
              ],
            ),
          ),
          const SizedBox(height: AppTokens.space12),

          // Second inner row: Rain tank
          Container(
            padding: const EdgeInsets.all(AppTokens.space16),
            decoration: BoxDecoration(
              color: AppColors.surfaceMuted,
              borderRadius: AppTokens.rowBorderRadius,
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppColors.rain,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Center(
                    child: Icon(Icons.cloud_outlined, color: Colors.white, size: 20),
                  ),
                ),
                const SizedBox(width: AppTokens.space12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Rain Tank', style: AppText.labelBold.copyWith(fontSize: 14)),
                      Text('100% • Backup Daily', style: AppText.bodySoft.copyWith(fontSize: 12)),
                    ],
                  ),
                ),
                const Icon(Icons.arrow_forward_ios, size: 14, color: AppColors.inkSoft),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
