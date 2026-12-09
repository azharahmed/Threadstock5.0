// ignore_for_file: deprecated_member_use
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/widgets/threadstock_page_header.dart';
import '../../../../core/responsive/responsive_values.dart';
import '../../../../core/theme/threadstock_typography.dart';

import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/auth/authorization_service.dart';
import '../../../../core/business/current_business_service.dart';
import '../../../../core/responsive/desktop_layout.dart';
import '../../../../core/widgets/safe_image.dart';
import '../../../../core/widgets/threadstock_hover_row.dart';
import '../../../../core/widgets/threadstock_tooltip.dart';
import '../widgets/access_restricted_view.dart';
import '../widgets/create_purchase_order_view.dart';
import '../widgets/purchase_order_detail_view.dart';
import '../widgets/purchase_order_status_badge.dart';
import '../widgets/return_to_supplier_view.dart';
import '../../../inventory/domain/inventory_change_notifier.dart';
import '../../data/purchasing_repository.dart';
import 'package:threadstock/core/logging/app_logger.dart';

enum PurchasingViewMode {
  overview,
  poDetail,
  accessRestricted,
  returnToSupplier,
  createPo,
}

class PurchasingPage extends StatefulWidget {
  const PurchasingPage({
    super.key,
    this.initialMode = PurchasingViewMode.overview,
    this.initialPoNumber = '',
    this.initialPoId = '',
    this.initialSupplierId,
    this.initialSupplierName,
    this.initialProductId,
    this.initialProductName,
    this.initialVariantId,
    this.initialVariantName,
    this.initialSku,
    this.initialLocationId,
    this.initialCostPrice,
    this.initialAvailable,
    this.onTitleChanged,
    this.onNavigateToDashboard,
  });

  final PurchasingViewMode initialMode;
  final String initialPoNumber;
  final String initialPoId;
  final String? initialSupplierId;
  final String? initialSupplierName;
  final String? initialProductId;
  final String? initialProductName;
  final String? initialVariantId;
  final String? initialVariantName;
  final String? initialSku;
  final String? initialLocationId;
  final int? initialCostPrice;
  final int? initialAvailable;
  final ValueChanged<String>? onTitleChanged;
  final VoidCallback? onNavigateToDashboard;

  @override
  State<PurchasingPage> createState() => _PurchasingPageState();
}

class _PurchaseOrder {
  const _PurchaseOrder({
    required this.id,
    required this.poNumber,
    required this.supplier,
    required this.destination,
    required this.itemsSummary,
    required this.totalValue,
    required this.eta,
    required this.status,
    required this.rawStatus,
    required this.statusBg,
    required this.statusColor,
    required this.createdOn,
    required this.createdBy,
    required this.notes,
    required this.reference,
    required this.orderedQuantity,
    required this.receivedQuantity,
    required this.remainingQuantity,
    required this.items,
  });

  final String id;
  final String poNumber;
  final String supplier;
  final String destination;
  final String itemsSummary;
  final String totalValue;
  final String eta;
  final String status;
  final String rawStatus;
  final Color statusBg;
  final Color statusColor;
  final String createdOn;
  final String createdBy;
  final String notes;
  final String reference;
  final int orderedQuantity;
  final int receivedQuantity;
  final int remainingQuantity;
  final List<_PoItem> items;

  PurchaseOrderActionPolicy policy({AuthorizationService? auth}) {
    final a = auth ?? AuthorizationService.instance;
    return PurchaseOrderActionPolicy.actionsFor(
      status: rawStatus.isNotEmpty ? rawStatus : status,
      remainingQuantity: remainingQuantity,
      orderedQuantity: orderedQuantity,
      receivedQuantity: receivedQuantity,
      hasManagePermission: a.can('purchasing.manage'),
      hasReceivePermission: a.can('purchasing.receive'),
      hasViewPermission: a.can('purchasing.view'),
    );
  }
}

class _PoItem {
  const _PoItem({
    required this.name,
    required this.variant,
    required this.quantity,
    this.orderedQuantity = 0,
    this.receivedQuantity = 0,
    this.remainingQuantity = 0,
    this.imageUrl,
    this.sku,
  });

  final String name;
  final String variant;
  final String quantity;
  final int orderedQuantity;
  final int receivedQuantity;
  final int remainingQuantity;
  final String? imageUrl;
  final String? sku;
}

class _PurchasingPageState extends State<PurchasingPage> {
  late PurchasingViewMode _mode;
  late String _selectedPoNumber;
  int _selectedTab = 0;
  String _selectedPoId = '';
  bool _isLoadingOrders = true;
  String? _ordersErrorMessage;
  int _loadOrdersGeneration = 0;
  final Set<String> _selectedRowIds = {};
  final _searchController = TextEditingController();

  List<_PurchaseOrder> _orders = [];

