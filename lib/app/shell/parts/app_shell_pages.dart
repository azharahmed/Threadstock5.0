// ignore_for_file: deprecated_member_use
part of '../app_shell.dart';

extension _AppShellPages on AppShellState {
  String _getSearchHint() {
    if (_selectedIndex == 9) {
      if (_settingsSection == 'add_location') {
        return 'Search settings...';
      }
      if (_settingsSection == 'locations') {
        return 'Search settings, locations or help...';
      }
      if (_settingsSection == 'taxes_currency') {
        return 'Search settings or configuration...';
      }
      if (_settingsSection == 'documents_templates') {
        return 'Search settings, documents or help...';
      }
      if (_settingsSection == 'team_directory') {
        return 'Search ThreadStock or ask AI...';
      }
      if (_settingsSection == 'roles_permissions') {
        return 'Search roles, people or permissions...';
      }
      if (_settingsSection == 'security_sso' ||
          _settingsSection == 'security' ||
          _settingsTitle.contains('Security')) {
        return 'Search settings, users or help...';
      }
      if (_settingsSection == 'sales_channels' ||
          _settingsTitle.contains('Sales Channels')) {
        return 'Search settings or ask AI...';
      }
      if (_settingsSection == 'notification_settings' ||
          _settingsSection == 'notifications_schema' ||
          _settingsTitle.contains('Notification') ||
          _settingsSection == 'barcode_printing' ||
          _settingsSection == 'barcode' ||
          _settingsTitle.contains('Barcode') ||
          _settingsSection == 'inventory_rules' ||
          _settingsSection == 'rules' ||
          _settingsTitle.contains('Inventory Rules') ||
          _settingsSection == 'purchasing_defaults' ||
          _settingsSection == 'purchasing' ||
          _settingsTitle.contains('Purchasing Defaults') ||
          _settingsSection == 'transfer_settings' ||
          _settingsSection == 'transfer_defaults' ||
          _settingsTitle.contains('Transfer Settings') ||
          _settingsSection == 'import_export' ||
          _settingsSection == 'import_export_studio' ||
          _settingsSection == 'import_export_center' ||
          _settingsTitle.contains('Import / Export') ||
          _settingsSection == 'api_webhooks' ||
          _settingsSection == 'webhooks' ||
          _settingsTitle.contains('API & Webhooks') ||
          _settingsSection == 'audit_log' ||
          _settingsSection == 'system_audit_log' ||
          _settingsSection == 'activity_logs' ||
          _settingsTitle.contains('Audit Log')) {
        return 'Search settings or ask AI...';
      }
      if (_settingsSection == 'shopify_connector' ||
          _settingsTitle.contains('Shopify Connector')) {
        return 'Search or ask AI...';
      }
      if (_settingsSection == 'integrations' ||
          _settingsTitle.contains('Integrations') ||
          _settingsSection == 'system_integration_sync' ||
          _settingsTitle.contains('Sync')) {
        return 'Search ThreadStock or ask AI...';
      }
      return 'Search settings, features or help...';
    }

    if (_selectedIndex == 1) {
      if (_inventoryTitle == 'Product details' ||
          _inventoryTitle == 'Inventory' ||
          _inventoryTitle == 'Variant Matrix Configurator' ||
          _inventoryTitle == 'Create New Product' ||
          _inventoryTitle == 'Add Product' ||
          _inventoryTitle == 'Stock Count Reconciliation' ||
          _inventoryTitle == 'Active Stock Count') {
        return 'Search product, SKU or barcode...';
      }
      if (_inventoryTitle == 'Locations') {
        return 'Search location, SKU or scan barcode...';
      }
      if (_inventoryTitle == 'Stock Ageing Report') {
        return 'Search analytics, products, or insights...';
      }
      return 'Search ThreadStock or ask AI...';
    }

    if (_selectedIndex == 7 &&
        (_aiStudioSubSection == 'ai_actions' ||
            _aiStudioTitle == 'AI Actions' ||
            _aiStudioTitle == 'AI Studio')) {
      return 'Search or ask ThreadStock AI...';
    }

    if (_selectedIndex == 4 && _transfersTitle == 'New Stock Transfer') {
      return 'Search product, SKU or location...';
    }

    if (_selectedIndex == 2 &&
        (_salesSubSection == 'returnExchange' ||
            _salesTitle == 'Return / Exchange')) {
      return 'Search product, SKU or customer...';
    }

    if ((_selectedIndex == 3 &&
            (_purchasingTitle == 'Return to Supplier' ||
                _purchasingTitle == 'POs / Returns')) ||
        (_selectedIndex == 4 &&
            (_transfersTitle == 'TR-1042' ||
                _transfersTitle == 'Active' ||
                _transfersTitle == 'Transfer Order'))) {
      return 'Search inventory, POs, actions...';
    }

    if (_selectedIndex == 6 &&
        (_insightsSubSection == 'report_studio' ||
            _insightsSubSection == 'weekly_sales_summary')) {
      return 'Search reports, templates or analytics...';
    }

    if (_selectedIndex == 6 && _insightsSubSection == 'suppliers') {
      return 'Search analytics, suppliers, or insights...';
    }

    if (_selectedIndex == 6 &&
        (_insightsSubSection == 'profitability' ||
            _insightsSubSection == 'locations' ||
            _insightsSubSection == 'forecast_accuracy' ||
            _insightsSubSection == 'dead_stock')) {
      return 'Search analytics, products, or insights...';
    }

    return 'Search ThreadStock or ask AI...';
  }

