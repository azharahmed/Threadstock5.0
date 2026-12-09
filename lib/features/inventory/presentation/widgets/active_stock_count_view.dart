import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/business/current_business_service.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/widgets/threadstock_hover_row.dart';
import '../../../../core/auth/authorization_service.dart';
import '../../data/location_repository.dart';
import '../../data/product_repository.dart';
import '../../data/stock_count_repository.dart';
import '../../domain/models/product_variant.dart';
import '../../domain/models/stock_count.dart';
import '../../domain/models/stock_count_line.dart';
import '../../domain/models/stock_location.dart';

class ActiveStockCountView extends StatefulWidget {
  final VoidCallback? onViewFullReport;
  final VoidCallback? onPauseSession;
  final VoidCallback? onSubmitAudit;
  final VoidCallback? onScanBarcode;
  final VoidCallback? onGoToReconciliation;
  final String? businessId;
  final String? locationId;
  final StockCountRepository? repository;
  final LocationRepository? locationRepository;
  final ProductRepository? productRepository;

  const ActiveStockCountView({
    super.key,
    this.onViewFullReport,
    this.onPauseSession,
    this.onSubmitAudit,
    this.onScanBarcode,
    this.onGoToReconciliation,
    this.businessId,
    this.locationId,
    this.repository,
    this.locationRepository,
    this.productRepository,
  });

  @override
  State<ActiveStockCountView> createState() => _ActiveStockCountViewState();
}

class _ActiveStockCountViewState extends State<ActiveStockCountView> {
  late final StockCountRepository _stockCountRepo =
      widget.repository ?? StockCountRepository();
  late final LocationRepository _locationRepo =
      widget.locationRepository ?? LocationRepository();
  late final ProductRepository _productRepo =
      widget.productRepository ?? ProductRepository();

  int _loadGeneration = 0;
  int _operationGeneration = 0;
  static final _uuidRegex = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  int? _activeOperationId;
  bool _isLoading = true;
  bool _isSubmitting = false;
  bool _isResolvingUncertainOutcome = false;
  bool _hasUnresolvedOutcome = false;
  String? _unresolvedAction;
  String? _unresolvedOutcomeMessage;
  String? _errorMessage;

  List<StockLocation> _locations = [];
  List<StockCount> _activeCounts = [];
  StockCount? _selectedCount;
  List<StockCountLine> _lines = [];

  final Map<String, int> _countedQuantities = {};
  final Map<String, String> _lineReasons = {};

