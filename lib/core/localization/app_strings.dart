/// Multi-Language Translation Dictionary (English default & Indonesian)
class AppStrings {
  static const Map<String, Map<String, String>> _translations = {
    // APP GENERAL & NAV
    'appName': {
      'en': 'SolderLab',
      'id': 'SolderLab',
    },
    'appSubtitle': {
      'en': 'ELECTRONIC SOLDER INSPECTION & LEARNING',
      'id': 'ASISTEN INSPEKSI & BELAJAR SOLDER ELEKTRONIKA',
    },
    'logoSubtitle': {
      'en': 'SOLDER QUALITY CONTROL',
      'id': 'PENGENDALI MUTU SOLDER',
    },
    'navHome': {
      'en': 'Home',
      'id': 'Beranda',
    },
    'navGuide': {
      'en': 'Guide',
      'id': 'Kamus',
    },
    'navStats': {
      'en': 'Stats',
      'id': 'Statistik',
    },
    'navHistory': {
      'en': 'History',
      'id': 'Riwayat',
    },
    'settingsTooltip': {
      'en': 'Settings',
      'id': 'Pengaturan',
    },
    'systemReady': {
      'en': 'System Ready • Solder Quality Standard',
      'id': 'Sistem Siap Digunakan • Standar Mutu Solder',
    },
    'cancel': {
      'en': 'Cancel',
      'id': 'Batal',
    },
    'save': {
      'en': 'Save',
      'id': 'Simpan',
    },
    'delete': {
      'en': 'Delete',
      'id': 'Hapus',
    },
    'ok': {
      'en': 'OK',
      'id': 'OK',
    },
    'zoom': {
      'en': 'Zoom',
      'id': 'Perbesar',
    },

    // SPLASH SCREEN
    'splashInit': {
      'en': 'Preparing detection modules...',
      'id': 'Menyiapkan modul deteksi...',
    },
    'splashTip1': {
      'en': 'Loading IPC-A-610 solder quality database...',
      'id': 'Memuat basis data standar mutu IPC-A-610...',
    },
    'splashTip2': {
      'en': 'Initializing on-device computer vision engine...',
      'id': 'Menginisialisasi mesin penglihatan komputer...',
    },
    'splashTip3': {
      'en': 'Preparing multi-joint solder detection...',
      'id': 'Menyiapkan modul deteksi multi-titik solder...',
    },
    'splashTip4': {
      'en': 'System ready! Opening SolderLab workbench...',
      'id': 'Sistem siap! Masuk ke meja kerja SolderLab...',
    },
    'loadingSystem': {
      'en': 'Loading System',
      'id': 'Memuat Sistem',
    },
    'splashPrivacy': {
      'en': '100% On-Device AI • Privacy Guaranteed',
      'id': '100% On-Device AI • Privasi Terjamin',
    },

    // PERMISSIONS SCREEN
    'permissionAppBar': {
      'en': 'Device Permissions',
      'id': 'Izin Akses Perangkat',
    },
    'deviceAccessRequired': {
      'en': 'DEVICE ACCESS REQUIRED',
      'id': 'AKSES PERANGKAT DIPERLUKAN',
    },
    'permissionDesc': {
      'en': 'SolderLab only requests camera hardware access to scan PCBs offline within a private app sandbox.',
      'id': 'SolderLab hanya meminta izin kamera untuk memindai PCB secara offline di sandbox privat aplikasi.',
    },
    'cameraPermissionTitle': {
      'en': 'Camera Hardware Access',
      'id': 'Izin Kamera Perangkat',
    },
    'cameraPermissionDesc': {
      'en': 'Used to capture solder joints on circuit boards and inspect multiple pads in real-time.',
      'id': 'Digunakan untuk membidik sambungan solder pada papan PCB dan memeriksa banyak pad secara real-time.',
    },
    'localSandboxTitle': {
      'en': 'Private Offline Sandbox (No Storage Permission)',
      'id': 'Sandbox Privat Offline (Tanpa Izin Penyimpanan)',
    },
    'localSandboxDesc': {
      'en': 'All inspection records, AI weights, and photos stay inside the app sandbox with backup disabled and zero internet access.',
      'id': 'Seluruh data inspeksi, model AI, dan foto tersimpan di sandbox aplikasi tanpa backup cloud dan tanpa akses internet.',
    },
    'privacyGuarantee': {
      'en': 'This application does not run in the background when minimized or closed. All camera feeds and computing processes are automatically released for battery efficiency and privacy.',
      'id': 'Aplikasi tidak berjalan di latar belakang saat diminimalkan atau ditutup. Seluruh proses kamera dan komputasi otomatis dibebaskan demi efisiensi baterai dan privasi.',
    },
    'grantAndContinue': {
      'en': 'GRANT & CONTINUE',
      'id': 'SETUJUI & LANJUTKAN',
    },
    'enableCameraSnack': {
      'en': 'Enable camera access so the solder scanner can operate.',
      'id': 'Aktifkan izin kamera agar pemindai solder dapat berjalan.',
    },
    'cameraDeniedSnack': {
      'en': 'Camera permission denied by Android. Allow camera access to scan PCBs.',
      'id': 'Izin kamera ditolak oleh sistem Android. Izinkan kamera untuk memindai PCB.',
    },

    // DASHBOARD
    'soldyReadyBadge': {
      'en': 'SOLDY AI V7 READY',
      'id': 'SOLDY AI V7 SIAP',
    },
    'soldySummaryBadge': {
      'en': 'SOLDY AI SUMMARY',
      'id': 'RINGKASAN SOLDY AI',
    },
    'scanNewBoard': {
      'en': 'Scan New Board',
      'id': 'Scan Papan Baru',
    },
    'boardsInspected': {
      'en': 'BOARDS INSPECTED',
      'id': 'PAPAN DIPERIKSA',
    },
    'boardSuffix': {
      'en': ' Boards',
      'id': ' Papan',
    },
    'accumulatedBoards': {
      'en': 'Completed board runs',
      'id': 'Akumulasi uji modul',
    },
    'solderJoints': {
      'en': 'SOLDER JOINTS',
      'id': 'SAMBUNGAN SOLDER',
    },
    'jointSuffix': {
      'en': ' Joints',
      'id': ' Kaki',
    },
    'padsEvaluated': {
      'en': 'Pads evaluated',
      'id': 'Titik pad dievaluasi',
    },
    'yieldRateLabel': {
      'en': 'Optimal Rate: ',
      'id': 'Tingkat Kerapian: ',
    },
    'noDefectsLogged': {
      'en': 'No defects recorded yet',
      'id': 'Belum ada cacat tercatat',
    },
    'dailyQualityTrend': {
      'en': 'DAILY QUALITY TREND',
      'id': 'TREN MUTU HARIAN',
    },
    'dayOne': {
      'en': 'Day 1',
      'id': 'Hari ke-1',
    },
    'daysSuffix': {
      'en': ' Days',
      'id': ' Hari',
    },
    'sparklineNeed2Days': {
      'en': 'Need at least 2 days of data for trend',
      'id': 'Butuh minimal 2 hari data untuk tren',
    },
    'startNewInspection': {
      'en': 'Start New Solder Inspection',
      'id': 'Mulai Pemeriksaan Solder Baru',
    },
    'recentInspections': {
      'en': 'RECENT INSPECTIONS',
      'id': 'RIWAYAT PEMERIKSAAN TERKINI',
    },
    'viewAllArrow': {
      'en': 'View All →',
      'id': 'Lihat Semua →',
    },
    'noHistoryYet': {
      'en': 'No inspection records saved yet.\nTap the button above to start your first PCB scan.',
      'id': 'Belum ada data pemeriksaan tersimpan.\nKetuk tombol di atas untuk memulai pemindaian pertama.',
    },
    'passLabel': {
      'en': 'PASS',
      'id': 'LULUS',
    },
    'failLabel': {
      'en': 'REWORK',
      'id': 'REWORK',
    },
    'reviewLabel': {
      'en': 'REVIEW',
      'id': 'TINJAU',
    },

    // WORKSTATION SETUP
    'workstationSetupTitle': {
      'en': 'Workbench Setup',
      'id': 'Persiapan Meja Solder',
    },
    'soldyPrescanBadge': {
      'en': 'SOLDY PRE-SCAN GUIDE',
      'id': 'PANDUAN SOLDY SEBELUM MEMBIDIK',
    },
    'pcbModuleType': {
      'en': 'PCB MODULE TYPE',
      'id': 'PILIHAN MODUL PCB',
    },
    'angleLightingChecklist': {
      'en': 'ANGLE & LIGHTING CHECKLIST',
      'id': 'CHECKLIST SUDUT & PENCAHAYAAN',
    },
    'checkAngleTitle': {
      'en': 'Camera Perpendicular (90°)',
      'id': 'Sudut Kamera Tegak Lurus (90°)',
    },
    'checkAngleDesc': {
      'en': 'Hold lens directly above the PCB parallel to the solder surface.',
      'id': 'Posisikan lensa tepat di atas papan PCB sejajar bidang permukaan solder.',
    },
    'checkLightTitle': {
      'en': 'Even Lighting (No Glare)',
      'id': 'Pencahayaan Merata (Tanpa Silau)',
    },
    'checkLightDesc': {
      'en': 'Use neutral white bench light; avoid harsh shadows and specular glare.',
      'id': 'Gunakan lampu meja putih netral, hindari bayangan tajam & pantulan kilau timah.',
    },
    'checkLensTitle': {
      'en': 'Clean & Dust-Free Lens',
      'id': 'Lensa Bersih & Bebas Debu',
    },
    'checkLensDesc': {
      'en': 'Ensure camera glass is free of solder flux fume residue.',
      'id': 'Pastikan kaca kamera tidak terkena residu asap pasta flux solder.',
    },
    'checkStableTitle': {
      'en': 'PCB Stable & Flat',
      'id': 'Papan Sirkuit Stabil & Rata',
    },
    'checkStableDesc': {
      'en': 'Place PCB on a holder or anti-static mat to prevent blur during scan.',
      'id': 'Letakkan PCB di atas holder / mat antistatis agar tidak goyang saat scan.',
    },
    'startSolderInspection': {
      'en': 'Start Solder Inspection',
      'id': 'Mulai Pemeriksaan Solder',
    },

    // CAMERA SCAN & PRE-CAPTURE
    'multiJointMode': {
      'en': 'Scan Multi-Solder PCB',
      'id': 'Pindai Multi-Solder PCB',
    },
    'singleMacroMode': {
      'en': 'Macro Joint Inspection',
      'id': 'Scan Makro Sambungan',
    },
    'multiInstruction': {
      'en': 'Point camera at the PCB solder side. Soldy detects joints automatically.',
      'id': 'Arahkan kamera ke area sambungan solder PCB. Sistem mendeteksi multi-titik otomatis.',
    },
    'macroInstruction': {
      'en': 'Center one solder joint or pad inside the guide box.',
      'id': 'Pusatkan satu kaki komponen/pad solder pada kotak panduan.',
    },
    'analyzingJoints': {
      'en': 'Analyzing Solder Joints...',
      'id': 'Menganalisis Titik Solder Elektronika...',
    },
    'hudLightOk': {
      'en': 'Light: OK',
      'id': 'Cahaya: OK',
    },
    'hudLightDark': {
      'en': 'Dark',
      'id': 'Gelap',
    },
    'hudLightGlare': {
      'en': 'Glare',
      'id': 'Silau',
    },
    'hudFocusSharp': {
      'en': 'Focus: Sharp',
      'id': 'Fokus: Tajam',
    },
    'hudFocusBlur': {
      'en': 'Blurry',
      'id': 'Buram',
    },
    'hudPadsSuffix': {
      'en': 'Pads',
      'id': 'Solder Pad',
    },
    'statusNoSolder': {
      'en': 'No solder joints detected in frame.',
      'id': 'Belum terdeteksi sambungan solder.',
    },
    'retakeNeeded': {
      'en': 'Photo Needs Retake',
      'id': 'Foto Perlu Diulang',
    },
    'retakeButton': {
      'en': 'RETAKE',
      'id': 'AMBIL ULANG',
    },
    'turnOnFlash': {
      'en': 'TURN ON FLASH',
      'id': 'NYALAKAN FLASH',
    },
    'cameraNotFoundTitle': {
      'en': 'Camera Not Found',
      'id': 'Kamera Tidak Ditemukan',
    },
    'cameraNotFoundMsg': {
      'en': 'No camera hardware detected on this device.',
      'id': 'Tidak ada perangkat kamera yang terdeteksi.',
    },
    'cameraInitFailedTitle': {
      'en': 'Camera Initialization Failed',
      'id': 'Inisialisasi Kamera Gagal',
    },
    'analysisFailedTitle': {
      'en': 'Analysis Failed',
      'id': 'Analisis Gagal',
    },
    'reworkBannerPrefix': {
      'en': 'REWORK RESCAN • PARENT #',
      'id': 'FOTO ULANG REWORK • INDUK #',
    },
    'adviceDark': {
      'en': 'Tip: Tap the lightning icon at the top right to enable the camera flash.',
      'id': 'Saran: Tekan tombol petir di pojok kanan atas untuk mengaktifkan lampu flash.',
    },
    'adviceBlur': {
      'en': 'Tip: Hold your phone steady with both hands at 7–10 cm from the PCB.',
      'id': 'Saran: Tahan smartphone dengan kedua tangan dan jaga jarak lensa sekitar 7-10 cm.',
    },
    'adviceNoSolder': {
      'en': 'Tip: Point the lens perpendicular to the solder side of the PCB pads.',
      'id': 'Saran: Arahkan lensa kamera tegak lurus pada sisi bawah PCB tempat kaki komponen disolder.',
    },

    // JOINT REVIEW SCREEN
    'confirmJointsTitle': {
      'en': 'Confirm Solder Points',
      'id': 'Konfirmasi Titik Solder',
    },
    'resetPoints': {
      'en': 'Reset Points',
      'id': 'Reset Titik',
    },
    'reviewBannerHint': {
      'en': 'Tap a reticle to remove it, or tap an empty solder pad to add a target.',
      'id': 'Ketuk titik untuk menghapus, ketuk area solder kosong untuk menambah target.',
    },
    'addMinOneJoint': {
      'en': 'Add at least 1 solder point before starting analysis.',
      'id': 'Tambahkan minimal 1 titik solder sebelum analisis.',
    },
    'soldyAnalyzingTitle': {
      'en': 'SOLDY AI ANALYZING JOINTS...',
      'id': 'SOLDY AI MENGANALISIS SOLDER...',
    },
    'pointsCompleted': {
      'en': 'Points Completed',
      'id': 'Titik Selesai',
    },
    'startQualityEval': {
      'en': 'Start Quality Evaluation',
      'id': 'Mulai Evaluasi Mutu',
    },
    'imageLoadFailed': {
      'en': 'Unable to load captured PCB image.',
      'id': 'Gagal memuat citra PCB hasil tangkapan.',
    },

    // INSPECTION RESULT & DETAIL
    'inspectionResultTitle': {
      'en': 'Solder Inspection Results',
      'id': 'Hasil Pemeriksaan Solder',
    },
    'inspectionDetailTitle': {
      'en': 'Inspection Details',
      'id': 'Detail Pemeriksaan',
    },
    'inspectionNotFound': {
      'en': 'Inspection record not found.',
      'id': 'Data inspeksi tidak ditemukan.',
    },
    'inspectionUnavailable': {
      'en': 'Inspection data is unavailable.',
      'id': 'Data pemeriksaan tidak tersedia.',
    },
    'saveSuccessSnack': {
      'en': 'Inspection saved to local SQLite database.',
      'id': 'Pemeriksaan berhasil disimpan ke basis data SQLite lokal.',
    },
    'saveFailSnack': {
      'en': 'Failed to save inspection',
      'id': 'Gagal menyimpan pemeriksaan',
    },
    'exportPdfTooltip': {
      'en': 'Export PDF',
      'id': 'Ekspor PDF',
    },
    'sharePdfTitle': {
      'en': 'Share SolderLab PDF Report',
      'id': 'Bagikan Laporan PDF SolderLab',
    },
    'openingPdfShare': {
      'en': 'Opening PDF share / save sheet...',
      'id': 'Membuka pilihan bagikan/simpan PDF...',
    },
    'pdfCreated': {
      'en': 'PDF report created',
      'id': 'PDF berhasil dibuat',
    },
    'exportFailed': {
      'en': 'Export failed',
      'id': 'Ekspor gagal',
    },
    'passHeadline': {
      'en': 'Standard Passed: Optimal Solder',
      'id': 'Lulus Standar: Solder Optimal',
    },
    'uncertainHeadline': {
      'en': 'Manual Verification Needed',
      'id': 'Perlu Verifikasi Manual',
    },
    'soldyAnalysisBadge': {
      'en': 'SOLDY AI ANALYSIS',
      'id': 'ANALISIS SOLDY AI',
    },
    'soldyAuditBadge': {
      'en': 'SOLDY AUDIT NOTES',
      'id': 'CATATAN AUDIT SOLDY',
    },
    'totalPointsBox': {
      'en': 'TOTAL JOINTS',
      'id': 'TOTAL TITIK',
    },
    'padsInspectedSub': {
      'en': 'Pads inspected',
      'id': 'Kaki diperiksa',
    },
    'optimalBox': {
      'en': 'OPTIMAL',
      'id': 'OPTIMAL',
    },
    'reworkBox': {
      'en': 'REWORK',
      'id': 'PERLU REWORK',
    },
    'needsFixSub': {
      'en': 'Needs rework',
      'id': 'Perlu perbaikan',
    },
    'zeroDefectsSub': {
      'en': 'Zero defects',
      'id': 'Nol defek',
    },
    'reworkSectionTitle': {
      'en': 'JOINTS REQUIRING REWORK',
      'id': 'TITIK SAMBUNGAN PERLU REWORK',
    },
    'allJointsSectionTitle': {
      'en': 'ALL SOLDER JOINTS BREAKDOWN',
      'id': 'RINCIAN SEMUA SAMBUNGAN',
    },
    'detailJointsSectionTitle': {
      'en': 'SOLDER JOINT DETAILS (TAP TO OVERRIDE)',
      'id': 'RINCIAN SAMBUNGAN SOLDER (KETUK KOREKSI)',
    },
    'reverifyTitle': {
      'en': 'RE-VERIFICATION PROCEDURE',
      'id': 'PROSEDUR VERIFIKASI ULANG',
    },
    'reverifyBody': {
      'en': 'After reworking the joints above, clean residual flux with isopropyl alcohol (IPA) and re-scan the board to verify quality conformance.',
      'id': 'Setelah menyolder ulang titik di atas, bersihkan residu pasta flux dengan alkohol isopropil (IPA) lalu lakukan foto ulang untuk memastikan akseptansi mutu.',
    },
    'scanOtherBoard': {
      'en': 'Scan Another',
      'id': 'Foto PCB Lain',
    },
    'reworkRescanBtn': {
      'en': 'Rework Scan',
      'id': 'Scan Rework',
    },
    'saveToLog': {
      'en': 'Save to Log',
      'id': 'Simpan ke Log',
    },
    'saved': {
      'en': 'Saved',
      'id': 'Tersimpan',
    },
    'saving': {
      'en': 'Saving...',
      'id': 'Menyimpan...',
    },
    'tapToOverride': {
      'en': 'Tap to verify / override status',
      'id': 'Ketuk untuk verifikasi / koreksi status',
    },
    'reworkThisBoard': {
      'en': 'Re-scan / Rework This Board',
      'id': 'Foto Ulang / Rework Solder Ini',
    },

    // IPC STANDARD GUIDE
    'ipcTitle': {
      'en': 'Solder Standards Guide',
      'id': 'Kamus Standar Solder',
    },
    'ipcSubtitle': {
      'en': 'Visual quality acceptance criteria & solder defect taxonomy',
      'id': 'Kriteria visual mutu ideal & klasifikasi cacat solder',
    },
    'ipcPassBadge': {
      'en': '[QUALITY BENCHMARK] Ideal Concave Fillet',
      'id': '[ACUAN MUTU] Fillet Cekung Sempurna',
    },
    'ipcPassDesc': {
      'en': 'Bright concave meniscus with < 90° wetting contact angle. Solder wets copper pad and lead uniformly 360° without excess blobs.',
      'id': 'Meniskus cekung mengilap dengan sudut kontak wetting < 90°. Timah membasahi pad tembaga dan kaki komponen secara merata 360° tanpa gumpalan.',
    },
    'ipcPassFooter': {
      'en': 'Ideal acceptance criterion for long-term circuit reliability.',
      'id': 'Kriteria akseptansi ideal untuk integritas sirkuit jangka panjang.',
    },
    'ipcClassSection': {
      'en': 'ELECTRONIC SOLDER DEFECT TAXONOMY',
      'id': 'KLASIFIKASI CACAT SOLDER ELEKTRONIKA',
    },
    'ipcFooterNote': {
      'en': 'Referenced from international IPC-A-610 Class 2 standards for commercial electronics assembly reliability.',
      'id': 'Mengacu pada standar internasional IPC-A-610 Kelas 2 untuk keandalan perakitan elektronik komersial.',
    },

    // STATISTICS
    'statisticsTitle': {
      'en': 'Solder Defect Distribution',
      'id': 'Distribusi Defek Solder',
    },
    'statisticsSubtitle': {
      'en': 'Pareto defect breakdown & technician rework priority',
      'id': 'Analisis Pareto cacat sambungan solder & prioritas tindakan teknisi',
    },
    'paretoBadge': {
      'en': 'SOLDY PARETO INSIGHT',
      'id': 'INSIGHT PARETO SOLDY',
    },
    'defectDistributionTitle': {
      'en': 'IPC-A-610 DEFECT DISTRIBUTION (D1 - D5)',
      'id': 'DISTRIBUSI CACAT IPC-A-610 (D1 - D5)',
    },
    'totalDefectsTitle': {
      'en': 'TOTAL DEFECTS',
      'id': 'TOTAL CACAT',
    },
    'accumulatedNonConf': {
      'en': 'Accumulated non-conformance',
      'id': 'Akumulasi non-conformance',
    },
    'vitalFewDesc': {
      'en': 'Dominant top 2 defect classes',
      'id': 'Dominasi 2 tipe defek utama',
    },
    'openIpcGuide': {
      'en': 'Open Solder Standards Guide',
      'id': 'Buka Kamus Standar Solder',
    },

    // HISTORY
    'historyTitle': {
      'en': 'Inspection History',
      'id': 'Riwayat Pemeriksaan',
    },
    'historySubtitle': {
      'en': 'Solder QC audit log & technician practice records',
      'id': 'Log audit mutu solder & rekam jejak latihan teknisi',
    },
    'exportAllCsvTooltip': {
      'en': 'Export All History (CSV)',
      'id': 'Ekspor Semua Riwayat (CSV)',
    },
    'noHistoryToExport': {
      'en': 'No inspection history available to export.',
      'id': 'Tidak ada riwayat untuk diekspor.',
    },
    'shareCsvTitle': {
      'en': 'Share SolderLab History (CSV)',
      'id': 'Bagikan Riwayat SolderLab (CSV)',
    },
    'searchHistoryHint': {
      'en': 'Search QC code, board type (SMD, General), or notes...',
      'id': 'Cari kode QC, jenis papan (SMD, Umum), atau catatan...',
    },
    'filterAll': {
      'en': 'All',
      'id': 'Semua',
    },
    'emptyHistoryBadge': {
      'en': 'EMPTY HISTORY',
      'id': 'RIWAYAT KOSONG',
    },
    'deleteHistoryTitle': {
      'en': 'Delete Record?',
      'id': 'Hapus Riwayat?',
    },

    // SETTINGS
    'settingsTitle': {
      'en': 'Settings & Profile',
      'id': 'Pengaturan & Profil',
    },
    'workstationRole': {
      'en': 'Offline PCB Solder QC Workstation',
      'id': 'Workstation QC Solder PCB (Offline)',
    },
    'editWorkstationTooltip': {
      'en': 'Edit Workstation Name',
      'id': 'Ubah Nama Workstation',
    },
    'operatorDialogTitle': {
      'en': 'Operator / Workstation Name',
      'id': 'Nama Operator / Workstation',
    },
    'operatorDialogHint': {
      'en': 'e.g. Assembly Bench 01',
      'id': 'Mis. Meja Perakitan 01',
    },
    'languageSection': {
      'en': 'LANGUAGE / BAHASA',
      'id': 'PENGATURAN BAHASA / LANGUAGE',
    },
    'englishOption': {
      'en': 'English',
      'id': 'English',
    },
    'englishSubtitle': {
      'en': 'Default international technical standard format',
      'id': 'Format standar teknis internasional (Default)',
    },
    'indonesianOption': {
      'en': 'Bahasa Indonesia',
      'id': 'Bahasa Indonesia',
    },
    'indonesianSubtitle': {
      'en': 'Official Indonesian technical terms and IPC standard guide',
      'id': 'Format resmi istilah teknis dan panduan IPC',
    },
    'aiParamsSection': {
      'en': 'ON-DEVICE AI DETECTION PARAMETERS',
      'id': 'PARAMETER DETEKSI AI ON-DEVICE',
    },
    'confidenceLabel': {
      'en': 'Confidence Threshold',
      'id': 'Ambang Keyakinan (Confidence)',
    },
    'blurLabel': {
      'en': 'Sharpness Threshold (Blur)',
      'id': 'Ambang Ketajaman (Laplacian Blur)',
    },
    'storageSection': {
      'en': 'LOCAL STORAGE & CACHE',
      'id': 'PENYIMPANAN & CACHE LOKAL',
    },
    'clearBtn': {
      'en': 'Clear',
      'id': 'Bersihkan',
    },
    'processingBtn': {
      'en': 'Clearing...',
      'id': 'Proses...',
    },
    'permissionsSection': {
      'en': 'DEVICE ACCESS PERMISSIONS',
      'id': 'IZIN AKSES PERANGKAT',
    },
    'opticalMacroCam': {
      'en': 'Macro Optical Camera',
      'id': 'Kamera Optik Makro',
    },
    'storageSqlite': {
      'en': 'Local Sandbox & SQLite',
      'id': 'Penyimpanan & SQLite',
    },
    'permGranted': {
      'en': 'Granted',
      'id': 'Diizinkan',
    },
    'permPending': {
      'en': 'Required',
      'id': 'Perlu Izin',
    },
    'settingsFooterSub': {
      'en': 'On-Device Electronics Solder Quality Control System',
      'id': 'Sistem Kendali Mutu Solder Elektronika On-Device',
    },
  };

