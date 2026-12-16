import 'package:flutter/material.dart';
import 'debugger/hardware_debugger_screen.dart';
import 'hardware/hardware_manager.dart';

class DebugStateScreen extends StatelessWidget {
  final HardwareManager? hardwareManager;

  const DebugStateScreen({super.key, this.hardwareManager});

  @override
  Widget build(BuildContext context) {
    return HardwareDebuggerScreen(hardwareManager: hardwareManager);
  }
}
