import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/animations/anim_kit.dart';
import '../../core/constants/app_constants.dart';
import '../../core/localization/locale_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../features/shared/widgets/soldy_avatar_animated.dart';
import '../../features/shared/widgets/soldy_coach_banner.dart';
import '../providers/inspection_providers.dart';
import 'camera_scan_screen.dart';
import 'permission_screen.dart';

/// WorkstationSetupScreen: Layar Persiapan Meja Solder (Pre-Flight Diagnostics)
class WorkstationSetupScreen extends ConsumerStatefulWidget {
  const WorkstationSetupScreen({super.key});

  @override
  ConsumerState<WorkstationSetupScreen> createState() => _WorkstationSetupScreenState();
}

class _WorkstationSetupScreenState extends ConsumerState<WorkstationSetupScreen> {
  bool _angleReady = true;
  bool _lightingReady = true;
  bool _lensClean = true;
  bool _pcbStable = true;
  bool _isStarting = false;
  String _selectedBoardCode = AppConstants.boardGeneralPcb;

  static const List<String> _boardCodes = [
    AppConstants.boardGeneralPcb,
    AppConstants.boardSmdMixed,
    AppConstants.boardHeaderConnector,
    AppConstants.boardIcSocket,
    AppConstants.boardCustom,
  ];

