// ignore_for_file: deprecated_member_use
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../../core/auth/auth_service.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/widgets/threadstock_page_header.dart';
import '../../../../core/responsive/responsive_values.dart';

import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/auth/authorization_service.dart';
import '../../../../core/business/current_business_service.dart';
import '../../../../core/events/reporting_refresh_coordinator.dart';
import '../../../../core/storage/signed_media_url_service.dart';
import '../../../../core/responsive/desktop_layout.dart';
import '../../../../core/widgets/threadstock_hover_row.dart';
import '../widgets/customers_view.dart';
import '../widgets/held_sales_view.dart';
import '../widgets/new_sale_view.dart';
import '../widgets/return_exchange_view.dart';
import '../widgets/sale_detail_view.dart';
import '../widgets/sale_invoice_view.dart';
import '../widgets/sales_analytics_view.dart';
import '../widgets/sale_complete_modal.dart';
import '../../data/sales_repository.dart';
import '../../domain/models/sale_return.dart';
import '../../domain/models/sales_overview_metrics.dart';
import '../../domain/models/sales_transaction_row.dart';
import '../widgets/return_items_dialog.dart';
import '../../domain/services/return_authorization_policy.dart';
import '../widgets/sale_returns_table.dart';
import '../widgets/sales_ui_components.dart';

import '../../../inventory/data/location_repository.dart';
import '../../../inventory/data/product_media_repository.dart';
import 'package:threadstock/core/logging/app_logger.dart';

part 'sales_page_parts/sales_page_models.dart';
part 'sales_page_parts/sales_page_data_loading.dart';
part 'sales_page_parts/sales_page_kpis_and_header.dart';
part 'sales_page_parts/sales_page_transactions_table.dart';
part 'sales_page_parts/sales_page_transaction_drawer.dart';


class SalesPage extends StatefulWidget {
  const SalesPage({
    super.key,
    this.initialMode = SalesPageMode.analytics,
    this.initialSaleId = '',
    this.onTitleChanged,
    this.onModeRequested,
    this.onConfigureGst,
  });

  final SalesPageMode initialMode;
  final String initialSaleId;
  final ValueChanged<String>? onTitleChanged;
  final ValueChanged<SalesPageMode>? onModeRequested;
  final VoidCallback? onConfigureGst;

  @override
  State<SalesPage> createState() => _SalesPageState();
}


class _SalesPageState extends State<SalesPage> {
  void _updateState(VoidCallback fn) => setState(fn);
  late SalesPageMode _mode;
  int _selectedTab = 0;
  late String _selectedSaleId;
  bool _isLoadingTransactions = true;
  String? _transactionsError;
  final Set<String> _selectedRowIds = {};
  final _searchController = TextEditingController();

  int _currentPage = 1;
  int _pageSize = 10;

  List<_SalesTransaction> _transactions = [];
  List<SaleReturn> _saleReturns = [];
  SalesOverviewMetrics _salesMetrics = SalesOverviewMetrics.empty;
  String? _metricsError;
  bool _isLoadingSaleReturns = false;
  String? _saleReturnsError;
  Map<String, String> _productImagesCache = {};

