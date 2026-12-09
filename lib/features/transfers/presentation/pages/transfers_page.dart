// ignore_for_file: deprecated_member_use
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/widgets/threadstock_page_header.dart';
import '../../../../core/responsive/responsive_values.dart';
import '../../../../core/theme/threadstock_typography.dart';

import '../../../../core/auth/authorization_service.dart';
import '../../../../core/business/current_business_service.dart';
import '../../../../core/responsive/desktop_layout.dart';
import '../../../../core/widgets/threadstock_hover_row.dart';
import '../../../../core/widgets/threadstock_tooltip.dart';

import '../widgets/dispatch_transfer_view.dart';
import '../widgets/new_stock_transfer_view.dart';
import '../widgets/receive_transfer_view.dart';
import '../widgets/receiving_queue_view.dart';
import '../widgets/transfer_order_detail_view.dart';
import '../../../inventory/data/location_repository.dart';
import '../../../inventory/domain/models/stock_location.dart';
import '../../data/transfers_repository.dart';
import '../../domain/transfers_change_notifier.dart';
import 'package:threadstock/core/logging/app_logger.dart';

enum TransfersViewMode {
  overview,
  orderDetail,
  dispatchTransfer,
  receiveTransfer,
  receivingQueue,
  newTransfer,
}

class TransfersPage extends StatefulWidget {
  const TransfersPage({
    super.key,
    this.initialMode = TransfersViewMode.overview,
    this.initialTransferId = '',
    this.onTitleChanged,
    this.onNavigateToOverview,
    this.repository,
    this.clock,
  });

  final TransfersViewMode initialMode;
  final String initialTransferId;
  final ValueChanged<String>? onTitleChanged;
  final VoidCallback? onNavigateToOverview;
  final TransfersRepository? repository;
  final DateTime Function()? clock;

  @override
  State<TransfersPage> createState() => _TransfersPageState();
}

class _StockTransfer {
  const _StockTransfer({
    required this.id,
    required this.transferNumber,
    this.sourceLocationId,
    this.destinationLocationId,
    required this.fromLocation,
    required this.toLocation,
    required this.itemsSummary,
    this.totalItems = 0,
    this.totalUnits = 0,
    required this.createdDate,
    this.createdDateTime,
    required this.createdTimestamp,
    required this.eta,
    required this.status,
    this.domainStatus = 'draft',
    required this.statusBg,
    required this.statusColor,
    required this.items,
  });

  final String id;
  final String transferNumber;
  final String? sourceLocationId;
  final String? destinationLocationId;
  final String fromLocation;
  final String toLocation;
  final String itemsSummary;
  final int totalItems;
  final int totalUnits;
  final String createdDate;
  final DateTime? createdDateTime;
  final String createdTimestamp;
  final String eta;
  final String status;
  final String domainStatus;
  final Color statusBg;
  final Color statusColor;
  final List<_TransferItem> items;
}

class _TransferItem {
  const _TransferItem({
    required this.name,
    required this.variant,
    required this.quantity,
    required this.imageAsset,
  });

  final String name;
  final String variant;
  final String quantity;
  final String imageAsset;
}

class _TransfersPageState extends State<TransfersPage> {
  late TransfersViewMode _mode;
  late String _transferId;
  int _selectedTab =
      0; // 0: All, 1: In Transit, 2: Pending, 3: Completed, 4: Draft
  String? _selectedTransferId;
  final Set<String> _selectedRowIds = {};
  final _searchController = TextEditingController();
  final LocationRepository _locationRepository = LocationRepository();
  List<StockLocation> _locations = [];
  bool _isLoading = true;
  bool _hasError = false;
  String? _errorMessage;
  bool _isAiCardDismissed = false;

  // Authoritative side panel items state
  int _sidePanelRequestId = 0;
  bool _isLoadingSidePanel = false;
  String? _sidePanelError;
  List<_TransferItem> _sidePanelItems = [];
  int? _sidePanelTotalUnits;
  String? _sidePanelLoadedTransferId;

  TransfersRepository get _transfersRepo =>
      widget.repository ?? TransfersRepository.instance;

  final List<_StockTransfer> _transfers = [];