  Future<void> _startInspection() async {
    if (_isStarting) return;
    _isStarting = true;
    try {
      bool granted = true;
      try {
        granted = await ref.read(repositoryProvider).isPermissionGranted();
      } catch (_) {
        granted = true;
      }

      if (!granted && mounted) {
        final ok = await Navigator.push<bool>(
          context,
          SolderPageRoute(builder: (_) => const PermissionScreen(returnResultOnGrant: true)),
        );
        if (ok != true || !mounted) return;
      }

      if (!mounted) return;
      await Navigator.push(
        context,
        SolderPageRoute(
          builder: (_) => CameraScanScreen(boardType: _selectedBoardCode),
        ),
      );
    } finally {
      _isStarting = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final locale = ref.watch(localeProvider);
    final isId = locale == 'id';
    final allReady = _angleReady && _lightingReady && _lensClean && _pcbStable;

    final coachMessages = allReady
        ? (isId
            ? const [
                'Semua kondisi optik optimal! Soldy akan memindai titik timah dan otomatis menyaring kaki komponen yang belum terpotong.',
                'Tip: Jika papan kecil, dekatkan kamera secukupnya agar solder cone terlihat kontras terhadap warna PCB.',
              ]
            : const [
                'All optical checks look great! Soldy scans solder joints and filters out uncut component leads automatically.',
                'Tip: For small boards, move slightly closer so solder cones stand out cleanly against the solder mask.',
              ])
        : (isId
            ? const [
                'Beberapa syarat optik belum dicentang. Pastikan lensa tegak lurus 90° dan pencahayaan bebas silau agar evaluasi maksimal.',
                'Latar meja yang tenang dan stabil membantu Soldy memisahkan papan PCB dari bayangan.',
              ]
            : const [
                'Some optical checks are unchecked. Keep the lens perpendicular (90°) under glare-free lighting for best accuracy.',
                'A clean, steady desk background helps Soldy isolate PCB solder joints reliably.',
              ]);

    return Scaffold(
      backgroundColor: AppTheme.warmEggshell,
      appBar: AppBar(
        backgroundColor: AppTheme.warmEggshell,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: AppTheme.slateBlue),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          ref.tr('workstationSetupTitle'),
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: AppTheme.slateBlueDark,
          ),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                children: [
                  FadeSlideIn(
                    index: 0,
                    child: SoldyCoachBanner(
                      mood: allReady ? SoldyMood.happy : SoldyMood.warning,
                      badge: ref.tr('soldyPrescanBadge'),
                      locale: locale,
                      messages: coachMessages,
                    ),
                  ),
                  const SizedBox(height: 12),

                  // PCB Module Selector
                  FadeSlideIn(
                    index: 1,
                    child: Text(
                      ref.tr('pcbModuleType'),
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.slateBlue,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  FadeSlideIn(
                    index: 1,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                      decoration: AppTheme.cardDecoration(),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: _selectedBoardCode,
                          isExpanded: true,
                          icon: const Icon(Icons.keyboard_arrow_down_rounded, color: AppTheme.slateBlue),
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppTheme.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                          items: _boardCodes.map((code) {
                            return DropdownMenuItem<String>(
                              value: code,
                              child: Text(
                                AppConstants.boardLabel(code, locale: locale),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            );
                          }).toList(),
                          onChanged: (val) {
                            if (val != null) setState(() => _selectedBoardCode = val);
                          },
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),

                  // 4 Checklist Cards
                  FadeSlideIn(
                    index: 2,
                    child: Text(
                      ref.tr('angleLightingChecklist'),
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.slateBlue,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),

                  FadeSlideIn(
                    index: 2,
                    child: _buildChecklistCard(
                      title: ref.tr('checkAngleTitle'),
                      description: ref.tr('checkAngleDesc'),
                      icon: Icons.crop_free_rounded,
                      isChecked: _angleReady,
                      onToggle: () => setState(() => _angleReady = !_angleReady),
                    ),
                  ),
                  const SizedBox(height: 8),

                  FadeSlideIn(
                    index: 3,
                    child: _buildChecklistCard(
                      title: ref.tr('checkLightTitle'),
                      description: ref.tr('checkLightDesc'),
                      icon: Icons.wb_sunny_outlined,
                      isChecked: _lightingReady,
                      onToggle: () => setState(() => _lightingReady = !_lightingReady),
                    ),
                  ),
                  const SizedBox(height: 8),

                  FadeSlideIn(
                    index: 4,
                    child: _buildChecklistCard(
                      title: ref.tr('checkLensTitle'),
                      description: ref.tr('checkLensDesc'),
                      icon: Icons.cleaning_services_outlined,
                      isChecked: _lensClean,
                      onToggle: () => setState(() => _lensClean = !_lensClean),
                    ),
                  ),
                  const SizedBox(height: 8),

                  FadeSlideIn(
                    index: 5,
                    child: _buildChecklistCard(
                      title: ref.tr('checkStableTitle'),
                      description: ref.tr('checkStableDesc'),
                      icon: Icons.layers_outlined,
                      isChecked: _pcbStable,
                      onToggle: () => setState(() => _pcbStable = !_pcbStable),
                    ),
                  ),
                ],
              ),
            ),

            // Bottom Action Bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: AppTheme.softSkyBorder, width: 1)),
              ),
              child: PressableScale(
                onTap: _startInspection,
                child: Container(
                  width: double.infinity,
                  height: 50,
                  decoration: BoxDecoration(
                    color: AppTheme.slateBlue,
                    borderRadius: BorderRadius.circular(16),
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
                      Flexible(
                        child: Text(
                          ref.tr('startSolderInspection'),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.3,
                            color: Colors.white,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Icon(Icons.arrow_forward_rounded, size: 20, color: Colors.white),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChecklistCard({
    required String title,
    required String description,
    required IconData icon,
    required bool isChecked,
    required VoidCallback onToggle,
  }) {
    return PressableScale(
      onTap: onToggle,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.all(12),
        decoration: AppTheme.cardDecoration(
          borderColor: isChecked ? AppTheme.slateBlue.withValues(alpha: 0.45) : AppTheme.softSkyBorder,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: isChecked ? AppTheme.softSky : Colors.grey.shade100,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                icon,
                color: isChecked ? AppTheme.slateBlue : Colors.grey.shade500,
                size: 19,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    description,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppTheme.textSecondary,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isChecked ? AppTheme.slateBlue : Colors.transparent,
                border: Border.all(
                  color: isChecked ? AppTheme.slateBlue : AppTheme.softSkyBorder,
                  width: 1.5,
                ),
              ),
              alignment: Alignment.center,
              child: AnimatedScale(
                scale: isChecked ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutBack,
                child: const Icon(Icons.check_rounded, color: Colors.white, size: 16),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
