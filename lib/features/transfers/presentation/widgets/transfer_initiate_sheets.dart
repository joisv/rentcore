part of '../transfers_screen.dart';

class _InitiateTransferForm extends ConsumerStatefulWidget {
  final VoidCallback onSuccess;

  const _InitiateTransferForm({required this.onSuccess});

  @override
  ConsumerState<_InitiateTransferForm> createState() => _InitiateTransferFormState();
}

class _InitiateTransferFormState extends ConsumerState<_InitiateTransferForm> {
  int? _selectedSourceBranchId;
  Map<String, dynamic>? _selectedAsset;
  int? _selectedDestinationAffiliateId;
  String? _selectedRecipientId;
  final _notesController = TextEditingController();
  bool _isLoading = false;
  String? _createTransferIdempotencyKey;

  List<Map<String, dynamic>> _recipients = [];
  bool _isLoadingRecipients = false;

  List<Map<String, dynamic>> _extractBusinessBranches(BusinessState bizState) {
    final rawBranches = bizState.currentBusiness?['branches'] as List<dynamic>?;
    return rawBranches
            ?.whereType<Map>()
            .map((b) => Map<String, dynamic>.from(b))
            .where((b) => b['is_active'] != false)
            .toList() ??
        const <Map<String, dynamic>>[];
  }

  @override
  void initState() {
    super.initState();
    final bizState = ref.read(businessProvider);
    if (!bizState.isConsolidated) {
      _selectedSourceBranchId = bizState.activeBranchId;
    }
  }

