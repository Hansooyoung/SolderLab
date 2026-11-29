import 'dart:developer' as developer;
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/animations/anim_kit.dart';
import '../../core/localization/locale_provider.dart';
import '../../core/theme/app_theme.dart';
import '../providers/inspection_providers.dart';
import '../widgets/app_logo.dart';
import 'main_navigation_scaffold.dart';

/// Halaman Permintaan Perizinan Aplikasi SolderLab (Kamera Real-Time & Info Sandbox Offline)
class PermissionScreen extends ConsumerStatefulWidget {
  const PermissionScreen({super.key});

  @override
  ConsumerState<PermissionScreen> createState() => _PermissionScreenState();
}

class _PermissionScreenState extends ConsumerState<PermissionScreen> {
  static const MethodChannel _platformChannel = MethodChannel('com.solderlab.app/platform');
  bool _cameraGranted = true;
  bool _isRequesting = false;

  Future<bool> _requestOsCameraPermission() async {
    if (!Platform.isAndroid) return true;
    try {
      final granted = await _platformChannel.invokeMethod<bool>('requestCameraPermission');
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
        const SnackBar(
          content: Text('Aktifkan izin kamera agar pemindai solder dapat berjalan.'),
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
          const SnackBar(
            content: Text('Izin kamera ditolak oleh sistem Android. Izinkan kamera untuk memindai PCB.'),
            backgroundColor: AppTheme.failRed,
          ),
        );
        return;
      }

      await ref.read(repositoryProvider).setPermissionGranted(true);
      if (mounted) {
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
        title: const Text('Izin Akses Perangkat'),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Center(
                child: AppLogo(size: 48, showText: true, fontSize: 20),
              ),
              const SizedBox(height: 24),
              Center(
                child: Text(
                  ref.tr('deviceAccessRequired'),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                    color: AppTheme.slateBlueDark,
                  ),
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
              const SizedBox(height: 24),

              // 1. Izin Kamera (aktif)
              _buildPermissionTile(
                icon: Icons.camera_alt_outlined,
                title: ref.tr('cameraPermissionTitle'),
                description: ref.tr('cameraPermissionDesc'),
                isGranted: _cameraGranted,
                onToggle: (val) => setState(() => _cameraGranted = val),
              ),
              const SizedBox(height: 12),

              // 2. Informasi Sandbox Privat Offline (tanpa izin penyimpanan eksternal)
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
              const SizedBox(height: 16),

              // 3. Jaminan Privasi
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
              const Spacer(),

              // Tombol Setujui & Lanjutkan
              SizedBox(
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
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
          ),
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
