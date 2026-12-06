import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/animations/anim_kit.dart';
import '../../core/localization/app_strings.dart';
import '../../core/localization/locale_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../features/shared/widgets/soldy_avatar_animated.dart';
import '../../features/shared/widgets/soldy_coach_banner.dart';
import '../providers/inspection_providers.dart';
import '../widgets/status_chip.dart';
import 'history_screen.dart';
import 'inspection_detail_screen.dart';
import 'workstation_setup_screen.dart';

/// DashboardScreen: Beranda Utama SolderLab (Warm Eggshell & Modern Card Layout)
class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(localeProvider);
    final isId = locale == 'id';
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final statsAsync = ref.watch(statisticsProvider);
    final historyAsync = ref.watch(recentInspectionsProvider);
    final yieldTrendAsync = ref.watch(yieldTrendProvider);

    return Scaffold(
      backgroundColor: AppTheme.warmEggshell,
      body: RefreshIndicator(
        color: AppTheme.slateBlue,
        backgroundColor: Colors.white,
        onRefresh: () async {
          ref.invalidate(statisticsProvider);
          ref.invalidate(recentInspectionsProvider);
          ref.invalidate(inspectionsListProvider);
          ref.invalidate(yieldTrendProvider);
          await Future.wait([
            ref.read(statisticsProvider.future),
            ref.read(recentInspectionsProvider.future),
            ref.read(yieldTrendProvider.future),
          ]);
        },
        child: ListView(
          padding: EdgeInsets.only(left: 20, right: 20, top: 8, bottom: 120 + bottomInset),
          children: [
            // 1. Real QC Activity Coach Summary
            Builder(
              builder: (context) {
                final stats = statsAsync.value;
                final list = historyAsync.value ?? const [];
                final activeDays = list
                    .map((i) => i.inspectedAt.length >= 10 ? i.inspectedAt.substring(0, 10) : '')
                    .where((d) => d.isNotEmpty)
                    .toSet()
                    .length;
                final hasData = stats != null && stats.totalInspections > 0;
                final mood = !hasData
                    ? SoldyMood.idle
                    : (stats.overallYieldRate >= 85.0
                        ? SoldyMood.happy
                        : (stats.overallYieldRate >= 60.0 ? SoldyMood.warning : SoldyMood.alert));
                final coachMessages = hasData
                    ? (isId
                        ? <String>[
                            'Aktivitas QC: $activeDays Hari Tercatat • ${stats.totalInspections} sesi selesai dengan tingkat rapi ${stats.overallYieldRate.toStringAsFixed(1)}%.',
                            'Soldy-Net-V7 aktif menyaring kaki komponen panjang yang belum dipotong agar hasil cek fokus pada sambungan timah.',
                            'Tip Soldy: Gunakan cahaya meja netral tanpa silau tajam dan pegang kamera tegak 90° di atas papan PCB.',
                          ]
                        : <String>[
                            'QC Activity: $activeDays Day(s) Logged • ${stats.totalInspections} board run(s) completed with ${stats.overallYieldRate.toStringAsFixed(1)}% optimal rate.',
                            'Soldy-Net-V7 filters out uncut component leads automatically so inspections focus strictly on solder joints.',
                            'Soldy Tip: Use diffused neutral lighting and hold the lens perpendicular (90°) above the PCB.',
                          ])
                    : (isId
                        ? const <String>[
                            'Hai! Aku Soldy AI. Ketuk tombol di bawah untuk mulai inspeksi titik solder di papan PCB apa pun (THT, IC, Header, SMD).',
                            'Soldy-Net-V7 otomatis menolak kawat kaki komponen sebelum dipotong, papan kosong, dan permukaan meja kerja.',
                            'Tip Praktik: Panaskan pad & kaki komponen bersamaan 2–3 detik agar timah membentuk meniskus cekung mengilap.',
                          ]
                        : const <String>[
                            'Hi! I am Soldy AI. Tap below to inspect solder joints on any PCB (Through-Hole, IC sockets, headers, or SMD).',
                            'Soldy-Net-V7 automatically rejects uncut component leads, bare un-soldered boards, and workbench textures.',
                            'Practice Tip: Heat pad and lead together for 2–3s so solder flows into a smooth, bright concave fillet.',
                          ]);

                return FadeSlideIn(
                  index: 0,
                  child: SoldyCoachBanner(
                    mood: mood,
                    badge: hasData ? ref.tr('soldySummaryBadge') : ref.tr('soldyReadyBadge'),
                    locale: locale,
                    messages: coachMessages,
                    actionLabel: hasData ? ref.tr('scanNewBoard') : null,
                    onActionTap: hasData
                        ? () {
                            Navigator.push(
                              context,
                              SolderPageRoute(builder: (_) => const WorkstationSetupScreen()),
                            );
                          }
                        : null,
                  ),
                );
              },
            ),
            const SizedBox(height: 12),

            // 2. 2 KPI Boxes (Side by Side)
            statsAsync.when(
              data: (stats) {
                final totalBoards = stats.totalInspections;
                final totalJoints = stats.totalJointsInspected;
                final yieldRate = stats.totalInspections > 0 ? stats.overallYieldRate : 100.0;
                final totalFail = stats.totalFailJoints;
                final totalUncertain = stats.totalUncertainJoints;

                String topDefectLabel = ref.tr('noDefectsLogged');
                if (totalFail > 0) {
                  String? topCode;
                  int topCount = 0;
                  stats.defectBreakdown.forEach((k, v) {
                    if (v > topCount) {
                      topCount = v;
                      topCode = k;
                    }
                  });
                  if (topCode != null) {
                    final defectLabel = AppStrings.defectName(topCode!, locale);
                    topDefectLabel = isId
                        ? '$totalFail Titik Rework (Terbanyak: $defectLabel)'
                        : '$totalFail Rework Joint(s) (Top: $defectLabel)';
                  } else {
                    topDefectLabel = isId
                        ? '$totalFail Titik Perlu Rework'
                        : '$totalFail Joint(s) Need Rework';
                  }
                } else if (totalUncertain > 0) {
                  topDefectLabel = isId
                      ? '$totalUncertain Titik Perlu Tinjauan Manual'
                      : '$totalUncertain Joint(s) Need Manual Review';
                } else if (totalJoints > 0) {
                  topDefectLabel = isId
                      ? 'Semua $totalJoints titik lulus kriteria visual'
                      : 'All $totalJoints joints pass visual standards';
                }

                return Column(
                  children: [
                    FadeSlideIn(
                      index: 1,
                      child: Row(
                        children: [
                          Expanded(
                            child: _buildKpiBox(
                              title: ref.tr('boardsInspected'),
                              numericValue: totalBoards.toDouble(),
                              suffix: isId
                                  ? ' Papan'
                                  : (totalBoards == 1 ? ' Board' : ' Boards'),
                              subtitle: ref.tr('accumulatedBoards'),
                              icon: Icons.memory_rounded,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _buildKpiBox(
                              title: ref.tr('solderJoints'),
                              numericValue: totalJoints.toDouble(),
                              suffix: isId
                                  ? ' Kaki'
                                  : (totalJoints == 1 ? ' Joint' : ' Joints'),
                              subtitle: ref.tr('padsEvaluated'),
                              icon: Icons.grain_rounded,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // 3. Yield Summary Card
                    FadeSlideIn(
                      index: 2,
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: AppTheme.cardDecoration(),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: AppTheme.softSky,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(Icons.verified_outlined, color: AppTheme.slateBlue, size: 22),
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
                                          ref.tr('yieldRateLabel'),
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: AppTheme.textSecondary,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      CountUpText(
                                        value: yieldRate,
                                        decimals: 1,
                                        suffix: '%',
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
                                          color: AppTheme.slateBlueDark,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    topDefectLabel,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: AppTheme.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (totalBoards > 0) ...[
                      const SizedBox(height: 12),
                      FadeSlideIn(
                        index: 3,
                        child: yieldTrendAsync.when(
                          data: (trend) => Container(
                            padding: const EdgeInsets.all(14),
                            decoration: AppTheme.cardDecoration(),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        ref.tr('dailyQualityTrend'),
                                        style: const TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w800,
                                          color: AppTheme.textMuted,
                                          letterSpacing: 0.7,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: AppTheme.softSky,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        trend.length >= 2
                                            ? '${trend.length}${ref.tr('daysSuffix')}'
                                            : ref.tr('dayOne'),
                                        style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          color: AppTheme.slateBlueDark,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                AnimatedSparkline(
                                  values: trend,
                                  color: AppTheme.slateBlue,
                                  height: 48,
                                  locale: locale,
                                ),
                              ],
                            ),
                          ),
                          loading: () => const SizedBox.shrink(),
                          error: (_, _) => const SizedBox.shrink(),
                        ),
                      ),
                    ],
                  ],
                );
              },
              loading: () => const Center(child: CircularProgressIndicator(color: AppTheme.slateBlue)),
              error: (_, _) => const SizedBox(),
            ),
            const SizedBox(height: 14),

            // 4. Quick Action Button
            FadeSlideIn(
              index: 4,
              child: PressableScale(
                onTap: () {
                  Navigator.push(
                    context,
                    SolderPageRoute(builder: (_) => const WorkstationSetupScreen()),
                  );
                },
                child: Container(
                  width: double.infinity,
                  height: 48,
                  decoration: BoxDecoration(
                    color: AppTheme.slateBlue,
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [
                      BoxShadow(
                        color: AppTheme.slateBlue.withValues(alpha: 0.25),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.camera_alt_rounded, size: 18, color: Colors.white),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          ref.tr('startNewInspection'),
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),

            // 5. Recent Inspections
            FadeSlideIn(
              index: 5,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      ref.tr('recentInspections'),
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.slateBlue,
                        letterSpacing: 0.6,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  PressableScale(
                    onTap: () {
                      Navigator.push(
                        context,
                        SolderPageRoute(builder: (_) => const HistoryScreen(isStandalone: true)),
                      );
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                      child: Text(
                        ref.tr('viewAllArrow'),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.slateBlue,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),

            // Recent History List
            historyAsync.when(
              data: (inspections) {
                if (inspections.isEmpty) {
                  return Container(
                    padding: const EdgeInsets.all(16),
                    decoration: AppTheme.cardDecoration(),
                    child: Center(
                      child: Text(
                        ref.tr('noHistoryYet'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 12, color: AppTheme.textMuted, height: 1.4),
                      ),
                    ),
                  );
                }

                final displayList = inspections.take(4).toList();
                return ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: displayList.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final item = displayList[index];
                    final jointsSummary = isId
                        ? '${item.boardNameFor(locale)} • ${item.totalJoints} Titik (${item.passCount} Optimal, ${item.failCount} Perlu Rework)'
                        : '${item.boardNameFor(locale)} • ${item.totalJoints} Joints (${item.passCount} Pass, ${item.failCount} Rework)';
                    return FadeSlideIn(
                      index: 5 + index,
                      child: PressableScale(
                        onTap: () {
                          if (item.id != null) {
                            Navigator.push(
                              context,
                              SolderPageRoute(
                                builder: (_) => InspectionDetailScreen(inspectionId: item.id!),
                              ),
                            );
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: AppTheme.cardDecoration(),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            '#${item.inspectionCode}',
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w800,
                                              color: AppTheme.slateBlueDark,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        StatusChip(
                                          status: item.overallStatus,
                                          useIndonesian: isId,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      jointsSummary,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: AppTheme.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: AppTheme.softSkyBorder),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
              loading: () => const SizedBox(height: 80, child: Center(child: CircularProgressIndicator())),
              error: (_, _) => const SizedBox(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildKpiBox({
    required String title,
    required double numericValue,
    required String suffix,
    required String subtitle,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: AppTheme.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.textMuted,
                    letterSpacing: 0.6,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 4),
              Icon(icon, size: 16, color: AppTheme.slateBlue),
            ],
          ),
          const SizedBox(height: 6),
          CountUpText(
            value: numericValue,
            suffix: suffix,
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w900,
              color: AppTheme.slateBlueDark,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: const TextStyle(
              fontSize: 10.5,
              color: AppTheme.textSecondary,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
