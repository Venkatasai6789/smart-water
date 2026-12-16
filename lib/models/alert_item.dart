enum AlertSeverity {
  info,
  warning,
  danger,
}

class AlertItem {
  final String id;
  final String message;
  final AlertSeverity severity;
  final DateTime timestamp;

  const AlertItem({
    required this.id,
    required this.message,
    required this.severity,
    required this.timestamp,
  });

  String get relativeTime {
    final diff = DateTime.now().difference(timestamp);
    if (diff.inSeconds < 45) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  static AlertSeverity resolveSeverity(String msg) {
    final lower = msg.toLowerCase();
    if (lower.contains('stop') ||
        lower.contains('fault') ||
        lower.contains('offline') ||
        lower.contains('danger') ||
        lower.contains('failed')) {
      return AlertSeverity.danger;
    }
    if (lower.contains('low') ||
        lower.contains('dry') ||
        lower.contains('timeout') ||
        lower.contains('cutoff') ||
        lower.contains('locked') ||
        lower.contains('warning')) {
      return AlertSeverity.warning;
    }
    return AlertSeverity.info;
  }
}