  Future<void> _loadRecipients(int branchId) async {
    setState(() {
      _isLoadingRecipients = true;
      _recipients = [];
      _selectedRecipientId = null;
    });

    try {
      final repo = ref.read(transferRepositoryProvider);
      final recipients = await repo.fetchRecipients(branchId);
      if (mounted) {
        setState(() {
          _recipients = recipients;
          _isLoadingRecipients = false;
          if (_recipients.length == 1) {
            _selectedRecipientId = _recipients.first['id']?.toString();
          }
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingRecipients = false);
    }
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  InputDecoration _buildInputDecoration({String? hintText}) {
    const defaultBorder = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(12)),
      borderSide: BorderSide(color: Color(0xFFE2E8F0), width: 1),
    );
    const focusedBorder = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(12)),
      borderSide: BorderSide(color: Color(0xFF0F172A), width: 1.5),
    );
    const errorBorder = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(12)),
      borderSide: BorderSide(color: AppColors.danger, width: 1),
    );
    const focusedErrorBorder = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(12)),
      borderSide: BorderSide(color: AppColors.danger, width: 1.5),
    );

    return InputDecoration(
      hintText: hintText,
      hintStyle: const TextStyle(
        color: Color(0xFF94A3B8),
        fontSize: 14,
        fontWeight: FontWeight.w400,
      ),
      filled: true,
      fillColor: const Color(0xFFF8FAFC),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: defaultBorder,
      enabledBorder: defaultBorder,
      focusedBorder: focusedBorder,
      errorBorder: errorBorder,
      focusedErrorBorder: focusedErrorBorder,
    );
  }

  Widget _buildFieldLabel(String label) {
    return Text(
      label,
      style: const TextStyle(
        fontWeight: FontWeight.w600,
        fontSize: 13,
        color: Color(0xFF334155),
      ),
    );
  }

  Widget _buildEmptyFieldBox(String message, {Color textColor = const Color(0xFF64748B)}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0), width: 1),
      ),
      child: Text(
        message,
        style: TextStyle(color: textColor, fontSize: 13),
      ),
    );
  }

  Widget _buildUnitPickerTrigger({
    required BuildContext context,
    required int? branchId,
    required String branchName,
  }) {
    final selected = _selectedAsset;
    final model = selected?['model'] as Map<String, dynamic>?;
    final isEnabled = branchId != null;
    final placeholder = isEnabled
        ? 'Pilih Perangkat...'
        : 'Pilih cabang asal terlebih dahulu.';

    return Semantics(
      button: true,
      enabled: isEnabled,
      label: selected == null ? placeholder : 'Ganti unit terpilih',
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.control),
          border: Border.all(color: AppColors.hairlineBorder, width: 1),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: const Key('transfer_asset_picker_trigger'),
            borderRadius: BorderRadius.circular(AppRadius.control),
            onTap: isEnabled
                ? () async {
                    final picked =
                        await showModalBottomSheet<Map<String, dynamic>>(
                          context: context,
                          isScrollControlled: true,
                          useSafeArea: true,
                          backgroundColor: AppColors.canvas,
                          shape: const RoundedRectangleBorder(
                            borderRadius: BorderRadius.vertical(
                              top: Radius.circular(AppRadius.sheet),
                            ),
                          ),
                          builder: (_) => _TransferUnitPickerSheet(
                            branchId: branchId,
                            branchName: branchName,
                            selectedAssetId: selected?['id'] as int?,
                          ),
                        );
                    if (!mounted || picked == null) return;
                    setState(() => _selectedAsset = picked);
                  }
                : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              child: Row(
                children: [
                  Expanded(
                    child: selected == null
                        ? Text(
                            placeholder,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w400,
                              color: AppColors.inkMuted,
                            ),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                model?['name']?.toString() ?? 'Unit Inventaris',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.inkPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text.rich(
                                TextSpan(
                                  children: [
                                    const TextSpan(text: 'Kode: '),
                                    TextSpan(
                                      text:
                                          selected['asset_code']?.toString() ??
                                          '-',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontFeatures: [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                    const TextSpan(text: ' • SN: '),
                                    TextSpan(
                                      text:
                                          selected['serial_number']
                                              ?.toString() ??
                                          '-',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontFeatures: [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.inkSecondary,
                                ),
                              ),
                            ],
                          ),
                  ),
                  if (selected != null) ...[
                    const SizedBox(width: 8),
                    const Text(
                      'Ganti',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.accent,
                      ),
                    ),
                  ],
                  const SizedBox(width: 4),
                  const Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 20,
                    color: AppColors.inkMuted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bizState = ref.watch(businessProvider);
    final businessBranches = _extractBusinessBranches(bizState);
    final needsSourceBranchPicker =
        bizState.isConsolidated && businessBranches.isNotEmpty;

    final destinationsAsync = ref.watch(destinationAffiliatesProvider);
    final effectiveSourceBranchId = needsSourceBranchPicker
        ? _selectedSourceBranchId
        : bizState.activeBranchId;
    final selectedSourceBranch = businessBranches
        .where((b) => parseEntityIntId(b['id']) == effectiveSourceBranchId)
        .firstOrNull;
    final effectiveBranchName = needsSourceBranchPicker
        ? _formatBranchDisplayName(
            selectedSourceBranch?['name']?.toString(),
            fallback: 'Cabang Asal',
          )
        : ((bizState.activeBranchName ?? '').trim().isNotEmpty
              ? bizState.activeBranchName!.trim()
              : 'Cabang Aktif');
    final bool isFormValid = !_isLoading &&
        (!needsSourceBranchPicker || _selectedSourceBranchId != null) &&
        _selectedAsset != null &&
        _selectedDestinationAffiliateId != null &&
        _selectedRecipientId != null;

    return SingleChildScrollView(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 12,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Drag handle
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFCBD5E1),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Sheet Header
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Kirim Unit Antar Cabang',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 18,
                        color: Color(0xFF0F172A),
                        letterSpacing: -0.3,
                      ),
                    ),
                    SizedBox(height: 3),
                    Text(
                      'Pindahkan unit siap sewa ke cabang tujuan',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Material(
                color: const Color(0xFFF1F5F9),
                shape: const CircleBorder(),
                child: InkWell(
                  key: const Key('close_transfer_sheet_button'),
                  customBorder: const CircleBorder(),
                  onTap: () => Navigator.pop(context),
                  child: const SizedBox(
                    width: 32,
                    height: 32,
                    child: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: Color(0xFF475569),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Source Branch Selector (Required in Consolidated / "Semua Cabang" mode)
          if (needsSourceBranchPicker) ...[
            BranchTargetDropdown(
              dropdownKey: const Key('transfer_source_branch_dropdown'),
              label: 'Dari Cabang (Cabang Asal) *',
              hintText: 'Pilih Cabang Asal...',
              branches: businessBranches,
              selectedBranchId: _selectedSourceBranchId,
              onChanged: (val) {
                setState(() {
                  _selectedSourceBranchId = val;
                  _selectedAsset = null;
                  if (_selectedDestinationAffiliateId == val) {
                    _selectedDestinationAffiliateId = null;
                    _recipients = [];
                    _selectedRecipientId = null;
                  }
                });
              },
            ),
            const SizedBox(height: 16),
          ],

          // Asset Selector
          _buildFieldLabel('Pilih Unit Siap Sewa'),
          const SizedBox(height: 6),
          _buildUnitPickerTrigger(
            context: context,
            branchId: effectiveSourceBranchId,
            branchName: effectiveBranchName,
          ),
          const SizedBox(height: 16),

          // Destination Branch Selector
          _buildFieldLabel('Cabang Tujuan'),
          const SizedBox(height: 6),
          destinationsAsync.when(
            loading: () => const Center(
              child: Padding(
                padding: EdgeInsets.all(12),
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
            error: (err, _) => Text(
              'Gagal memuat cabang tujuan: $err',
              style: const TextStyle(color: AppColors.danger, fontSize: 12),
            ),
            data: (destinations) {
              final filteredDestinations = destinations.where((branch) {
                final bId = branch['id'] is int
                    ? branch['id'] as int
                    : int.tryParse(branch['id']?.toString() ?? '');
                return effectiveSourceBranchId == null ||
                    bId != effectiveSourceBranchId;
              }).toList();
              if (filteredDestinations.isEmpty) {
                return _buildEmptyFieldBox('Tidak ada cabang tujuan lain yang aktif.');
              }
              final effectiveDestId = filteredDestinations.any(
                (b) =>
                    (b['id'] is int
                        ? b['id'] as int
                        : int.tryParse(b['id']?.toString() ?? '')) ==
                    _selectedDestinationAffiliateId,
              )
                  ? _selectedDestinationAffiliateId
                  : null;
              return DropdownButtonFormField<int>(
                key: const Key('transfer_destination_dropdown'),
                initialValue: effectiveDestId,
                isExpanded: true,
                dropdownColor: Colors.white,
                icon: const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: Color(0xFF64748B),
                  size: 20,
                ),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF0F172A),
                ),
                decoration: _buildInputDecoration(hintText: 'Pilih Cabang Tujuan...'),
                items: filteredDestinations.map((branch) {
                  return DropdownMenuItem<int>(
                    value: branch['id'] as int,
                    child: Text(
                      '${_formatBranchDisplayName(branch['name']?.toString(), fallback: '-')} (${branch['code']})',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFF0F172A),
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  );
                }).toList(),
                onChanged: (val) {
                  setState(() => _selectedDestinationAffiliateId = val);
                  if (val != null) {
                    _loadRecipients(val);
                  }
                },
              );
            },
          ),

          // Recipient Selector
          if (_selectedDestinationAffiliateId != null) ...[
            const SizedBox(height: 16),
            _buildFieldLabel('Staf Penerima di Cabang Tujuan'),
            const SizedBox(height: 6),
            if (_isLoadingRecipients)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              )
            else if (_recipients.isEmpty)
              _buildEmptyFieldBox(
                'Belum ada staf yang terdaftar di cabang tujuan ini.',
                textColor: AppColors.danger,
              )
            else
              DropdownButtonFormField<String>(
                key: const Key('transfer_recipient_dropdown'),
                initialValue: _selectedRecipientId,
                isExpanded: true,
                dropdownColor: Colors.white,
                icon: const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: Color(0xFF64748B),
                  size: 20,
                ),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF0F172A),
                ),
                decoration: _buildInputDecoration(hintText: 'Pilih Staf Penerima...'),
                items: _recipients.map((r) {
                  return DropdownMenuItem<String>(
                    value: r['id']?.toString(),
                    child: Text(
                      '${r['name']} (${r['role'] ?? 'staff'})',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFF0F172A),
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  );
                }).toList(),
                onChanged: (val) => setState(() => _selectedRecipientId = val),
              ),
          ],
          const SizedBox(height: 16),

          // Notes
          _buildFieldLabel('Catatan Mutasi (Opsional)'),
          const SizedBox(height: 6),
          TextField(
            key: const Key('transfer_notes_field'),
            controller: _notesController,
            maxLines: 2,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: Color(0xFF0F172A),
            ),
            decoration: _buildInputDecoration(
              hintText: 'Misal: Kebutuhan lonjakan sewa akhir pekan...',
            ),
          ),
          const SizedBox(height: 24),

          // Submit Button
          SizedBox(
            height: 48,
            width: double.infinity,
            child: ElevatedButton(
              key: const Key('transfer_submit_button'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0F172A),
                foregroundColor: Colors.white,
                disabledBackgroundColor: const Color(0xFFF1F5F9),
                disabledForegroundColor: const Color(0xFF94A3B8),
                elevation: 0,
                minimumSize: const Size(double.infinity, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: isFormValid
                      ? BorderSide.none
                      : const BorderSide(color: Color(0xFFE2E8F0), width: 1),
                ),
              ),
              onPressed: !isFormValid
                  ? null
                  : () async {
                      setState(() => _isLoading = true);
                      final messenger = ScaffoldMessenger.of(context);
                      _createTransferIdempotencyKey ??=
                          IdempotencyHelper.generateUuidV4();
                      try {
                        final repo = ref.read(transferRepositoryProvider);
                        await repo.createTransfer(
                          assetId: _selectedAsset!['id'] as int,
                          fromBranchId: effectiveSourceBranchId,
                          toAffiliateId: _selectedDestinationAffiliateId!,
                          recipientId: _selectedRecipientId!,
                          notes: _notesController.text.trim(),
                          idempotencyKey: _createTransferIdempotencyKey,
                        );
                        _createTransferIdempotencyKey = null;
                        if (!mounted) return;
                        widget.onSuccess();
                      } catch (e) {
                        if (mounted) {
                          setState(() => _isLoading = false);
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text(
                                ApiClient.extractErrorMessage(
                                  e,
                                  fallback: 'Gagal inisiasi mutasi.',
                                ),
                              ),
                              backgroundColor: AppColors.danger,
                            ),
                          );
                        }
                      }
                    },
              child: _isLoading
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                    )
                  : const Text(
                      'Konfirmasi & Kirim Unit',
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

const int _transferUnitPageSize = 30;

class _TransferUnitPickerSheet extends ConsumerStatefulWidget {
  final int branchId;
  final String branchName;
  final int? selectedAssetId;

  const _TransferUnitPickerSheet({
    required this.branchId,
    required this.branchName,
    this.selectedAssetId,
  });

  @override
  ConsumerState<_TransferUnitPickerSheet> createState() =>
      _TransferUnitPickerSheetState();
}

class _TransferUnitPickerSheetState
    extends ConsumerState<_TransferUnitPickerSheet> {
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();
  final _debouncer = DebouncedSearchController(
    delay: const Duration(milliseconds: 300),
  );

  List<Map<String, dynamic>> _units = [];
  int _page = 0;
  int _total = 0;
  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _hasMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _fetch(reset: true);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _searchController.dispose();
    _debouncer.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.maxScrollExtent - position.pixels <= 200) {
      _loadMore();
    }
  }

  void _loadMore() {
    if (_hasMore && !_isLoading && !_isLoadingMore) {
      _fetch(reset: false);
    }
  }

  Future<void> _fetch({
    required bool reset,
    String? search,
    CancelToken? cancelToken,
  }) async {
    final query = (search ?? _searchController.text).trim();
    final token = cancelToken ?? (reset ? _debouncer.nextCancelToken() : null);
    setState(() {
      if (reset) {
        _isLoading = true;
        _error = null;
      } else {
        _isLoadingMore = true;
      }
    });

    try {
      final result = await ref
          .read(bookingRepositoryProvider)
          .fetchReadyAssetsPaginated(
            branchId: widget.branchId,
            search: query.isEmpty ? null : query,
            page: reset ? 1 : _page + 1,
            perPage: _transferUnitPageSize,
            cancelToken: token,
          );
      if (!mounted || (token?.isCancelled ?? false)) return;
      setState(() {
        if (reset) {
          _units = List<Map<String, dynamic>>.from(result.items);
        } else {
          final seenIds = <dynamic>{for (final u in _units) u['id']};
          _units.addAll(
            result.items.where((u) => u['id'] == null || seenIds.add(u['id'])),
          );
        }
        _page = result.currentPage;
        _total = result.total;
        _hasMore = result.hasMore;
        _isLoading = false;
        _isLoadingMore = false;
        _error = null;
      });
    } catch (e) {
      if (DebouncedSearchController.isCancelError(e) || !mounted) return;
      setState(() {
        _error = ApiClient.extractErrorMessage(
          e,
          fallback: 'Gagal memuat unit.',
        );
        _isLoading = false;
        _isLoadingMore = false;
      });
    }
  }

  void _onSearchChanged(String value) {
    _debouncer.run(value, (query, token) {
      if (!mounted) return;
      _fetch(reset: true, search: query, cancelToken: token);
    });
  }

  void _clearSearch() {
    _searchController.clear();
    _debouncer.cancelPending();
    _fetch(reset: true, search: '');
  }

  @override
  Widget build(BuildContext context) {
    final searchValue = _searchController.text.trim();
    final countLabel = _isLoading && _units.isEmpty
        ? 'Memuat unit...'
        : 'Menampilkan ${_units.length} dari $_total unit siap kirim di ${widget.branchName}';

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.8,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Pilih Unit Siap Kirim',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppColors.inkPrimary,
                            letterSpacing: -0.2,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.branchName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppColors.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const Key('transfer_unit_picker_close'),
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: AppColors.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextField(
                key: const Key('transfer_unit_search_field'),
                controller: _searchController,
                onChanged: _onSearchChanged,
                textInputAction: TextInputAction.search,
                style: const TextStyle(
                  fontSize: 13.5,
                  color: AppColors.inkPrimary,
                ),
                decoration: InputDecoration(
                  hintText: 'Cari nama model, kode unit, atau nomor seri...',
                  hintStyle: const TextStyle(
                    fontSize: 13,
                    color: AppColors.inkMuted,
                  ),
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    size: 19,
                    color: AppColors.inkMuted,
                  ),
                  suffixIcon: searchValue.isEmpty
                      ? null
                      : IconButton(
                          key: const Key('transfer_unit_search_clear'),
                          onPressed: _clearSearch,
                          icon: const Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: AppColors.inkMuted,
                          ),
                        ),
                  isDense: true,
                  filled: true,
                  fillColor: AppColors.surface,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.control),
                    borderSide: const BorderSide(
                      color: AppColors.hairlineBorder,
                      width: 1,
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.control),
                    borderSide: const BorderSide(
                      color: AppColors.hairlineBorder,
                      width: 1,
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.control),
                    borderSide: const BorderSide(
                      color: AppColors.accent,
                      width: 1.5,
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 6),
              child: Text(
                countLabel,
                key: const Key('transfer_unit_count_label'),
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: AppColors.inkSecondary,
                ),
              ),
            ),
            const Divider(
              height: 1,
              thickness: 1,
              color: AppColors.hairlineBorder,
            ),
            Expanded(child: _buildListBody()),
          ],
        ),
      ),
    );
  }

  Widget _buildListBody() {
    if (_error != null && _units.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline_rounded,
                size: 40,
                color: AppColors.danger,
              ),
              const SizedBox(height: 10),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, color: AppColors.inkMuted),
              ),
              const SizedBox(height: 8),
              TextButton(
                key: const Key('transfer_unit_retry'),
                onPressed: () => _fetch(reset: true),
                child: const Text('Coba Lagi'),
              ),
            ],
          ),
        ),
      );
    }
    if (_isLoading && _units.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }
    if (_units.isEmpty) {
      final query = _searchController.text.trim();
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            query.isEmpty
                ? 'Tidak ada unit siap kirim di ${widget.branchName}.'
                : 'Tidak ada unit yang cocok dengan pencarian "$query".',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, color: AppColors.inkMuted),
          ),
        ),
      );
    }

    return ListView.separated(
      key: const Key('transfer_unit_list'),
      controller: _scrollController,
      padding: EdgeInsets.zero,
      itemCount: _units.length + (_hasMore ? 1 : 0),
      separatorBuilder: (_, _) => const SizedBox.shrink(),
      itemBuilder: (context, index) {
        if (index >= _units.length) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Center(
              child: TextButton(
                key: const Key('transfer_unit_load_more'),
                onPressed: _isLoadingMore ? null : _loadMore,
                child: _isLoadingMore
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Muat Lebih Banyak'),
              ),
            ),
          );
        }
        return _buildUnitTile(_units[index]);
      },
    );
  }

  Widget _buildUnitTile(Map<String, dynamic> unit) {
    final id = unit['id'];
    final model = unit['model'] as Map<String, dynamic>?;
    final isSelected = id == widget.selectedAssetId;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: Key('transfer_unit_option_$id'),
        onTap: () => Navigator.pop(context, unit),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: const BoxDecoration(
            border: Border(
              bottom: BorderSide(color: AppColors.hairlineBorder, width: 1),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  border: Border.all(
                    color: AppColors.hairlineBorder,
                    width: 1,
                  ),
                ),
                alignment: Alignment.center,
                child: const Icon(
                  Icons.inventory_2_outlined,
                  size: 20,
                  color: AppColors.inkPrimary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      model?['name']?.toString() ?? 'Unit Inventaris',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text.rich(
                      TextSpan(
                        children: [
                          const TextSpan(text: 'Kode: '),
                          TextSpan(
                            text: unit['asset_code']?.toString() ?? '-',
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          const TextSpan(text: ' • SN: '),
                          TextSpan(
                            text: unit['serial_number']?.toString() ?? '-',
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.inkSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (isSelected)
                const Icon(
                  Icons.check_circle_rounded,
                  size: 20,
                  color: AppColors.accent,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
