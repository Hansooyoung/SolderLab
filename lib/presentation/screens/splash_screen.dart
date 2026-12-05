import 'dart:developer' as developer;
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization/locale_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../data/database/app_database.dart';
import '../../features/shared/widgets/soldy_avatar_animated.dart';
import '../providers/inspection_providers.dart';
import 'main_navigation_scaffold.dart';

/// SplashScreen: Layar Pembuka SolderLab (Warm Eggshell & Dual Capsule Loading)
class SplashScreen extends ConsumerStatefulWidget {
  final bool autoStart;
  const SplashScreen({super.key, this.autoStart = true});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> with SingleTickerProviderStateMixin {
  late AnimationController _progressController;
  late Animation<double> _progressAnimation;
  int _tipIndex = 0;

  @override
  void initState() {
    super.initState();
    _progressController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
      value: widget.autoStart ? 0.0 : 0.70,
    );

    _progressAnimation = CurvedAnimation(
      parent: _progressController,
      curve: Curves.easeInOutCubic,
    );

    _progressController.addListener(() {
      final val = _progressController.value;
      final nextIdx = val < 0.3
          ? 0
          : (val < 0.65 ? 1 : (val < 0.9 ? 2 : 3));
      if (nextIdx != _tipIndex && mounted) {
        setState(() => _tipIndex = nextIdx);
      }
    });

    if (widget.autoStart) {
      _startAppInit();
    } else {
      _tipIndex = 2;
    }
  }

  Future<void> _startAppInit() async {
    _progressController.forward();

    try {
      // Jalankan inisialisasi DB/AI paralel dengan animasi pembuka minimal 2.2 detik
      await Future.wait([
        AppDatabase.instance.database,
        ref.read(aiServiceProvider.future),
        Future.delayed(const Duration(milliseconds: 2250)),
      ]);
    } catch (e, st) {
      developer.log('Inisialisasi awal Splash mengalami kendala: $e', name: 'SplashScreen', stackTrace: st);
      await Future.delayed(const Duration(milliseconds: 2250));
    }

    if (!mounted) return;

    Navigator.pushReplacement(
      context,
      PageRouteBuilder(
        pageBuilder: (context, animation, secondaryAnimation) => const MainNavigationScaffold(),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return FadeTransition(opacity: animation, child: child);
        },
        transitionDuration: const Duration(milliseconds: 500),
      ),
    );
  }

  @override
  void dispose() {
    _progressController.dispose();
    super.dispose();
  }

  String _currentTipText() {
    switch (_tipIndex) {
      case 0:
        return ref.tr('splashTip1');
      case 1:
        return ref.tr('splashTip2');
      case 2:
        return ref.tr('splashTip3');
      default:
        return ref.tr('splashTip4');
    }
  }

  @override
  Widget build(BuildContext context) {
    final tipText = _currentTipText();
    final loadingPrefix = ref.tr('loadingSystem');

    return Scaffold(
      backgroundColor: AppTheme.warmEggshell,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final avatarSize = math.min(210.0, (constraints.maxHeight - 280).clamp(110.0, 210.0));
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 20.0),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: math.max(0.0, constraints.maxHeight - 40.0)),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // 1. Header Judul Aplikasi SolderLab
                    Column(
                      children: [
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(11),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Color(0x2052738D),
                                    blurRadius: 8,
                                    offset: Offset(0, 3),
                                  ),
                                ],
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Image.asset(
                                'assets/branding/app_icon.png',
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stackTrace) => const Icon(
                                  Icons.bolt_rounded,
                                  color: AppTheme.slateBlue,
                                  size: 28,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            const Text(
                              'SolderLab',
                              style: TextStyle(
                                fontSize: 32,
                                fontWeight: FontWeight.w900,
                                color: AppTheme.slateBlueDark,
                                letterSpacing: -0.5,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          ref.tr('appSubtitle'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textMuted,
                            letterSpacing: 1.0,
                          ),
                        ),
                      ],
                    ),

                    // 2. Soldy Animated Living Mascot
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SoldyAvatarAnimated(
                            size: avatarSize,
                            enableBreathing: widget.autoStart,
                            enableBlinking: widget.autoStart,
                          ),
                          const SizedBox(height: 14),
                          AnimatedBuilder(
                            animation: _progressAnimation,
                            builder: (context, _) {
                              return Text(
                                tipText,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.slateBlue,
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),

                    // 3. Dual Capsule Progress Bar & Bottom Tip
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AnimatedBuilder(
                          animation: _progressAnimation,
                          builder: (context, _) {
                            final percent = (_progressAnimation.value * 100).toInt();
                            return Column(
                              children: [
                                Container(
                                  width: double.infinity,
                                  height: 12,
                                  decoration: BoxDecoration(
                                    color: AppTheme.softSky,
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(color: AppTheme.softSkyBorder, width: 1),
                                  ),
                                  child: FractionallySizedBox(
                                    alignment: Alignment.centerLeft,
                                    widthFactor: _progressAnimation.value.clamp(0.05, 1.0),
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: AppTheme.slateBlue,
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  '$loadingPrefix $percent%',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.slateBlue,
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 18),

                        // Bottom Info Capsule
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: AppTheme.softSkyBorder),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x0F52738D),
                                blurRadius: 8,
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.lock_outline_rounded, size: 14, color: AppTheme.slateBlue),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  ref.tr('splashPrivacy'),
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppTheme.slateBlue,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