  static const List<Widget> _pages = [
    OverviewPage(),
    InventoryPage(),
    SalesPage(),
    PurchasingPage(),
    TransfersPage(),
    SuppliersPage(),
    InsightsPage(),
    AiStudioPage(),
    AutomationsPage(),
    SettingsPage(),
    ProfilePage(),
  ];

  Widget _buildActivePage() {
    if (_selectedIndex == 0) {
      return OverviewPage(
        initialMode: OverviewPageMode.operationalOverview,
        onTitleChanged: (title) {
          if (_overviewTitle != title) {
            _safeSetState(() {
              _overviewTitle = title;
            });
          }
        },
        onNavigateToIndex: (index) {
          _safeSetState(() => _selectedIndex = index);
        },
        onNavigateToSection: (index, {title, subSection}) {
          _safeSetState(() {
            _selectedIndex = index;
            if (index == 1) {
              if (subSection == 'history') {
                _inventoryTitle = 'Stock History';
              } else if (title != null) {
                _inventoryTitle = title;
              }
            } else if (index == 2) {
              if (title != null) _salesTitle = title;
              if (subSection != null) _salesSubSection = subSection;
            } else if (index == 3) {
              if (title != null) _purchasingTitle = title;
              if (subSection != null) _purchasingSubSection = subSection;
            } else if (index == 4) {
              if (title != null) _transfersTitle = title;
            }
          });
        },
      );
    }
    if (_selectedIndex == 1) {
      final authGuard = _checkAuthorizationAccess(
        resource: 'Inventory',
        requiredPermission: 'inventory.view',
      );
      if (authGuard != null) return authGuard;
      final InventoryPageMode invMode;
      switch (_inventoryTitle) {
        case 'Product details':
          invMode = InventoryPageMode.productDetails;
          break;
        case 'Inventory':
        case 'Stock Registry':
          invMode = InventoryPageMode.stockList;
          break;
        case 'Variant Matrix Configurator':
          invMode = InventoryPageMode.variantMatrix;
          break;
        case 'Create New Product':
        case 'Add Product':
          invMode = InventoryPageMode.createProduct;
          break;
        case 'Stock Count Reconciliation':
          invMode = InventoryPageMode.reconciliation;
          break;
        case 'Active Stock Count':
          invMode = InventoryPageMode.activeStockCount;
          break;
        case 'Labels':
          invMode = InventoryPageMode.labels;
          break;
        case 'Location Details':
        case 'SoHo Flagship Store':
          invMode = InventoryPageMode.locationDetails;
          break;
        case 'Locations':
          invMode = InventoryPageMode.locations;
          break;
        case 'New Adjustment':
        case 'Stock Adjustment':
        case 'Adjustments':
          invMode = InventoryPageMode.stockAdjustment;
          break;
        case 'Import Inventory':
          invMode = InventoryPageMode.uploadFile;
          break;
        case 'Map & Validate Data':
          invMode = InventoryPageMode.mapValidate;
          break;
        case 'Validate Rows':
          invMode = InventoryPageMode.validateRows;
          break;
        case 'Review & Import':
          invMode = InventoryPageMode.reviewImport;
          break;
        case 'Inventory Analytics':
          invMode = InventoryPageMode.analytics;
          break;
        case 'Damaged Stock & Quarantine':
        case 'Damaged Stock':
          invMode = InventoryPageMode.damagedStock;
          break;
        case 'Stock Ageing Report':
        case 'Inventory Ageing':
          invMode = InventoryPageMode.ageingReport;
          break;
        case 'Stock History & Audit Log':
        case 'Stock History':
          invMode = InventoryPageMode.stockHistory;
          break;
        default:
          invMode = InventoryPageMode.stockList;
          break;
      }
      return InventoryPage(
        businessId: CurrentBusinessService.instance.currentBusinessId,
        locationId: _selectedLocation == 'none' ? null : _selectedLocation,
        initialMode: invMode,
        onTitleChanged: (title) {
          if (_inventoryTitle != title) {
            _safeSetState(() {
              _inventoryTitle = title;
            });
          }
        },
        onReplenishProduct:
            ({
              required String productId,
              required String productName,
              String? sku,
              String? variantId,
              String? variantName,
              String? supplierId,
              String? supplierName,
              String? locationId,
              int? costPrice,
              int? available,
            }) {
              _safeSetState(() {
                _selectedIndex = 3; // Purchasing
                _purchasingTitle = 'Create Purchase Order';
                _purchasingSubSection = 'createPo';
                _purchasingInitialSupplierId = supplierId;
                _purchasingInitialSupplierName = supplierName;
                _purchasingInitialProductId = productId;
                _purchasingInitialProductName = productName;
                _purchasingInitialVariantId = variantId;
                _purchasingInitialVariantName = variantName;
                _purchasingInitialSku = sku;
                _purchasingInitialLocationId = locationId;
                _purchasingInitialCostPrice = costPrice;
                _purchasingInitialAvailable = available;
              });
            },
        onTransferProduct:
            ({
              required String productId,
              required String productName,
              String? sourceLocationName,
              String? destinationLocationName,
              String? sourceLocationId,
              String? destinationLocationId,
              String? variantId,
            }) {
              _safeSetState(() {
                _selectedIndex = 4; // Transfers
                _transfersTitle = 'New Stock Transfer';
              });
            },
      );
    }
    if (_selectedIndex == 2) {
      final authGuard = _checkAuthorizationAccess(
        resource: 'Sales',
        requiredPermission: 'sales.view',
      );
      if (authGuard != null) return authGuard;
      final salesMode = _salesSubSection == 'heldSales'
          ? SalesPageMode.heldSales
          : (_salesSubSection == 'invoice'
                ? SalesPageMode.invoice
                : (_salesSubSection == 'newSale'
                      ? SalesPageMode.newSale
                      : (_salesSubSection == 'customers'
                            ? SalesPageMode.customers
                            : (_salesSubSection == 'returnExchange'
                                  ? SalesPageMode.returnExchange
                                  : (_salesSubSection == 'overview'
                                        ? SalesPageMode.overview
                                        : SalesPageMode.analytics)))));
      return SalesPage(
        initialMode: salesMode,
        initialSaleId: '',
        onTitleChanged: (title) {
          if (_salesTitle != title) {
            _safeSetState(() {
              _salesTitle = title;
            });
          }
        },
        onModeRequested: (mode) {
          _safeSetState(() {
            if (mode == SalesPageMode.newSale) {
              _salesSubSection = 'newSale';
              _salesTitle = 'New Sale';
            } else if (mode == SalesPageMode.heldSales) {
              _salesSubSection = 'heldSales';
              _salesTitle = 'Held Sales';
            }
          });
        },
        onConfigureGst: () {
          _safeSetState(() {
            _selectedIndex = 9;
            _settingsTitle = 'Settings';
            _settingsSubtitle = 'Business Profile';
            _settingsSection = 'business_profile';
          });
        },
      );
    }
    if (_selectedIndex == 3) {
      final authGuard = _checkAuthorizationAccess(
        resource: 'Purchasing',
        requiredPermission: 'purchasing.view',
      );
      if (authGuard != null) return authGuard;
      final canViewPurchasing = AuthorizationService.instance.can(
        'purchasing.view',
      );
      final mode = !canViewPurchasing
          ? PurchasingViewMode.accessRestricted
          : (_purchasingSubSection == 'returnToSupplier'
                ? PurchasingViewMode.returnToSupplier
                : (_purchasingSubSection == 'accessRestricted'
                      ? PurchasingViewMode.accessRestricted
                      : (_purchasingSubSection == 'createPo'
                            ? PurchasingViewMode.createPo
                            : (_purchasingSubSection == 'poDetail'
                                  ? PurchasingViewMode.poDetail
                                  : PurchasingViewMode.overview))));
      return PurchasingPage(
        key: ValueKey('purchasing_page_$_purchasingSubSection'),
        initialMode: mode,
        initialPoNumber: '',
        initialSupplierId: _purchasingInitialSupplierId,
        initialSupplierName: _purchasingInitialSupplierName,
        initialProductId: _purchasingInitialProductId,
        initialProductName: _purchasingInitialProductName,
        initialVariantId: _purchasingInitialVariantId,
        initialVariantName: _purchasingInitialVariantName,
        initialSku: _purchasingInitialSku,
        initialLocationId: _purchasingInitialLocationId,
        initialCostPrice: _purchasingInitialCostPrice,
        initialAvailable: _purchasingInitialAvailable,
        onNavigateToDashboard: () {
          _safeSetState(() => _selectedIndex = 0);
        },
        onTitleChanged: (title) {
          if (_purchasingTitle != title) {
            _safeSetState(() {
              _purchasingTitle = title;
              // Keep subsection in sync when page internally navigates
              if (title == 'Return to Supplier') {
                _purchasingSubSection = 'returnToSupplier';
              } else if (title == 'Purchasing Settings') {
                _purchasingSubSection = 'accessRestricted';
              } else if (title == 'Create Purchase Order') {
                _purchasingSubSection = 'createPo';
              } else if (title.startsWith('PO ') || title.startsWith('PO-')) {
                _purchasingSubSection = 'poDetail';
              } else {
                _purchasingSubSection = 'overview';
              }
            });
          }
        },
      );
    }
    if (_selectedIndex == 4) {
      final authGuard = _checkAuthorizationAccess(
        resource: 'Stock Transfers',
        requiredPermission: 'transfers.view',
      );
      if (authGuard != null) return authGuard;
      final mode = (_transfersTitle == 'New Stock Transfer')
          ? TransfersViewMode.newTransfer
          : ((_transfersTitle == 'Receiving' ||
                    _transfersTitle == 'Inbound Logistics & Shipments')
                ? TransfersViewMode.receivingQueue
                : ((_transfersTitle == 'Receiving Workflow' ||
                          _transfersTitle == 'Receive Transfer TR-1042')
                      ? TransfersViewMode.receiveTransfer
                      : (_transfersTitle == 'Dispatch Transfer TR-1042'
                            ? TransfersViewMode.dispatchTransfer
                            : ((_transfersTitle == 'TR-1042' ||
                                      _transfersTitle == 'Active' ||
                                      _transfersTitle == 'Transfer Order')
                                  ? TransfersViewMode.orderDetail
                                  : TransfersViewMode.overview))));
      return TransfersPage(
        initialMode: mode,
        initialTransferId: 'TR-1042',
        onTitleChanged: (title) {
          if (_transfersTitle != title) {
            _safeSetState(() {
              _transfersTitle = title;
            });
          }
        },
        onNavigateToOverview: () {
          _safeSetState(() {
            _transfersTitle = 'Stock Transfers';
          });
        },
      );
    }
    if (_selectedIndex == 5) {
      final authGuard = _checkAuthorizationAccess(
        resource: 'Suppliers',
        requiredPermission: 'purchasing.manage',
      );
      if (authGuard != null) return authGuard;
      final mode =
          (_suppliersTitle == 'Partner Directory' ||
              _suppliersTitle == 'Partners & Manufacturers' ||
              _suppliersTitle == 'Suppliers')
          ? SuppliersViewMode.directory
          : SuppliersViewMode.profile;
      return SuppliersPage(
        initialMode: mode,
        supplierName: (mode == SuppliersViewMode.directory)
            ? ''
            : _suppliersTitle,
        onNavigateToPo: (poNumber) {
          _safeSetState(() {
            _selectedIndex = 3; // Purchasing
            _purchasingTitle = poNumber;
            _purchasingSubSection = 'poDetail';
          });
        },
        onNavigateToCreatePo: (supplierId, supplierName) {
          _safeSetState(() {
            _selectedIndex = 3; // Purchasing
            _purchasingTitle = 'Create Purchase Order';
            _purchasingSubSection = 'createPo';
            _purchasingInitialSupplierId = supplierId;
            _purchasingInitialSupplierName = supplierName;
          });
        },
        onTitleChanged: (title) {
          if (_suppliersTitle != title) {
            _safeSetState(() {
              _suppliersTitle = title;
            });
          }
        },
      );
    }
    if (_selectedIndex == 6) {
      final authGuard = _checkAuthorizationAccess(
        resource: 'Insights',
        requiredPermission: 'insights.view',
      );
      if (authGuard != null) return authGuard;
      final sub = _insightsSubSection.toLowerCase().trim();
      final title = _insightsTitle.trim();

      InsightsViewMode mode;
      if (sub == 'report_studio' || sub == 'reports' || title == 'Report Studio') {
        mode = InsightsViewMode.reportStudio;
      } else if (sub == 'weekly_sales_summary' || title == 'Weekly Sales Summary') {
        mode = InsightsViewMode.weeklySalesSummary;
      } else if (sub == 'restock_recommendation' || title == 'Restock Recommendation') {
        mode = InsightsViewMode.restockRecommendation;
      } else if (sub == 'shrinkage_investigation' || sub == 'investigation' || title == 'Shrinkage Investigation') {
        mode = InsightsViewMode.shrinkageInvestigation;
      } else if (sub == 'anomaly_center' || sub == 'anomalies' || title == 'Anomaly Center') {
        mode = InsightsViewMode.anomalyCenter;
      } else if (sub == 'dead_stock' || title == 'Dead Stock Analysis') {
        mode = InsightsViewMode.deadStock;
      } else if (sub == 'forecast_accuracy' || sub == 'forecasting' || title == 'Forecast Accuracy') {
        mode = InsightsViewMode.forecastAccuracy;
      } else if (sub == 'suppliers' || title == 'Supplier Performance') {
        mode = InsightsViewMode.supplierPerformance;
      } else if (sub == 'locations' || title == 'Location Comparison') {
        mode = InsightsViewMode.locationComparison;
      } else if (sub == 'profitability' || title == 'Profitability Analysis') {
        mode = InsightsViewMode.profitabilityAnalysis;
      } else {
        mode = InsightsViewMode.reportStudio;
      }

      return InsightsPage(
        key: ValueKey('insights_page_${mode.name}'),
        initialMode: mode,
        showScheduleDialogOnInit: false,
        onTitleChanged: (newTitle) {
          if (_insightsTitle != newTitle) {
            _safeSetState(() {
              _insightsTitle = newTitle;
              if (newTitle == 'Report Studio') {
                _insightsSubSection = 'report_studio';
              } else if (newTitle == 'Weekly Sales Summary') {
                _insightsSubSection = 'weekly_sales_summary';
              } else if (newTitle == 'Restock Recommendation') {
                _insightsSubSection = 'restock_recommendation';
              } else if (newTitle == 'Shrinkage Investigation') {
                _insightsSubSection = 'shrinkage_investigation';
              } else if (newTitle == 'Anomaly Center') {
                _insightsSubSection = 'anomaly_center';
              } else if (newTitle == 'Dead Stock Analysis') {
                _insightsSubSection = 'dead_stock';
              } else if (newTitle == 'Forecast Accuracy') {
                _insightsSubSection = 'forecast_accuracy';
              } else if (newTitle == 'Supplier Performance') {
                _insightsSubSection = 'suppliers';
              } else if (newTitle == 'Location Comparison') {
                _insightsSubSection = 'locations';
              } else if (newTitle == 'Profitability Analysis') {
                _insightsSubSection = 'profitability';
              }
            });
          }
        },
        onNavigateToAutomations: () {
          _safeSetState(() => _selectedIndex = 8);
        },
        onNavigateToInventory: () {
          _safeSetState(() => _selectedIndex = 1);
        },
        onNavigateToPurchasing: () {
          _safeSetState(() => _selectedIndex = 3);
        },
        onNavigateToSuppliers: () {
          _safeSetState(() {
            _selectedIndex = 5;
            _suppliersTitle = 'Partner Directory';
          });
        },
      );
    }
    if (_selectedIndex == 7) {
      final authGuard = _checkAuthorizationAccess(
        resource: 'AI Studio',
        requiredPermission: 'insights.view',
      );
      if (authGuard != null) return authGuard;
      final mode =
          (_aiStudioSubSection == 'demand_forecast' ||
              _aiStudioTitle == 'Demand Forecast')
          ? AiStudioViewMode.demandForecast
          : ((_aiStudioSubSection == 'ai_history' ||
                    _aiStudioTitle == 'AI History')
                ? AiStudioViewMode.aiHistory
                : ((_aiStudioSubSection == 'proposal_detail' ||
                          _aiStudioTitle == 'Proposal Detail')
                      ? AiStudioViewMode.proposalDetail
                      : ((_aiStudioSubSection == 'ai_actions' ||
                                _aiStudioTitle == 'AI Actions' ||
                                _aiStudioTitle == 'AI Studio')
                            ? AiStudioViewMode.aiActions
                            : AiStudioViewMode.demandForecast)));
      return AiStudioPage(
        key: ValueKey(mode),
        initialMode: mode,
        locationId: _selectedLocation,
        onTitleChanged: (title) {
          if (_aiStudioTitle != title) {
            _safeSetState(() {
              _aiStudioTitle = title;
              if (title == 'Demand Forecast') {
                _aiStudioSubSection = 'demand_forecast';
              } else if (title == 'AI History') {
                _aiStudioSubSection = 'ai_history';
              } else if (title == 'Proposal Detail') {
                _aiStudioSubSection = 'proposal_detail';
              } else if (title == 'AI Actions' || title == 'AI Studio') {
                _aiStudioSubSection = 'ai_actions';
              }
            });
          }
        },
        onNavigateToIndex: (index) {
          _safeSetState(() => _selectedIndex = index);
        },
      );
    }
    if (_selectedIndex == 9) {
      final authGuard = _checkAuthorizationAccess(
        resource: 'Settings',
        requiredPermission: 'settings.view',
      );
      if (authGuard != null) return authGuard;
      return SettingsPage(
        initialSection: _settingsSection,
        onSubNavChanged: (title, subtitle) {
          if (_settingsTitle != title || _settingsSubtitle != subtitle) {
            _safeSetState(() {
              _settingsTitle = title;
              _settingsSubtitle = subtitle;
              if (title == 'Settings Search' ||
                  title == 'Settings' ||
                  title == 'System Settings') {
                _settingsSection = 'settings_search';
              } else if (title == 'Add Location') {
                _settingsSection = 'add_location';
              } else if (title == 'Locations') {
                _settingsSection = 'locations';
              } else if (title == 'Business Profile') {
                _settingsSection = 'business_profile';
              } else if (title == 'Taxes & Currency') {
                _settingsSection = 'taxes_currency';
              } else if (title == 'Document Settings') {
                _settingsSection = 'documents_templates';
              } else if (title == 'Team & Access' ||
                  title == 'Team Directory') {
                _settingsSection = 'team_directory';
              } else if (title == 'Roles & Permissions') {
                _settingsSection = 'roles_permissions';
              } else if (title == 'Settings > Notification Settings' ||
                  title == 'Notification Preferences' ||
                  title == 'Notification Settings') {
                _settingsSection = 'notification_settings';
              } else if (title == 'Settings > Barcode & Printing' ||
                  title == 'Barcode & Printing') {
                _settingsSection = 'barcode_printing';
              } else if (title == 'Settings > Inventory Rules' ||
                  title == 'Inventory Rules') {
                _settingsSection = 'inventory_rules';
              } else if (title.contains('Purchasing Defaults') ||
                  title == 'Purchasing') {
                _settingsSection = 'purchasing_defaults';
              }
            });
          }
        },
      );
    }
    if (_selectedIndex == 10) {
      return ProfilePage(
        onConfigureNotifications: () {
          _safeSetState(() {
            _selectedIndex = 9;
            _settingsTitle = 'Preferences';
          });
        },
      );
    }
    if (_selectedIndex == 11 ||
        _selectedIndex == 12 ||
        _selectedIndex == 13 ||
        _selectedIndex == 14) {
      final authGuard = _checkAuthorizationAccess(
        resource: 'Catalog Setup',
        requiredPermission: 'inventory.manage',
      );
      if (authGuard != null) return authGuard;
      final tab = _selectedIndex == 11
          ? CatalogTab.categories
          : (_selectedIndex == 12
                ? CatalogTab.collections
                : (_selectedIndex == 13
                      ? CatalogTab.brands
                      : CatalogTab.attributes));
      return CatalogManagerPage(
        key: ValueKey(tab),
        initialTab: tab,
        onTabChanged: (newTab) {
          final targetIndex = 11 + newTab.index;
          if (_selectedIndex != targetIndex) {
            _safeSetState(() {
              _selectedIndex = targetIndex;
            });
          }
        },
      );
    }
    if (_selectedIndex == 8) {
      final authGuard = _checkAuthorizationAccess(
        resource: 'Automations',
        requiredPermission: 'settings.manage',
      );
      if (authGuard != null) return authGuard;
      return AutomationsPage(
        initialMode: AutomationsViewMode.createAutomation,
        onTitleChanged: (title) {
          if (_automationsTitle != title) {
            _safeSetState(() => _automationsTitle = title);
          }
        },
      );
    }
    if (_selectedIndex == 15) {
      final authGuard = _checkAuthorizationAccess(
        resource: 'Customers',
        requiredPermission: 'customers.view',
      );
      if (authGuard != null) return authGuard;
      return SalesPage(
        initialMode: SalesPageMode.customers,
        onTitleChanged: (title) {
          if (_salesTitle != title) {
            _safeSetState(() {
              _salesTitle = title;
            });
          }
        },
      );
    }
    if (_selectedIndex == 16) {
      final authGuard = _checkAuthorizationAccess(
        resource: 'Team & Access',
        requiredPermission: 'team.view',
      );
      if (authGuard != null) return authGuard;
      return SettingsPage(
        initialSection: 'team_directory',
        onSubNavChanged: (title, subtitle) {
          if (_settingsTitle != title || _settingsSubtitle != subtitle) {
            _safeSetState(() {
              _settingsTitle = title;
              _settingsSubtitle = subtitle;
            });
          }
        },
      );
    }
    return _pages[_selectedIndex < _pages.length ? _selectedIndex : 0];
  }

