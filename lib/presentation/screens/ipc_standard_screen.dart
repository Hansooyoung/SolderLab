import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/animations/anim_kit.dart';
import '../../core/localization/locale_provider.dart';
import '../../core/theme/app_theme.dart';

/// IpcStandardScreen: Kamus Standar Solder (Visual Quality Reference & IPC-A-610 Guide)
class IpcStandardScreen extends ConsumerWidget {
  final bool isStandalone;
  const IpcStandardScreen({super.key, this.isStandalone = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(localeProvider);
    final isId = locale == 'id';
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: AppTheme.warmEggshell,
      appBar: isStandalone
          ? AppBar(
              backgroundColor: AppTheme.warmEggshell,
              elevation: 0,
              leading: IconButton(
                icon: const Icon(Icons.arrow_back_rounded, color: AppTheme.slateBlue),
                onPressed: () => Navigator.pop(context),
              ),
              title: Text(
                ref.tr('ipcTitle'),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.slateBlueDark,
                ),
              ),
            )
          : null,
      body: ListView(
        padding: EdgeInsets.only(left: 20, right: 20, top: 8, bottom: (isStandalone ? 24 : 120) + bottomInset),
        children: [
          if (!isStandalone) ...[
            // Header Judul
            FadeSlideIn(
              index: 0,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ref.tr('ipcTitle'),
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                      color: AppTheme.slateBlueDark,
                      letterSpacing: -0.4,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    ref.tr('ipcSubtitle'),
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],

          // 1. Card 0: Acuan Mutu Sempurna (Soft Sky Highlight)
          FadeSlideIn(
            index: 1,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: AppTheme.cardDecoration(
                backgroundColor: AppTheme.softSky,
                borderColor: AppTheme.softSkyBorder,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.star_rounded, color: AppTheme.slateBlue, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          ref.tr('ipcPassBadge'),
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.slateBlueDark,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          ref.tr('ipcPassDesc'),
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppTheme.textPrimary,
                            height: 1.35,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          ref.tr('ipcPassFooter'),
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.slateBlue,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          FadeSlideIn(
            index: 2,
            child: Text(
              ref.tr('ipcClassSection'),
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                color: AppTheme.textMuted,
                letterSpacing: 0.8,
              ),
            ),
          ),
          const SizedBox(height: 10),

          // 2. D1 Solder Bridge
          FadeSlideIn(
            index: 2,
            child: _buildDefectCard(
              badge: isId ? '[CACAT D1]' : '[DEFECT D1]',
              title: isId ? 'Jembatan Solder (Solder Bridge)' : 'Solder Bridge (D1)',
              description: isId
                  ? 'Hubungan timah tak sengaja antar dua pad atau jalur konduktor yang memicu korsleting listrik.'
                  : 'Unintended tin bridge connecting two adjacent copper pads or leads, causing an electrical short.',
              reworkSolution: isId
                  ? 'Solusi: Serap jembatan timah menggunakan copper wick atau penyedot timah ber-flux.'
                  : 'Fix: Apply flux and draw away the bridge with braided copper desoldering wick.',
              icon: Icons.alt_route_rounded,
            ),
          ),
          const SizedBox(height: 10),

          // 3. D2 Cold Joint
          FadeSlideIn(
            index: 3,
            child: _buildDefectCard(
              badge: isId ? '[CACAT D2]' : '[DEFECT D2]',
              title: isId ? 'Solder Dingin (Cold Joint)' : 'Cold / Disturbed Joint (D2)',
              description: isId
                  ? 'Permukaan timah kusam, kasar, atau retak akibat suhu solder kurang atau PCB bergoyang sebelum timah beku.'
                  : 'Dull, grainy, or fractured solder fillet caused by insufficient iron heat or lead movement while cooling.',
              reworkSolution: isId
                  ? 'Solusi: Oleskan sedikit pasta flux lalu panaskan ulang pad selama 2-3 detik hingga timah mengalir licin.'
                  : 'Fix: Apply rosin flux and reflow pad + component lead for 2–3s until solder shines smoothly.',
              icon: Icons.ac_unit_rounded,
            ),
          ),
          const SizedBox(height: 10),

          // 4. D3 Insufficient Solder
          FadeSlideIn(
            index: 4,
            child: _buildDefectCard(
              badge: isId ? '[CACAT D3]' : '[DEFECT D3]',
              title: isId ? 'Kurang Timah (Insufficient Solder)' : 'Insufficient Solder (D3)',
              description: isId
                  ? 'Volume timah terlalu sedikit sehingga pad tembaga belum tertutup 360° atau kekuatan mekanik sambungan rapuh.'
                  : 'Starved solder volume leaving copper pad exposed (< 360° wetting) or weak barrel fill.',
              reworkSolution: isId
                  ? 'Solusi: Panaskan pad dan tambahkan kawat timah 0.8mm berinti flux selama 1 detik.'
                  : 'Fix: Heat pad and feed 0.8mm rosin-core solder wire for 1s until a complete concave fillet forms.',
              icon: Icons.trending_down_rounded,
            ),
          ),
          const SizedBox(height: 10),

          // 5. D4 Excess Solder
          FadeSlideIn(
            index: 5,
            child: _buildDefectCard(
              badge: isId ? '[CACAT D4]' : '[DEFECT D4]',
              title: isId ? 'Kelebihan Timah (Excess Solder)' : 'Excess Solder (D4)',
              description: isId
                  ? 'Gumpalan cembung bulat berlebih menutupi bentuk kaki komponen (> 90° wetting angle).'
                  : 'Bulbous convex solder blob hiding pin contours with a wetting contact angle > 90°.',
              reworkSolution: isId
                  ? 'Solusi: Tempelkan pita tembaga (desoldering wick) ber-flux ke pad untuk menyerap kelebihan timah.'
                  : 'Fix: Touch heated iron over fluxed copper wick to absorb excess tin cleanly.',
              icon: Icons.bubble_chart_rounded,
              isVitalFew: true,
            ),
          ),
          const SizedBox(height: 10),

          // 6. D5 Pinhole / Blowhole (All 6 Soldy-Net-V7 classes covered!)
          FadeSlideIn(
            index: 6,
            child: _buildDefectCard(
              badge: isId ? '[CACAT D5]' : '[DEFECT D5]',
              title: isId ? 'Rongga Udara / Pinhole (D5)' : 'Gas Pinhole / Blowhole (D5)',
              description: isId
                  ? 'Rongga gas mikro atau kawah berlubang pada permukaan meniskus fillet solder akibat uap kelembapan PCB.'
                  : 'Microscopic gas cavity or crater void on the solder surface caused by trapped flux gas or board moisture.',
              reworkSolution: isId
                  ? 'Solusi: Oleskan flux lalu panaskan ulang titik berongga agar uap gas keluar sebelum timah membeku.'
                  : 'Fix: Apply fresh flux and reflow the joint so trapped vapor escapes before solidifying.',
              icon: Icons.radio_button_unchecked_rounded,
            ),
          ),
          const SizedBox(height: 14),

          // 7. Footer Note IPC-A-610
          FadeSlideIn(
            index: 7,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppTheme.softSkyBorder),
              ),
              child: Row(
                children: [
                  const Icon(Icons.verified_user_outlined, size: 18, color: AppTheme.slateBlue),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      ref.tr('ipcFooterNote'),
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: AppTheme.textSecondary,
                        height: 1.3,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDefectCard({
    required String badge,
    required String title,
    required String description,
    required String reworkSolution,
    required IconData icon,
    bool isVitalFew = false,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: AppTheme.cardDecoration(
        backgroundColor: Colors.white,
        borderColor: AppTheme.softSkyBorder,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: isVitalFew ? AppTheme.softSky : const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              icon,
              color: isVitalFew ? AppTheme.slateBlue : AppTheme.textSecondary,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      badge,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: isVitalFew ? AppTheme.slateBlue : AppTheme.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 2,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.slateBlueDark,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppTheme.textPrimary,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Text(
                    reworkSolution,
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.slateBlue,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