  _StockTransfer? get _selectedTransfer {
    try {
      return _transfers.firstWhere((t) => t.id == _selectedTransferId);
    } catch (_) {
      return null;
    }
  }

  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _transferId = widget.initialTransferId;
    _searchController.addListener(() {
      setState(() {});
    });
    CurrentBusinessService.instance.addListener(_handleBusinessContextChanged);
    TransfersChangeNotifier.instance.addListener(_handleTransfersRealtimeChanged);
    _loadInitialData();
  }

  void _handleTransfersRealtimeChanged() {
    if (!mounted) return;
    final activeBiz = CurrentBusinessService.instance.currentBusinessId;
    final changedBiz = TransfersChangeNotifier.instance.lastBusinessId;
    if (changedBiz != null && activeBiz != null && changedBiz != activeBiz) {
      return;
    }
    if (_mode == TransfersViewMode.overview ||
        _mode == TransfersViewMode.receivingQueue) {
      unawaited(_loadTransfers());
    }
  }

  @override
  void didUpdateWidget(TransfersPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialMode != oldWidget.initialMode &&
        widget.initialMode != _mode) {
      _transitionToMode(widget.initialMode);
    }
    if (widget.initialTransferId != oldWidget.initialTransferId) {
      if (widget.initialTransferId.isEmpty) {
        setState(() {
          _transferId = '';
          _selectedTransferId = null;
        });
        _loadSidePanelDetails(null);
      } else if (widget.initialTransferId != _transferId) {
        setState(() {
          _transferId = widget.initialTransferId;
          _selectedTransferId = widget.initialTransferId;
        });
        _loadSidePanelDetails(widget.initialTransferId);
      }
    }
  }

  Future<void> _transitionToMode(
    TransfersViewMode targetMode, {
    String? targetTitle,
  }) async {
    if (!mounted) return;
    final gen = ++_loadGeneration;
    setState(() {
      _mode = targetMode;
      if (targetTitle != null) {
        widget.onTitleChanged?.call(targetTitle);
      }
    });

    if (targetMode == TransfersViewMode.overview ||
        targetMode == TransfersViewMode.receivingQueue) {
      await _loadTransfers(expectedGen: gen);
    }
  }

  void _handleBusinessContextChanged() {
    if (!mounted) return;
    final gen = ++_loadGeneration;
    ++_sidePanelRequestId; // Immediately invalidate in-flight detail requests
    setState(() {
      _transfers.clear();
      _selectedTransferId = null;
      _selectedRowIds.clear();
      _sidePanelItems = [];
      _sidePanelTotalUnits = null;
      _sidePanelLoadedTransferId = null;
      _isLoadingSidePanel = false;
      _sidePanelError = null;
      _isLoading = true;
      _hasError = false;
      _errorMessage = null;
    });
    _loadInitialData(expectedGen: gen);
  }

  Future<void> _loadInitialData({int? expectedGen}) async {
    final gen = expectedGen ?? ++_loadGeneration;
    try {
      final locs = await _locationRepository.getLocations();
      if (!mounted || gen != _loadGeneration) return;
      setState(() => _locations = locs);
    } catch (error, stackTrace) {
      AppLogger.swallowed('TransfersPage', 'Handled exception in _loadInitialData', error, stackTrace);
    }
    if (!mounted || gen != _loadGeneration) return;
    await _loadTransfers(expectedGen: gen);
  }

  Future<void> _loadTransfers({int? expectedGen}) async {
    final gen = expectedGen ?? ++_loadGeneration;
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _hasError = false;
      _errorMessage = null;
    });

    final activeLocId = CurrentBusinessService.instance.currentLocationId;
    final isAllLocs = CurrentBusinessService.instance.isAllLocations;
    final String? destFilter =
        (_mode == TransfersViewMode.receivingQueue &&
            !isAllLocs &&
            activeLocId != null &&
            activeLocId.isNotEmpty &&
            activeLocId != 'all')
        ? activeLocId
        : null;

    try {
      final rows = await _transfersRepo.getTransfers(
        destinationLocationId: destFilter,
      );
      if (!mounted || gen != _loadGeneration) return;
      final loaded = rows.map((r) {
        final rawStatus = (r['status'] as String? ?? 'draft').toLowerCase();
        String displayStatus;
        Color bg;
        Color fg;

        switch (rawStatus) {
          case 'in_transit':
            displayStatus = 'In Transit';
            bg = const Color(0xFFEFF6FF);
            fg = const Color(0xFF2563EB);
            break;
          case 'pending':
            displayStatus = 'Pending';
            bg = const Color(0xFFFFFBEB);
            fg = const Color(0xFFD97706);
            break;
          case 'received':
          case 'completed':
            displayStatus = 'Completed';
            bg = const Color(0xFFECFDF5);
            fg = const Color(0xFF059669);
            break;
          case 'cancelled':
            displayStatus = 'Cancelled';
            bg = const Color(0xFFFEF2F2);
            fg = const Color(0xFFDC2626);
            break;
          case 'draft':
          default:
            displayStatus = 'Draft';
            bg = const Color(0xFFF3F4F6);
            fg = const Color(0xFF4B5563);
            break;
        }

        final createdAtStr = r['created_at']?.toString() ?? '';
        final parsedDate = createdAtStr.isNotEmpty
            ? DateTime.tryParse(createdAtStr)?.toUtc()
            : null;
        final dateFormatted = parsedDate != null
            ? '${parsedDate.year}-${parsedDate.month.toString().padLeft(2, '0')}-${parsedDate.day.toString().padLeft(2, '0')}'
            : '—';
        final createdTimestamp = parsedDate != null
            ? '$dateFormatted · ${parsedDate.hour.toString().padLeft(2, '0')}:${parsedDate.minute.toString().padLeft(2, '0')} UTC'
            : '—';
        final totalItems = (r['total_items'] as num?)?.toInt() ?? 0;
        final totalUnits = (r['total_units'] as num?)?.toInt() ?? 0;

        final rawId = r['id']?.toString() ?? '';
        final rawNumber =
            r['transfer_number']?.toString() ??
            (rawId.isNotEmpty ? rawId : 'TRF');
        final uuid = rawId.isNotEmpty ? rawId : rawNumber;

        return _StockTransfer(
          id: uuid,
          transferNumber: rawNumber,
          sourceLocationId: r['source_location_id']?.toString(),
          destinationLocationId: r['destination_location_id']?.toString(),
          fromLocation: r['source_location_name'] as String? ?? 'Source',
          toLocation:
              r['destination_location_name'] as String? ?? 'Destination',
          itemsSummary: '$totalItems styles ($totalUnits units)',
          totalItems: totalItems,
          totalUnits: totalUnits,
          createdDate: dateFormatted,
          createdDateTime: parsedDate,
          createdTimestamp: createdTimestamp,
          eta: '—',
          status: displayStatus,
          domainStatus: rawStatus,
          statusBg: bg,
          statusColor: fg,
          items: const [],
        );
      }).toList();

      setState(() {
        _transfers
          ..clear()
          ..addAll(loaded);
        _isLoading = false;
        _hasError = false;
        if (_transfers.isNotEmpty) {
          if (_selectedTransferId == null ||
              !_transfers.any((t) => t.id == _selectedTransferId)) {
            _selectedTransferId = _transfers.first.id;
          }
          if (_transferId.isEmpty) {
            _transferId = _transfers.first.id;
          }
        }
      });
      if (_selectedTransferId != null) {
        unawaited(_loadSidePanelDetails(_selectedTransferId));
      }
    } catch (e) {
      AppLogger.warn('TransfersPage', 'Failed to load transfers: $e');
      if (!mounted || gen != _loadGeneration) return;
      setState(() {
        _isLoading = false;
        _hasError = true;
        _errorMessage = e.toString();
      });
    }
  }

  Future<void> _loadSidePanelDetails(String? transferId) async {
    // Always advance request ID immediately to invalidate prior in-flight requests
    final requestId = ++_sidePanelRequestId;
    final capturedBizId = CurrentBusinessService.instance.currentBusinessId;
    final capturedLocId = CurrentBusinessService.instance.currentLocationId;

    bool isRequestValid() {
      if (!mounted) return false;
      if (requestId != _sidePanelRequestId) return false;
      if (_selectedTransferId != transferId) return false;
      final currentBizId = CurrentBusinessService.instance.currentBusinessId;
      final currentLocId = CurrentBusinessService.instance.currentLocationId;
      if (capturedBizId != currentBizId || capturedLocId != currentLocId)
        return false;
      return true;
    }

    if (transferId == null || transferId.isEmpty) {
      if (mounted) {
        setState(() {
          _sidePanelLoadedTransferId = null;
          _sidePanelItems = [];
          _sidePanelTotalUnits = null;
          _isLoadingSidePanel = false;
          _sidePanelError = null;
        });
      }
      return;
    }

    if (mounted) {
      setState(() {
        _isLoadingSidePanel = true;
        _sidePanelError = null;
        if (_sidePanelLoadedTransferId != transferId) {
          _sidePanelItems = [];
          _sidePanelTotalUnits = null;
          _sidePanelLoadedTransferId = transferId;
        }
      });
    }

    try {
      final isUuid = RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(transferId.trim());
      if (!isUuid) {
        if (!isRequestValid()) return;
        final selected = _selectedTransfer;
        setState(() {
          _isLoadingSidePanel = false;
          _sidePanelItems = selected?.items ?? [];
          _sidePanelTotalUnits = selected?.totalUnits;
          _sidePanelError = null;
        });
        return;
      }

      final details = await _transfersRepo.getTransferDetails(
        transferId: transferId.trim(),
      );
      if (!isRequestValid()) return;

      if (details == null) {
        setState(() {
          _isLoadingSidePanel = false;
          _sidePanelError = 'Transfer details not found';
        });
        return;
      }

      final lines = (details['lines'] as List<dynamic>?) ?? [];
      int sumUnits = 0;
      final loadedItems = lines.map((l) {
        final line = l as Map<String, dynamic>;
        final productName = line['product_name']?.toString() ?? 'Item';
        final sku = line['sku']?.toString() ?? '';
        final rawQty = line['quantity'];
        final qty =
            (rawQty is num
                ? rawQty.toInt()
                : int.tryParse(rawQty?.toString() ?? '0')) ??
            0;
        sumUnits += qty;
        return _TransferItem(
          name: productName,
          variant: sku.isNotEmpty ? 'SKU: $sku' : '',
          quantity: 'Qty: $qty',
          imageAsset: 'assets/images/placeholder.png',
        );
      }).toList();

      setState(() {
        _isLoadingSidePanel = false;
        _sidePanelItems = loadedItems;
        _sidePanelTotalUnits = sumUnits;
        _sidePanelError = null;
      });
    } catch (e) {
      if (!isRequestValid()) return;
      setState(() {
        _isLoadingSidePanel = false;
        _sidePanelError = 'Failed to load transfer items: $e';
      });
    }
  }

  void _openCreateTransfer() {
    setState(() {
      _mode = TransfersViewMode.newTransfer;
    });
    widget.onTitleChanged?.call('New Stock Transfer');
  }

  void _openTransferDetail(String transferId) {
    setState(() {
      _transferId = transferId;
      _selectedTransferId = transferId;
      _mode = TransfersViewMode.orderDetail;
    });
    widget.onTitleChanged?.call('Transfer Order Details');
  }

  @override
  void dispose() {
    CurrentBusinessService.instance.removeListener(
      _handleBusinessContextChanged,
    );
    TransfersChangeNotifier.instance.removeListener(
      _handleTransfersRealtimeChanged,
    );
    _searchController.dispose();
    super.dispose();
  }

  List<_StockTransfer> get _filteredTransfers {
    final query = _searchController.text.trim().toLowerCase();

    return _transfers.where((transfer) {
      // 1. Tab Filter
      if (_selectedTab == 1 && transfer.status != 'In Transit') return false;
      if (_selectedTab == 2 && transfer.status != 'Pending') return false;
      if (_selectedTab == 3 && transfer.status != 'Completed') return false;
      if (_selectedTab == 4 && transfer.status != 'Draft') return false;
      if (_selectedTab == 5 && transfer.status != 'Cancelled') return false;

      // 2. Search Query Filter
      if (query.isNotEmpty) {
        final matchesQuery =
            transfer.id.toLowerCase().contains(query) ||
            transfer.transferNumber.toLowerCase().contains(query) ||
            transfer.fromLocation.toLowerCase().contains(query) ||
            transfer.toLocation.toLowerCase().contains(query) ||
            transfer.itemsSummary.toLowerCase().contains(query) ||
            transfer.status.toLowerCase().contains(query);
        if (!matchesQuery) return false;
      }

      return true;
    }).toList();
  }

  void _showFeedback(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(
              Icons.check_circle_rounded,
              color: Color(0xFFBA8A55),
              size: 18,
            ),
            const SizedBox(width: 10),
            Text(
              message,
              style: GoogleFonts.inter(fontSize: 13, color: Colors.white),
            ),
          ],
        ),
        backgroundColor: const Color(0xFF1E1C1A),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selectedTransfer = _selectedTransfer;
    if (_mode == TransfersViewMode.receivingQueue) {
      final activeLocId = CurrentBusinessService.instance.currentLocationId;
      final isAllLocs = CurrentBusinessService.instance.isAllLocations;

      final eligibleShipments = _transfers
          .where((t) {
            final isEligibleStatus =
                t.domainStatus == 'in_transit' ||
                t.domainStatus == 'pending' ||
                t.domainStatus == 'completed' ||
                t.domainStatus == 'received' ||
                t.status == 'In Transit' ||
                t.status == 'Pending' ||
                t.status == 'Completed' ||
                t.status == 'Received';
            if (!isEligibleStatus) return false;

            // Enforce receiving queue destination scope:
            if (!isAllLocs &&
                activeLocId != null &&
                activeLocId.isNotEmpty &&
                activeLocId != 'all') {
              return t.destinationLocationId != null &&
                  t.destinationLocationId!.isNotEmpty &&
                  t.destinationLocationId == activeLocId;
            }
            return true;
          })
          .map(
            (t) => InboundShipmentItem(
              poNumber: t.transferNumber,
              transferNumber: t.transferNumber,
              transferId: t.id,
              sourceLocationId: t.sourceLocationId,
              destinationLocationId: t.destinationLocationId,
              supplierCode: 'TRF',
              sourceLocationCode: t.fromLocation.length >= 3
                  ? t.fromLocation.substring(0, 3).toUpperCase()
                  : 'TRF',
              supplierName: '${t.fromLocation} → ${t.toLocation}',
              sourceLocationName: t.fromLocation,
              destinationLocationName: t.toLocation,
              createdDate: t.createdDate,
              createdAt: t.createdDateTime,
              itemsCount: t.itemsSummary,
              status: t.status,
              domainStatus: t.domainStatus,
              trackingId: '—',
            ),
          )
          .toList();

      return Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopContentConstraint(
          verticalPadding: 16,
          child: ReceivingQueueView(
            destinationLocationId: isAllLocs ? null : activeLocId,
            shipments: eligibleShipments,
            isLoading: _isLoading,
            hasError: _hasError,
            errorMessage: _errorMessage,
            onRetry: () => _loadTransfers(),
            clock: widget.clock,
            onSelectTransfer: (transferUuid) {
              final trimmed = transferUuid.trim();
              if (RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(trimmed)) {
                setState(() {
                  _transferId = trimmed;
                  _mode = TransfersViewMode.receiveTransfer;
                  widget.onTitleChanged?.call('Receiving Workflow');
                });
              }
            },
            onSelectPo:
                null, // TransfersPage only processes stock transfers, never purchase orders
            onLogReceipt: () {
              final targetId =
                  _selectedTransfer?.id ??
                  (_transfers.isNotEmpty ? _transfers.first.id : '');
              if (targetId.isNotEmpty &&
                  RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(targetId)) {
                setState(() {
                  _transferId = targetId;
                  _mode = TransfersViewMode.receiveTransfer;
                  widget.onTitleChanged?.call('Receiving Workflow');
                });
              }
            },
          ),
        ),
      );
    }

    if (_mode == TransfersViewMode.receiveTransfer) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopContentConstraint(
          verticalPadding: 16,
          child: ReceiveTransferView(
            transferId: _transferId,
            repository: _transfersRepo,
            onViewTransfer: () {
              _transitionToMode(
                TransfersViewMode.receivingQueue,
                targetTitle: 'Receiving',
              );
            },
            onNavigateBack: () {
              _transitionToMode(
                TransfersViewMode.overview,
                targetTitle: 'Transfers',
              );
            },
            onCompleteReceiving: () async {
              // Exact single ownership: ReceiveTransferView already completed the mutation.
              // TransfersPage transitions to overview, loads overview-scoped dataset, and invalidates older requests.
              await _transitionToMode(
                TransfersViewMode.overview,
                targetTitle: 'Transfers',
              );
            },
          ),
        ),
      );
    }

    if (_mode == TransfersViewMode.dispatchTransfer) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopContentConstraint(
          verticalPadding: 16,
          child: DispatchTransferView(
            transferId: _transferId,
            repository: _transfersRepo,
            sourceName: selectedTransfer?.fromLocation ?? 'Source Location',
            destName: selectedTransfer?.toLocation ?? 'Destination Location',
            onNavigateBack: () {
              _transitionToMode(
                TransfersViewMode.overview,
                targetTitle: 'Transfers',
              );
            },
            onMarkAsDispatched: () async {
              await _transitionToMode(
                TransfersViewMode.overview,
                targetTitle: 'Transfers',
              );
            },
          ),
        ),
      );
    }

    if (_mode == TransfersViewMode.orderDetail) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopContentConstraint(
          verticalPadding: 16,
          child: TransferOrderDetailView(
            transferId: _transferId,
            repository: _transfersRepo,
            status: selectedTransfer?.status ?? 'Draft',
            sourceName: selectedTransfer?.fromLocation ?? 'Primary Facility',
            destName: selectedTransfer?.toLocation ?? 'Destination Store',
            createdOn: selectedTransfer?.createdTimestamp ?? '',
            totalUnits: selectedTransfer?.itemsSummary ?? '0 units',
            onDispatchTransfer: () {
              setState(() {
                _transferId = selectedTransfer?.id ?? _transferId;
                _mode = TransfersViewMode.dispatchTransfer;
                widget.onTitleChanged?.call('Dispatch Transfer');
              });
            },
            onReceiveTransfer: () {
              setState(() {
                _transferId = selectedTransfer?.id ?? _transferId;
                _mode = TransfersViewMode.receiveTransfer;
                widget.onTitleChanged?.call('Receiving Workflow');
              });
            },
            onCancelTransfer: () async {
              await _transitionToMode(
                TransfersViewMode.overview,
                targetTitle: 'Transfers',
              );
            },
          ),
        ),
      );
    }

    if (_mode == TransfersViewMode.newTransfer) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopContentConstraint(
          maxWidth: 1360,
          child: NewStockTransferView(
            transfersRepository: _transfersRepo,
            onSaveDraft: () {
              _transitionToMode(
                TransfersViewMode.overview,
                targetTitle: 'Transfers',
              );
            },
            onShipTransfer: () {
              _transitionToMode(
                TransfersViewMode.overview,
                targetTitle: 'Transfers',
              );
            },
            onNavigateBack: () {
              _transitionToMode(
                TransfersViewMode.overview,
                targetTitle: 'Transfers',
              );
            },
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: DesktopContentConstraint(
        verticalPadding: 24,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(),
              const SizedBox(height: 20),
              if (_isLoading)
                _buildLoadingState()
              else if (_hasError)
                _buildErrorState()
              else if (_transfers.isEmpty)
                _buildTrueEmptyState()
              else ...[
                _buildTabsRow(),
                const SizedBox(height: 18),
                _buildFilterToolbar(),
                const SizedBox(height: 16),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final isWide = constraints.maxWidth >= 1050;

                    if (isWide) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Left: Stock Transfers Main Section
                          Expanded(
                            child: RepaintBoundary(child: _buildTableCard()),
                          ),
                          const SizedBox(width: 20),

                          // Right: AI Auto-Replenishment + Transfer Details
                          SizedBox(
                            width: 360,
                            child: RepaintBoundary(
                              child: Column(
                                children: [
                                  if (!_isAiCardDismissed) ...[
                                    _buildAiAutoReplenishmentCard(),
                                    const SizedBox(height: 20),
                                  ],
                                  if (selectedTransfer != null)
                                    _buildTransferDetailsCard(selectedTransfer),
                                ],
                              ),
                            ),
                          ),
                        ],
                      );
                    }

                    // Compact Layout
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        RepaintBoundary(child: _buildTableCard()),
                        const SizedBox(height: 24),
                        if (!_isAiCardDismissed) ...[
                          RepaintBoundary(
                            child: _buildAiAutoReplenishmentCard(),
                          ),
                          const SizedBox(height: 20),
                        ],
                        if (selectedTransfer != null)
                          RepaintBoundary(
                            child: _buildTransferDetailsCard(selectedTransfer),
                          ),
                      ],
                    );
                  },
                ),
              ],
              const SizedBox(height: 40),
            ],
          ),
        ),
      ),
    );
  }

  // ========================================================
  // 1. HEADER ROW: Transfers [+ count and CTA when transfers exist]
  // ========================================================
  Widget _buildHeader() {
    final hasTransfers = !_isLoading && !_hasError && _transfers.isNotEmpty;
    final canManage = AuthorizationService.instance.can('transfers.manage');

    return ThreadStockPageHeader(
      title: 'Transfers',
      titleBadge: hasTransfers
          ? Text(
              _transfers.length == 1
                  ? '1 transfer active'
                  : '${_transfers.length} transfers active',
              style: GoogleFonts.inter(
                fontSize: 14,
                color: const Color(0xFF6B6358),
              ),
            )
          : null,
      actions: [
        // Direct, discoverable Receiving Queue entry
        Container(
          constraints: const BoxConstraints(
            minHeight: ThreadStockLayout.buttonHeight,
          ),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(
              ThreadStockLayout.controlRadius,
            ),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              key: const ValueKey('header_receiving_queue_btn'),
              borderRadius: BorderRadius.circular(
                ThreadStockLayout.controlRadius,
              ),
              onTap: () {
                _transitionToMode(
                  TransfersViewMode.receivingQueue,
                  targetTitle: 'Receiving',
                );
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8.5,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.call_received_rounded,
                      size: 16,
                      color: Color(0xFF1E293B),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Receiving Queue',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF1E293B),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (hasTransfers && canManage) ...[
          Container(
            constraints: const BoxConstraints(
              minHeight: ThreadStockLayout.buttonHeight,
            ),
            decoration: BoxDecoration(
              color: const Color(0xFF1E1C1A),
              borderRadius: BorderRadius.circular(
                ThreadStockLayout.controlRadius,
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF1E1C1A).withOpacity(0.12),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                key: const ValueKey('header_create_transfer_btn'),
                borderRadius: BorderRadius.circular(
                  ThreadStockLayout.controlRadius,
                ),
                onTap: _openCreateTransfer,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 9,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.add_rounded,
                        size: 17,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Create Transfer',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  // ========================================================
  // TRUE EMPTY STATE (totalTransfers == 0)
  // ========================================================
  Widget _buildTrueEmptyState() {
    final canManage = AuthorizationService.instance.can('transfers.manage');

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 56),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.94),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE8DFD3), width: 1.1),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.03),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Transfer Icon inside soft ivory circle badge
              Container(
                width: 64,
                height: 64,
                decoration: const BoxDecoration(
                  color: Color(0xFFF5EDE1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.swap_horiz_rounded,
                  size: 30,
                  color: Color(0xFFBA8A55),
                ),
              ),
              const SizedBox(height: 20),

              // Title
              Text(
                'No transfers yet',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF1E1C1A),
                  letterSpacing: -0.2,
                ),
              ),
              const SizedBox(height: 8),

              // Description
              Text(
                'Move stock between your locations by creating your first transfer.',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF7E766B),
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 28),

              // Action Buttons: Receiving Queue and Create Transfer
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 14,
                runSpacing: 12,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        key: const ValueKey('empty_state_receiving_queue_btn'),
                        borderRadius: BorderRadius.circular(8),
                        onTap: () {
                          _transitionToMode(
                            TransfersViewMode.receivingQueue,
                            targetTitle: 'Receiving',
                          );
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 12,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.call_received_rounded,
                                size: 17,
                                color: Color(0xFF1E293B),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Receiving Queue',
                                style: GoogleFonts.inter(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF1E293B),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (canManage)
                    Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E1C1A),
                        borderRadius: BorderRadius.circular(8),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF1E1C1A).withOpacity(0.14),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          key: const ValueKey(
                            'empty_state_create_transfer_btn',
                          ),
                          borderRadius: BorderRadius.circular(8),
                          onTap: _openCreateTransfer,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 22,
                              vertical: 12,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.add_rounded,
                                  size: 18,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'Create Transfer',
                                  style: GoogleFonts.inter(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              if (!canManage)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFAF7F2),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFE8DFD3)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.lock_outline_rounded,
                        size: 16,
                        color: Color(0xFF9E7036),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'Transfer management permissions required to create transfers.',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: const Color(0xFF7E766B),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ========================================================
  // LOADING STATE
  // ========================================================
  Widget _buildLoadingState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 80),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.94),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE8DFD3), width: 1.1),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 32,
              height: 32,
              child: CircularProgressIndicator(
                color: Color(0xFFBA8A55),
                strokeWidth: 2.5,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Loading transfers...',
              style: GoogleFonts.inter(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF7E766B),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ========================================================
  // ERROR STATE
  // ========================================================
  Widget _buildErrorState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 56),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.94),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE8DFD3), width: 1.1),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.03),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: const BoxDecoration(
                  color: Color(0xFFFEF2F2),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.error_outline_rounded,
                  size: 28,
                  color: Color(0xFFDC2626),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Unable to load transfers',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF1E1C1A),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _errorMessage != null && _errorMessage!.isNotEmpty
                    ? 'A problem occurred while retrieving stock transfer records ($_errorMessage). Please check your connection and try again.'
                    : 'A problem occurred while retrieving stock transfer records. Please check your connection and try again.',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF7E766B),
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: _loadTransfers,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: Text(
                  'Retry',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1E1C1A),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 11,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ========================================================
  // 2. STATUS TABS ROW
  // ========================================================
  Widget _buildTabsRow() {
    final tabs = [
      {'label': 'All', 'count': '${_transfers.length}'},
      {
        'label': 'In Transit',
        'count': '${_transfers.where((t) => t.status == "In Transit").length}',
      },
      {
        'label': 'Pending',
        'count': '${_transfers.where((t) => t.status == "Pending").length}',
      },
      {
        'label': 'Completed',
        'count': '${_transfers.where((t) => t.status == "Completed").length}',
      },
      {
        'label': 'Draft',
        'count': '${_transfers.where((t) => t.status == "Draft").length}',
      },
      {
        'label': 'Cancelled',
        'count': '${_transfers.where((t) => t.status == "Cancelled").length}',
      },
    ];

    return Container(
      decoration: const BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Color(0xFFE8DFD3), width: 1.0),
        ),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: List.generate(tabs.length, (index) {
            final tab = tabs[index];
            final isSelected = _selectedTab == index;

            return InkWell(
              onTap: () {
                setState(() {
                  _selectedTab = index;
                  final filtered = _filteredTransfers;
                  if (filtered.isNotEmpty) {
                    if (_selectedTransferId == null ||
                        !filtered.any((t) => t.id == _selectedTransferId)) {
                      _selectedTransferId = filtered.first.id;
                    }
                  } else {
                    _selectedTransferId = null;
                  }
                });
              },
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: isSelected
                          ? const Color(0xFFBA8A55)
                          : Colors.transparent,
                      width: 2.0,
                    ),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      tab['label']!,
                      style: GoogleFonts.inter(
                        fontSize: 13.5,
                        fontWeight: isSelected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: isSelected
                            ? const Color(0xFF1E1C1A)
                            : const Color(0xFF7E766B),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? const Color(0xFFFAF3E6)
                            : const Color(0xFFF3ECE1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        tab['count']!,
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: isSelected
                              ? const Color(0xFF9E6516)
                              : const Color(0xFF7E766B),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ),
      ),
    );
  }

  // ========================================================
  // 3. FILTER TOOLBAR
  // ========================================================
  Widget _buildFilterToolbar() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          // Search Input
          Container(
            width: 290,
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFDFD4C5)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.search_rounded,
                  size: 17,
                  color: Color(0xFF8A8275),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Search transfer ID, warehouse or items...',
                      hintStyle: GoogleFonts.inter(
                        fontSize: 12.5,
                        color: const Color(0xFF9E958A),
                      ),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),

          // Dropdown: From
          _buildDropdownFilter('From'),
          const SizedBox(width: 10),

          // Dropdown: To
          _buildDropdownFilter('To'),
          const SizedBox(width: 10),

          // Dropdown: Status
          _buildDropdownFilter('Status'),
          const SizedBox(width: 10),

          // Date Range Button
          Container(
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFDFD4C5)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.calendar_today_outlined,
                  size: 15,
                  color: Color(0xFF5E574E),
                ),
                const SizedBox(width: 6),
                Text(
                  'Date Range',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF1E1C1A),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),

          // More Filters Button
          Container(
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFDFD4C5)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.filter_list_rounded,
                  size: 16,
                  color: Color(0xFF5E574E),
                ),
                const SizedBox(width: 6),
                Text(
                  'More Filters',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF1E1C1A),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDropdownFilter(String label) {
    return Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFDFD4C5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF1E1C1A),
            ),
          ),
          const SizedBox(width: 6),
          const Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 16,
            color: Color(0xFF8A8275),
          ),
        ],
      ),
    );
  }

  // ========================================================
  // 4. MAIN TRANSFERS TABLE CARD
  // ========================================================
  Widget _buildTableCard() {
    final transfers = _filteredTransfers;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.94),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE8DFD3), width: 1.1),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.03),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        children: [
          // Enclose table in horizontal scroll with fixed 760px minimum width for safety
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: 760,
              child: Column(
                children: [
                  // Table Header Row
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: const BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: Color(0xFFEDE5DA),
                          width: 1.0,
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        _buildCheckbox(
                          value:
                              _selectedRowIds.length == transfers.length &&
                              transfers.isNotEmpty,
                          onChanged: (val) {
                            setState(() {
                              if (val == true) {
                                _selectedRowIds.addAll(
                                  transfers.map((t) => t.id),
                                );
                              } else {
                                _selectedRowIds.clear();
                              }
                            });
                          },
                        ),
                        const SizedBox(width: 14),
                        _buildTh('Transfer ID', flex: 2),
                        _buildTh('From', flex: 3),
                        _buildTh('To', flex: 3),
                        _buildTh('Items', flex: 2),
                        _buildTh('Created', flex: 2),
                        _buildTh('ETA', flex: 2),
                        _buildTh('Status', flex: 2),
                        const SizedBox(
                          width: 24,
                          child: Icon(
                            Icons.more_vert_rounded,
                            size: 16,
                            color: Color(0xFF8A8275),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Table Rows or Filtered Empty Message
                  if (transfers.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 48,
                        horizontal: 24,
                      ),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: const BoxDecoration(
                                color: Color(0xFFFAF7F2),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.search_off_rounded,
                                size: 22,
                                color: Color(0xFF8A8275),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'No transfers match the current filters.',
                              textAlign: TextAlign.center,
                              style: GoogleFonts.inter(
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF5E574E),
                              ),
                            ),
                            const SizedBox(height: 14),
                            OutlinedButton.icon(
                              onPressed: () {
                                setState(() {
                                  _selectedTab = 0;
                                  _searchController.clear();
                                });
                              },
                              icon: const Icon(
                                Icons.filter_alt_off_rounded,
                                size: 14,
                              ),
                              label: Text(
                                'Clear Filters',
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFF1E1C1A),
                                side: const BorderSide(
                                  color: Color(0xFFDFD4C5),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 8,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(6),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    ...transfers.map((transfer) {
                      final isRowSelected = _selectedTransferId == transfer.id;
                      final isChecked = _selectedRowIds.contains(transfer.id);

                      return ThreadStockHoverRow(
                        isSelected: isRowSelected,
                        onTap: () {
                          setState(() {
                            _selectedTransferId = transfer.id;
                          });
                          _loadSidePanelDetails(transfer.id);
                        },
                        onDoubleTap: () => _openTransferDetail(transfer.id),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        border: const Border(
                          bottom: BorderSide(
                            color: Color(0xFFF1EAE0),
                            width: 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            _buildCheckbox(
                              value: isChecked,
                              onChanged: (val) {
                                setState(() {
                                  if (val == true) {
                                    _selectedRowIds.add(transfer.id);
                                  } else {
                                    _selectedRowIds.remove(transfer.id);
                                  }
                                });
                              },
                            ),
                            const SizedBox(width: 14),

                            // Transfer ID
                            Expanded(
                              flex: 2,
                              child: Text(
                                transfer.transferNumber,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF1E1C1A),
                                ),
                              ),
                            ),

                            // From
                            Expanded(
                              flex: 3,
                              child: Text(
                                transfer.fromLocation,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: const Color(0xFF2A2520),
                                ),
                              ),
                            ),

                            // To
                            Expanded(
                              flex: 3,
                              child: Text(
                                transfer.toLocation,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF5E574E),
                                ),
                              ),
                            ),

                            // Items
                            Expanded(
                              flex: 2,
                              child: Text(
                                transfer.itemsSummary,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF5E574E),
                                ),
                              ),
                            ),

                            // Created
                            Expanded(
                              flex: 2,
                              child: Text(
                                transfer.createdDate,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF5E574E),
                                ),
                              ),
                            ),

                            // ETA
                            Expanded(
                              flex: 2,
                              child: Text(
                                transfer.eta,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF5E574E),
                                ),
                              ),
                            ),

                            // Status Badge
                            Expanded(
                              flex: 2,
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: transfer.statusBg,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    transfer.status,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.inter(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: transfer.statusColor,
                                    ),
                                  ),
                                ),
                              ),
                            ),

                            // Chevron Trailing
                            const SizedBox(
                              width: 24,
                              child: Icon(
                                Icons.chevron_right_rounded,
                                size: 18,
                                color: Color(0xFF8A8275),
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                ],
              ),
            ),
          ),

          // Pagination Footer
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  transfers.isEmpty
                      ? '0 matching transfers'
                      : 'Showing 1–${transfers.length} of ${transfers.length} transfers',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w400,
                    color: const Color(0xFF7E766B),
                  ),
                ),
                if (transfers.isNotEmpty)
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFDFD4C5)),
                        ),
                        child: Row(
                          children: [
                            Text(
                              '10 per page',
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF1E1C1A),
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 14,
                              color: Color(0xFF8A8275),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      const Icon(
                        Icons.chevron_left_rounded,
                        size: 18,
                        color: Color(0xFF8A8275),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(color: const Color(0xFFBA8A55)),
                        ),
                        child: Center(
                          child: Text(
                            '1',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFFBA8A55),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: Color(0xFF8A8275),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTh(String title, {required int flex}) {
    Widget text = Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: GoogleFonts.inter(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: const Color(0xFF7E766B),
      ),
    );

    if (title == 'From') {
      text = ThreadStockTooltip.fromKey(TooltipKey.transferSource, child: text);
    } else if (title == 'To') {
      text = ThreadStockTooltip.fromKey(
        TooltipKey.transferDestination,
        child: text,
      );
    } else if (title == 'ETA') {
      text = ThreadStockTooltip.fromKey(
        TooltipKey.expectedDelivery,
        child: text,
      );
    } else if (title == 'Status') {
      text = ThreadStockTooltip.fromKey(TooltipKey.status, child: text);
    } else if (title == 'Transfer ID') {
      text = ThreadStockTooltip(
        title: 'Transfer Order',
        description: 'Inter-branch stock transfer movement identifier.',
        icon: Icons.sync_alt_rounded,
        accent: TooltipAccent.transfers,
        child: text,
      );
    }

    return Expanded(flex: flex, child: text);
  }

  Widget _buildCheckbox({
    required bool value,
    required ValueChanged<bool?> onChanged,
  }) {
    return SizedBox(
      width: 18,
      height: 18,
      child: Checkbox(
        value: value,
        onChanged: onChanged,
        activeColor: const Color(0xFF1E1C1A),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        side: const BorderSide(color: Color(0xFFCDC2B4), width: 1.2),
      ),
    );
  }

  // ========================================================
  // 5. RIGHT PANEL - CARD 1: AI AUTO-REPLENISHMENT
  // ========================================================
  Widget _buildAiAutoReplenishmentCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.96),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFEADBCA), width: 1.1),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.04),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: AI Auto-Replenishment
          Row(
            children: [
              const Icon(
                Icons.auto_awesome_outlined,
                size: 18,
                color: Color(0xFFBA8A55),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'AI Auto-Replenishment',
                  style: ThreadStockTypography.cardTitle(
                    context,
                    color: const Color(0xFF946A36),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Inset Honest Box
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFFFAF7F2),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFEADBCA)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _transfers.isNotEmpty
                      ? 'Stock balancing active'
                      : 'Transfer Intelligence',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF1E1C1A),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _locations.length < 2
                      ? 'Add another location before creating an inter-location transfer.'
                      : 'Create a transfer to move physical stock between your store locations.',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                    color: const Color(0xFF5E574E),
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ========================================================
  // 6. RIGHT PANEL - CARD 2: TRANSFER DETAILS
  // ========================================================
  Widget _buildTransferDetailsCard(_StockTransfer transfer) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.96),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE8DFD3), width: 1.1),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.04),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Transfer Details + More
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  'Transfer Details',
                  style: ThreadStockTypography.cardTitle(
                    context,
                    color: const Color(0xFF181513),
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.more_horiz_rounded, size: 18),
                color: const Color(0xFF7E766B),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: () => _showFeedback('Transfer actions menu'),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Transfer ID
          _buildDetailRow('Transfer ID', transfer.transferNumber, isBold: true),
          const SizedBox(height: 10),

          // From
          _buildDetailRow('From', transfer.fromLocation),
          const SizedBox(height: 10),

          // To
          _buildDetailRow('To', transfer.toLocation),
          const SizedBox(height: 10),

          // Created On
          _buildDetailRow('Created On', transfer.createdTimestamp),
          const SizedBox(height: 10),

          // ETA
          _buildDetailRow('ETA', transfer.eta),
          const SizedBox(height: 10),

          // Total Styles & Total Units
          Builder(
            builder: (context) {
              final bool detailsLoaded =
                  _sidePanelLoadedTransferId == transfer.id &&
                  !_isLoadingSidePanel &&
                  _sidePanelError == null;
              final String stylesText;
              final String unitsText;

              if (detailsLoaded) {
                stylesText = '${_sidePanelItems.length}';
                unitsText = '${_sidePanelTotalUnits ?? 0}';
              } else if (_isLoadingSidePanel) {
                stylesText = transfer.totalItems > 0
                    ? '${transfer.totalItems}'
                    : '…';
                unitsText = transfer.totalUnits > 0
                    ? '${transfer.totalUnits}'
                    : '…';
              } else {
                stylesText = transfer.totalItems > 0
                    ? '${transfer.totalItems}'
                    : '${transfer.items.length}';
                unitsText = transfer.totalUnits > 0
                    ? '${transfer.totalUnits}'
                    : (transfer.items.isNotEmpty
                          ? '${transfer.items.length}'
                          : '—');
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildDetailRow('Total Styles', stylesText),
                  const SizedBox(height: 10),
                  _buildDetailRow('Total Units', unitsText),
                  const SizedBox(height: 10),
                ],
              );
            },
          ),

          // Status Badge Row
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Status',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF7E766B),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: transfer.statusBg,
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  transfer.status,
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: transfer.statusColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Items Header with authoritative count
          Builder(
            builder: (context) {
              final bool detailsLoaded =
                  _sidePanelLoadedTransferId == transfer.id &&
                  !_isLoadingSidePanel &&
                  _sidePanelError == null;
              final String countDisplay;

              if (detailsLoaded) {
                countDisplay = '${_sidePanelItems.length}';
              } else if (_isLoadingSidePanel) {
                countDisplay = '…';
              } else if (_sidePanelError != null) {
                countDisplay = '—';
              } else if (transfer.totalItems > 0) {
                countDisplay = '${transfer.totalItems}';
              } else if (transfer.items.isNotEmpty) {
                countDisplay = '${transfer.items.length}';
              } else {
                countDisplay = '0';
              }

              return Text(
                'Items ($countDisplay)',
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF1E1C1A),
                ),
              );
            },
          ),
          const SizedBox(height: 12),

          // Side panel items list / loading / error states
          if (_isLoadingSidePanel &&
              _sidePanelItems.isEmpty &&
              transfer.items.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Color(0xFFBA8A55),
                  ),
                ),
              ),
            )
          else if (_sidePanelError != null &&
              _sidePanelItems.isEmpty &&
              transfer.items.isEmpty)
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: const Color(0xFFFCA5A5)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _sidePanelError!,
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      color: const Color(0xFFDC2626),
                    ),
                  ),
                  const SizedBox(height: 6),
                  InkWell(
                    onTap: () => _loadSidePanelDetails(transfer.id),
                    child: Text(
                      'Retry loading items',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFFBA8A55),
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else ...[
            ...(((_sidePanelLoadedTransferId == transfer.id &&
                        !_isLoadingSidePanel &&
                        _sidePanelError == null)
                    ? _sidePanelItems
                    : (_sidePanelItems.isNotEmpty
                          ? _sidePanelItems
                          : transfer.items))
                .map((item) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            width: 42,
                            height: 42,
                            color: const Color(0xFF1A2740),
                            child: Image.asset(
                              item.imageAsset,
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) =>
                                  const Icon(
                                    Icons.checkroom_rounded,
                                    color: Color(0xFFBA8A55),
                                    size: 20,
                                  ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF1E1C1A),
                                ),
                              ),
                              if (item.variant.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  item.variant,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w400,
                                    color: const Color(0xFF7E766B),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          item.quantity,
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF1E1C1A),
                          ),
                        ),
                      ],
                    ),
                  );
                })),
            if ((_sidePanelLoadedTransferId == transfer.id &&
                    !_isLoadingSidePanel &&
                    _sidePanelError == null)
                ? _sidePanelItems.isEmpty
                : (_sidePanelItems.isEmpty && transfer.items.isEmpty))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'No items recorded for this transfer',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: const Color(0xFF7E766B),
                  ),
                ),
              ),
          ],
          const SizedBox(height: 14),

          // View all items link
          InkWell(
            onTap: () => _openTransferDetail(transfer.id),
            child: Row(
              children: [
                Text(
                  'View all items',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFFBA8A55),
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(
                  Icons.arrow_forward_rounded,
                  size: 14,
                  color: Color(0xFFBA8A55),
                ),
              ],
            ),
          ),
          // Open Order Details Primary Button
          SizedBox(
            width: double.infinity,
            height: 38,
            child: ElevatedButton.icon(
              key: const ValueKey('open_order_detail_btn'),
              onPressed: () => _openTransferDetail(transfer.id),
              icon: const Icon(Icons.open_in_new_rounded, size: 16),
              label: Text(
                'Open Order Details',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF181513),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                elevation: 0,
              ),
            ),
          ),
          const SizedBox(height: 10),

          // View Transfer History Outlined Button
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFEADBCA)),
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => _showFeedback('Transfer audit history opened.'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.access_time_rounded,
                        size: 16,
                        color: Color(0xFF1E1C1A),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'View Transfer History',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF1E1C1A),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailRow(String label, String value, {bool isBold = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: FontWeight.w400,
            color: const Color(0xFF7E766B),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.end,
            style: GoogleFonts.inter(
              fontSize: isBold ? 13.5 : 12.5,
              fontWeight: isBold ? FontWeight.w600 : FontWeight.w500,
              color: const Color(0xFF1E1C1A),
            ),
          ),
        ),
      ],
    );
  }
}