  Widget? _checkAuthorizationAccess({
    required String resource,
    required String requiredPermission,
  }) {
    final auth = AuthorizationService.instance;
    if (auth.hasLoadError && !auth.isLoaded) {
      return _buildAuthorizationErrorPage(
        resource: resource,
        onRetry: () => auth.refreshAuthorization(forceRefresh: true),
      );
    }
    if (auth.isLoading && !auth.isLoaded) {
      return _buildAuthorizationLoadingPage(resource: resource);
    }
    if (!auth.can(requiredPermission)) {
      return _buildAccessDeniedPage(
        resource: resource,
        requiredPermission: requiredPermission,
      );
    }
    return null;
  }

  Widget _buildAuthorizationLoadingPage({required String resource}) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Center(
        child: Container(
          width: 480,
          margin: const EdgeInsets.all(32),
          padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 36),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFEADBCA)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0C000000),
                blurRadius: 24,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const SizedBox(
                width: 36,
                height: 36,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  valueColor: AlwaysStoppedAnimation<Color>(Color(0xFFB37B42)),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Verifying Access',
                style: ThreadStockTypography.modalTitle(
                  context,
                  color: const Color(0xFF181513),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Checking permissions for $resource...',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF6B6357),
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAuthorizationErrorPage({
    required String resource,
    required VoidCallback onRetry,
  }) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Center(
        child: Container(
          width: 480,
          margin: const EdgeInsets.all(32),
          padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 36),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFEADBCA)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0C000000),
                blurRadius: 24,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: const Color(0xFFFDE8E8),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: const Color(0xFFF8B4B4),
                    width: 1.5,
                  ),
                ),
                child: const Center(
                  child: Icon(
                    Icons.cloud_off_rounded,
                    size: 32,
                    color: Color(0xFFC81E1E),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Authorization Unavailable',
                style: ThreadStockTypography.modalTitle(
                  context,
                  color: const Color(0xFF181513),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Unable to verify permissions for $resource due to a connection error.',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF6B6357),
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: Text(
                  'Retry Verification',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1E1B18),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 12,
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

  Widget _buildAccessDeniedPage({
    required String resource,
    required String requiredPermission,
  }) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Center(
        child: Container(
          width: 480,
          margin: const EdgeInsets.all(32),
          padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 36),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFEADBCA)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0C000000),
                blurRadius: 24,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: const Color(0xFFFAF3E8),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: const Color(0xFFF2E7D5),
                    width: 1.5,
                  ),
                ),
                child: const Center(
                  child: Icon(
                    Icons.lock_outline_rounded,
                    size: 32,
                    color: Color(0xFF8D6433),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Access Restricted',
                style: ThreadStockTypography.modalTitle(
                  context,
                  color: const Color(0xFF181513),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                "You don't have permission to view $resource.",
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF6B6357),
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: () {
                  _safeSetState(() {
                    _selectedIndex = 0;
                    _overviewTitle = 'Overview';
                  });
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1E1B18),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: Text(
                  'Return to Overview',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSidebarSkeleton() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 80,
            height: 10,
            decoration: BoxDecoration(
              color: const Color(0xFFEBE2D5).withOpacity(0.6),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(height: 14),
          for (int i = 0; i < 4; i++) ...[
            Container(
              height: 38,
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFF7F3ED),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: const Color(0xFFEADBCA).withOpacity(0.5),
                ),
              ),
              child: Row(
                children: [
                  const SizedBox(width: 12),
                  Container(
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE2D6C5),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Container(
                    width: 90 + (i % 2) * 30.0,
                    height: 12,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE2D6C5),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _openCommandPalette() {
    CommandPaletteDialog.show(
      context,
      initialQuery: '',
      onNavigateToIndex: (index) {
        _updateState(() => _selectedIndex = index);
      },
      onNavigateToSalesMode: (mode) {
        _updateState(() {
          _selectedIndex = 2;
          _salesSubSection = mode;
        });
      },
      onNavigateToInventoryMode: (title) {
        _updateState(() {
          _selectedIndex = 1;
          _inventoryTitle = title;
        });
      },
      onNavigateToSettingsSection: (sec) {
        _updateState(() {
          _selectedIndex = 9;
          _settingsSection = sec;
        });
      },
    );
  }
}
