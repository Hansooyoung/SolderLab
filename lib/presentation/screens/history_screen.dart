import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/animations/anim_kit.dart';
import '../../core/localization/locale_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../features/shared/widgets/soldy_avatar_animated.dart';
import '../../features/shared/widgets/soldy_coach_banner.dart';
import '../../services/export/export_service.dart';
import '../providers/inspection_providers.dart';
import '../widgets/status_chip.dart';
import 'inspection_detail_screen.dart';

/// HistoryScreen: Layar Riwayat Pemeriksaan SolderLab (Search, Filter, Full Export)
class HistoryScreen extends ConsumerStatefulWidget {
  final bool isStandalone;
  const HistoryScreen({super.key, this.isStandalone = false});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  late String _searchQuery;
  late final TextEditingController _searchController;
  final Set<int> _dismissedIds = {};
  bool _isExportingCsv = false;

  @override
  void initState() {
    super.initState();
    final initialSearch = ref.read(historySearchProvider);
    _searchQuery = initialSearch.trim().toLowerCase();
    _searchController = TextEditingController(text: initialSearch);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _exportAllCsv(String locale) async {
    if (_isExportingCsv) return;
    setState(() => _isExportingCsv = true);
    final isId = locale == 'id';
    try {
      final allList = await ref.read(repositoryProvider).getInspections(limit: null);
      if (!mounted) return;
      if (allList.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(ref.trRead('noHistoryToExport'))),
        );
        return;
      }
      final path = await ExportService.exportToCsv(allList, locale: locale);
      final shared = await ExportService.shareExportFile(
        path,
        mimeType: 'text/csv',
        title: ref.trRead('shareCsvTitle'),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            shared
                ? (isId
                    ? 'Membuka pilihan simpan/bagikan CSV (${allList.length} sesi).'
                    : 'Opening CSV share / save sheet (${allList.length} records).')
                : (isId ? 'Riwayat diekspor ke: $path' : 'History exported to: $path'),
          ),
          backgroundColor: AppTheme.slateBlue,
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${ref.trRead('exportFailed')}: $e'),
            backgroundColor: AppTheme.failRed,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isExportingCsv = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final locale = ref.watch(localeProvider);
    final isId = locale == 'id';
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final historyAsync = ref.watch(inspectionsListProvider);
    final currentFilter = ref.watch(historyFilterProvider);

    final listBottomPad = (widget.isStandalone ? 24.0 : 120.0) + bottomInset;

    return Scaffold(
      backgroundColor: AppTheme.warmEggshell,
      appBar: widget.isStandalone
          ? AppBar(
              backgroundColor: AppTheme.warmEggshell,
              elevation: 0,
              leading: IconButton(
                icon: const Icon(Icons.arrow_back_rounded, color: AppTheme.slateBlue),
                onPressed: () => Navigator.pop(context),
              ),
              title: Text(
                ref.tr('historyTitle'),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.slateBlueDark,
                ),
              ),
              actions: [
                IconButton(
                  icon: const Icon(Icons.file_download_outlined, color: AppTheme.slateBlue),
                  tooltip: ref.tr('exportAllCsvTooltip'),
                  onPressed: _isExportingCsv ? null : () => _exportAllCsv(locale),
                ),
              ],
            )
          : null,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // Header & Search
            Padding(
              padding: const EdgeInsets.only(left: 20, right: 20, top: 8, bottom: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!widget.isStandalone) ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            ref.tr('historyTitle'),
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              color: AppTheme.slateBlueDark,
                              letterSpacing: -0.4,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.file_download_outlined, color: AppTheme.slateBlue),
                          tooltip: ref.tr('exportAllCsvTooltip'),
                          onPressed: _isExportingCsv ? null : () => _exportAllCsv(locale),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                  ],
                  Text(
                    ref.tr('historySubtitle'),
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Search Box
                  Container(
                    height: 44,
                    decoration: AppTheme.cardDecoration(
                      backgroundColor: Colors.white,
                      borderColor: AppTheme.softSkyBorder,
                      radius: 12,
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        const Icon(Icons.search_rounded, size: 20, color: AppTheme.textMuted),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _searchController,
                            style: const TextStyle(fontSize: 12.5, color: AppTheme.textPrimary),
                            decoration: InputDecoration(
                              hintText: ref.tr('searchHistoryHint'),
                              hintStyle: const TextStyle(fontSize: 12.5, color: AppTheme.textMuted),
                              border: InputBorder.none,
                              isDense: true,
                              contentPadding: EdgeInsets.zero,
                            ),
                            onChanged: (val) {
                              setState(() => _searchQuery = val.trim().toLowerCase());
                              ref.read(historySearchProvider.notifier).setSearch(val.trim());
                            },
                          ),
                        ),
                        if (_searchQuery.isNotEmpty)
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                              ref.read(historySearchProvider.notifier).setSearch('');
                            },
                            child: const Padding(
                              padding: EdgeInsets.all(6),
                              child: Icon(Icons.close_rounded, size: 18, color: AppTheme.textMuted),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Filter Pills
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _buildFilterPill('ALL', ref.tr('filterAll'), currentFilter),
                        const SizedBox(width: 8),
                        _buildFilterPill('PASS', ref.tr('passLabel'), currentFilter),
                        const SizedBox(width: 8),
                        _buildFilterPill('UNCERTAIN', ref.tr('reviewLabel'), currentFilter),
                        const SizedBox(width: 8),
                        _buildFilterPill('FAIL', ref.tr('failLabel'), currentFilter),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // History List
            Expanded(
              child: historyAsync.when(
                data: (inspections) {
                  var filtered = inspections
                      .where((item) => item.id == null || !_dismissedIds.contains(item.id))
                      .toList();
                  if (_searchQuery.isNotEmpty) {
                    filtered = filtered.where((item) {
                      final matchCode = item.inspectionCode.toLowerCase().contains(_searchQuery);
                      final matchBoard = item.boardNameFor('en').toLowerCase().contains(_searchQuery) ||
                          item.boardNameFor('id').toLowerCase().contains(_searchQuery) ||
                          item.boardType.toLowerCase().contains(_searchQuery);
                      final matchNotes = (item.notes ?? '').toLowerCase().contains(_searchQuery);
                      return matchCode || matchBoard || matchNotes;
                    }).toList();
                  }

                  if (filtered.isEmpty) {
                    return SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(24, 16, 24, listBottomPad),
                      child: Center(
                        child: SoldyCoachBanner(
                          mood: SoldyMood.idle,
                          badge: ref.tr('emptyHistoryBadge'),
                          locale: locale,
                          messages: [
                            _searchQuery.isNotEmpty
                                ? (isId
                                    ? 'Tidak ditemukan log untuk "$_searchQuery". Coba kata kunci lain atau bersihkan pencarian.'
                                    : 'No inspection records matched "$_searchQuery". Try another keyword or clear the search.')
                                : (isId
                                    ? 'Belum ada sesi QC tersimpan. Ketuk tombol Kamera untuk mulai memeriksa papan PCB bersama Soldy.'
                                    : 'No saved inspections yet. Tap the Camera button below to start scanning a PCB with Soldy.'),
                          ],
                        ),
                      ),
                    );
                  }

                  return ListView.separated(
                    padding: EdgeInsets.only(left: 20, right: 20, top: 6, bottom: listBottomPad),
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final item = filtered[index];
                      final summaryLine = isId
                          ? '${item.totalJoints} Titik • ${item.passCount} Optimal • ${item.failCount} Perlu Rework'
                          : '${item.totalJoints} Joints • ${item.passCount} Pass • ${item.failCount} Rework';
                      return FadeSlideIn(
                        index: index % 8,
                        child: Dismissible(
                          key: ValueKey('history_${item.id ?? item.inspectionCode}'),
                          direction: DismissDirection.endToStart,
                          background: Container(
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.only(right: 20),
                            decoration: BoxDecoration(
                              color: AppTheme.reworkBadgeBg,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: AppTheme.reworkBadgeBorder),
                            ),
                            child: const Icon(Icons.delete_outline_rounded, color: AppTheme.failRed),
                          ),
                          confirmDismiss: (_) async {
                            if (item.id == null) return false;
                            return await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                backgroundColor: Colors.white,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                title: Text(
                                  ref.trRead('deleteHistoryTitle'),
                                  style: const TextStyle(fontWeight: FontWeight.w800, color: AppTheme.slateBlueDark),
                                ),
                                content: Text(
                                  isId
                                      ? 'Hapus pemeriksaan #${item.inspectionCode} beserta foto buktinya?'
                                      : 'Delete inspection #${item.inspectionCode} and its evidence photos?',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx, false),
                                    child: Text(ref.trRead('cancel')),
                                  ),
                                  ElevatedButton(
                                    onPressed: () => Navigator.pop(ctx, true),
                                    style: ElevatedButton.styleFrom(backgroundColor: AppTheme.failRed),
                                    child: Text(ref.trRead('delete'), style: const TextStyle(color: Colors.white)),
                                  ),
                                ],
                              ),
                            );
                          },
                          onDismissed: (_) async {
                            final dismissedId = item.id;
                            if (dismissedId == null) return;
                            setState(() => _dismissedIds.add(dismissedId));
                            bool deleteSucceeded = false;
                            try {
                              await ref.read(repositoryProvider).deleteInspection(dismissedId);
                              deleteSucceeded = true;
                            } catch (e) {
                              if (mounted) {
                                setState(() => _dismissedIds.remove(dismissedId));
                                ScaffoldMessenger.of(this.context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      isId ? 'Gagal menghapus log: $e' : 'Failed to delete record: $e',
                                    ),
                                    backgroundColor: AppTheme.failRed,
                                  ),
                                );
                              }
                            } finally {
                              if (mounted) {
                                ref.invalidate(statisticsProvider);
                                ref.invalidate(recentInspectionsProvider);
                                ref.invalidate(inspectionsListProvider);
                                ref.invalidate(yieldTrendProvider);
                                if (deleteSucceeded) {
                                  try {
                                    await ref.read(inspectionsListProvider.future);
                                  } catch (_) {}
                                  if (mounted) {
                                    setState(() => _dismissedIds.remove(dismissedId));
                                  }
                                }
                              }
                            }
                          },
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
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                          children: [
                                            Expanded(
                                              child: Text(
                                                '#${item.inspectionCode} • ${item.boardNameFor(locale)}',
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
                                              fontSize: 10,
                                              useIndonesian: isId,
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          summaryLine,
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            color: AppTheme.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          _formatDate(item.createdAt),
                                          style: const TextStyle(
                                            fontSize: 10,
                                            color: AppTheme.textMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: AppTheme.softSkyBorder),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  );
                },
                loading: () => const Center(child: CircularProgressIndicator(color: AppTheme.slateBlue)),
                error: (err, _) => Center(
                  child: Text(isId ? 'Gagal memuat: $err' : 'Failed to load: $err'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterPill(String filterKey, String label, String activeFilter) {
    final isSelected = activeFilter == filterKey;
    return PressableScale(
      onTap: () => ref.read(historyFilterProvider.notifier).setFilter(filterKey),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? AppTheme.slateBlue : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? AppTheme.slateBlue : AppTheme.softSkyBorder,
            width: 1,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
            color: isSelected ? Colors.white : AppTheme.slateBlue,
          ),
        ),
      ),
    );
  }

  String _formatDate(DateTime dt) {
    return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }
}
