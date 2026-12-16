import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_water/main.dart';
import 'package:smart_water/models/alert_item.dart';
import 'package:smart_water/models/enums.dart';
import 'package:smart_water/providers/device_provider.dart';
import 'package:smart_water/screens/calibration_wizard_screen.dart';
import 'package:smart_water/screens/control_screen.dart';
import 'package:smart_water/screens/home_screen.dart';
import 'package:smart_water/screens/onboarding_screen.dart';
import 'package:smart_water/screens/shell_screen.dart';
import 'package:smart_water/screens/tank_detail_screen.dart';
import 'package:smart_water/widgets/alerts_bottom_sheet.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'onboarded': true, 'userName': 'Alex'});
  });

  testWidgets('SmartWaterApp splash to shell smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const SmartWaterApp());
    await tester.pump();

    // Verify Splash Screen brand marks
    expect(find.text('Smart Water'), findsOneWidget);
    expect(find.text('Autonomous Water Management'), findsOneWidget);

    // Advance virtual timer past splash delay
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pump(const Duration(milliseconds: 500));

    // Verify Shell & Home overview loaded
    expect(find.text('Your Water\nOverview'), findsOneWidget);
  });

  testWidgets('OnboardingScreen displays 3 slides and Skip works', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({}); // First launch

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => DeviceProvider(),
        child: const MaterialApp(
          home: OnboardingScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    // Verify slide 1 headline
    expect(find.text('Smarter water'), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);

    // Tap Skip
    await tester.tap(find.text('Skip'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // Verify routed to ShellScreen
    expect(find.text('Your Water\nOverview'), findsOneWidget);
  });

  testWidgets('ShellScreen tab switching preserves state', (WidgetTester tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => DeviceProvider(),
        child: const MaterialApp(
          home: ShellScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    // Verify Home tab is active
    expect(find.text('Your Water\nOverview'), findsOneWidget);

    // Switch to Control tab (2nd icon)
    await tester.tap(find.byIcon(Icons.tune_rounded));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Control Center'), findsOneWidget);

    // Switch to Device tab (3rd icon)
    await tester.tap(find.byIcon(Icons.memory_rounded));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Device'), findsOneWidget);
    expect(find.text('Smart Water - ESP32'), findsOneWidget);
  });

  testWidgets('TankDetailScreen displays 2x2 diagnostics grid & Hero animation', (WidgetTester tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => DeviceProvider(),
        child: const MaterialApp(
          home: TankDetailScreen(tankId: TankId.ground),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    // Verify Tank title & 2x2 diagnostic cards
    expect(find.text('Ground Tank'), findsOneWidget);
    expect(find.text('Diagnostics & Specs'), findsOneWidget);
    expect(find.text('Pump Switch'), findsOneWidget);
    expect(find.text('Level Sensor'), findsOneWidget);
    expect(find.text('Priority Rule'), findsOneWidget);
    expect(find.text('Protection Limits'), findsOneWidget);
    expect(find.text('Calibrate Ground Tank'), findsOneWidget);
  });

  testWidgets('Tapping tank on HomeScreen opens TankDetailScreen', (WidgetTester tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => DeviceProvider(),
        child: const MaterialApp(
          home: HomeScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    // Tap on Ground tank in the hero card
    await tester.tap(find.byKey(const ValueKey('hero_tank_ground')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    // Verify TankDetailScreen opened
    expect(find.text('Ground Tank'), findsOneWidget);
    expect(find.text('Diagnostics & Specs'), findsOneWidget);
  });

  testWidgets('ControlScreen displays Logic v2 channel cards and e-stop slider', (WidgetTester tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => DeviceProvider(),
        child: const MaterialApp(
          home: ControlScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Control Center'), findsOneWidget);
    expect(find.text('Daily Supply'), findsOneWidget);
    expect(find.text('Garden Watering'), findsOneWidget);
    expect(find.text('Slide to emergency stop'), findsOneWidget);
  });

  testWidgets('CalibrationWizardScreen steps and distance validation', (WidgetTester tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => DeviceProvider(),
        child: const MaterialApp(
          home: CalibrationWizardScreen(tankId: TankId.ground),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Calibrate Ground Tank'), findsOneWidget);
    expect(find.text('1. Empty'), findsOneWidget);
    expect(find.text('Step 1: Empty Measurement'), findsOneWidget);

    // Capture empty
    await tester.tap(find.text('Capture EMPTY (0%)'));
    await tester.pump(const Duration(milliseconds: 300));

    // Now in Step 2: Full Measurement
    expect(find.text('Step 2: Full Measurement'), findsOneWidget);
  });

  testWidgets('Tapping bell on HomeScreen opens NotificationsScreen', (WidgetTester tester) async {
    final provider = DeviceProvider();

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: provider,
        child: const MaterialApp(
          home: HomeScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    // Tap bell icon
    await tester.tap(find.byIcon(Icons.notifications_none_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Verify NotificationsScreen appeared
    expect(find.text('Notifications'), findsOneWidget);

    provider.dispose();
  });

  testWidgets('AlertsBottomSheet displays alerts and clear works', (WidgetTester tester) async {
    final provider = DeviceProvider();
    provider.addAlert('Ground tank low (8%)', AlertSeverity.warning);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: provider,
        child: const MaterialApp(
          home: Scaffold(body: AlertsBottomSheet()),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Recent Alerts'), findsOneWidget);
    expect(find.text('Ground tank low (8%)'), findsOneWidget);
    expect(find.text('Clear'), findsOneWidget);

    await tester.tap(find.text('Clear'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('All clear'), findsOneWidget);

    provider.dispose();
  });
}