  _PurchaseOrder? get _selectedOrder {
    try {
      return _orders.firstWhere((po) => po.id == _selectedPoId);
    } catch (_) {
      if (_orders.isNotEmpty) return _orders.first;
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _selectedPoNumber = widget.initialPoNumber;
    _selectedPoId = widget.initialPoId;
    _searchController.addListener(() {
      setState(() {});
    });
    InventoryChangeNotifier.instance.addListener(_loadOrders);
    CurrentBusinessService.instance.addListener(_onBusinessChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_mode == PurchasingViewMode.accessRestricted) {
        widget.onTitleChanged?.call('Purchasing Settings');
      } else if (_mode == PurchasingViewMode.poDetail) {
        widget.onTitleChanged?.call('PO $_selectedPoNumber');
      } else if (_mode == PurchasingViewMode.returnToSupplier) {
        widget.onTitleChanged?.call('Return to Supplier');
      } else if (_mode == PurchasingViewMode.createPo) {
        widget.onTitleChanged?.call('Create Purchase Order');
      } else {
        widget.onTitleChanged?.call('Purchase Orders');
      }
    });
    _loadOrders();
  }

  void _onBusinessChanged() {
    if (!mounted) return;
    setState(() {
      _orders = [];
      _selectedPoId = '';
      _selectedRowIds.clear();
      _ordersErrorMessage = null;
    });
    _loadOrders();
  }

  @override
  void didUpdateWidget(covariant PurchasingPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialMode != widget.initialMode) {
      setState(() {
        _mode = widget.initialMode;
        if (widget.initialPoNumber.isNotEmpty) {
          _selectedPoNumber = widget.initialPoNumber;
        }
        if (widget.initialPoId.isNotEmpty) {
          _selectedPoId = widget.initialPoId;
        }
      });
      if (_mode == PurchasingViewMode.overview) {
        _loadOrders();
      }
    }
  }

  List<_PurchaseOrder> get _filteredOrders {
    final query = _searchController.text.trim().toLowerCase();
    return _orders.where((order) {
      final s = order.status.toLowerCase();
      if (_selectedTab == 1 && s != 'draft') return false;
      if (_selectedTab == 2 &&
          !s.contains('awaiting') &&
          !s.contains('pending'))
        return false;
      if (_selectedTab == 3 &&
          ![
            'ordered',
            'in transit',
            'in_transit',
            'partially_received',
            'partially received',
          ].contains(s))
        return false;
      if (_selectedTab == 4 && !['received', 'arrived'].contains(s))
        return false;

      if (query.isEmpty) return true;
      return order.poNumber.toLowerCase().contains(query) ||
          order.supplier.toLowerCase().contains(query) ||
          order.destination.toLowerCase().contains(query) ||
          order.status.toLowerCase().contains(query);
    }).toList();
  }

  @override
  void dispose() {
    InventoryChangeNotifier.instance.removeListener(_loadOrders);
    CurrentBusinessService.instance.removeListener(_onBusinessChanged);
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadOrders() async {
    final gen = ++_loadOrdersGeneration;
    setState(() {
      _isLoadingOrders = true;
      _ordersErrorMessage = null;
    });

    try {
      final businessId = CurrentBusinessService.instance.currentBusinessId;
      if (PurchasingRepository.testingPurchaseOrdersHandler != null) {
        final mockRows = PurchasingRepository.testingPurchaseOrdersHandler!(
          businessId ?? '',
        );
        final list = _parseOrderRows(mockRows);
        if (mounted && gen == _loadOrdersGeneration) {
          setState(() {
            _orders = list;
            _isLoadingOrders = false;
            _ordersErrorMessage = null;
          });
          if (_selectedOrder != null) {
            unawaited(_enrichSelectedOrder(_selectedOrder!.id));
          }
        }
        return;
      }

      final SupabaseClient sb;
      try {
        sb = Supabase.instance.client;
      } catch (_) {
        if (mounted && gen == _loadOrdersGeneration) {
          setState(() {
            _isLoadingOrders = false;
            _ordersErrorMessage = 'Database client is not available.';
          });
        }
        return;
      }
      if (businessId == null ||
          businessId.isEmpty ||
          businessId.startsWith('biz_')) {
        if (mounted && gen == _loadOrdersGeneration) {
          setState(() {
            _orders = [];
            _isLoadingOrders = false;
            _ordersErrorMessage = null;
          });
        }
        return;
      }
      final response = await sb
          .from('purchase_orders')
          .select('''
            id,
            po_number,
            status,
            created_at,
            expected_delivery_date,
            total_amount_cents,
            notes,
            reference,
            created_by,
            profiles:created_by (
              id,
              full_name
            ),
            suppliers (
              name
            ),
            locations (
              name
            ),
            purchase_order_lines (
              id,
              quantity,
              received_quantity,
              product_name,
              sku,
              product_id,
              variant_id
            )
          ''')
          .eq('business_id', businessId)
          .order('created_at', ascending: false)
          .limit(50);
      final list = _parseOrderRows(response as List);
      if (mounted && gen == _loadOrdersGeneration) {
        setState(() {
          _orders = list;
          _isLoadingOrders = false;
          _ordersErrorMessage = null;
        });
        if (_selectedOrder != null) {
          unawaited(_enrichSelectedOrder(_selectedOrder!.id));
        }
      }
    } on PostgrestException catch (e) {
      if (mounted && gen == _loadOrdersGeneration) {
        setState(() {
          _orders = [];
          _isLoadingOrders = false;
          _ordersErrorMessage =
              e.message.contains('permission') || e.code == '42501'
              ? 'Permission denied: purchasing.view required.'
              : 'Unable to load purchase orders. Please verify network or access permissions.';
        });
      }
    } catch (e) {
      AppLogger.warn('PurchasingPage', '_loadOrders error: $e');
      if (mounted && gen == _loadOrdersGeneration) {
        setState(() {
          _orders = [];
          _isLoadingOrders = false;
          _ordersErrorMessage =
              'Unable to load purchase orders. Please try again.';
        });
      }
    }
  }

  static List<_PurchaseOrder> _parseOrderRows(List dynamicRows) {
    return dynamicRows.map((rawRow) {
      final row = Map<String, dynamic>.from(rawRow as Map);
      final status = (row['status'] as String? ?? 'draft').trim();
      final (statusBg, statusColor) = _poStatusColors(status);
      final totalCents = (row['total_amount_cents'] as num?)?.toDouble() ?? 0;
      final suppMap = row['suppliers'] is Map ? row['suppliers'] as Map : null;
      final locMap = row['locations'] is Map ? row['locations'] as Map : null;
      final lines = (row['purchase_order_lines'] as List?) ?? const [];

      int totalOrdered = 0;
      int totalReceived = 0;
      for (final l in lines) {
        final lm = l as Map;
        final q = (lm['quantity'] as num?)?.toInt() ?? 0;
        final r = (lm['received_quantity'] as num?)?.toInt() ?? 0;
        totalOrdered += q;
        totalReceived += r;
      }
      final remaining = (totalOrdered - totalReceived).clamp(0, totalOrdered);

      final summary = lines.isEmpty
          ? '0 items'
          : '$totalOrdered units (${lines.length} lines)';

      String createdBy = '—';
      final profilesMap = row['profiles'] is Map
          ? row['profiles'] as Map
          : null;
      if (profilesMap != null && profilesMap['full_name'] != null) {
        final name = profilesMap['full_name'].toString().trim();
        if (name.isNotEmpty) createdBy = name;
      } else if (row['created_by_name'] != null) {
        final name = row['created_by_name'].toString().trim();
        if (name.isNotEmpty) createdBy = name;
      }

      final poItems = lines.map((l) {
        final lm = l as Map;
        final ordered = (lm['quantity'] as num?)?.toInt() ?? 0;
        final received = (lm['received_quantity'] as num?)?.toInt() ?? 0;
        final rem = (ordered - received).clamp(0, ordered);
        return _PoItem(
          name: lm['product_name'] as String? ?? 'Item',
          variant: lm['sku'] as String? ?? 'Default',
          quantity: '$ordered units',
          orderedQuantity: ordered,
          receivedQuantity: received,
          remainingQuantity: rem,
          sku: lm['sku'] as String?,
          imageUrl: lm['image_url'] as String?,
        );
      }).toList();

      return _PurchaseOrder(
        id: row['id'] as String,
        poNumber:
            row['po_number'] as String? ??
            (row['id'] as String).substring(0, 8).toUpperCase(),
        supplier:
            suppMap?['name'] as String? ??
            row['supplier_name'] as String? ??
            '—',
        destination:
            locMap?['name'] as String? ??
            row['destination_name'] as String? ??
            '—',
        itemsSummary: summary,
        totalValue: totalCents > 0 ? _poFormatCurrency(totalCents / 100) : '—',
        eta: _poFormatDate(row['expected_delivery_date'] as String? ?? ''),
        status: _poStatusDisplayName(status),
        rawStatus: status,
        statusBg: statusBg,
        statusColor: statusColor,
        createdOn: _poFormatDate(row['created_at'] as String? ?? ''),
        createdBy: createdBy,
        notes: row['notes'] as String? ?? '',
        reference: row['reference'] as String? ?? '—',
        orderedQuantity: totalOrdered,
        receivedQuantity: totalReceived,
        remainingQuantity: remaining,
        items: poItems,
      );
    }).toList();
  }

  Future<void> _enrichSelectedOrder(String poId) async {
    if (poId.isEmpty) return;
    try {
      final detail = await PurchasingRepository.instance.getPurchaseOrderDetail(
        poId,
      );
      if (!mounted) return;
      setState(() {
        final idx = _orders.indexWhere((o) => o.id == poId);
        if (idx != -1) {
          final old = _orders[idx];
          final enrichedItems = detail.lines.map((dl) {
            return _PoItem(
              name: dl.productName,
              variant: dl.variantDisplay,
              quantity: '${dl.orderedQuantity} units',
              orderedQuantity: dl.orderedQuantity,
              receivedQuantity: dl.receivedQuantity,
              remainingQuantity: dl.remainingQuantity,
              imageUrl: dl.imageUrl,
              sku: dl.sku,
            );
          }).toList();

          _orders[idx] = _PurchaseOrder(
            id: old.id,
            poNumber: detail.poNumber,
            supplier: detail.supplierName ?? old.supplier,
            destination: detail.destinationLocationName ?? old.destination,
            itemsSummary:
                '${detail.totalOrderedQuantity} units (${detail.lines.length} lines)',
            totalValue: detail.totalAmountCents > 0
                ? _poFormatCurrency(detail.totalAmountCents / 100)
                : old.totalValue,
            eta: _poFormatDate(detail.expectedDeliveryDate ?? ''),
            status: _poStatusDisplayName(detail.status),
            rawStatus: detail.status,
            statusBg: _poStatusColors(detail.status).$1,
            statusColor: _poStatusColors(detail.status).$2,
            createdOn: _poFormatDate(
              detail.createdAt?.toIso8601String() ?? old.createdOn,
            ),
            createdBy: detail.createdBy ?? old.createdBy,
            notes: detail.notes ?? old.notes,
            reference: detail.reference ?? old.reference,
            orderedQuantity: detail.totalOrderedQuantity,
            receivedQuantity: detail.totalReceivedQuantity,
            remainingQuantity: detail.totalRemainingQuantity,
            items: enrichedItems,
          );
        }
      });
    } catch (error, stackTrace) {
      AppLogger.swallowed('PurchasingPage', 'Handled exception in _poFormatCurrency', error, stackTrace);
    }
  }

  Future<void> _handleReceivePurchaseOrder(_PurchaseOrder po) async {
    final bizId = CurrentBusinessService.instance.currentBusinessId;
    if (bizId == null) return;
    try {
      final detail = await PurchasingRepository.instance.getPurchaseOrderDetail(
        po.id,
      );
      if (!mounted) return;
      final itemsToReceive = detail.lines
          .where((l) => l.remainingQuantity > 0)
          .map(
            (l) => ReceivePurchaseOrderLineInput(
              lineId: l.id,
              quantity: l.remainingQuantity,
            ),
          )
          .toList();

      if (itemsToReceive.isEmpty) {
        _showFeedback('All items for ${po.poNumber} are already received.');
        return;
      }

      final idempotencyKey = PurchasingRepository.generateIdempotencyKey();
      final result = await PurchasingRepository.instance
          .receivePurchaseOrderLines(
            purchaseOrderId: po.id,
            idempotencyKey: idempotencyKey,
            items: itemsToReceive,
          );

      if (result.success || result.idempotentReplay) {
        _showFeedback(
          'Purchase Order ${po.poNumber} received. Stock added via ledger.',
        );
        await _loadOrders();
        await _enrichSelectedOrder(po.id);
      } else {
        _showFeedback('Failed to receive Purchase Order.');
      }
    } catch (e) {
      _showFeedback(
        e is PurchasingException
            ? e.userMessage
            : 'Failed to receive Purchase Order: $e',
      );
    }
  }

  Future<void> _handleApprovePurchaseOrder(String poId, String poNumber) async {
    try {
      await PurchasingRepository.instance.approvePurchaseOrder(poId);
      _showFeedback('Purchase Order $poNumber approved.');
      await _loadOrders();
      await _enrichSelectedOrder(poId);
    } catch (e) {
      _showFeedback(
        e is PurchasingException ? e.userMessage : 'Failed to approve: $e',
      );
    }
  }

  Future<void> _handleRejectPurchaseOrder(String poId, String poNumber) async {
    try {
      await PurchasingRepository.instance.rejectPurchaseOrder(poId);
      _showFeedback('Purchase Order $poNumber rejected.');
      await _loadOrders();
      await _enrichSelectedOrder(poId);
    } catch (e) {
      _showFeedback(
        e is PurchasingException ? e.userMessage : 'Failed to reject: $e',
      );
    }
  }

  static (Color, Color) _poStatusColors(String status) {
    switch (status.toLowerCase()) {
      case 'awaiting_approval':
      case 'pending_approval':
      case 'pending':
        return (const Color(0xFFFBF0DF), const Color(0xFF9E6516));
      case 'ordered':
      case 'in_transit':
        return (const Color(0xFFEAF1FB), const Color(0xFF2662BA));
      case 'arrived':
      case 'received':
        return (const Color(0xFFE9F6EE), const Color(0xFF1F7A46));
      case 'cancelled':
      case 'rejected':
        return (const Color(0xFFFEE2E2), const Color(0xFFDC2626));
      default:
        return (const Color(0xFFF0EBE3), const Color(0xFF6B6358));
    }
  }

  static String _poStatusDisplayName(String status) {
    return status
        .replaceAll('_', ' ')
        .split(' ')
        .map((w) => w.isNotEmpty ? '${w[0].toUpperCase()}${w.substring(1)}' : w)
        .join(' ');
  }

  static String _poFormatCurrency(double amount) {
    if (amount >= 10000000)
      return '₹${(amount / 10000000).toStringAsFixed(1)}Cr';
    if (amount >= 100000) return '₹${(amount / 100000).toStringAsFixed(1)}L';
    if (amount >= 1000) {
      return '₹${amount.toStringAsFixed(0).replaceAllMapped(RegExp(r'(\d+?)(?=(\d\d)+(\d)(?!\d))'), (m) => '${m[1]},')}';
    }
    return '₹${amount.toStringAsFixed(0)}';
  }

  static String _poFormatDate(String iso) {
    if (iso.isEmpty) return '—';
    try {
      final dt = DateTime.parse(iso);
      const months = [
        'Jan',
        'Feb',
        'Mar',
        'Apr',
        'May',
        'Jun',
        'Jul',
        'Aug',
        'Sep',
        'Oct',
        'Nov',
        'Dec',
      ];
      return '${dt.day} ${months[dt.month - 1]} ${dt.year}';
    } catch (_) {
      return iso;
    }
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
    if (_mode == PurchasingViewMode.returnToSupplier) {
      final rPo = _selectedOrder;
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopContentConstraint(
          maxWidth: 1320,
          child: ReturnToSupplierView(
            poNumber: rPo?.poNumber ?? '—',
            supplier: rPo?.supplier ?? '—',
            poDate: rPo?.createdOn ?? '—',
            receivedDate: '—',
            onViewOriginalPo: () {
              setState(() {
                _mode = PurchasingViewMode.overview;
                widget.onTitleChanged?.call('Purchase Orders');
              });
            },
            onBack: () {
              setState(() {
                _mode = PurchasingViewMode.overview;
                widget.onTitleChanged?.call('Purchase Orders');
              });
            },
            onCancel: () {
              setState(() {
                _mode = PurchasingViewMode.overview;
                widget.onTitleChanged?.call('Purchase Orders');
              });
            },
            onCreatePurchaseReturn: () {
              _showFeedback(
                'Supplier Returns are currently in preview mode and cannot be submitted.',
              );
            },
            onSaveDraft: () {
              _showFeedback(
                'Supplier Return drafts are currently in preview mode and cannot be saved.',
              );
            },
          ),
        ),
      );
    }

    if (_mode == PurchasingViewMode.createPo) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopContentConstraint(
          maxWidth: 1320,
          child: CreatePurchaseOrderView(
            initialSupplierId: widget.initialSupplierId,
            initialSupplierName: widget.initialSupplierName,
            initialProductId: widget.initialProductId,
            initialProductName: widget.initialProductName,
            initialVariantId: widget.initialVariantId,
            initialVariantName: widget.initialVariantName,
            initialSku: widget.initialSku,
            initialLocationId: widget.initialLocationId,
            initialCostPrice: widget.initialCostPrice,
            initialAvailable: widget.initialAvailable,
            onCreateOrder: () {
              _loadOrders();
              setState(() {
                _mode = PurchasingViewMode.overview;
                widget.onTitleChanged?.call('Purchase Orders');
              });
            },
            onSaveDraft: () {
              _loadOrders();
              setState(() {
                _mode = PurchasingViewMode.overview;
                widget.onTitleChanged?.call('Purchase Orders');
              });
            },
          ),
        ),
      );
    }

    if (_mode == PurchasingViewMode.accessRestricted) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopContentConstraint(
          maxWidth: 1320,
          child: AccessRestrictedView(
            resourceName: 'Purchasing settings',
            roleName: 'Cashier',
            onGoToDashboard: widget.onNavigateToDashboard,
            onSwitchToAdmin: () {
              setState(() {
                _mode = PurchasingViewMode.overview;
                widget.onTitleChanged?.call('Purchase Orders');
              });
            },
          ),
        ),
      );
    }

    if (_mode == PurchasingViewMode.poDetail) {
      return PurchaseOrderDetailView(
        purchaseOrderId: _selectedPoId,
        onBackToOverview: () {
          setState(() {
            _mode = PurchasingViewMode.overview;
          });
          widget.onTitleChanged?.call('Purchase Orders');
          _loadOrders();
        },
        onOrderUpdated: _loadOrders,
      );
    }

    final selectedPo = _selectedOrder;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: DesktopContentConstraint(
        verticalPadding: 24,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. Header: Purchase Orders + 4 active orders + Import / Create PO
              _buildHeader(),
              const SizedBox(height: 20),

              // 2. Tabs Row: All (12), Draft (3), Awaiting Approval (1), etc.
              _buildTabsRow(),
              const SizedBox(height: 18),

              // 3. Filter Toolbar
              _buildFilterToolbar(),
              const SizedBox(height: 16),

              // 4. Main Content: Table + Optional Detail Panel
              LayoutBuilder(
                builder: (context, constraints) {
                  final showSideBySide =
                      constraints.maxWidth >= 1050 && selectedPo != null;

                  if (showSideBySide) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Left: Table Card
                        Expanded(child: RepaintBoundary(child: _buildTableCard())),
                        const SizedBox(width: 18),

                        // Right: PO Detail Panel (360 px width)
                        SizedBox(
                          width: 360,
                          child: RepaintBoundary(
                            child: _buildDetailPanel(selectedPo),
                          ),
                        ),
                      ],
                    );
                  }

                  return Column(
                    children: [
                      RepaintBoundary(child: _buildTableCard()),
                      if (selectedPo != null) ...[
                        const SizedBox(height: 20),
                        RepaintBoundary(child: _buildDetailPanel(selectedPo)),
                      ],
                    ],
                  );
                },
              ),
              const SizedBox(height: 40),
            ],
          ),
        ),
      ),
    );
  }

  // ========================================================
  // 1. HEADER ROW
  // ========================================================
  Widget _buildHeader() {
    return ThreadStockPageHeader(
      title: 'Purchase Orders',
      titleBadge: Text(
        _isLoadingOrders
            ? 'Loading...'
            : '${_orders.length} order${_orders.length == 1 ? '' : 's'}',
        style: GoogleFonts.inter(fontSize: 14, color: const Color(0xFF6B6358)),
      ),
      actions: [
        // Import Button
        if (AuthorizationService.instance.can('purchasing.manage')) ...[
          Container(
            constraints: const BoxConstraints(
              minHeight: ThreadStockLayout.buttonHeight,
            ),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.9),
              borderRadius: BorderRadius.circular(
                ThreadStockLayout.controlRadius,
              ),
              border: Border.all(color: const Color(0xFFDFD4C5)),
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(
                  ThreadStockLayout.controlRadius,
                ),
                onTap: () =>
                    _showFeedback('CSV / EDI purchase catalog imported.'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.file_upload_outlined,
                        size: 16,
                        color: Color(0xFF1E1C1A),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Import',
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

        // Return to Supplier Button
        if (AuthorizationService.instance.can('purchasing.manage')) ...[
          Container(
            constraints: const BoxConstraints(
              minHeight: ThreadStockLayout.buttonHeight,
            ),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.9),
              borderRadius: BorderRadius.circular(
                ThreadStockLayout.controlRadius,
              ),
              border: Border.all(color: const Color(0xFFDFD4C5)),
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(
                  ThreadStockLayout.controlRadius,
                ),
                onTap: () {
                  setState(() {
                    _mode = PurchasingViewMode.returnToSupplier;
                    widget.onTitleChanged?.call('Return to Supplier');
                  });
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.assignment_return_outlined,
                        size: 16,
                        color: Color(0xFF1E1C1A),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Return to Supplier',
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

        // Create PO Button
        if (AuthorizationService.instance.can('purchasing.manage')) ...[
          Container(
            constraints: const BoxConstraints(
              minHeight: ThreadStockLayout.buttonHeight,
            ),
            decoration: BoxDecoration(
              color: const Color(0xFF1E1C1A),
              borderRadius: BorderRadius.circular(
                ThreadStockLayout.controlRadius,
              ),
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(
                  ThreadStockLayout.controlRadius,
                ),
                onTap: () {
                  setState(() {
                    _mode = PurchasingViewMode.createPo;
                    widget.onTitleChanged?.call('Create Purchase Order');
                  });
                },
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
                        'Create PO',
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
  // 2. TABS ROW
  // ========================================================
  Widget _buildTabsRow() {
    final draftCount = _orders
        .where((o) => o.status.toLowerCase() == 'draft')
        .length;
    final awaitingCount = _orders
        .where((o) => o.status.toLowerCase().contains('awaiting'))
        .length;
    final orderedCount = _orders.where((o) {
      final s = o.status.toLowerCase();
      return [
        'ordered',
        'in transit',
        'in_transit',
        'partially_received',
        'partially received',
      ].contains(s);
    }).length;
    final receivedCount = _orders
        .where((o) => ['received', 'arrived'].contains(o.status.toLowerCase()))
        .length;
    final tabs = [
      {'label': 'All', 'count': _orders.length.toString()},
      {'label': 'Draft', 'count': draftCount.toString()},
      {'label': 'Awaiting Approval', 'count': awaitingCount.toString()},
      {'label': 'Ordered', 'count': orderedCount.toString()},
      {'label': 'Received', 'count': receivedCount.toString()},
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
              onTap: () => setState(() => _selectedTab = index),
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
            width: 280,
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
                      hintText: 'Search PO number, supplier or items...',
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

          // Dropdown: Supplier
          _buildDropdownFilter('Supplier'),
          const SizedBox(width: 10),

          // Dropdown: Status
          _buildDropdownFilter('Status'),
          const SizedBox(width: 10),

          // Dropdown: Date Range
          _buildDropdownFilter('Date Range'),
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
          const SizedBox(width: 10),

          // View Switcher (List View Icon)
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFDFD4C5)),
            ),
            child: const Center(
              child: Icon(
                Icons.view_headline_rounded,
                size: 18,
                color: Color(0xFF5E574E),
              ),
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
  // 4. MAIN PURCHASE ORDERS TABLE CARD
  // ========================================================
  Widget _buildTableCard() {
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
          // Table Headers & Rows inside horizontal scroll for zero-overflow safety
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: 780,
              child: Column(
                children: [
                  // Table Header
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
                          value: _selectedRowIds.length == _orders.length,
                          onChanged: (val) {
                            setState(() {
                              if (val == true) {
                                _selectedRowIds.addAll(
                                  _orders.map((o) => o.id),
                                );
                              } else {
                                _selectedRowIds.clear();
                              }
                            });
                          },
                        ),
                        const SizedBox(width: 14),
                        _buildTh('PO Number', flex: 2),
                        _buildTh('Supplier', flex: 3),
                        _buildTh('Destination', flex: 3),
                        _buildTh('Items', flex: 2),
                        _buildTh('Total Value', flex: 3),
                        _buildTh('ETA', flex: 2),
                        _buildTh(
                          'Status',
                          flex: 3,
                          trailing: const Icon(
                            Icons.unfold_more_rounded,
                            size: 14,
                            color: Color(0xFF8A8275),
                          ),
                        ),
                        const SizedBox(width: 24),
                      ],
                    ),
                  ),

                  // Table Rows
                  if (_isLoadingOrders)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 40),
                      child: Center(
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFFBA8A55),
                        ),
                      ),
                    )
                  else if (_ordersErrorMessage != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 40,
                        horizontal: 24,
                      ),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 48,
                              height: 48,
                              decoration: const BoxDecoration(
                                color: Color(0xFFFDE8E8),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.error_outline_rounded,
                                size: 24,
                                color: Color(0xFFC81E1E),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Failed to load purchase orders',
                              style: GoogleFonts.inter(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF1E1C1A),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _ordersErrorMessage!,
                              textAlign: TextAlign.center,
                              style: GoogleFonts.inter(
                                fontSize: 12.5,
                                color: const Color(0xFF7E766B),
                              ),
                            ),
                            const SizedBox(height: 16),
                            OutlinedButton.icon(
                              onPressed: _loadOrders,
                              icon: const Icon(Icons.refresh_rounded, size: 16),
                              label: const Text('Retry'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFF1E1C1A),
                                side: const BorderSide(
                                  color: Color(0xFFDFD4C5),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else if (_filteredOrders.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 48),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: _searchController.text.trim().isNotEmpty
                                    ? const Color(0xFFF0EBE1)
                                    : const Color(0xFFF5EDE1),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                _searchController.text.trim().isNotEmpty
                                    ? Icons.search_off_rounded
                                    : Icons.receipt_long_outlined,
                                size: 24,
                                color: const Color(0xFFBA8A55),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _searchController.text.trim().isNotEmpty
                                  ? 'No matching purchase orders'
                                  : (_selectedTab != 0
                                        ? 'No purchase orders in this status'
                                        : 'No purchase orders yet'),
                              style: GoogleFonts.inter(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF1E1C1A),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _searchController.text.trim().isNotEmpty
                                  ? 'No orders found matching "${_searchController.text.trim()}". Try checking for spelling errors or clear search.'
                                  : (_selectedTab != 0
                                        ? 'There are no purchase orders matching the selected status filter.'
                                        : 'Create your first PO to start tracking purchases.'),
                              textAlign: TextAlign.center,
                              style: GoogleFonts.inter(
                                fontSize: 12.5,
                                color: const Color(0xFF7E766B),
                              ),
                            ),
                            if (_searchController.text.trim().isNotEmpty) ...[
                              const SizedBox(height: 14),
                              TextButton.icon(
                                onPressed: () {
                                  _searchController.clear();
                                },
                                icon: const Icon(Icons.clear_rounded, size: 16),
                                label: const Text('Clear search'),
                                style: TextButton.styleFrom(
                                  foregroundColor: const Color(0xFFBA8A55),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  else
                    ..._filteredOrders.map((order) {
                      final isRowSelected = _selectedPoId == order.id;
                      final isChecked = _selectedRowIds.contains(order.id);

                      return ThreadStockHoverRow(
                        isSelected: isRowSelected,
                        onTap: () {
                          setState(() {
                            _selectedPoId = order.id;
                            _selectedPoNumber = order.poNumber;
                            if (MediaQuery.of(context).size.width < 1050) {
                              _mode = PurchasingViewMode.poDetail;
                              widget.onTitleChanged?.call(
                                'PO ${order.poNumber}',
                              );
                            }
                          });
                          _enrichSelectedOrder(order.id);
                        },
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
                                    _selectedRowIds.add(order.id);
                                  } else {
                                    _selectedRowIds.remove(order.id);
                                  }
                                });
                              },
                            ),
                            const SizedBox(width: 14),

                            // PO Number
                            Expanded(
                              flex: 2,
                              child: Text(
                                order.poNumber,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF1E1C1A),
                                ),
                              ),
                            ),

                            // Supplier
                            Expanded(
                              flex: 3,
                              child: Text(
                                order.supplier,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: const Color(0xFF2A2520),
                                ),
                              ),
                            ),

                            // Destination
                            Expanded(
                              flex: 3,
                              child: Text(
                                order.destination,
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
                                order.itemsSummary,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF5E574E),
                                ),
                              ),
                            ),

                            // Total Value
                            Expanded(
                              flex: 3,
                              child: Text(
                                order.totalValue,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF1E1C1A),
                                ),
                              ),
                            ),

                            // ETA
                            Expanded(
                              flex: 2,
                              child: Text(
                                order.eta,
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
                              flex: 3,
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: order.statusBg,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    order.status,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.inter(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: order.statusColor,
                                    ),
                                  ),
                                ),
                              ),
                            ),

                            // Trailing Arrow
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 18,
                              color: Color(0xFF8A8275),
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
                  _isLoadingOrders
                      ? 'Loading orders...'
                      : _filteredOrders.isEmpty
                      ? 'No purchase orders yet'
                      : 'Showing 1–${_filteredOrders.length} of ${_orders.length} orders',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w400,
                    color: const Color(0xFF7E766B),
                  ),
                ),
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

  Widget _buildTh(String title, {required int flex, Widget? trailing}) {
    Widget content = Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: GoogleFonts.inter(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: const Color(0xFF7E766B),
      ),
    );

    if (title == 'PO Number') {
      content = ThreadStockTooltip.fromKey(
        TooltipKey.purchaseOrder,
        child: content,
      );
    } else if (title == 'Supplier') {
      content = ThreadStockTooltip.fromKey(TooltipKey.supplier, child: content);
    } else if (title == 'Destination') {
      content = ThreadStockTooltip.fromKey(
        TooltipKey.transferDestination,
        child: content,
      );
    } else if (title == 'ETA') {
      content = ThreadStockTooltip.fromKey(
        TooltipKey.expectedDelivery,
        child: content,
      );
    } else if (title == 'Status') {
      content = ThreadStockTooltip.fromKey(TooltipKey.status, child: content);
    }

    return Expanded(
      flex: flex,
      child: Row(
        children: [
          Flexible(child: content),
          if (trailing != null) ...[const SizedBox(width: 4), trailing],
        ],
      ),
    );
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
  // 5. RIGHT PO DETAIL PANEL
  // ========================================================
  Widget _buildDetailPanel(_PurchaseOrder po) {
    return Container(
      key: const Key('po_detail_panel'),
      padding: const EdgeInsets.all(22),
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
          // Header: PO-4098 Details + More / Close
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  '${po.poNumber} Details',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ThreadStockTypography.cardTitle(
                    context,
                    color: const Color(0xFF181513),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.more_horiz_rounded, size: 18),
                    color: const Color(0xFF7E766B),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: () => _showFeedback('More actions menu'),
                  ),
                  const SizedBox(width: 10),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 18),
                    color: const Color(0xFF7E766B),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: () => setState(() => _selectedPoId = ''),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Supplier
          Text(
            'Supplier',
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w400,
              color: const Color(0xFF7E766B),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  po.supplier,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF1E1C1A),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: () => _showFeedback('Navigating to supplier details'),
                child: Row(
                  children: [
                    Text(
                      'View Supplier',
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
            ],
          ),
          const SizedBox(height: 14),

          // Destination
          Text(
            'Destination',
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w400,
              color: const Color(0xFF7E766B),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            po.destination,
            style: GoogleFonts.inter(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF1E1C1A),
            ),
          ),
          const SizedBox(height: 14),

          // Expected Date
          Text(
            'Expected Date',
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w400,
              color: const Color(0xFF7E766B),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Text(
                po.eta,
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF1E1C1A),
                ),
              ),
              const SizedBox(width: 8),
              const Icon(
                Icons.calendar_today_outlined,
                size: 15,
                color: Color(0xFF6B6358),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Items (2)
          Text(
            'Items (${po.items.length})',
            style: GoogleFonts.inter(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF1E1C1A),
            ),
          ),
          const SizedBox(height: 10),
          ...po.items.map((item) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      width: 40,
                      height: 40,
                      color: const Color(0xFFF5EFEB),
                      child: SafeImage(
                        source: item.imageUrl,
                        fit: BoxFit.cover,
                        fallbackIcon: Icons.checkroom_rounded,
                        iconColor: const Color(0xFFBA8A55),
                        fallbackColor: const Color(0xFFF5EFEB),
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
          }),
          const SizedBox(height: 12),
          const Divider(color: Color(0xFFEADBCA), height: 1),
          const SizedBox(height: 14),

          // Total Items
          _buildSummaryRow('Total Items', po.itemsSummary),
          const SizedBox(height: 8),

          // Total Value
          _buildSummaryRow('Total Value', po.totalValue, isBold: true),
          const SizedBox(height: 8),

          // Status Badge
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
              PurchaseOrderStatusBadge(
                status: po.rawStatus.isNotEmpty ? po.rawStatus : po.status,
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Ordered Units
          _buildSummaryRow('Ordered Units', '${po.orderedQuantity}'),
          const SizedBox(height: 8),

          // Received Units
          _buildSummaryRow('Received Units', '${po.receivedQuantity}'),
          const SizedBox(height: 8),

          // Remaining Units
          _buildSummaryRow('Remaining Units', '${po.remainingQuantity}'),
          const SizedBox(height: 8),

          // Reference
          if (po.reference.isNotEmpty && po.reference != '—') ...[
            _buildSummaryRow('Reference', po.reference),
            const SizedBox(height: 8),
          ],

          // Created By
          _buildSummaryRow('Created By', po.createdBy),
          const SizedBox(height: 8),

          // Created On
          _buildSummaryRow('Created On', po.createdOn),
          const SizedBox(height: 14),

          // Notes
          Text(
            'Notes',
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF7E766B),
            ),
          ),
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFAF7F2),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFEADBCA)),
            ),
            child: Text(
              po.notes.isNotEmpty ? po.notes : 'No notes attached.',
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w400,
                color: const Color(0xFF423B33),
                height: 1.45,
              ),
            ),
          ),
          const SizedBox(height: 18),

          // ==========================================
          // ACTION BUTTONS VIA CANONICAL ACTION POLICY
          // ==========================================
          () {
            final policy = po.policy();
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Inconsistency alert
                if (policy.statusInconsistencyWarning != null) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF2F2),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFFCA5A5)),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.warning_amber_rounded,
                          size: 16,
                          color: Color(0xFFDC2626),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            policy.statusInconsistencyWarning!,
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: const Color(0xFF991B1B),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                // Receive Purchase Order Button
                if (policy.canReceiveItems) ...[
                  Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: const Color(0xFF1F7A46),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => _handleReceivePurchaseOrder(po),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.inventory_2_outlined,
                                size: 17,
                                color: Colors.white,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  po.rawStatus.toLowerCase() ==
                                          'partially_received'
                                      ? 'Receive Remaining Items'
                                      : 'Receive Purchase Order',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],

                // Approve Purchase Order Button
                if (policy.canApprove) ...[
                  Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: const Color(0xFF241E18),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () =>
                            _handleApprovePurchaseOrder(po.id, po.poNumber),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.check_circle_outline_rounded,
                                size: 17,
                                color: Colors.white,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  'Approve Purchase Order',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],

                // Reject PO Button
                if (policy.canReject) ...[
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
                        onTap: () =>
                            _handleRejectPurchaseOrder(po.id, po.poNumber),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.close_rounded,
                                size: 17,
                                color: Color(0xFFB83A28),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  'Reject PO',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFFB83A28),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],

                // Return to Supplier Button
                if (policy.canReturnToSupplier) ...[
                  Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFDFD4C5)),
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () {
                          setState(() {
                            _selectedPoId = po.id;
                            _selectedPoNumber = po.poNumber;
                            _mode = PurchasingViewMode.returnToSupplier;
                            widget.onTitleChanged?.call('Return to Supplier');
                          });
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.assignment_return_outlined,
                                size: 16,
                                color: Color(0xFF1E1C1A),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  'Return to Supplier',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: const Color(0xFF1E1C1A),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],

                // View Full Purchase Order Button
                if (policy.canViewDetails) ...[
                  Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: (policy.canApprove || policy.canReceiveItems)
                          ? Colors.white
                          : const Color(0xFF1E1C1A),
                      borderRadius: BorderRadius.circular(8),
                      border: (policy.canApprove || policy.canReceiveItems)
                          ? Border.all(color: const Color(0xFFDFD4C5))
                          : null,
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () {
                          setState(() {
                            _selectedPoId = po.id;
                            _selectedPoNumber = po.poNumber;
                            _mode = PurchasingViewMode.poDetail;
                          });
                          widget.onTitleChanged?.call('PO ${po.poNumber}');
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.visibility_outlined,
                                size: 16,
                                color:
                                    (policy.canApprove ||
                                        policy.canReceiveItems)
                                    ? const Color(0xFF1E1C1A)
                                    : Colors.white,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  'View Full Purchase Order',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color:
                                        (policy.canApprove ||
                                            policy.canReceiveItems)
                                        ? const Color(0xFF1E1C1A)
                                        : Colors.white,
                                  ),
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
          }(),
        ],
      ),
    );
  }

  Widget _buildSummaryRow(String label, String value, {bool isBold = false}) {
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
