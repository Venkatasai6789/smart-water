import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/device_state.dart';
import '../../providers/device_provider.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/home/home_state.dart';
import '../../widgets/skeleton_shimmer.dart';

class UsageDetailScreen extends StatelessWidget {
  const UsageDetailScreen({super.key});

  String _formatDurationDetailed(int seconds) {
    if (seconds <= 0) return '0s';
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    final s = seconds % 60;
    if (h > 0) return '${h}h ${m}m ${s}s';
    if (m > 0) return '${m}m ${s}s';
    return '${s}s';
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DeviceProvider>();
    ConnectionStatus? connStatus;
    try {
      final dyn = (provider as dynamic).connectionStatus;
      if (dyn is ConnectionStatus) connStatus = dyn;
    } catch (_) {}

    final homeState = HomeState.from(
      rawState: provider.state,
      isLoaded: provider.isLoaded,
      connectionStatus: connStatus,
    );

    final totalSeconds =
        homeState.useGround + homeState.useRain + homeState.useRecycle;

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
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
        title: Text('Today\'s Usage', style: AppText.title),
        centerTitle: true,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppTokens.screenPadding),
          child: !homeState.isLoaded
              ? const SkeletonListRows()
              : Opacity(
                  opacity: homeState.isOfflineOrStale ? 0.6 : 1.0,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (!homeState.timeSynced) ...[
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF4EC),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: AppColors.warning.withValues(alpha: 0.4),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.schedule_rounded,
                                color: AppColors.warning,
                                size: 18,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Since boot (time not synced)',
                                  style: AppText.labelBold.copyWith(
                                    color: AppColors.ink,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppTokens.space16),
                      ],
                      if (homeState.isOfflineOrStale) ...[
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppTokens.space12),
                          child: Text(
                            'Last updated ${homeState.formatLastUpdated()}',
                            style: AppText.labelBold.copyWith(
                              color: AppColors.inkSoft,
                            ),
                          ),
                        ),
                      ],
                      Container(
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
                            Text(
                              homeState.timeSynced
                                  ? 'Total pump runtime today'
                                  : 'Total runtime since boot',
                              style: AppText.bodySoft.copyWith(fontSize: 13),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              HomeState.formatUsage(totalSeconds),
                              style: AppText.bigNumber.copyWith(fontSize: 38),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Exact total: ${_formatDurationDetailed(totalSeconds)}',
                              style: AppText.label.copyWith(
                                color: AppColors.inkSoft,
                              ),
                            ),
                            if (homeState.ds != 0 || homeState.gp) ...[
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  if (homeState.ds != 0)
                                    _activeRunChip(
                                      label:
                                          '${homeState.ds == 1 ? 'Ground' : 'Rain'} active: ${_formatDurationDetailed(homeState.dRun)}',
                                      color: homeState.ds == 1
                                          ? AppColors.ground
                                          : AppColors.rain,
                                    ),
                                  if (homeState.gp)
                                    _activeRunChip(
                                      label:
                                          'Recycle active: ${_formatDurationDetailed(homeState.gRun)}',
                                      color: AppColors.recycle,
                                    ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: AppTokens.space24),
                      Text('Per-Tank Runtime', style: AppText.title),
                      const SizedBox(height: AppTokens.space12),
                      _usageRow(
                        name: 'Ground Tank Pump',
                        role: 'Daily primary supply',
                        icon: Icons.water,
                        color: AppColors.ground,
                        seconds: homeState.useGround,
                        totalSeconds: totalSeconds,
                        isActive: homeState.ds == 1,
                      ),
                      _usageRow(
                        name: 'Rain Tank Pump',
                        role: 'Daily backup supply',
                        icon: Icons.cloud_outlined,
                        color: AppColors.rain,
                        seconds: homeState.useRain,
                        totalSeconds: totalSeconds,
                        isActive: homeState.ds == 2,
                      ),
                      _usageRow(
                        name: 'Recycle Tank Pump',
                        role: 'Garden only',
                        icon: Icons.eco_outlined,
                        color: AppColors.recycle,
                        seconds: homeState.useRecycle,
                        totalSeconds: totalSeconds,
                        isActive: homeState.gp,
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  Widget _activeRunChip({required String label, required Color color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: AppTokens.pillBorderRadius,
      ),
      child: Text(
        label,
        style: AppText.labelBold.copyWith(color: color, fontSize: 11),
      ),
    );
  }

  Widget _usageRow({
    required String name,
    required String role,
    required IconData icon,
    required Color color,
    required int seconds,
    required int totalSeconds,
    required bool isActive,
  }) {
    final ratio = totalSeconds > 0 ? (seconds / totalSeconds).clamp(0.0, 1.0) : 0.0;

    return Container(
      margin: const EdgeInsets.only(bottom: 12.0),
      padding: const EdgeInsets.all(AppTokens.space16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppTokens.rowBorderRadius,
        boxShadow: AppTokens.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 18, color: color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            name,
                            style: AppText.labelBold.copyWith(fontSize: 14),
                          ),
                        ),
                        if (isActive) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.live,
                              borderRadius: AppTokens.pillBorderRadius,
                            ),
                            child: Text(
                              'RUNNING',
                              style: AppText.labelBold.copyWith(
                                fontSize: 10,
                                color: AppColors.ink,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(role, style: AppText.bodySoft.copyWith(fontSize: 12)),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    HomeState.formatUsage(seconds),
                    style: AppText.labelBold.copyWith(fontSize: 14),
                  ),
                  Text(
                    _formatDurationDetailed(seconds),
                    style: AppText.label.copyWith(
                      fontSize: 11,
                      color: AppColors.inkSoft,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 6,
              backgroundColor: AppColors.surfaceMuted,
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
        ],
      ),
    );
  }
}