  /// Ambil string terjemahan berdasarkan key dan locale code ('en' atau 'id')
  static String tr(String key, String locale) {
    final entry = _translations[key];
    if (entry == null) return key;
    return entry[locale] ?? entry['en'] ?? key;
  }

  /// Terjemahan nama kategori/cacat berdasarkan kode kelas IPC
  static String defectName(String code, String locale, {String? fallback}) {
    final bool isId = locale == 'id';
    switch (code) {
      case 'PASS_NORMAL':
        return isId ? 'Sambungan Solder Normal' : 'Normal Solder Joint';
      case 'D1_BRIDGE':
        return isId ? 'Jembatan Solder (Bridge)' : 'Solder Bridging';
      case 'D2_COLD':
        return isId ? 'Solder Dingin (Cold Joint)' : 'Cold / Disturbed Solder';
      case 'D3_INSUFFICIENT':
        return isId ? 'Kurang Timah (Insufficient)' : 'Insufficient Wetting / Solder';
      case 'D4_EXCESS':
        return isId ? 'Kelebihan Timah (Excess)' : 'Excess Solder';
      case 'D5_PINHOLE':
        return isId ? 'Rongga Udara / Pinhole' : 'Pin Holes / Blow Holes';
      case 'NON_SOLDER':
        return isId ? 'Objek Non-Solder' : 'Non-Solder Object';
      default:
        return fallback ?? code;
    }
  }

