import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/enums.dart';
import '../services/background_service.dart';
import '../services/notification_service.dart';
import '../state/event_store.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import '../theme/app_tokens.dart';
import 'notification_diagnostics_screen.dart';
import 'tank_detail_screen.dart';

class NotificationsScreen extends StatefulWidget {
  final EventStore? eventStore;
  final NotificationService? notificationService;
  final Widget Function(TankId tankId)? tankDetailBuilder;

  const NotificationsScreen({
    super.key,
    this.eventStore,
    this.notificationService,
    this.tankDetailBuilder,
  });

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  EventStore _resolveStore(BuildContext context) {
    if (widget.eventStore != null) return widget.eventStore!;
    try {
      return Provider.of<EventStore>(context, listen: false);
    } catch (_) {
      return EventStore.instance;
    }
  }

  NotificationService _resolveNotificationService(BuildContext context) {
    if (widget.notificationService != null) return widget.notificationService!;
    try {
      return Provider.of<NotificationService>(context, listen: false);
    } catch (_) {
      return NotificationService.instance;
    }
  }

  void _openPreferencesSheet(
    BuildContext context,
    NotificationService notificationService,
  ) {
    HapticFeedback.selectionClick();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return _AlertPreferencesSheet(notificationService: notificationService);
      },
    );
  }

  void _onTapEvent(
    BuildContext context,
    EventStore store,
    DeviceEvent event,
  ) {
    HapticFeedback.selectionClick();
    store.markAsRead(event.dedupeKey);

    final TankId? targetTank = event.tankId;
    if (targetTank != null) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              widget.tankDetailBuilder?.call(targetTank) ??
              TankDetailScreen(tankId: targetTank),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = _resolveStore(context);
    final notificationService = _resolveNotificationService(context);

    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final events = store.events;
        final unreadCount = store.unreadCount;

        return Scaffold(
          backgroundColor: AppColors.canvas,
          appBar: AppBar(
            backgroundColor: AppColors.canvas,
            elevation: 0,
            scrolledUnderElevation: 0,
            leading: Padding(
              padding: const EdgeInsets.only(left: 16.0),
              child: Center(
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: const BoxDecoration(
                    color: AppColors.surface,
                    shape: BoxShape.circle,
                    boxShadow: AppTokens.softShadow,
                  ),
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    icon: const Icon(
                      Icons.arrow_back_ios_new_rounded,
                      size: 16,
                      color: AppColors.ink,
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
              ),
            ),
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    'Notifications',
                    style: AppText.title,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (unreadCount > 0) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primaryTint,
                      borderRadius: AppTokens.pillBorderRadius,
                    ),
                    child: Text(
                      '$unreadCount',
                      style: AppText.labelBold.copyWith(
                        fontSize: 11,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            actions: [
              IconButton(
                icon: const Icon(
                  Icons.health_and_safety_outlined,
                  color: AppColors.ink,
                  size: 20,
                ),
                tooltip: 'Notification Diagnostics',
                onPressed: () {
                  HapticFeedback.selectionClick();
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => NotificationDiagnosticsScreen(
                        notificationService: notificationService,
                      ),
                    ),
                  );
                },
              ),
              IconButton(
                icon: const Icon(
                  Icons.tune_rounded,
                  color: AppColors.ink,
                  size: 20,
                ),
                tooltip: 'Alert settings',
                onPressed: () =>
                    _openPreferencesSheet(context, notificationService),
              ),
              const SizedBox(width: 8),
            ],
          ),
          body: Column(
            children: [
              // Wi-Fi delivery notice (Task 7)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppTokens.screenPadding,
                  8.0,
                  AppTokens.screenPadding,
                  8.0,
                ),
                child: Container(
                  padding: const EdgeInsets.all(14.0),
                  decoration: BoxDecoration(
                    color: AppColors.primaryTint,
                    borderRadius: AppTokens.rowBorderRadius,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.wifi_tethering_rounded,
                        size: 18,
                        color: AppColors.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          NotificationService.settingsNotice,
                          style: AppText.bodySoft.copyWith(
                            fontSize: 12,
                            color: AppColors.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Subheader row: unread summary & "Mark all read" action
              if (events.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppTokens.screenPadding,
                    0.0,
                    AppTokens.screenPadding,
                    8.0,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          unreadCount > 0
                              ? '$unreadCount unread ${unreadCount == 1 ? 'alert' : 'alerts'}'
                              : 'All caught up',
                          style: AppText.label.copyWith(
                            fontSize: 12,
                            color: AppColors.inkSoft,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      TextButton(
                        onPressed: unreadCount > 0
                            ? () {
                                HapticFeedback.selectionClick();
                                store.markAllRead();
                              }
                            : null,
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          minimumSize: const Size(0, 36),
                        ),
                        child: Text(
                          'Mark all read',
                          style: AppText.labelBold.copyWith(
                            color: unreadCount > 0
                                ? AppColors.primary
                                : AppColors.inkFaint,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              // Events list or empty state
              Expanded(
                child: events.isEmpty
                    ? _buildEmptyState()
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(
                          AppTokens.screenPadding,
                          4.0,
                          AppTokens.screenPadding,
                          32.0,
                        ),
                        itemCount: events.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final event = events[index];
                          return _EventListTile(
                            event: event,
                            onTap: () => _onTapEvent(context, store, event),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: const BoxDecoration(
                color: AppColors.skyWashTop,
                shape: BoxShape.circle,
              ),
              child: const Center(
                child: Icon(
                  Icons.notifications_none_rounded,
                  size: 34,
                  color: AppColors.primary,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text('No alerts yet', style: AppText.title),
            const SizedBox(height: 6),
            Text(
              'Tank overflow, low level, sensor fault, and system alerts appear here.',
              style: AppText.bodySoft.copyWith(fontSize: 13),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _EventListTile extends StatelessWidget {
  final DeviceEvent event;
  final VoidCallback onTap;

  const _EventListTile({
    required this.event,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final style = _resolveEventVisuals(event);
    final timeStr = DateFormat('HH:mm').format(event.timestamp);

    return Material(
      color: event.isRead ? AppColors.surface : AppColors.surface,
      borderRadius: AppTokens.rowBorderRadius,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppTokens.rowBorderRadius,
        child: Container(
          padding: const EdgeInsets.all(14.0),
          decoration: BoxDecoration(
            borderRadius: AppTokens.rowBorderRadius,
            border: Border.all(
              color: event.isRead
                  ? AppColors.hairline
                  : AppColors.primary.withValues(alpha: 0.35),
              width: event.isRead ? 1.0 : 1.5,
            ),
            boxShadow: AppTokens.softShadow,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Event Icon
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: style.color.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(style.icon, color: style.color, size: 20),
              ),
              const SizedBox(width: 12),

              // Title, body, tank chip, time
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            event.title,
                            style: AppText.labelBold.copyWith(fontSize: 14),
                          ),
                        ),
                        if (!event.isRead) ...[
                          const SizedBox(width: 8),
                          Container(
                            width: 8,
                            height: 8,
                            margin: const EdgeInsets.only(top: 5),
                            decoration: const BoxDecoration(
                              color: AppColors.primary,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      event.body,
                      style: AppText.bodySoft.copyWith(fontSize: 12),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (event.tankName.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: style.tankColor.withValues(alpha: 0.12),
                              borderRadius: AppTokens.pillBorderRadius,
                            ),
                            child: Text(
                              event.tankName,
                              style: AppText.labelBold.copyWith(
                                fontSize: 11,
                                color: style.tankColor,
                              ),
                            ),
                          ),
                        Text(
                          '${event.relativeTime} • $timeStr',
                          style: AppText.label.copyWith(
                            fontSize: 11,
                            color: AppColors.inkFaint,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              if (event.tankId != null) ...[
                const SizedBox(width: 4),
                const Padding(
                  padding: EdgeInsets.only(top: 10),
                  child: Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: AppColors.inkSoft,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  _EventVisualStyle _resolveEventVisuals(DeviceEvent event) {
    final Color tankColor = event.tank == 0
        ? AppColors.ground
        : event.tank == 1
            ? AppColors.rain
            : event.tank == 2
                ? AppColors.recycle
                : AppColors.inkSoft;

    switch (event.code) {
      case 'TANK_FULL':
        return _EventVisualStyle(
          icon: Icons.water_damage_rounded,
          color: AppColors.warning,
          tankColor: tankColor,
        );
      case 'TANK_LOW':
        return _EventVisualStyle(
          icon: Icons.water_drop_outlined,
          color: AppColors.warning,
          tankColor: tankColor,
        );
      case 'SENSOR_FAULT':
        return _EventVisualStyle(
          icon: Icons.sensors_off_rounded,
          color: AppColors.danger,
          tankColor: tankColor,
        );
      case 'GARDEN_TIMEOUT':
        return _EventVisualStyle(
          icon: Icons.timer_off_outlined,
          color: AppColors.warning,
          tankColor: AppColors.recycle,
        );
      case 'ESTOP':
        return _EventVisualStyle(
          icon: Icons.emergency_rounded,
          color: AppColors.danger,
          tankColor: tankColor,
        );
      case 'LINK_LOST_MANUAL':
        return _EventVisualStyle(
          icon: Icons.link_off_rounded,
          color: AppColors.inkSoft,
          tankColor: tankColor,
        );
      default:
        return _EventVisualStyle(
          icon: Icons.notifications_outlined,
          color: AppColors.primary,
          tankColor: tankColor,
        );
    }
  }
}

class _EventVisualStyle {
  final IconData icon;
  final Color color;
  final Color tankColor;

  const _EventVisualStyle({
    required this.icon,
    required this.color,
    required this.tankColor,
  });
}

class _AlertPreferencesSheet extends StatelessWidget {
  final NotificationService notificationService;

  const _AlertPreferencesSheet({
    required this.notificationService,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: notificationService,
      builder: (context, _) {
        return Container(
          decoration: const BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28.0)),
          ),
          padding: const EdgeInsets.fromLTRB(
            AppTokens.screenPadding,
            14.0,
            AppTokens.screenPadding,
            24.0,
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.hairline,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text('Alert Settings', style: AppText.title),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceMuted,
                      borderRadius: AppTokens.rowBorderRadius,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          NotificationService.settingsNotice,
                          style: AppText.bodySoft.copyWith(
                            fontSize: 12,
                            color: AppColors.ink,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          BackgroundService.iosBackgroundNote,
                          style: AppText.bodySoft.copyWith(fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  ...NotificationService.alertTypeOptions.map((option) {
                    final enabled =
                        notificationService.isNotificationEnabled(option.code);
                    return SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        option.title,
                        style: AppText.labelBold.copyWith(fontSize: 14),
                      ),
                      subtitle: Text(
                        option.subtitle,
                        style: AppText.bodySoft.copyWith(fontSize: 12),
                      ),
                      value: enabled,
                      activeTrackColor: AppColors.primary,
                      onChanged: option.canDisable
                          ? (val) {
                              HapticFeedback.selectionClick();
                              notificationService.setNotificationEnabled(
                                option.code,
                                val,
                              );
                            }
                          : null,
                    );
                  }),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => NotificationDiagnosticsScreen(
                            notificationService: notificationService,
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.health_and_safety_outlined, size: 18),
                    label: const Text('Open Notification Diagnostics'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.ink,
                      minimumSize: const Size(double.infinity, 48),
                      shape: RoundedRectangleBorder(
                        borderRadius: AppTokens.pillBorderRadius,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
