import 'dart:developer' as developer;
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import '../../core/constants/app_constants.dart';
import '../../core/localization/locale_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../features/shared/widgets/soldy_avatar_animated.dart';
import '../../services/export/export_service.dart';
import '../providers/inspection_providers.dart';
import 'permission_screen.dart';

/// SettingsScreen: Layar Pengaturan & Profil SolderLab
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  double _confidenceThreshold = AppConstants.defaultConfidenceThreshold;
  double _blurThreshold = AppConstants.defaultBlurThreshold;
  String _operatorName = 'QC Technician';
  bool _cameraPermGranted = true;
  int _stagingFileCount = 0;
  double _stagingSizeMb = 0.0;
  bool _isClearingCache = false;

  @override
  void initState() {
    super.initState();
    _loadSettings();
    _measureStagingCache();
  }

  Future<void> _measureStagingCache() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      int count = 0;
      int totalBytes = 0;

      for (final subDirName in const ['qc_staging', 'exports']) {
        final subDir = Directory('${dir.path}/$subDirName');
        if (await subDir.exists()) {
          await for (final entity in subDir.list(recursive: true, followLinks: false)) {
            if (entity is File) {
              try {
                final len = await entity.length();
                count++;
                totalBytes += len;
              } catch (_) {}
            }
          }
        }
      }

      if (mounted) {
        setState(() {
          _stagingFileCount = count;
          _stagingSizeMb = totalBytes / (1024.0 * 1024.0);
        });
      }
    } catch (e, st) {
      developer.log('Gagal menghitung cache lokal: $e', name: 'SettingsScreen', stackTrace: st);
    }
  }

  Future<void> _clearStagingCache() async {
    if (_isClearingCache) return;
    setState(() => _isClearingCache = true);
    final isId = ref.read(localeProvider) == 'id';
    int clearedCount = 0;
    try {
      final dir = await getApplicationDocumentsDirectory();
      final stagingDir = Directory('${dir.path}/qc_staging');
      if (await stagingDir.exists()) {
        await for (final entity in stagingDir.list(recursive: true, followLinks: false)) {
          if (entity is File) {
            try {
              await entity.delete();
              clearedCount++;
            } catch (e, st) {
              developer.log('Lewati penghapusan berkas staging (${entity.path}): $e',
                  name: 'SettingsScreen', stackTrace: st);
            }
          }
        }
      }
      clearedCount += await ExportService.clearExports();
    } catch (e, st) {
      developer.log('Gagal membersihkan cache lokal: $e', name: 'SettingsScreen', stackTrace: st);
    }
    await _measureStagingCache();
    if (mounted) {
      setState(() => _isClearingCache = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            clearedCount > 0
                ? (isId
                    ? 'Membersihkan $clearedCount berkas sementara & ekspor dari penyimpanan lokal.'
                    : 'Cleared $clearedCount temporary staging & export file(s) from local storage.')
                : (isId ? 'Penyimpanan sementara sudah bersih.' : 'Local temporary storage is already clean.'),
          ),
          backgroundColor: AppTheme.slateBlue,
        ),
      );
    }
  }

  Future<void> _loadSettings() async {
    try {
      final repo = ref.read(repositoryProvider);
      final conf = await repo.getDoubleSetting('confidence_threshold', AppConstants.defaultConfidenceThreshold);
      final blur = await repo.getDoubleSetting('blur_threshold', AppConstants.defaultBlurThreshold);
      final opName = await repo.getStringSetting('operator_name', 'QC Technician');
      final permGranted = await PermissionScreen.isCameraAccessReady(repo);
      if (!mounted) return;
      setState(() {
        _confidenceThreshold = conf.clamp(0.20, 0.95);
        _blurThreshold = blur.clamp(10.0, 50.0);
        _operatorName = opName;
        _cameraPermGranted = permGranted;
      });
    } catch (e, st) {
      developer.log('Gagal memuat pengaturan lokal: $e', name: 'SettingsScreen', stackTrace: st);
    }
  }

  Future<void> _editOperatorName() async {
    final saved = await showDialog<String>(
      context: context,
      builder: (_) => _OperatorNameDialog(
        initialName: _operatorName,
        title: ref.trRead('operatorDialogTitle'),
        hint: ref.trRead('operatorDialogHint'),
        cancelLabel: ref.trRead('cancel'),
        saveLabel: ref.trRead('save'),
      ),
    );
    if (saved != null && saved.isNotEmpty && mounted) {
      final previous = _operatorName;
      setState(() => _operatorName = saved);
      try {
        await ref.read(repositoryProvider).setSetting('operator_name', saved);
      } catch (e, st) {
        developer.log('Gagal menyimpan nama operator: $e', name: 'SettingsScreen', stackTrace: st);
        if (mounted) {
          setState(() => _operatorName = previous);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('${ref.trRead('saveFailSnack')}: $e'),
              backgroundColor: AppTheme.failRed,
            ),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentLocale = ref.watch(localeProvider);
    final isId = currentLocale == 'id';
    final aiAsync = ref.watch(aiServiceProvider);
    final modelName = aiAsync.value?.modelEngine.metadata.modelName ?? AppConstants.defaultModelVersion;
    final initials = _operatorName
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .take(2)
        .map((s) => s[0].toUpperCase())
        .join();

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
          ref.tr('settingsTitle'),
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
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                children: [
                  // 1. Workstation Profile & Active AI Engine
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: AppTheme.cardDecoration(),
                    child: Row(
                      children: [
                        Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            color: AppTheme.softSky,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: AppTheme.softSkyBorder, width: 1.5),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            initials.isEmpty ? 'QC' : initials,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: AppTheme.slateBlueDark,
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _operatorName,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.slateBlueDark,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                ref.tr('workstationRole'),
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Engine: $modelName',
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.textMuted,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.edit_outlined, size: 18, color: AppTheme.slateBlue),
                          tooltip: ref.tr('editWorkstationTooltip'),
                          onPressed: _editOperatorName,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 2. Language Settings
                  Text(
                    ref.tr('languageSection'),
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.slateBlue,
                      letterSpacing: 0.6,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    decoration: AppTheme.cardDecoration(),
                    child: Column(
                      children: [
                        _buildRadioTile(
                          title: ref.tr('englishOption'),
                          subtitle: ref.tr('englishSubtitle'),
                          isSelected: currentLocale == 'en',
                          onTap: () => ref.read(localeProvider.notifier).setLocale('en'),
                        ),
                        const Divider(height: 1),
                        _buildRadioTile(
                          title: ref.tr('indonesianOption'),
                          subtitle: ref.tr('indonesianSubtitle'),
                          isSelected: currentLocale == 'id',
                          onTap: () => ref.read(localeProvider.notifier).setLocale('id'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 3. AI Parameters
                  Text(
                    ref.tr('aiParamsSection'),
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.slateBlue,
                      letterSpacing: 0.6,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: AppTheme.cardDecoration(),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                ref.tr('confidenceLabel'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${(_confidenceThreshold * 100).round()}%',
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppTheme.slateBlue),
                            ),
                          ],
                        ),
                        SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            activeTrackColor: AppTheme.slateBlue,
                            thumbColor: AppTheme.slateBlue,
                            inactiveTrackColor: AppTheme.softSky,
                          ),
                          child: Slider(
                            value: _confidenceThreshold,
                            min: 0.20,
                            max: 0.95,
                            divisions: 15,
                            onChanged: (val) => setState(() => _confidenceThreshold = val),
                            onChangeEnd: (val) => ref
                                .read(repositoryProvider)
                                .setSetting('confidence_threshold', val.toStringAsFixed(2))
                                .catchError((_) {}),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                ref.tr('blurLabel'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _blurThreshold.toStringAsFixed(1),
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppTheme.slateBlue),
                            ),
                          ],
                        ),
                        SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            activeTrackColor: AppTheme.slateBlue,
                            thumbColor: AppTheme.slateBlue,
                            inactiveTrackColor: AppTheme.softSky,
                          ),
                          child: Slider(
                            value: _blurThreshold,
                            min: 10.0,
                            max: 50.0,
                            divisions: 8,
                            onChanged: (val) => setState(() => _blurThreshold = val),
                            onChangeEnd: (val) => ref
                                .read(repositoryProvider)
                                .setSetting('blur_threshold', val.toStringAsFixed(1))
                                .catchError((_) {}),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 4. Local Staging & Export Cache
                  Text(
                    ref.tr('storageSection'),
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.slateBlue,
                      letterSpacing: 0.6,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: AppTheme.cardDecoration(),
                    child: Row(
                      children: [
                        SoldyAvatarAnimated(
                          size: 44,
                          mood: _stagingFileCount > 40 ? SoldyMood.warning : SoldyMood.happy,
                          onTap: _measureStagingCache,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isId
                                    ? 'Cache Staging & Ekspor ($_stagingFileCount item)'
                                    : 'Staging & Export Cache ($_stagingFileCount items)',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.slateBlueDark,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                isId
                                    ? 'Terpakai ${_stagingSizeMb.toStringAsFixed(2)} MB di perangkat lokal'
                                    : 'Using ${_stagingSizeMb.toStringAsFixed(2)} MB on local storage',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          onPressed: _isClearingCache ? null : _clearStagingCache,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppTheme.slateBlue,
                            side: const BorderSide(color: AppTheme.softSkyBorder),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          child: Text(
                            _isClearingCache ? ref.tr('processingBtn') : ref.tr('clearBtn'),
                            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 5. Device Permissions
                  Text(
                    ref.tr('permissionsSection'),
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.slateBlue,
                      letterSpacing: 0.6,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    decoration: AppTheme.cardDecoration(),
                    child: Column(
                      children: [
                        InkWell(
                          onTap: () async {
                            await Navigator.push<bool>(
                              context,
                              MaterialPageRoute(builder: (_) => const PermissionScreen(returnResultOnGrant: true)),
                            );
                            final ready = await PermissionScreen.isCameraAccessReady(ref.read(repositoryProvider));
                            if (mounted) {
                              setState(() => _cameraPermGranted = ready);
                            }
                          },
                          child: _buildPermissionItem(
                            icon: Icons.camera_alt_outlined,
                            title: ref.tr('opticalMacroCam'),
                            status: _cameraPermGranted ? ref.tr('permGranted') : ref.tr('permPending'),
                          ),
                        ),
                        const Divider(height: 1),
                        _buildPermissionItem(
                          icon: Icons.folder_outlined,
                          title: ref.tr('storageSqlite'),
                          status: ref.tr('permGranted'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            ),

            // Pinned Footer
            Container(
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: AppTheme.softSkyBorder, width: 1)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'SolderLab v${AppConstants.appVersion} • Build 2026.12',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.slateBlueDark,
                      letterSpacing: 0.2,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    ref.tr('settingsFooterSub'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: AppTheme.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRadioTile({
    required String title,
    required String subtitle,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Icon(
              isSelected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
              color: isSelected ? AppTheme.slateBlue : AppTheme.textMuted,
              size: 20,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPermissionItem({
    required IconData icon,
    required String title,
    required String status,
  }) {
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Row(
              children: [
                Icon(icon, color: AppTheme.slateBlue, size: 20),
                const SizedBox(width: 12),
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: AppTheme.softSky,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.softSkyBorder),
            ),
            child: Text(
              status,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: AppTheme.slateBlueDark,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OperatorNameDialog extends StatefulWidget {
  final String initialName;
  final String title;
  final String hint;
  final String cancelLabel;
  final String saveLabel;

  const _OperatorNameDialog({
    required this.initialName,
    required this.title,
    required this.hint,
    required this.cancelLabel,
    required this.saveLabel,
  });

  @override
  State<_OperatorNameDialog> createState() => _OperatorNameDialogState();
}

class _OperatorNameDialogState extends State<_OperatorNameDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(
        widget.title,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppTheme.slateBlueDark),
      ),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textInputAction: TextInputAction.done,
        onSubmitted: (val) => Navigator.pop(context, val.trim()),
        decoration: InputDecoration(
          hintText: widget.hint,
          border: const OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(widget.cancelLabel)),
        ElevatedButton(
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          style: ElevatedButton.styleFrom(backgroundColor: AppTheme.slateBlue, foregroundColor: Colors.white),
          child: Text(widget.saveLabel),
        ),
      ],
    );
  }
}
