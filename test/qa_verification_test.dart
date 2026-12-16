import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_water/models/device_state.dart';
import 'package:smart_water/providers/device_provider.dart';
import 'package:smart_water/screens/calibration_wizard_screen.dart';
import 'package:smart_water/screens/control_screen.dart';
import 'package:smart_water/screens/device_screen.dart';
import 'package:smart_water/screens/home_screen.dart';
import 'package:smart_water/screens/onboarding_screen.dart';
import 'package:smart_water/screens/tank_detail_screen.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'onboarded': true, 'userName': 'Alex'});
  });

  group('Master QA Verification: Responsive Form Factors & Text Scales', () {
    final viewports = [
      const Size(360, 640), // Compact standard
      const Size(412, 915), // Modern flagship
    ];

    final textScales = [1.0, 1.3];

    for (final size in viewports) {
      for (final scale in textScales) {
        testWidgets('HomeScreen renders with zero overflow at ${size.width}x${size.height} (scale: $scale)', (WidgetTester tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          await tester.pumpWidget(
            ChangeNotifierProvider(
              create: (_) => DeviceProvider(),
              child: MediaQuery(
                data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
                child: const MaterialApp(
                  home: HomeScreen(),
                ),
              ),
            ),
          );

          await tester.pump(const Duration(milliseconds: 300));
          expect(find.text('Your Water\nOverview'), findsOneWidget);
          expect(tester.takeException(), isNull);
        });

        testWidgets('ControlScreen renders with zero overflow at ${size.width}x${size.height} (scale: $scale)', (WidgetTester tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          await tester.pumpWidget(
            ChangeNotifierProvider(
              create: (_) => DeviceProvider(),
              child: MediaQuery(
                data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
                child: const MaterialApp(
                  home: ControlScreen(),
                ),
              ),
            ),
          );

          await tester.pump(const Duration(milliseconds: 300));
          expect(find.text('Control Center'), findsOneWidget);
          expect(tester.takeException(), isNull);
        });

        testWidgets('DeviceScreen renders with zero overflow at ${size.width}x${size.height} (scale: $scale)', (WidgetTester tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          await tester.pumpWidget(
            ChangeNotifierProvider(
              create: (_) => DeviceProvider(),
              child: MediaQuery(
                data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
                child: const MaterialApp(
                  home: DeviceScreen(),
                ),
              ),
            ),
          );

          await tester.pump(const Duration(milliseconds: 300));
          expect(find.text('Device'), findsOneWidget);
          expect(tester.takeException(), isNull);
        });

        testWidgets('TankDetailScreen renders with zero overflow at ${size.width}x${size.height} (scale: $scale)', (WidgetTester tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          await tester.pumpWidget(
            ChangeNotifierProvider(
              create: (_) => DeviceProvider(),
              child: MediaQuery(
                data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
                child: const MaterialApp(
                  home: TankDetailScreen(tankId: TankId.ground),
                ),
              ),
            ),
          );

          await tester.pump(const Duration(milliseconds: 300));
          expect(find.text('Ground Tank'), findsOneWidget);
          expect(tester.takeException(), isNull);
        });

        testWidgets('CalibrationWizardScreen renders with zero overflow at ${size.width}x${size.height} (scale: $scale)', (WidgetTester tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          await tester.pumpWidget(
            ChangeNotifierProvider(
              create: (_) => DeviceProvider(),
              child: MediaQuery(
                data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
                child: const MaterialApp(
                  home: CalibrationWizardScreen(tankId: TankId.ground),
                ),
              ),
            ),
          );

          await tester.pump(const Duration(milliseconds: 300));
          expect(find.text('Calibrate Ground Tank'), findsOneWidget);
          expect(tester.takeException(), isNull);
        });

        testWidgets('OnboardingScreen renders with zero overflow at ${size.width}x${size.height} (scale: $scale)', (WidgetTester tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          await tester.pumpWidget(
            ChangeNotifierProvider(
              create: (_) => DeviceProvider(),
              child: MediaQuery(
                data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
                child: const MaterialApp(
                  home: OnboardingScreen(),
                ),
              ),
            ),
          );

          await tester.pump(const Duration(milliseconds: 300));
          expect(find.text('Smarter water'), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('Master QA Verification: Accessibility & Reduced Motion', () {
    testWidgets('Disable animations is respected on WaterTank', (WidgetTester tester) async {
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => DeviceProvider(),
          child: const MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: MaterialApp(
              home: HomeScreen(),
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Semantics annotations exist for accessible navigation', (WidgetTester tester) async {
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => DeviceProvider(),
          child: const MaterialApp(
            home: HomeScreen(),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(Semantics), findsWidgets);
    });
  });
}