  final TextEditingController _searchController = TextEditingController();
  String _filterType = 'all'; // all, uncounted, discrepant

  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  @override
  void didUpdateWidget(covariant ActiveStockCountView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.businessId != oldWidget.businessId ||
        widget.locationId != oldWidget.locationId) {
      _loadGeneration++;
      _operationGeneration++;
      _activeOperationId = null;
      setState(() {
        _activeCounts = [];
        _selectedCount = null;
        _lines = [];
        _countedQuantities.clear();
        _lineReasons.clear();
        _errorMessage = null;
        _isLoading = true;
        _isSubmitting = false;
        _isResolvingUncertainOutcome = false;
        _hasUnresolvedOutcome = false;
        _unresolvedAction = null;
        _unresolvedOutcomeMessage = null;
      });
      _loadInitialData();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String? _resolveTargetLocationId() {
    if (widget.locationId != null) {
      final loc = widget.locationId!.trim();
      if (loc == 'all' || loc == 'All Locations' || loc == 'none' || loc.isEmpty) {
        return null;
      }
      return loc;
    }
    final serviceLoc = CurrentBusinessService.instance.currentInventoryLocationId.trim();
    if (serviceLoc == 'all' || serviceLoc == 'All Locations' || serviceLoc == 'none' || serviceLoc.isEmpty) {
      return null;
    }
    return serviceLoc;
  }

  Future<void> _loadInitialData([int? gen]) async {
    final targetGen = gen ?? ++_loadGeneration;
    if (_hasUnresolvedOutcome || _isResolvingUncertainOutcome) {
      // Ordinary refresh cannot bypass unresolved-outcome protection or wipe preserved inputs
      return;
    }
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final targetBizId = widget.businessId ??
        CurrentBusinessService.instance.currentBusinessId;
    final targetLocId = _resolveTargetLocationId();

    try {
      final locs = await _locationRepo.getLocations(businessId: targetBizId);
      final inProgressCounts = await _stockCountRepo.getStockCounts(
        businessId: targetBizId,
        locationId: targetLocId,
        status: 'in_progress',
      );

      if (!mounted || targetGen != _loadGeneration) return;

      _locations = locs;
      _activeCounts = inProgressCounts;

      if (_activeCounts.isNotEmpty) {
        _selectedCount = _activeCounts.first;
        await _loadCountLines(_selectedCount!.id, targetGen);
      } else {
        _selectedCount = null;
        _lines = [];
      }

      if (mounted && targetGen == _loadGeneration) {
        setState(() => _isLoading = false);
      }
    } catch (e) {
      if (mounted && targetGen == _loadGeneration) {
        setState(() {
          _errorMessage = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _loadCountLines(String countId, [int? gen]) async {
    final targetGen = gen ?? _loadGeneration;
    try {
      final list = await _stockCountRepo.getStockCountLines(countId: countId);
      if (!mounted) return;
      if (targetGen != _loadGeneration) return;
      if (_selectedCount == null || _selectedCount!.id != countId) return;

      _countedQuantities.clear();
      _lineReasons.clear();
      for (final line in list) {
        if (line.countedQty != null) {
          _countedQuantities[line.variantId] = line.countedQty!;
        }
        if (line.reason != null) {
          _lineReasons[line.variantId] = line.reason!;
        }
      }
      if (mounted && targetGen == _loadGeneration && _selectedCount?.id == countId) {
        setState(() => _lines = list);
      }
    } catch (e) {
      if (mounted && targetGen == _loadGeneration && _selectedCount?.id == countId) {
        setState(() {
          _errorMessage = e.toString();
        });
      }
    }
  }

  Future<void> _showStartCountModal() async {
    final canAdjust = AuthorizationService.instance.can('inventory.adjust');
    if (!canAdjust) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Access Denied: You do not have inventory.adjust permission.',
          ),
          backgroundColor: Color(0xFFDC2626),
        ),
      );
      return;
    }

    if (_locations.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No stock locations available to count.')),
      );
      return;
    }

    final capturedBizId = widget.businessId ??
        CurrentBusinessService.instance.currentBusinessId;
    final capturedLocId = _resolveTargetLocationId();
    final capturedOpId = ++_operationGeneration;
    final capturedGen = _loadGeneration;

    String selectedLocId = (_locations.any((l) => l.id == capturedLocId))
        ? capturedLocId!
        : _locations.first.id;
    final notesController = TextEditingController();

    await showDialog(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              title: Text(
                'Start Physical Stock Count',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              content: SizedBox(
                width: 440,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Creates an audited count session snapshotting active product variants. Zero-balance variants are automatically included.',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        color: const Color(0xFF6B7280),
                      ),
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      initialValue: selectedLocId,
                      style: ThreadStockTheme.formText(),
                      dropdownColor: Colors.white,
                      decoration: InputDecoration(
                        labelText: 'Location',
                        labelStyle: ThreadStockTheme.formLabel(),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: _locations
                          .map(
                            (loc) => DropdownMenuItem(
                              value: loc.id,
                              child: Text(
                                loc.name,
                                style: ThreadStockTheme.formText(),
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (val) {
                        if (val != null)
                          setModalState(() => selectedLocId = val);
                      },
                    ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String>(
                      initialValue: 'full',
                      style: ThreadStockTheme.formText(),
                      dropdownColor: Colors.white,
                      decoration: InputDecoration(
                        labelText: 'Count Scope',
                        labelStyle: ThreadStockTheme.formLabel(),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'full',
                          child: Text(
                            'Full Physical Count (All SKUs)',
                          ),
                        ),
                      ],
                      onChanged: null,
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: notesController,
                      style: ThreadStockTheme.formText(),
                      decoration: InputDecoration(
                        labelText: 'Notes / Session Label',
                        labelStyle: ThreadStockTheme.formLabel(),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(),
                  child: Text(
                    'Cancel',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF6B7280),
                    ),
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF181513),
                    foregroundColor: Colors.white,
                    textStyle: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onPressed: () async {
                    Navigator.of(dialogCtx).pop();
                    if (!mounted) return;

                    final currentBizId = widget.businessId ??
                        CurrentBusinessService.instance.currentBusinessId;
                    final currentLocId = _resolveTargetLocationId();
                    if (currentBizId != capturedBizId || currentLocId != capturedLocId) {
                      return;
                    }
                    if (!AuthorizationService.instance.can('inventory.adjust')) {
                      return;
                    }
                    if (_isSubmitting || _activeOperationId != null) return;
                    if (_loadGeneration != capturedGen) return;

                    setState(() {
                      _isLoading = true;
                      _isSubmitting = true;
                      _activeOperationId = capturedOpId;
                    });
                    try {
                      final targetBizId = widget.businessId ??
                          CurrentBusinessService.instance.currentBusinessId;
                      final res = await _stockCountRepo.startStockCount(
                        businessId: targetBizId,
                        locationId: selectedLocId,
                        countType: 'full',
                        notes: notesController.text.trim().isNotEmpty
                            ? notesController.text.trim()
                            : null,
                      );
                      if (!mounted ||
                          _activeOperationId != capturedOpId ||
                          _loadGeneration != capturedGen) {
                        return;
                      }

                      final rawCountId = res['count_id'];
                      final isValidUuid = rawCountId is String &&
                          _uuidRegex.hasMatch(rawCountId.trim());

                      final isSuccess = res['success'] == true &&
                          res['status'] == 'in_progress' &&
                          isValidUuid;

                      if (!isSuccess) {
                        final err = res['error'] ??
                            res['message'] ??
                            'Failed to start count: server returned an invalid or unsuccessful response.';
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('$err'),
                            backgroundColor: const Color(0xFFDC2626),
                          ),
                        );
                        return;
                      }

                      final countNum = (res['count_number'] is String &&
                              (res['count_number'] as String).trim().isNotEmpty)
                          ? (res['count_number'] as String).trim()
                          : 'Session';
                      final rawLines = res['lines_count'];
                      final countScopeMsg = (rawLines is int && rawLines >= 0)
                          ? ' ($rawLines items in scope)'
                          : '';

                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'Count started successfully: $countNum$countScopeMsg',
                          ),
                          backgroundColor: const Color(0xFF16A34A),
                        ),
                      );
                      await _loadInitialData();
                    } catch (e) {
                      if (!mounted ||
                          _activeOperationId != capturedOpId ||
                          _loadGeneration != capturedGen) {
                        return;
                      }
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Failed to start count: $e'),
                          backgroundColor: const Color(0xFFDC2626),
                        ),
                      );
                    } finally {
                      if (mounted && _activeOperationId == capturedOpId) {
                        setState(() {
                          _isLoading = false;
                          _isSubmitting = false;
                          _activeOperationId = null;
                        });
                      }
                    }
                  },
                  child: const Text('Start Count'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _showAddUnexpectedSkuModal() async {
    if (_selectedCount == null) return;

    final skuController = TextEditingController();
    final qtyController = TextEditingController(text: '1');
    String? modalError;
    ProductVariant? foundVariant;

    await showDialog(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              title: Text(
                'Scan / Add Unexpected SKU',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              content: SizedBox(
                width: 420,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'If a physically present item was not initially expected in this count, discover and add it with expected_qty = 0.',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        color: const Color(0xFF6B7280),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: skuController,
                            decoration: const InputDecoration(
                              labelText: 'SKU or Barcode',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: () async {
                            final code = skuController.text.trim();
                            if (code.isEmpty) return;
                            try {
                              final variant = await _productRepo
                                  .findVariantBySkuOrBarcode(
                                    code,
                                    businessId: CurrentBusinessService
                                        .instance
                                        .currentBusinessId,
                                  );
                              setModalState(() {
                                foundVariant = variant;
                                modalError = variant == null
                                    ? 'No variant found with SKU: $code'
                                    : null;
                              });
                            } catch (e) {
                              setModalState(() => modalError = e.toString());
                            }
                          },
                          child: const Text('Lookup'),
                        ),
                      ],
                    ),
                    if (modalError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        modalError!,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: Colors.red,
                        ),
                      ),
                    ],
                    if (foundVariant != null) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Discovered: ${foundVariant!.title}',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              'SKU: ${foundVariant!.sku} | Expected: 0 units',
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: qtyController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Counted Quantity Physically Present',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF181513),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: foundVariant == null
                      ? null
                      : () {
                          final counted = int.tryParse(qtyController.text) ?? 1;
                          setState(() {
                            _countedQuantities[foundVariant!.id] = counted;
                            // Add synthetic line into UI list if not present
                            if (!_lines.any(
                              (l) => l.variantId == foundVariant!.id,
                            )) {
                              _lines.add(
                                StockCountLine(
                                  id: 'temp_${foundVariant!.id}',
                                  businessId: _selectedCount!.businessId,
                                  countId: _selectedCount!.id,
                                  variantId: foundVariant!.id,
                                  expectedQty: 0,
                                  countedQty: counted,
                                  discrepancy: counted,
                                  status: 'counted',
                                  sku: foundVariant!.sku,
                                  productName: foundVariant!.title,
                                  createdAt: DateTime.now(),
                                  updatedAt: DateTime.now(),
                                ),
                              );
                            }
                          });
                          Navigator.of(dialogCtx).pop();
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Added unexpected SKU ${foundVariant!.sku} ($counted units). This line is unsaved locally and will be recorded upon submission.',
                              ),
                            ),
                          );
                        },
                  child: const Text('Add to Count'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _submitAuditForReconciliation() async {
    final canAdjust = AuthorizationService.instance.can('inventory.adjust');
    if (!canAdjust) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Access Denied: You do not have inventory.adjust permission.',
          ),
          backgroundColor: Color(0xFFDC2626),
        ),
      );
      return;
    }

    if (_selectedCount == null || _isSubmitting || _activeOperationId != null) return;
    if (_selectedCount!.status == 'completed' || _selectedCount!.status == 'cancelled') return;

    final capturedBizId = widget.businessId ??
        CurrentBusinessService.instance.currentBusinessId;
    final capturedLocId = _resolveTargetLocationId();
    final capturedCountId = _selectedCount!.id;
    final capturedOpId = ++_operationGeneration;
    final capturedGen = _loadGeneration;

    final uncountedLines = _lines
        .where((l) => !_countedQuantities.containsKey(l.variantId))
        .toList();
    if (uncountedLines.isNotEmpty) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Uncounted Items Remain'),
          content: Text(
            'There are ${uncountedLines.length} items with no counted quantity recorded. All items must have an explicit count recorded before submission. If an item has zero physical stock, enter 0 explicitly.',
          ),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Review & Count Items'),
            ),
          ],
        ),
      );
      return;
    }

    if (!mounted) return;
    final currentBizId = widget.businessId ??
        CurrentBusinessService.instance.currentBusinessId;
    final currentLocId = _resolveTargetLocationId();
    if (currentBizId != capturedBizId || currentLocId != capturedLocId) return;
    if (_selectedCount == null || _selectedCount!.id != capturedCountId) return;
    if (_selectedCount!.status == 'completed' || _selectedCount!.status == 'cancelled') return;
    if (!AuthorizationService.instance.can('inventory.adjust')) return;
    if (_isSubmitting || _activeOperationId != null) return;
    if (_loadGeneration != capturedGen) return;

    setState(() {
      _isSubmitting = true;
      _activeOperationId = capturedOpId;
    });

    final linesPayload = _lines.map((l) {
      final counted = _countedQuantities[l.variantId]!;
      return {
        'variant_id': l.variantId,
        'counted_qty': counted,
        'reason':
            _lineReasons[l.variantId] ??
            (counted != l.expectedQty
                ? 'Discrepancy recorded during count'
                : null),
      };
    }).toList();

    try {
      final res = await _stockCountRepo.submitStockCount(
        countId: capturedCountId,
        lines: linesPayload,
      );

      if (!mounted ||
          _activeOperationId != capturedOpId ||
          _selectedCount?.id != capturedCountId ||
          _loadGeneration != capturedGen) {
        return;
      }

      final isSuccess = res['success'] == true &&
          (res['status'] == 'submitted' || res['status'] == 'in_reconciliation') &&
          res['count_id'] is String &&
          res['count_id'] == capturedCountId;

      if (!isSuccess) {
        final err = res['error'] ??
            res['message'] ??
            'Submission rejected: server returned an invalid or unsuccessful response.';
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Submission failed: $err'),
            backgroundColor: const Color(0xFFDC2626),
          ),
        );
        return;
      }

      final countNum = (res['count_number'] is String &&
              (res['count_number'] as String).trim().isNotEmpty)
          ? (res['count_number'] as String).trim()
          : (_selectedCount?.countNumber ?? '');
      final rawProcessed = res['lines_processed'];
      final processedMsg = (rawProcessed is int && rawProcessed >= 0)
          ? ' ($rawProcessed lines processed)'
          : '';

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Stock count $countNum submitted for reconciliation$processedMsg.',
          ),
          backgroundColor: const Color(0xFF16A34A),
        ),
      );
      widget.onGoToReconciliation?.call();
      await _loadInitialData();
    } catch (e) {
      if (!mounted ||
          _activeOperationId != capturedOpId ||
          _selectedCount?.id != capturedCountId ||
          _loadGeneration != capturedGen) {
        return;
      }

      final isDefiniteRejection = e.toString().contains('inventory.adjust') ||
          e.toString().contains('42501') ||
          e.toString().contains('Access Denied');

      if (isDefiniteRejection) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Submission failed: $e'),
            backgroundColor: const Color(0xFFDC2626),
          ),
        );
        return;
      }

      // Potentially committed mutation lost its response: run guarded fresh read
      await _resolveUncertainSubmission(
        capturedBizId: capturedBizId,
        capturedLocId: capturedLocId,
        capturedCountId: capturedCountId,
        capturedOpId: capturedOpId,
        capturedGen: capturedGen,
        error: e,
      );
    } finally {
      if (mounted &&
          _activeOperationId == capturedOpId &&
          !_hasUnresolvedOutcome &&
          !_isResolvingUncertainOutcome) {
        setState(() {
          _isSubmitting = false;
          _activeOperationId = null;
        });
      }
    }
  }

  Future<void> _resolveUncertainSubmission({
    required String? capturedBizId,
    required String? capturedLocId,
    required String capturedCountId,
    required int capturedOpId,
    required int capturedGen,
    required Object error,
  }) async {
    setState(() {
      _isResolvingUncertainOutcome = true;
      _isSubmitting = true;
      _unresolvedAction = 'submission';
    });

    try {
      final serverCount = await _stockCountRepo.getStockCountById(
        countId: capturedCountId,
        businessId: capturedBizId,
      );

      if (!mounted ||
          _activeOperationId != capturedOpId ||
          _selectedCount?.id != capturedCountId ||
          _loadGeneration != capturedGen) {
        return;
      }

      // If record is absent, inaccessible, or null, do NOT interpret as mutation failure!
      if (serverCount == null) {
        setState(() {
          _hasUnresolvedOutcome = true;
          _unresolvedAction = 'submission';
          _isResolvingUncertainOutcome = false;
          _isSubmitting = false;
          _unresolvedOutcomeMessage =
              'Submission outcome is uncertain. The count record could not be verified on the server ($error). Entered counts are preserved.';
        });
        return;
      }

      // Handle verified statuses explicitly:
      if (serverCount.status == 'submitted' ||
          serverCount.status == 'in_reconciliation' ||
          serverCount.status == 'completed') {
        // Authoritative server transition confirmed!
        setState(() {
          _hasUnresolvedOutcome = false;
          _unresolvedAction = null;
          _isResolvingUncertainOutcome = false;
          _isSubmitting = false;
          _activeOperationId = null;
          _selectedCount = serverCount;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Stock count ${serverCount.countNumber} submitted for reconciliation (verified as ${serverCount.status}).',
            ),
            backgroundColor: const Color(0xFF16A34A),
          ),
        );
        widget.onGoToReconciliation?.call();
        await _loadInitialData(capturedGen);
      } else if (serverCount.status == 'cancelled') {
        // Authoritative terminal state: cancelled
        setState(() {
          _hasUnresolvedOutcome = false;
          _unresolvedAction = null;
          _isResolvingUncertainOutcome = false;
          _isSubmitting = false;
          _activeOperationId = null;
          _selectedCount = serverCount;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Stock count ${serverCount.countNumber} is cancelled and locked.',
            ),
            backgroundColor: const Color(0xFF6B7280),
          ),
        );
      } else if (serverCount.status == 'in_progress') {
        // Eligible nonterminal state: refresh relevant header/lines before enabling operator decision.
        // Preserve entered values separately while resolving; never automatically retry mutation.
        final savedCounts = Map<String, int>.from(_countedQuantities);
        final savedReasons = Map<String, String>.from(_lineReasons);

        // Keep recovery locked until authoritative line refresh succeeds:
        // Retain operation ownership, resolving state, and mutation locks while fetching count lines.
        // Do not clear _activeOperationId, _isSubmitting, or unresolved protection before the read completes.
        List<StockCountLine> refreshedLines;
        try {
          refreshedLines = await _stockCountRepo.getStockCountLines(countId: serverCount.id);
        } catch (lineErr) {
          if (!mounted ||
              _activeOperationId != capturedOpId ||
              _loadGeneration != capturedGen) {
            return;
          }
          setState(() {
            _hasUnresolvedOutcome = true;
            _unresolvedAction = 'submission';
            _isResolvingUncertainOutcome = false;
            _isSubmitting = false;
            _unresolvedOutcomeMessage =
                'Submission was not recorded on server; session is in progress, but authoritative count lines could not be refreshed ($lineErr). Entered quantities have been preserved.';
          });
          return;
        }

        // After successful refresh:
        // 1. Revalidate context, count identity, and operation ownership.
        if (!mounted ||
            _activeOperationId != capturedOpId ||
            _loadGeneration != capturedGen) {
          return;
        }
        final currentBizId = widget.businessId ??
            CurrentBusinessService.instance.currentBusinessId;
        final currentLocId = _resolveTargetLocationId();
        if (currentBizId != capturedBizId || currentLocId != capturedLocId) {
          return;
        }

        // 2. Restore preserved operator inputs for review.
        // 3. Then release recovery locks.
        setState(() {
          _selectedCount = serverCount;
          _lines = refreshedLines;
          _countedQuantities.clear();
          _lineReasons.clear();
          for (final line in refreshedLines) {
            if (line.countedQty != null) {
              _countedQuantities[line.variantId] = line.countedQty!;
            }
            if (line.reason != null) {
              _lineReasons[line.variantId] = line.reason!;
            }
          }
          _countedQuantities.addAll(savedCounts);
          _lineReasons.addAll(savedReasons);

          _hasUnresolvedOutcome = false;
          _unresolvedAction = null;
          _isResolvingUncertainOutcome = false;
          _isSubmitting = false;
          _activeOperationId = null;
        });

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Submission was not recorded; session remains in progress. Entered quantities have been preserved for review.',
            ),
            backgroundColor: Color(0xFFD97706),
          ),
        );
      } else {
        // Unexpected or malformed status: do NOT assume failure; keep outcome unresolved!
        setState(() {
          _hasUnresolvedOutcome = true;
          _unresolvedAction = 'submission';
          _isResolvingUncertainOutcome = false;
          _isSubmitting = false;
          _unresolvedOutcomeMessage =
              'Stock count ${serverCount.countNumber} returned unexpected status "${serverCount.status}". Outcome remains unresolved. Entered counts are preserved.';
        });
      }
    } catch (readErr) {
      if (!mounted ||
          _activeOperationId != capturedOpId ||
          _selectedCount?.id != capturedCountId ||
          _loadGeneration != capturedGen) {
        return;
      }
      setState(() {
        _hasUnresolvedOutcome = true;
        _unresolvedAction = 'submission';
        _isResolvingUncertainOutcome = false;
        _isSubmitting = false;
        _unresolvedOutcomeMessage =
            'Submission outcome is uncertain due to a network interruption ($error). Server status could not be verified ($readErr). Entered counts are preserved.';
      });
    }
  }

  Future<void> _retryResolveSubmissionOutcome() async {
    if (_selectedCount == null || _isResolvingUncertainOutcome) return;
    final capturedBizId = widget.businessId ??
        CurrentBusinessService.instance.currentBusinessId;
    final capturedLocId = _resolveTargetLocationId();
    final capturedCountId = _selectedCount!.id;
    final capturedOpId = _activeOperationId ?? ++_operationGeneration;
    _activeOperationId = capturedOpId;
    final capturedGen = _loadGeneration;

    await _resolveUncertainSubmission(
      capturedBizId: capturedBizId,
      capturedLocId: capturedLocId,
      capturedCountId: capturedCountId,
      capturedOpId: capturedOpId,
      capturedGen: capturedGen,
      error: 'Manual retry check',
    );
  }

  Future<void> _retryResolveCancellationOutcome() async {
    if (_selectedCount == null || _isResolvingUncertainOutcome) return;
    final capturedBizId = widget.businessId ??
        CurrentBusinessService.instance.currentBusinessId;
    final capturedLocId = _resolveTargetLocationId();
    final capturedCountId = _selectedCount!.id;
    final capturedOpId = _activeOperationId ?? ++_operationGeneration;
    _activeOperationId = capturedOpId;
    final capturedGen = _loadGeneration;

    await _resolveUncertainCancellation(
      capturedBizId: capturedBizId,
      capturedLocId: capturedLocId,
      capturedCountId: capturedCountId,
      capturedOpId: capturedOpId,
      capturedGen: capturedGen,
      error: 'Manual retry check',
    );
  }

  Future<void> _retryResolveUncertainOutcome() async {
    if (_unresolvedAction == 'cancellation') {
      await _retryResolveCancellationOutcome();
    } else {
      await _retryResolveSubmissionOutcome();
    }
  }

  Future<void> _cancelActiveCount() async {
    final canAdjust = AuthorizationService.instance.can('inventory.adjust');
    if (!canAdjust) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Access Denied: You do not have inventory.adjust permission.',
          ),
          backgroundColor: Color(0xFFDC2626),
        ),
      );
      return;
    }

    if (_selectedCount == null || _isSubmitting || _activeOperationId != null) return;
    if (_selectedCount!.status == 'completed' || _selectedCount!.status == 'cancelled') return;

    final capturedBizId = widget.businessId ??
        CurrentBusinessService.instance.currentBusinessId;
    final capturedLocId = _resolveTargetLocationId();
    final capturedCountId = _selectedCount!.id;
    final capturedOpId = ++_operationGeneration;
    final capturedGen = _loadGeneration;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel Stock Count'),
        content: const Text(
          'Are you sure you want to cancel this stock count? This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Back'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Cancel Count Session'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    if (!mounted) return;
    final currentBizId = widget.businessId ??
        CurrentBusinessService.instance.currentBusinessId;
    final currentLocId = _resolveTargetLocationId();
    if (currentBizId != capturedBizId || currentLocId != capturedLocId) return;
    if (_selectedCount == null || _selectedCount!.id != capturedCountId) return;
    if (_selectedCount!.status == 'completed' || _selectedCount!.status == 'cancelled') return;
    if (!AuthorizationService.instance.can('inventory.adjust')) return;
    if (_isSubmitting || _activeOperationId != null) return;
    if (_loadGeneration != capturedGen) return;

    setState(() {
      _isSubmitting = true;
      _activeOperationId = capturedOpId;
    });

    try {
      final res = await _stockCountRepo.cancelStockCount(
        countId: capturedCountId,
        reason: 'Cancelled by user',
      );
      if (!mounted ||
          _activeOperationId != capturedOpId ||
          _selectedCount?.id != capturedCountId ||
          _loadGeneration != capturedGen) {
        return;
      }

      final isSuccess = res['success'] == true &&
          res['status'] == 'cancelled' &&
          res['count_id'] is String &&
          res['count_id'] == capturedCountId;

      if (!isSuccess) {
        final err = res['error'] ??
            res['message'] ??
            'Cancellation rejected: server returned an invalid or unsuccessful response.';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to cancel count: $err'),
            backgroundColor: const Color(0xFFDC2626),
          ),
        );
        return;
      }

      final countNum = (res['count_number'] is String &&
              (res['count_number'] as String).trim().isNotEmpty)
          ? (res['count_number'] as String).trim()
          : (_selectedCount?.countNumber ?? '');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Stock count $countNum cancelled.'),
          backgroundColor: const Color(0xFF6B7280),
        ),
      );
      await _loadInitialData();
    } catch (e) {
      if (!mounted ||
          _activeOperationId != capturedOpId ||
          _selectedCount?.id != capturedCountId ||
          _loadGeneration != capturedGen) {
        return;
      }

      final isDefiniteRejection = e.toString().contains('inventory.adjust') ||
          e.toString().contains('42501') ||
          e.toString().contains('Access Denied');

      if (isDefiniteRejection) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Cancellation failed: $e'),
            backgroundColor: const Color(0xFFDC2626),
          ),
        );
        return;
      }

      await _resolveUncertainCancellation(
        capturedBizId: capturedBizId,
        capturedLocId: capturedLocId,
        capturedCountId: capturedCountId,
        capturedOpId: capturedOpId,
        capturedGen: capturedGen,
        error: e,
      );
    } finally {
      if (mounted &&
          _activeOperationId == capturedOpId &&
          !_hasUnresolvedOutcome &&
          !_isResolvingUncertainOutcome) {
        setState(() {
          _isSubmitting = false;
          _activeOperationId = null;
        });
      }
    }
  }

  Future<void> _resolveUncertainCancellation({
    required String? capturedBizId,
    required String? capturedLocId,
    required String capturedCountId,
    required int capturedOpId,
    required int capturedGen,
    required Object error,
  }) async {
    setState(() {
      _isResolvingUncertainOutcome = true;
      _isSubmitting = true;
      _unresolvedAction = 'cancellation';
    });

    try {
      final serverCount = await _stockCountRepo.getStockCountById(
        countId: capturedCountId,
        businessId: capturedBizId,
      );

      if (!mounted ||
          _activeOperationId != capturedOpId ||
          _selectedCount?.id != capturedCountId ||
          _loadGeneration != capturedGen) {
        return;
      }

      if (serverCount == null) {
        setState(() {
          _hasUnresolvedOutcome = true;
          _unresolvedAction = 'cancellation';
          _isResolvingUncertainOutcome = false;
          _isSubmitting = false;
          _unresolvedOutcomeMessage =
              'Cancellation outcome is uncertain. The count record could not be verified on the server ($error). Mutation controls are locked.';
        });
        return;
      }

      if (serverCount.status == 'cancelled') {
        setState(() {
          _hasUnresolvedOutcome = false;
          _unresolvedAction = null;
          _isResolvingUncertainOutcome = false;
          _isSubmitting = false;
          _activeOperationId = null;
          _selectedCount = serverCount;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Stock count ${serverCount.countNumber} cancelled (verified on server).',
            ),
            backgroundColor: const Color(0xFF6B7280),
          ),
        );
        await _loadInitialData(capturedGen);
      } else if (serverCount.status == 'completed') {
        setState(() {
          _hasUnresolvedOutcome = false;
          _unresolvedAction = null;
          _isResolvingUncertainOutcome = false;
          _isSubmitting = false;
          _activeOperationId = null;
          _selectedCount = serverCount;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Stock count ${serverCount.countNumber} is completed on server.',
            ),
            backgroundColor: const Color(0xFF16A34A),
          ),
        );
        await _loadInitialData(capturedGen);
      } else if (serverCount.status == 'in_progress') {
        final savedCounts = Map<String, int>.from(_countedQuantities);
        final savedReasons = Map<String, String>.from(_lineReasons);

        List<StockCountLine> refreshedLines;
        try {
          refreshedLines = await _stockCountRepo.getStockCountLines(countId: serverCount.id);
        } catch (lineErr) {
          if (!mounted ||
              _activeOperationId != capturedOpId ||
              _loadGeneration != capturedGen) {
            return;
          }
          setState(() {
            _hasUnresolvedOutcome = true;
            _unresolvedAction = 'cancellation';
            _isResolvingUncertainOutcome = false;
            _isSubmitting = false;
            _unresolvedOutcomeMessage =
                'Cancellation was not recorded on server; session remains in progress, but authoritative count lines could not be refreshed ($lineErr). Entered quantities have been preserved.';
          });
          return;
        }

        if (!mounted ||
            _activeOperationId != capturedOpId ||
            _loadGeneration != capturedGen) {
          return;
        }
        final currentBizId = widget.businessId ??
            CurrentBusinessService.instance.currentBusinessId;
        final currentLocId = _resolveTargetLocationId();
        if (currentBizId != capturedBizId || currentLocId != capturedLocId) {
          return;
        }

        setState(() {
          _selectedCount = serverCount;
          _lines = refreshedLines;
          _countedQuantities.clear();
          _lineReasons.clear();
          for (final line in refreshedLines) {
            if (line.countedQty != null) {
              _countedQuantities[line.variantId] = line.countedQty!;
            }
            if (line.reason != null) {
              _lineReasons[line.variantId] = line.reason!;
            }
          }
          _countedQuantities.addAll(savedCounts);
          _lineReasons.addAll(savedReasons);

          _hasUnresolvedOutcome = false;
          _unresolvedAction = null;
          _isResolvingUncertainOutcome = false;
          _isSubmitting = false;
          _activeOperationId = null;
        });

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Cancellation was not recorded on server; session remains in progress. Entered quantities have been preserved.',
            ),
            backgroundColor: Color(0xFFD97706),
          ),
        );
      } else {
        setState(() {
          _hasUnresolvedOutcome = true;
          _unresolvedAction = 'cancellation';
          _isResolvingUncertainOutcome = false;
          _isSubmitting = false;
          _unresolvedOutcomeMessage =
              'Cancellation outcome is uncertain. Session remains in status "${serverCount.status}" on server ($error). Mutation controls are locked.';
        });
      }
    } catch (readErr) {
      if (!mounted ||
          _activeOperationId != capturedOpId ||
          _selectedCount?.id != capturedCountId ||
          _loadGeneration != capturedGen) {
        return;
      }
      setState(() {
        _hasUnresolvedOutcome = true;
        _unresolvedAction = 'cancellation';
        _isResolvingUncertainOutcome = false;
        _isSubmitting = false;
        _unresolvedOutcomeMessage =
            'Cancellation outcome is uncertain due to a network interruption ($error). Server status could not be verified ($readErr). Mutation controls are locked.';
      });
    }
  }

  List<StockCountLine> get _filteredLines {
    var list = _lines;
    if (_filterType == 'uncounted') {
      list = list
          .where((l) => !_countedQuantities.containsKey(l.variantId))
          .toList();
    } else if (_filterType == 'discrepant') {
      list = list.where((l) {
        final c = _countedQuantities[l.variantId];
        return c != null && c != l.expectedQty;
      }).toList();
    }

    final q = _searchController.text.trim().toLowerCase();
    if (q.isEmpty) return list;
    return list.where((l) {
      final sku = (l.variantSku ?? '').toLowerCase();
      final name = (l.productName ?? '').toLowerCase();
      return sku.contains(q) || name.contains(q);
    }).toList();
  }

  String _formatDate(DateTime? dt) {
    if (dt == null) return '-';
    final d = dt.toLocal();
    final y = d.year;
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    final h = d.hour.toString().padLeft(2, '0');
    final min = d.minute.toString().padLeft(2, '0');
    return '$y-$m-$day $h:$min';
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(60),
          child: CircularProgressIndicator(),
        ),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 80, horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline_rounded,
                size: 40,
                color: Color(0xFFDC2626),
              ),
              const SizedBox(height: 16),
              Text(
                'Failed to load active stock count',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF111827),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: const Color(0xFF6B7280),
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                key: const ValueKey('stock_count_error_retry_btn'),
                onPressed: _loadInitialData,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Retry'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF181513),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final totalCount = _lines.length;
    final countedCount = _lines
        .where((l) => _countedQuantities.containsKey(l.variantId))
        .length;
    final discrepantCount = _lines.where((l) {
      final c = _countedQuantities[l.variantId];
      return c != null && c != l.expectedQty;
    }).length;

    final canAdjust = AuthorizationService.instance.can('inventory.adjust');
    final isTerminal = _selectedCount?.isCompleted == true ||
        _selectedCount?.isCancelled == true;

    return Container(
      color: const Color(0xFFF9FAFB),
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          LayoutBuilder(
            builder: (ctx, constraints) {
              final isCompact = constraints.maxWidth < 900;
              final titleWidget = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Active Stock Count',
                    style: GoogleFonts.inter(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF111827),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _selectedCount != null
                        ? 'Session ${_selectedCount!.countNumber} • Location: ${_selectedCount!.locationName ?? 'Store'} • Started ${_formatDate(_selectedCount!.startedAt)}'
                        : 'No active stock count session in progress.',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      color: const Color(0xFF6B7280),
                    ),
                  ),
                ],
              );

              final actionWidgets = [
                if (_selectedCount == null)
                  ElevatedButton.icon(
                    onPressed: (!canAdjust || _isSubmitting)
                        ? null
                        : _showStartCountModal,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Start New Count'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF181513),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                    ),
                  )
                else if (isTerminal) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: _selectedCount!.isCompleted
                          ? const Color(0xFFDCFCE7)
                          : const Color(0xFFFEE2E2),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      _selectedCount!.isCompleted
                          ? 'Count Completed'
                          : 'Count Cancelled',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _selectedCount!.isCompleted
                            ? const Color(0xFF15803D)
                            : const Color(0xFFDC2626),
                      ),
                    ),
                  ),
                ] else ...[
                  OutlinedButton.icon(
                    onPressed: (!canAdjust ||
                            _isSubmitting ||
                            _hasUnresolvedOutcome ||
                            _isResolvingUncertainOutcome)
                        ? null
                        : _showAddUnexpectedSkuModal,
                    icon: const Icon(Icons.qr_code_scanner_rounded, size: 16),
                    label: const Text('Scan Unexpected SKU'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF374151),
                      side: const BorderSide(color: Color(0xFFD1D5DB)),
                    ),
                  ),
                  OutlinedButton(
                    onPressed: (!canAdjust ||
                            _isSubmitting ||
                            _hasUnresolvedOutcome ||
                            _isResolvingUncertainOutcome)
                        ? null
                        : _cancelActiveCount,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFDC2626),
                      side: const BorderSide(color: Color(0xFFFCA5A5)),
                    ),
                    child: const Text('Cancel Session'),
                  ),
                  ElevatedButton.icon(
                    onPressed: (!canAdjust ||
                            _isSubmitting ||
                            _hasUnresolvedOutcome ||
                            _isResolvingUncertainOutcome ||
                            _lines.isEmpty)
                        ? null
                        : _submitAuditForReconciliation,
                    icon: _isSubmitting
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2,
                            ),
                          )
                        : const Icon(Icons.send_rounded, size: 16),
                    label: const Text('Submit for Reconciliation'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF181513),
                      foregroundColor: Colors.white,
                    ),
                  ),
                ],
              ];

              if (isCompact) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    titleWidget,
                    if (actionWidgets.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: actionWidgets,
                      ),
                    ],
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(child: titleWidget),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: actionWidgets,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),

          if (_hasUnresolvedOutcome) ...[
            Container(
              key: const ValueKey('active_count_unresolved_banner'),
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFF59E0B)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.warning_amber_rounded, color: Color(0xFFD97706)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _unresolvedAction == 'cancellation'
                              ? 'Cancellation Outcome Unresolved'
                              : 'Submission Outcome Unresolved',
                          style: GoogleFonts.inter(
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF92400E),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _unresolvedOutcomeMessage ??
                              'A network interruption occurred. Please verify status before retrying.',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: const Color(0xFFB45309),
                          ),
                        ),
                      ],
                    ),
                  ),
                  ElevatedButton.icon(
                    key: const ValueKey('active_count_check_status_retry_btn'),
                    onPressed: _isResolvingUncertainOutcome
                        ? null
                        : _retryResolveUncertainOutcome,
                    icon: const Icon(Icons.sync_rounded, size: 16),
                    label: const Text('Check Status'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFD97706),
                      foregroundColor: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ],

          if (_selectedCount == null) ...[
            Expanded(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.fact_check_outlined,
                      size: 64,
                      color: Colors.grey.shade400,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'No Active Physical Count',
                      style: GoogleFonts.inter(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF374151),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Start a new count to snapshot expected quantities across all tracked products.',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        color: const Color(0xFF6B7280),
                      ),
                    ),
                    const SizedBox(height: 20),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF181513),
                        foregroundColor: Colors.white,
                      ),
                      onPressed: (!canAdjust || _isSubmitting)
                          ? null
                          : _showStartCountModal,
                      child: const Text('Start Stock Count'),
                    ),
                  ],
                ),
              ),
            ),
          ] else ...[
            // Metrics Summary Row (Honest Data)
            LayoutBuilder(
              builder: (ctx, constraints) {
                final isNarrow = constraints.maxWidth < 650;
                if (isNarrow) {
                  return Column(
                    children: [
                      Row(
                        children: [
                          _buildStatCard(
                            'Total Items in Scope',
                            '$totalCount SKUs',
                            Icons.inventory_2_outlined,
                            const Color(0xFF475569),
                          ),
                          const SizedBox(width: 12),
                          _buildStatCard(
                            'Counted Items',
                            '$countedCount / $totalCount',
                            Icons.check_circle_outline_rounded,
                            const Color(0xFF16A34A),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          _buildStatCard(
                            'Discrepancies',
                            '$discrepantCount SKUs',
                            Icons.warning_amber_rounded,
                            const Color(0xFFDC2626),
                          ),
                        ],
                      ),
                    ],
                  );
                }
                return Row(
                  children: [
                    _buildStatCard(
                      'Total Items in Scope',
                      '$totalCount SKUs',
                      Icons.inventory_2_outlined,
                      const Color(0xFF475569),
                    ),
                    const SizedBox(width: 12),
                    _buildStatCard(
                      'Counted Items',
                      '$countedCount / $totalCount',
                      Icons.check_circle_outline_rounded,
                      const Color(0xFF16A34A),
                    ),
                    const SizedBox(width: 12),
                    _buildStatCard(
                      'Discrepancies',
                      '$discrepantCount SKUs',
                      Icons.warning_amber_rounded,
                      const Color(0xFFDC2626),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 16),

            // Filter bar
            LayoutBuilder(
              builder: (ctx, constraints) {
                final isNarrow = constraints.maxWidth < 650;
                final searchInput = TextField(
                  controller: _searchController,
                  decoration: const InputDecoration(
                    hintText: 'Search SKU or product name...',
                    prefixIcon: Icon(Icons.search, size: 18),
                    border: InputBorder.none,
                    isDense: true,
                  ),
                  onChanged: (_) => setState(() {}),
                );

                final segmentBtn = SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'all', label: Text('All')),
                      ButtonSegment(
                        value: 'uncounted',
                        label: Text('Uncounted'),
                      ),
                      ButtonSegment(
                        value: 'discrepant',
                        label: Text('Discrepancies'),
                      ),
                    ],
                    selected: {_filterType},
                    onSelectionChanged: (set) =>
                        setState(() => _filterType = set.first),
                  ),
                );

                return Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFE5E7EB)),
                  ),
                  child: isNarrow
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            searchInput,
                            const Divider(height: 12),
                            Center(child: segmentBtn),
                          ],
                        )
                      : Row(
                          children: [
                            Expanded(child: searchInput),
                            const SizedBox(width: 12),
                            segmentBtn,
                          ],
                        ),
                );
              },
            ),
            const SizedBox(height: 12),

            // Count Lines Table
            Expanded(
              child: Material(
                color: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: const BorderSide(color: Color(0xFFE5E7EB)),
                ),
                clipBehavior: Clip.antiAlias,
                child: ListView.separated(
                  itemCount: _filteredLines.length,
                  separatorBuilder: (_, _) =>
                      const Divider(height: 1, color: Color(0xFFF3F4F6)),
                  itemBuilder: (ctx, i) {
                    final line = _filteredLines[i];
                    final inputsLocked = isTerminal ||
                        !canAdjust ||
                        _isSubmitting ||
                        _hasUnresolvedOutcome ||
                        _isResolvingUncertainOutcome;
                    final hasCounted = _countedQuantities.containsKey(
                      line.variantId,
                    );
                    final counted = _countedQuantities[line.variantId] ?? 0;
                    final variance = hasCounted
                        ? (counted - line.expectedQty)
                        : null;

                    return ThreadStockHoverRow(
                      child: ListTile(
                        dense: true,
                        tileColor: Colors.transparent,
                        title: Text(
                          line.productName ?? 'Product',
                          style: GoogleFonts.inter(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          line.id.startsWith('temp_')
                              ? 'SKU: ${line.variantSku ?? '-'} | Expected: ${line.expectedQty} units (Unsaved - Pending Submission)'
                              : 'SKU: ${line.variantSku ?? '-'} | Expected: ${line.expectedQty} units',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: line.id.startsWith('temp_')
                                ? const Color(0xFFB45309)
                                : const Color(0xFF6B7280),
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (variance != null)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: variance == 0
                                      ? const Color(0xFFDCFCE7)
                                      : (variance < 0
                                            ? const Color(0xFFFEE2E2)
                                            : const Color(0xFFFEF3C7)),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  '${variance > 0 ? '+' : ''}$variance',
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: variance == 0
                                        ? const Color(0xFF15803D)
                                        : (variance < 0
                                              ? const Color(0xFFDC2626)
                                              : const Color(0xFFD97706)),
                                  ),
                                ),
                              ),
                            const SizedBox(width: 14),
                            // Stepper
                            IconButton(
                              icon: const Icon(
                                Icons.remove_circle_outline,
                                size: 20,
                              ),
                              onPressed: inputsLocked
                                  ? null
                                  : () {
                                      final current =
                                          _countedQuantities[line.variantId] ??
                                          line.expectedQty;
                                      if (current > 0) {
                                        setState(
                                          () => _countedQuantities[line.variantId] =
                                              current - 1,
                                        );
                                      }
                                    },
                            ),
                            SizedBox(
                              width: 50,
                              child: TextFormField(
                                key: ValueKey('${line.variantId}_$counted'),
                                initialValue: hasCounted ? '$counted' : '',
                                textAlign: TextAlign.center,
                                keyboardType: TextInputType.number,
                                enabled: !inputsLocked,
                                decoration: const InputDecoration(
                                  hintText: '-',
                                  isDense: true,
                                  contentPadding: EdgeInsets.symmetric(
                                    vertical: 6,
                                  ),
                                ),
                                onChanged: (val) {
                                  final parsed = int.tryParse(val);
                                  if (parsed != null && parsed >= 0) {
                                    setState(
                                      () => _countedQuantities[line.variantId] =
                                          parsed,
                                    );
                                  }
                                },
                              ),
                            ),
                            IconButton(
                              icon: const Icon(
                                Icons.add_circle_outline,
                                size: 20,
                              ),
                              onPressed: inputsLocked
                                  ? null
                                  : () {
                                      final current =
                                          _countedQuantities[line.variantId] ??
                                          line.expectedQty;
                                      setState(
                                        () => _countedQuantities[line.variantId] =
                                            current + 1,
                                      );
                                    },
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStatCard(
    String label,
    String value,
    IconData icon,
    Color color,
  ) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFFE5E7EB)),
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      color: const Color(0xFF6B7280),
                    ),
                  ),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF111827),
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
}
