import 'dart:developer' as developer;
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/animations/anim_kit.dart';
import '../../core/localization/locale_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../data/repositories/inspection_repository.dart';
import '../providers/inspection_providers.dart';
import '../widgets/app_logo.dart';
import 'main_navigation_scaffold.dart';

/// Halaman Permintaan Perizinan Aplikasi SolderLab (Kamera Real-Time & Info Sandbox Offline)
class PermissionScreen extends ConsumerStatefulWidget {
  static const MethodChannel _platformChannel = MethodChannel('com.solderlab.app/platform');

  /// Verifies both persisted onboarding flag and live Android CAMERA permission.
  static Future<bool> isCameraAccessReady(InspectionRepository repo) async {
    bool granted = true;
    try {
      granted = await repo.isPermissionGranted();
    } catch (_) {
      granted = true;
    }
    if (!granted || !Platform.isAndroid) return granted;
    try {
      final osGranted = await _platformChannel.invokeMethod<bool>('hasCameraPermission');
      return osGranted ?? true;
    } on MissingPluginException {
      return true;
    } catch (_) {
      return true;
    }
  }

  final bool returnResultOnGrant;
  const PermissionScreen({super.key, this.returnResultOnGrant = false});

  @override
  ConsumerState<PermissionScreen> createState() => _PermissionScreenState();
}

class _PermissionScreenState extends ConsumerState<PermissionScreen> {
  bool _cameraGranted = true;
  bool _isRequesting = false;

  Future<bool> _requestOsCameraPermission() async {
    if (!Platform.isAndroid) return true;
    try {
      final granted = await PermissionScreen._platformChannel.invokeMethod<bool>('requestCameraPermission');
      return granted ?? false;
    } on MissingPluginException {
      return true;
    } catch (e, st) {
      developer.log('Permintaan izin kamera gagal: $e', name: 'PermissionScreen', stackTrace: st);
      return false;
    }
  }

  Future<void> _onContinue() async {
    if (_isRequesting) return;
    if (!_cameraGranted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ref.trRead('enableCameraSnack')),
          backgroundColor: AppTheme.failRed,
        ),
      );
      return;
    }

    setState(() => _isRequesting = true);
    try {
      final osGranted = await _requestOsCameraPermission();
      if (!mounted) return;
      if (!osGranted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(ref.trRead('cameraDeniedSnack')),
            backgroundColor: AppTheme.failRed,
          ),
        );
        return;
      }

      try {
        await ref.read(repositoryProvider).setPermissionGranted(true);
      } catch (e, st) {
        developer.log('Persist permission skipped: $e', name: 'PermissionScreen', stackTrace: st);
      }
      if (!mounted) return;
      if (widget.returnResultOnGrant) {
        Navigator.pop(context, true);
      } else {
        Navigator.pushReplacement(
          context,
          SolderPageRoute(builder: (_) => const MainNavigationScaffold()),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isRequesting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.warmEggshell,
      appBar: AppBar(
        title: Text(ref.tr('permissionAppBar')),
        centerTitle: true,
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 16.0),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: math.max(0.0, constraints.maxHeight - 32.0)),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: AppLogo(
                            size: 48,
                            showText: true,
                            fontSize: 20,
                            subtitle: ref.tr('logoSubtitle'),
                          ),
                        ),
                        const SizedBox(height: 20),
                        Center(
                          child: Text(
                            ref.tr('deviceAccessRequired'),
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                              color: AppTheme.slateBlueDark,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Center(
                          child: Text(
                            ref.tr('permissionDesc'),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppTheme.textSecondary,
                              height: 1.4,
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),

                        // 1. Camera Permission
                        _buildPermissionTile(
                          icon: Icons.camera_alt_outlined,
                          title: ref.tr('cameraPermissionTitle'),
                          description: ref.tr('cameraPermissionDesc'),
                          isGranted: _cameraGranted,
                          onToggle: (val) => setState(() => _cameraGranted = val),
                        ),
                        const SizedBox(height: 12),

                        // 2. Private Offline Sandbox
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: AppTheme.cardDecoration(),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: AppTheme.softSky,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Icon(Icons.lock_outline_rounded, color: AppTheme.slateBlue, size: 20),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      ref.tr('localSandboxTitle'),
                                      style: const TextStyle(
                                          fontSize: 13, fontWeight: FontWeight.w800, color: AppTheme.slateBlueDark),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      ref.tr('localSandboxDesc'),
                                      style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary, height: 1.3),
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(Icons.verified_user_outlined, color: AppTheme.passGreen, size: 20),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),

                        // 3. Privacy Guarantee
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: AppTheme.cardDecoration(
                            backgroundColor: AppTheme.softSky,
                            borderColor: AppTheme.softSkyBorder,
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.security_rounded, size: 22, color: AppTheme.slateBlue),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  ref.tr('privacyGuarantee'),
                                  style: const TextStyle(fontSize: 11, color: AppTheme.slateBlueDark, height: 1.35),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),

                    // Action Button
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: ElevatedButton(
                          onPressed: _isRequesting ? null : _onContinue,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.slateBlue,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            elevation: 0,
                          ),
                          child: Text(
                            ref.tr('grantAndContinue'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                      ),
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

  Widget _buildPermissionTile({
    required IconData icon,
    required String title,
    required String description,
    required bool isGranted,
    required ValueChanged<bool> onToggle,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: AppTheme.cardDecoration(),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: isGranted ? AppTheme.softSky : Colors.grey.shade100,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: isGranted ? AppTheme.slateBlue : Colors.grey, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppTheme.slateBlueDark),
                ),
                const SizedBox(height: 2),
                Text(
                  description,
                  style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary, height: 1.3),
                ),
              ],
            ),
          ),
          Switch(
            value: isGranted,
            activeThumbColor: AppTheme.slateBlue,
            activeTrackColor: AppTheme.softSky,
            onChanged: onToggle,
          ),
        ],
      ),
    );
  }
}