  int? _serverTotal;
  int _historyScopeGeneration = 0;
  Timer? _searchDebounce;


  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    if (_mode == SalesPageMode.returnExchange &&
        !AuthorizationService.instance.can('sales.refund')) {
      _mode = SalesPageMode.overview;
    }
    if (_mode == SalesPageMode.newSale &&
        !AuthorizationService.instance.can('sales.create')) {
      _mode = SalesPageMode.overview;
    }
    if (_mode == SalesPageMode.customers &&
        !AuthorizationService.instance.can('customers.view')) {
      _mode = SalesPageMode.overview;
    }
    _selectedSaleId = widget.initialSaleId;
    _searchController.addListener(() {
      _searchDebounce?.cancel();
      _salesLoadToken++;
      setState(() => _currentPage = 1);
      _searchDebounce = Timer(
        const Duration(milliseconds: 200),
        _loadTransactions,
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_mode == SalesPageMode.analytics) {
        widget.onTitleChanged?.call('Sales Analytics');
      } else if (_mode == SalesPageMode.saleDetail) {
        widget.onTitleChanged?.call('Sale $_selectedSaleId');
      } else if (_mode == SalesPageMode.newSale) {
        widget.onTitleChanged?.call('New Sale');
      } else if (_mode == SalesPageMode.heldSales) {
        widget.onTitleChanged?.call('Held Sales');
      } else if (_mode == SalesPageMode.invoice) {
        widget.onTitleChanged?.call('Invoice');
      } else if (_mode == SalesPageMode.customers) {
        widget.onTitleChanged?.call('Customers');
      } else if (_mode == SalesPageMode.returnExchange) {
        widget.onTitleChanged?.call('Return / Exchange');
      } else {
        widget.onTitleChanged?.call('Sales');
      }
    });
    _loadTransactions();
    SalesChangeNotifier.instance.addListener(_onSalesChanged);
    CurrentBusinessService.instance.addListener(_resetHistoryScope);
    AuthService.instance.addListener(_resetHistoryScope);
    AuthorizationService.instance.addListener(_resetHistoryScope);
    ReportingRefreshCoordinator.instance.addListener(_onSalesChanged);
  }

  @override
  void didUpdateWidget(covariant SalesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialMode != widget.initialMode) {
      setState(() {
        _mode = widget.initialMode;
        if (_mode == SalesPageMode.returnExchange &&
            !AuthorizationService.instance.can('sales.refund')) {
          _mode = SalesPageMode.overview;
        }
        if (_mode == SalesPageMode.newSale &&
            !AuthorizationService.instance.can('sales.create')) {
          _mode = SalesPageMode.overview;
        }
        if (_mode == SalesPageMode.customers &&
            !AuthorizationService.instance.can('customers.view')) {
          _mode = SalesPageMode.overview;
        }
      });
      if (_mode == SalesPageMode.analytics) {
        widget.onTitleChanged?.call('Sales Analytics');
      } else if (_mode == SalesPageMode.saleDetail) {
        widget.onTitleChanged?.call('Sale $_selectedSaleId');
      } else if (_mode == SalesPageMode.newSale) {
        widget.onTitleChanged?.call('New Sale');
      } else if (_mode == SalesPageMode.heldSales) {
        widget.onTitleChanged?.call('Held Sales');
      } else if (_mode == SalesPageMode.invoice) {
        widget.onTitleChanged?.call('Invoice');
      } else if (_mode == SalesPageMode.customers) {
        widget.onTitleChanged?.call('Customers');
      } else if (_mode == SalesPageMode.returnExchange) {
        widget.onTitleChanged?.call('Return / Exchange');
      } else {
        widget.onTitleChanged?.call('Sales');
      }
    }
    if (oldWidget.initialSaleId != widget.initialSaleId) {
      setState(() {
        _selectedSaleId = widget.initialSaleId;
      });
    }
  }

  @override
  void dispose() {
    SalesChangeNotifier.instance.removeListener(_onSalesChanged);
    CurrentBusinessService.instance.removeListener(_resetHistoryScope);
    AuthService.instance.removeListener(_resetHistoryScope);
    AuthorizationService.instance.removeListener(_resetHistoryScope);
    _searchDebounce?.cancel();
    ReportingRefreshCoordinator.instance.removeListener(_onSalesChanged);
    _searchController.dispose();
    super.dispose();
  }

  int _salesLoadToken = 0;


  static String _formatRecordedAmount(int minor, String code) {
    final sign = minor < 0 ? '-' : '';
    final value = minor.abs();
    final whole = NumberFormat.decimalPattern('en_IN').format(value ~/ 100);
    return '$sign$code $whole.${(value % 100).toString().padLeft(2, '0')}';
  }

  static String _salFormatCurrency(double amount) {
    if (amount >= 10000000) {
      return '₹${(amount / 10000000).toStringAsFixed(1)}Cr';
    }
    if (amount >= 100000) return '₹${(amount / 100000).toStringAsFixed(1)}L';
    if (amount >= 1000) {
      return '₹${amount.toStringAsFixed(0).replaceAllMapped(RegExp(r'(\d+?)(?=(\d\d)+(\d)(?!\d))'), (m) => '${m[1]},')}';
    }
    return '₹${amount.toStringAsFixed(0)}';
  }

  static String _salFormatTime(String iso) {
    if (iso.isEmpty) return '—';
    try {
      final dt = DateTime.parse(iso).toLocal();
      final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
      final m = dt.minute.toString().padLeft(2, '0');
      final amPm = dt.hour < 12 ? 'AM' : 'PM';
      return '$h:$m $amPm';
    } catch (_) {
      return iso;
    }
  }

  static String _salFormatDateTime(String iso) {
    if (iso.isEmpty) return '—';
    try {
      final dt = DateTime.parse(iso).toLocal();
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
      final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
      final m = dt.minute.toString().padLeft(2, '0');
      final amPm = dt.hour < 12 ? 'AM' : 'PM';
      return '${months[dt.month - 1]} ${dt.day}, ${dt.year}, $h:$m $amPm';
    } catch (_) {
      return iso;
    }
  }


  @override
  Widget build(BuildContext context) {
    if (_mode == SalesPageMode.analytics) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopContentConstraint(
          verticalPadding: 24,
          child: SingleChildScrollView(
            child: SalesAnalyticsView(
              onNavigateToOverview: () {
                setState(() {
                  _mode = SalesPageMode.overview;
                  widget.onTitleChanged?.call('Sales');
                });
              },
              onNavigateToNewSale: () {
                setState(() {
                  _mode = SalesPageMode.newSale;
                  widget.onTitleChanged?.call('New Sale');
                });
              },
              onNavigateToSaleDetail: (saleId) {
                setState(() {
                  _selectedSaleId = saleId;
                  _mode = SalesPageMode.saleDetail;
                  widget.onTitleChanged?.call('Sale $saleId');
                });
              },
            ),
          ),
        ),
      );
    }

    if (_mode == SalesPageMode.saleDetail) {
      return SaleDetailView(
        key: ValueKey((_historyScopeGeneration, _selectedSaleId)),
        saleId: _selectedSaleId,
        onBackToOverview: () {
          setState(() {
            _mode = SalesPageMode.overview;
          });
          widget.onTitleChanged?.call('Sales');
        },
      );
    }

    if (_mode == SalesPageMode.newSale) {
      return NewSaleView(
        initialLocationId: CurrentBusinessService.instance.currentLocationId,
        initialBusinessId: CurrentBusinessService.instance.currentBusinessId,
        onBackToOverview: () {
          setState(() {
            _mode = SalesPageMode.overview;
          });
          widget.onTitleChanged?.call('Sales');
        },
        onConfigureGst: widget.onConfigureGst,
      );
    }

    if (_mode == SalesPageMode.heldSales) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopContentConstraint(
          maxWidth: 1320,
          child: HeldSalesView(
            onResumeOpened: () {
              widget.onModeRequested?.call(SalesPageMode.newSale);
              setState(() => _mode = SalesPageMode.newSale);
              widget.onTitleChanged?.call('New Sale');
            },
          ),
        ),
      );
    }

    if (_mode == SalesPageMode.invoice) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopContentConstraint(
          maxWidth: 1200,
          child: const SaleInvoiceView(),
        ),
      );
    }

    if (_mode == SalesPageMode.customers) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopContentConstraint(
          maxWidth: 1400,
          child: const CustomersView(),
        ),
      );
    }

    if (_mode == SalesPageMode.returnExchange) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopContentConstraint(
          maxWidth: 1400,
          child: ReturnExchangeView(
            onBackToSales: () {
              setState(() {
                _mode = SalesPageMode.overview;
              });
              widget.onTitleChanged?.call('Sales');
            },
          ),
        ),
      );
    }

    final selectedTx = _selectedTransaction;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: DesktopContentConstraint(
        verticalPadding: 24,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Responsive Split Layout: Left Table vs Right Selected Transaction
              LayoutBuilder(
                builder: (context, constraints) {
                  final isWide =
                      constraints.maxWidth >= 1050 && selectedTx != null;

                  if (isWide) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Left: Sales Overview & Table
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildHeader(),
                              const SizedBox(height: 20),
                              _buildKpiMetricsRow(),
                              const SizedBox(height: 20),
                              _buildTableCard(),
                            ],
                          ),
                        ),
                        const SizedBox(width: 20),

                        // Right: Selected Transaction Panel (approx 360px width)
                        SizedBox(
                          width: 360,
                          child: _buildSelectedTransactionPanel(selectedTx),
                        ),
                      ],
                    );
                  }

                  // Compact / Stacked Layout
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildHeader(),
                      const SizedBox(height: 20),
                      _buildKpiMetricsRow(),
                      const SizedBox(height: 20),
                      _buildTableCard(),
                      if (selectedTx != null) ...[
                        const SizedBox(height: 24),
                        _buildSelectedTransactionPanel(selectedTx),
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


}
