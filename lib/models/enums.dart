/// Tank identifiers
enum TankId {
  ground,
  rain,
  recycle;

  String get displayName {
    switch (this) {
      case TankId.ground:
        return 'Ground';
      case TankId.rain:
        return 'Rain';
      case TankId.recycle:
        return 'Recycle';
    }
  }

  String get code {
    switch (this) {
      case TankId.ground:
        return 'g';
      case TankId.rain:
        return 'r';
      case TankId.recycle:
        return 'c';
    }
  }

  int get indexZeroBased {
    switch (this) {
      case TankId.ground:
        return 0;
      case TankId.rain:
        return 1;
      case TankId.recycle:
        return 2;
    }
  }

  /// In Contract 2.4/2.5 `dt` and `ds`: 1 Ground, 2 Rain (0 none)
  int get contractValue {
    switch (this) {
      case TankId.ground:
        return 1;
      case TankId.rain:
        return 2;
      case TankId.recycle:
        return 3;
    }
  }

  static TankId? fromCode(String? code) {
    if (code == null) return null;
    final c = code.toLowerCase();
    if (c == 'g' || c == 'ground') return TankId.ground;
    if (c == 'r' || c == 'rain') return TankId.rain;
    if (c == 'c' || c == 'recycle') return TankId.recycle;
    return null;
  }

  static TankId? fromContractDailyValue(int? val) {
    if (val == 1) return TankId.ground;
    if (val == 2) return TankId.rain;
    return null;
  }

  static TankId? fromEventTankIndex(int? idx) {
    if (idx == 0) return TankId.ground;
    if (idx == 1) return TankId.rain;
    if (idx == 2) return TankId.recycle;
    return null;
  }
}

/// Channel operating mode (Logic v2): 0 off, 1 auto, 2 manual
enum ChannelMode {
  off,
  auto,
  manual;

  int get value {
    switch (this) {
      case ChannelMode.off:
        return 0;
      case ChannelMode.auto:
        return 1;
      case ChannelMode.manual:
        return 2;
    }
  }

  String get displayName {
    switch (this) {
      case ChannelMode.off:
        return 'Off';
      case ChannelMode.auto:
        return 'Auto';
      case ChannelMode.manual:
        return 'Manual';
    }
  }

  static ChannelMode fromInt(dynamic v) {
    if (v == 1 || v == '1' || v == 'auto' || v == 'AUTO') {
      return ChannelMode.auto;
    }
    if (v == 2 || v == '2' || v == 'manual' || v == 'MANUAL') {
      return ChannelMode.manual;
    }
    return ChannelMode.off;
  }
}

/// Tank status per contract 2.4 ("OK", "LOW", "FULL", "FAULT", "UNCAL")
enum TankStatus {
  ok,
  low,
  full,
  fault,
  uncal;

  String get label {
    switch (this) {
      case TankStatus.ok:
        return 'OK';
      case TankStatus.low:
        return 'LOW';
      case TankStatus.full:
        return 'FULL';
      case TankStatus.fault:
        return 'FAULT';
      case TankStatus.uncal:
        return 'UNCAL';
    }
  }

  static TankStatus fromString(String? str) {
    final s = str?.toUpperCase().trim();
    if (s == 'LOW') return TankStatus.low;
    if (s == 'FULL') return TankStatus.full;
    if (s == 'UNCAL' || s == 'UNCALIBRATED') return TankStatus.uncal;
    if (s == 'FAULT') return TankStatus.fault;
    return TankStatus.ok;
  }
}

/// Tank health / status enum (legacy compatibility)
enum TankHealth {
  ok,
  low,
  fault,
  uncalibrated;

  String get label {
    switch (this) {
      case TankHealth.ok:
        return 'OK';
      case TankHealth.low:
        return 'LOW';
      case TankHealth.fault:
        return 'FAULT';
      case TankHealth.uncalibrated:
        return 'UNCALIBRATED';
    }
  }
}

/// Soil moisture status: "DRY", "OK", "WET", "FAULT"
enum SoilStatus {
  dry,
  ok,
  wet,
  fault;

  String get label {
    switch (this) {
      case SoilStatus.dry:
        return 'DRY';
      case SoilStatus.ok:
        return 'OK';
      case SoilStatus.wet:
        return 'WET';
      case SoilStatus.fault:
        return 'FAULT';
    }
  }

  static SoilStatus fromString(String? str) {
    final s = str?.toUpperCase().trim();
    if (s == 'DRY') return SoilStatus.dry;
    if (s == 'WET') return SoilStatus.wet;
    if (s == 'FAULT' || s == 'UNKNOWN') return SoilStatus.fault;
    return SoilStatus.ok;
  }
}

/// App connection states per contract 2.8
enum ConnectionStatus {
  disconnected,
  connecting,
  connected,
  stale;

  String get displayName {
    switch (this) {
      case ConnectionStatus.disconnected:
        return 'Disconnected';
      case ConnectionStatus.connecting:
        return 'Connecting';
      case ConnectionStatus.connected:
        return 'Connected';
      case ConnectionStatus.stale:
        return 'Stale';
    }
  }
}

/// Legacy System Operating Mode
enum OperatingMode {
  off,
  daily,
  garden;

  String get displayName {
    switch (this) {
      case OperatingMode.off:
        return 'Off';
      case OperatingMode.daily:
        return 'Daily';
      case OperatingMode.garden:
        return 'Garden';
    }
  }
}

/// Legacy Master Control Mode
enum ControlMode {
  auto,
  manual;

  String get displayName {
    switch (this) {
      case ControlMode.auto:
        return 'Auto';
      case ControlMode.manual:
        return 'Manual';
    }
  }
}
