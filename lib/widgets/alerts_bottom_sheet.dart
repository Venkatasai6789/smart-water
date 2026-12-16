import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../models/alert_item.dart';
import '../providers/device_provider.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import '../theme/app_tokens.dart';

class AlertsBottomSheet extends StatelessWidget {
  const AlertsBottomSheet({super.key});

  static Future<void> show(BuildContext context) {
    HapticFeedback.selectionClick();
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const AlertsBottomSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DeviceProvider>();
    final alerts = provider.alertsHistory;

    return DraggableScrollableSheet(
      initialChildSize: 0.55,
      minChildSize: 0.35,
      maxChildSize: 0.88,
      builder: (context, scrollController) {
        return Container(
          decoration: const BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28.0)),
            boxShadow: AppTokens.softShadow,
          ),
          child: Column(
            children: [
              // 1. Drag Handle
              const SizedBox(height: 12),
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
              const SizedBox(height: 12),

              // 2. Header: Title, Count Badge & "Clear" Action
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppTokens.screenPadding),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Text('Recent Alerts', style: AppText.title),
                        if (alerts.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceMuted,
                              borderRadius: AppTokens.pillBorderRadius,
                            ),
                            child: Text(
                              '${alerts.length}',
                              style: AppText.labelBold.copyWith(
                                fontSize: 11,
                                color: AppColors.primary,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (alerts.isNotEmpty)
                      TextButton(
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          provider.clearAlerts();
                        },
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.inkSoft,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        ),
                        child: Text(
                          'Clear',
                          style: AppText.labelBold.copyWith(
                            color: AppColors.inkSoft,
                            fontSize: 13,
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              const Divider(height: 20, color: AppColors.hairline),

              // 3. Alerts List or Empty State
              Expanded(
                child: alerts.isEmpty
                    ? _buildEmptyState()
                    : ListView.separated(
                        controller: scrollController,
                        padding: const EdgeInsets.fromLTRB(
                          AppTokens.screenPadding,
                          4.0,
                          AppTokens.screenPadding,
                          32.0,
                        ),
                        itemCount: alerts.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          return _buildAlertTile(alerts[index]);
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
              decoration: BoxDecoration(
                color: AppColors.skyWashTop,
                shape: BoxShape.circle,
              ),
              child: const Center(
                child: Icon(
                  Icons.water_drop_rounded,
                  size: 36,
                  color: AppColors.primary,
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text('All clear', style: AppText.title),
            const SizedBox(height: 6),
            Text(
              'All tanks, sensors and pumps are operating within normal safety parameters.',
              style: AppText.bodySoft.copyWith(fontSize: 13),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAlertTile(AlertItem alert) {
    Color bg;
    Color iconColor;
    IconData icon;

    switch (alert.severity) {
      case AlertSeverity.danger:
        bg = AppColors.danger.withValues(alpha: 0.12);
        iconColor = AppColors.danger;
        icon = Icons.error_outline_rounded;
        break;
      case AlertSeverity.warning:
        bg = AppColors.warning.withValues(alpha: 0.12);
        iconColor = AppColors.warning;
        icon = Icons.warning_amber_rounded;
        break;
      case AlertSeverity.info:
        bg = AppColors.surfaceMuted;
        iconColor = AppColors.primary;
        icon = Icons.info_outline_rounded;
        break;
    }

    return Container(
      padding: const EdgeInsets.all(14.0),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: AppTokens.rowBorderRadius,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: bg,
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Icon(icon, color: iconColor, size: 20),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  alert.message,
                  style: AppText.labelBold.copyWith(fontSize: 13),
                ),
                const SizedBox(height: 4),
                Text(
                  alert.relativeTime,
                  style: AppText.bodySoft.copyWith(fontSize: 11),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