  /// Saran perbaikan spesifik berdasarkan kode cacat dan bahasa
  static String reworkAdvice(String? defectCode, bool isPass, String locale) {
    final bool isId = locale == 'id';
    if (isPass) {
      return isId
          ? 'Permukaan timah mengilap & membasahi pad dengan sempurna.'
          : 'Bright concave solder surface with clean 360° pad wetting.';
    }
    switch (defectCode) {
      case 'D1_BRIDGE':
        return isId
            ? 'Tindakan: Gunakan desoldering wick / penyedot timah untuk memisahkan timah yang menyatu.'
            : 'Action: Use fluxed desoldering wick or a solder sucker to clear the bridge.';
      case 'D2_COLD':
        return isId
            ? 'Tindakan: Beri sedikit pasta flux lalu panaskan pad selama 2-3 detik hingga timah mengalir rata.'
            : 'Action: Apply flux paste and reflow pad + lead for 2-3s until solder flows smoothly.';
      case 'D3_INSUFFICIENT':
        return isId
            ? 'Tindakan: Tambahkan sedikit timah 0.8mm berinti flux dan panaskan pad selama 1 detik.'
            : 'Action: Add a touch of 0.8mm rosin-core solder wire and heat pad for 1s.';
      case 'D4_EXCESS':
        return isId
            ? 'Tindakan: Sentuh mata solder hangat ke pad dan serap timah berlebih menggunakan copper wick.'
            : 'Action: Touch heated tip with fluxed copper wick to draw away excess solder.';
      case 'D5_PINHOLE':
        return isId
            ? 'Tindakan: Oleskan flux dan panaskan ulang titik berongga agar gas keluar sebelum membeku.'
            : 'Action: Apply flux and reflow the joint so trapped gas escapes before solidifying.';
      default:
        return isId
            ? 'Tindakan: Lakukan solder ulang sesuai kriteria IPC-A-610.'
            : 'Action: Reflow or inspect joint manually against IPC-A-610 criteria.';
    }
  }
}
