// ignore_for_file: deprecated_member_use, unused_field, use_build_context_synchronously
part of '../new_sale_view.dart';

extension _NewSaleCheckout on _NewSaleViewState {
  int get _quotedSubtotalMinor {
    if (_currentQuote != null &&
        (_currentQuote!.subtotalMinor > 0 || _subtotalMinor == 0)) {
      return _currentQuote!.subtotalMinor;
    }
    return _subtotalMinor;
  }

  double get _quotedSubtotal => MoneyMinor.toMajorDouble(_quotedSubtotalMinor);

  int get _quotedDiscountMinor {
    if (_currentQuote != null &&
        (_currentQuote!.discountMinor > 0 || _calculatedDiscountMinor == 0)) {
      return _currentQuote!.discountMinor;
    }
    return _calculatedDiscountMinor;
  }

  double get _quotedDiscount => MoneyMinor.toMajorDouble(_quotedDiscountMinor);

  /// Initiates a debounced quote request against the authoritative backend tax engine.
  void _triggerTaxQuote({bool immediate = false}) {
    if (!mounted) return;
    // If cart is empty, reset quote immediately
    if (_cartItems.isEmpty) {
      _quoteDebounceTimer?.cancel();
      _quoteRevision++;
      if (!mounted) return;
      _updateState(() {
        _currentQuote = const SaleQuote(
          currencyCode: 'INR',
          subtotalMinor: 0,
          discountMinor: 0,
          taxableAmountMinor: 0,
          taxMinor: 0,
          totalMinor: 0,
          gstRegistered: false,
          lines: [],
        );
        _quoteState = QuoteState.valid;
        _quoteErrorMessage = null;
      });
      return;
    }

    // Immediately mark current quote as stale, but preserve _currentQuote
    // so the UI retains the previous valid quote and does not flash GST ₹0.
    _quoteRevision++;
    if (!mounted) return;
    _updateState(() {
      _quoteState = QuoteState.stale;
      _quoteErrorMessage = null;
    });

    _quoteDebounceTimer?.cancel();
    if (immediate) {
      _executeTaxQuote();
    } else {
      _quoteDebounceTimer = Timer(const Duration(milliseconds: 250), () {
        if (!mounted) return;
        _executeTaxQuote();
      });
    }
  }

  Future<void> _executeTaxQuote() async {
    if (!mounted) return;
    final businessId = CurrentBusinessService.instance.currentBusinessId;
    if (businessId == null ||
        businessId.isEmpty ||
        businessId.startsWith('biz_')) {
      if (!mounted) return;
      _updateState(() {
        _currentQuote = null;
        _quoteState = QuoteState.error;
        _quoteErrorMessage = 'Select a business before calculating taxes.';
      });
      return;
    }

    final thisRevision = ++_quoteRevision;
    if (!mounted) return;
    _updateState(() {
      _quoteState = QuoteState.loading;
      _quoteErrorMessage = null;
    });

    final itemsPayload = _buildItemsPayload();
    final discountTypeStr = _discountType == SalesDiscountType.percentage
        ? 'percentage'
        : 'flat';
    final flatMinor = _discountType == SalesDiscountType.flat
        ? (_discountInputValue * 100).round()
        : 0;

    final result = await _salesRepository.quoteSaleTaxAndTotal(
      businessId: businessId,
      items: itemsPayload,
      discountType: discountTypeStr,
      discountRate: _discountType == SalesDiscountType.percentage
          ? _discountInputValue
          : 0.0,
      flatDiscountMinor: flatMinor,
    );

    if (!mounted || thisRevision != _quoteRevision) {
      // Obsolete / superseded response, ignore it
      return;
    }

    _updateState(() {
      if (result.success && result.quote != null) {
        _currentQuote = result.quote;
        _quoteState = QuoteState.valid;
        _quoteErrorMessage = null;
      } else {
        _currentQuote = null;
        _quoteState = QuoteState.error;
        _quoteErrorMessage =
            result.errorMessage ??
            "We couldn't calculate the sale total. Please retry before completing the sale.";
      }
    });
  }

  Widget _buildConfirmedSplitQuickAction() {
    final currentTotalMinor = _totalAmountMinor;
    final isStale = _paymentState.isStale(currentTotalMinor);
    final remainingMinor =
        currentTotalMinor - _paymentState.totalAllocatedMinor;
    final remainingFormatted = (remainingMinor.abs() / 100).toStringAsFixed(
      _cartHasDecimals ? 2 : 0,
    );

    return InkWell(
      onTap: () => _showSplitPaymentDialog(),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isStale ? const Color(0xFFFFF4E5) : const Color(0xFFF3ECE1),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isStale ? const Color(0xFFE07A5F) : const Color(0xFFBA8A55),
            width: 1.5,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(
                  isStale
                      ? Icons.warning_amber_rounded
                      : Icons.check_circle_outline_rounded,
                  size: 14,
                  color: isStale
                      ? const Color(0xFFC84C0C)
                      : const Color(0xFF1E7E34),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    isStale ? 'Split (Needs Update)' : 'Split Payment ✓',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: isStale
                          ? const Color(0xFFC84C0C)
                          : const Color(0xFF181513),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Text(
                  'Edit Split',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFFBA8A55),
                    decoration: TextDecoration.underline,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            Wrap(
              spacing: 6,
              runSpacing: 2,
              children: _paymentState.allocations.map((a) {
                return Text(
                  '${a.displayName} ₹${_formatCurrency(a.amount, showDecimals: _cartHasDecimals)}',
                  style: GoogleFonts.inter(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF6B6358),
                  ),
                );
              }).toList(),
            ),
            if (isStale) ...[
              const SizedBox(height: 2),
              Text(
                'Remaining: ₹$remainingFormatted',
                style: GoogleFonts.inter(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFFC84C0C),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTaxRow() {
    final country =
        CurrentBusinessService.instance.currentBusiness?.countryCode ?? 'IN';
    final isIndia = country.toUpperCase() == 'IN';
    final isUnreg = _isUnregisteredGst;
    final canConfigureGst =
        AuthorizationService.instance.isOwner ||
        AuthorizationService.instance.can('settings.manage');

    String displayValue;
    Color? valueColor;
    if (_quoteState == QuoteState.loading || _quoteState == QuoteState.stale) {
      displayValue = 'Calculating…';
      valueColor = const Color(0xFF8A8175);
    } else if (_quoteState == QuoteState.error) {
      displayValue = 'Unavailable';
      valueColor = const Color(0xFFB3261E);
    } else if (isUnreg) {
      displayValue = 'Not applicable';
      valueColor = const Color(0xFF6E665B);
    } else {
      displayValue =
          '₹${_formatCurrency(_taxAmount, showDecimals: _cartHasDecimals)}';
      valueColor = const Color(0xFF181513);
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                _taxLabel,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF635A4F),
                ),
              ),
              if (isIndia && isUnreg && _quoteState == QuoteState.valid) ...[
                const SizedBox(width: 5),
                ThreadStockTooltip(
                  title: 'GST Compliance',
                  description:
                      'GST is not being charged because this business is not currently marked as GST registered.',
                  icon: Icons.info_outline_rounded,
                  accent: TooltipAccent.neutral,
                  child: const MouseRegion(
                    cursor: SystemMouseCursors.help,
                    child: Icon(
                      Icons.info_outline_rounded,
                      size: 14,
                      color: Color(0xFF8A8175),
                    ),
                  ),
                ),
              ],
              const Spacer(),
              Text(
                displayValue,
                key: const Key('tax_amount_value'),
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: valueColor,
                  fontStyle:
                      (_quoteState == QuoteState.loading ||
                          _quoteState == QuoteState.stale)
                      ? FontStyle.italic
                      : FontStyle.normal,
                ),
              ),
            ],
          ),
          if (isIndia &&
              isUnreg &&
              _quoteState == QuoteState.valid &&
              canConfigureGst) ...[
            const SizedBox(height: 2),
            Align(
              alignment: Alignment.centerLeft,
              child: InkWell(
                key: const Key('configure_gst_button'),
                onTap: () {
                  if (widget.onConfigureGst != null) {
                    widget.onConfigureGst!();
                  } else {
                    _showToast(
                      'Navigate to Settings > Business Profile to configure GST.',
                    );
                  }
                },
                borderRadius: BorderRadius.circular(4),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 2,
                    vertical: 1,
                  ),
                  child: Text(
                    'Configure GST',
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFFBA8A55),
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
              ),
            ),
          ],
          if (_quoteState == QuoteState.error) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: Text(
                    "We couldn't calculate the sale total. Please retry before completing the sale.",
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFFB3261E),
                    ),
                  ),
                ),
                InkWell(
                  onTap: () => _triggerTaxQuote(immediate: true),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    child: Text(
                      'Retry',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFFBA8A55),
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // ========================================================
  // 7. POS CHECKOUT & MODALS
  // ========================================================
  void _completeSale() {
    if (!_hasConcreteLocation) {
      _showToast(
        'Select a store location before completing this sale.',
        isError: true,
      );
      return;
    }
    if (_cartItems.isEmpty) {
      _showToast('Cart is empty. Add products before completing a sale.');
      return;
    }
    if (_isProcessingSale) return;

    // Block completion if the server-authoritative tax quote is not yet confirmed.
    // The server will reject any total that doesn't match its own calculation.
    if (_quoteState == QuoteState.loading || _quoteState == QuoteState.stale) {
      _showToast(
        'Calculating taxes… please wait a moment before completing.',
        isError: true,
      );
      return;
    }
    if (!_hasValidQuote) {
      _showToast(
        _quoteErrorMessage ??
            "We couldn't calculate the sale total. Please retry before completing the sale.",
        isError: true,
      );
      _triggerTaxQuote(immediate: true);
      return;
    }

    // Check stock upfront before opening payment
    for (final item in _cartItems) {
      if (item.quantity > item.product.stockCount) {
        _showToast(
          '${item.product.title} only has ${item.product.stockCount} units available. Reduce the quantity before completing this sale.',
        );
        return;
      }
    }

    _showPaymentSelectionDialog();
  }

  Widget _buildPaymentMethodOption({
    required String label,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: isSelected ? const Color(0xFF1E1C1A) : Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isSelected
                  ? const Color(0xFF1E1C1A)
                  : const Color(0xFFDFD4C5),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 20,
                color: isSelected
                    ? const Color(0xFFFAF0E4)
                    : const Color(0xFF6B6358),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: isSelected ? Colors.white : const Color(0xFF181513),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _processConfirmedSale({
    required BuildContext dialogContext,
    required String selectedMethod,
    String? referenceNumber,
    required void Function(String?) setModalError,
    required int paymentQuoteRevision,
  }) async {
    if (_isProcessingSale) return;
    if (!_hasValidQuote || paymentQuoteRevision != _quoteRevision) {
      setModalError(
        'The tax quote changed. Close payment and review the updated total before completing.',
      );
      return;
    }
    final quote = _currentQuote!;
    // 1. Double check quantities against live stock
    for (final item in _cartItems) {
      if (item.product.isCustom) continue;
      if (item.quantity > item.product.stockCount) {
        setModalError(
          '${item.product.title} only has ${item.product.stockCount} units available. Reduce the quantity before completing this sale.',
        );
        return;
      }
    }

    // 2. Prepare payments payload
    final List<Map<String, dynamic>> paymentsPayload = [];
    final currentTotalMinor = _totalAmountMinor;

    if (selectedMethod == 'split') {
      if (!_paymentState.isConfirmed || _paymentState.allocations.isEmpty) {
        setModalError(
          'Please configure and confirm split payment allocations.',
        );
        return;
      }
      if (_paymentState.isStale(currentTotalMinor)) {
        setModalError(
          'Payment allocations do not match the current cart total. Please edit split.',
        );
        return;
      }
      if (_paymentState.totalAllocatedMinor != currentTotalMinor) {
        setModalError('Allocated amount does not match total payable.');
        return;
      }

      for (final alloc in _paymentState.allocations) {
        paymentsPayload.add({
          'payment_method': alloc.method,
          'amount_minor': alloc.amountMinor,
          'processing_type': 'recorded',
          if (alloc.reference != null && alloc.reference!.isNotEmpty)
            'reference_number': alloc.reference,
          'currency_code': _currentQuote!.currencyCode,
        });
      }
    } else {
      paymentsPayload.add({
        'payment_method': selectedMethod,
        'amount_minor': currentTotalMinor,
        'processing_type': 'recorded',
        if (referenceNumber != null && referenceNumber.isNotEmpty)
          'reference_number': referenceNumber,
        'currency_code': _currentQuote!.currencyCode,
      });
    }

    _updateState(() {
      _isProcessingSale = true;
    });

    final businessId =
        CurrentBusinessService.instance.currentBusinessId ?? 'default_business';
    final itemsPayload = quote.lines.map((line) => line.toJson()).toList();

    final operationId = ActiveSaleSession.instance.operationId ??
        PendingSaleOperationStore.generateOperationId();
    ActiveSaleSession.instance.operationId = operationId;

    try {
      await PendingSaleOperationStore.instance.recordSaleInFlight(
        operationId: operationId,
        businessId: businessId,
        userId: AuthService.instance.currentUser?.id,
        locationId: _locationId,
        saleId: _resumedSaleId,
        customerId: _selectedCustomerId,
        customerName: _selectedCustomer,
        subtotalMinor: quote.subtotalMinor,
        discountMinor: quote.discountMinor,
        taxMinor: quote.taxMinor,
        totalMinor: quote.totalMinor,
        items: itemsPayload,
        payments: paymentsPayload,
      );
    } catch (e) {
      if (mounted) {
        _updateState(() {
          _isProcessingSale = false;
        });
        setModalError(
          'Failed to record pending checkout operation to durable disk storage: $e. Unsafe to proceed without transaction identity.',
        );
      }
      return;
    }

    try {
      final result = await _salesRepository.completeSale(
        businessId: businessId,
        locationId: _locationId,
        saleId: _resumedSaleId,
        customerId: _selectedCustomerId,
        customerName: _selectedCustomer,
        subtotal: quote.subtotal,
        discount: quote.discount,
        discountType: _discountType == SalesDiscountType.percentage
            ? 'percentage'
            : 'flat',
        discountRate: _discountInputValue,
        tax: quote.tax,
        total: quote.total,
        currencyCode: quote.currencyCode,
        note: _saleNote,
        idempotencyKey: operationId,
        items: itemsPayload,
        payments: paymentsPayload,
      );

      if (!mounted) return;

      if (result.success && result.sale != null) {
        final completedSale = result.sale!;

        await PendingSaleOperationStore.instance.markSaleResolved(
          operationId,
          serverSaleId: completedSale.id,
          serverSaleNumber: completedSale.saleNumber,
        );
        ActiveSaleSession.instance.operationId = null;

        // Broadcast inventory & reporting changes
        InventoryChangeNotifier.instance.notifyInventoryChanged();
        if (businessId.isNotEmpty) {
          ReportingRefreshCoordinator.instance.notifySalesDataChanged(
            businessId: businessId,
            locationId: _locationId,
          );
        }

        // 1. Authoritative invoice loading from persisted completed sale
        final invoiceData = await SalesRepository.instance.loadInvoiceData(
          businessId: businessId,
          saleId: completedSale.id,
          preloadedSale: completedSale,
        );

        // 2. Decrement local catalog count immediately so UI reflects stock update
        for (final item in _cartItems) {
          if (item.product.isCustom) continue;
          final catIdx = _catalog.indexWhere((p) => p.id == item.product.id);
          if (catIdx >= 0) {
            final old = _catalog[catIdx];
            final newCount = (old.stockCount - item.quantity).clamp(0, 999999);
            _catalog[catIdx] = old.copyWith(stockCount: newCount);
          }
        }

        if (dialogContext.mounted) {
          Navigator.pop(dialogContext); // Close payment dialog
        }

        // 3. Clear active sale state AFTER persisted sale data is loaded
        _updateState(() {
          _clearActiveSaleState(preserveLocation: true);
          _isProcessingSale = false;
        });

        // Trigger background refresh of products/inventory
        unawaited(_loadProducts());

        // 4. Show polished Sale Complete modal
        if (invoiceData != null && mounted) {
          unawaited(SaleCompleteModal.show(
            context: context,
            invoice: invoiceData,
            onStartNewSale: () {
              _updateState(() {
                _clearActiveSaleState(preserveLocation: true);
              });
            },
          ));
        } else if (mounted) {
          _showSaleReceiptDialog(completedSale);
        }
      } else {
        _updateState(() {
          _isProcessingSale = false;
        });
        final msg = result.errorMessage ?? 'Failed to complete sale';
        final isDefinitive = msg.contains('available') ||
            msg.contains('authorized') ||
            msg.contains('mismatch') ||
            msg.contains('location') ||
            msg.contains('exceeds');
        if (isDefinitive) {
          await PendingSaleOperationStore.instance.markSaleRejected(
            operationId,
            msg,
          );
          ActiveSaleSession.instance.operationId = null;
        } else {
          await PendingSaleOperationStore.instance.markSaleUncertain(
            operationId,
            msg,
          );
        }
        setModalError(msg);
      }
    } catch (e) {
      final msg = e.toString();
      final isDefinitive = e is PostgrestException &&
          (e.code == 'P0001' || e.code == '42501' || e.code == '23503');
      if (isDefinitive) {
        await PendingSaleOperationStore.instance.markSaleRejected(
          operationId,
          msg,
        );
        ActiveSaleSession.instance.operationId = null;
      } else {
        await PendingSaleOperationStore.instance.markSaleUncertain(
          operationId,
          msg,
        );
      }
      if (mounted) {
        _updateState(() {
          _isProcessingSale = false;
        });
        setModalError(msg);
      }
    }
  }

  void _showSaleReceiptDialog(Sale sale) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFFAF7F2),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Color(0xFFDFD4C5)),
        ),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFE8F5E9),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.check_circle_rounded,
                color: Color(0xFF2E7D32),
                size: 24,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Sale Completed',
                    style: GoogleFonts.inter(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF181513),
                    ),
                  ),
                  Text(
                    'Receipt #${sale.saleNumber}',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF6B6358),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2D6C5)),
                ),
                child: Column(
                  children: [
                    _buildReceiptRow('Sale Number', sale.saleNumber),
                    const SizedBox(height: 6),
                    _buildReceiptRow(
                      'Customer',
                      sale.customerName ??
                          (sale.customerId == null
                              ? 'Walk-in Customer'
                              : 'Attached Customer'),
                    ),
                    const SizedBox(height: 6),
                    _buildReceiptRow(
                      'Payment',
                      sale.payments.isNotEmpty
                          ? '${sale.payments.first.paymentMethod.toUpperCase()} • ₹${_formatCurrency(sale.total, showDecimals: sale.total % 1 != 0)}'
                          : 'Recorded',
                    ),
                    const SizedBox(height: 6),
                    _buildReceiptRow(
                      'Date & Time',
                      '${DateTime.now().day}/${DateTime.now().month}/${DateTime.now().year} ${DateTime.now().hour.toString().padLeft(2, '0')}:${DateTime.now().minute.toString().padLeft(2, '0')}',
                    ),
                    const Divider(height: 18, color: Color(0xFFDFD4C5)),
                    _buildReceiptRow(
                      'Subtotal',
                      '₹${_formatCurrency(sale.subtotal, showDecimals: sale.subtotal % 1 != 0 || sale.discount % 1 != 0)}',
                    ),
                    if (sale.discount > 0) ...[
                      const SizedBox(height: 6),
                      _buildReceiptRow(
                        'Discount',
                        '-₹${_formatCurrency(sale.discount, showDecimals: sale.discount % 1 != 0)}',
                        color: const Color(0xFF1E7E34),
                      ),
                    ],
                    const SizedBox(height: 6),
                    _buildReceiptRow(
                      'Tax',
                      '₹${_formatCurrency(sale.tax, showDecimals: sale.tax % 1 != 0)}',
                    ),
                    const Divider(height: 18, color: Color(0xFFDFD4C5)),
                    _buildReceiptRow(
                      'Total Paid',
                      '₹${_formatCurrency(sale.total, showDecimals: sale.total % 1 != 0)}',
                      isBold: true,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: Color(0xFFDFD4C5)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () async {
              final businessId =
                  CurrentBusinessService.instance.currentBusinessId ??
                      sale.businessId;
              final inv = await SalesRepository.instance.loadInvoiceData(
                businessId: businessId,
                saleId: sale.id,
                preloadedSale: sale,
              );
              if (inv != null && ctx.mounted) {
                unawaited(FullInvoicePreviewDialog.show(context: ctx, invoice: inv));
              } else if (ctx.mounted) {
                _showToast(
                  'Invoice preview not available for ${sale.saleNumber}',
                );
              }
            },
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.print_outlined,
                  size: 16,
                  color: Color(0xFF2E2720),
                ),
                const SizedBox(width: 6),
                Text(
                  'Print / View Invoice',
                  style: GoogleFonts.inter(
                    color: const Color(0xFF2E2720),
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1E1C1A),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () {
              Navigator.pop(ctx);
            },
            child: Text(
              'New Sale',
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _holdSale() async {
    if (!_hasConcreteLocation) {
      _showToast(
        'Select a store location before completing this sale.',
        isError: true,
      );
      return;
    }
    if (_cartItems.isEmpty || _isHoldingSale || _isProcessingSale) return;
    _updateState(() => _isHoldingSale = true);

    final businessId = CurrentBusinessService.instance.currentBusinessId;
    if (businessId == null ||
        businessId.isEmpty ||
        businessId.startsWith('biz_')) {
      if (mounted) _updateState(() => _isHoldingSale = false);
      _showToast('Select a business before holding this sale.', isError: true);
      return;
    }

    final result = await SalesRepository.instance.holdSale(
      businessId: businessId,
      locationId: _locationId,
      customerId: _selectedCustomerId,
      customerName: _selectedCustomer,
      customerPhone: _customerPhone,
      saleId: _resumedSaleId,
      subtotal: _subtotal,
      discount: _calculatedDiscountAmount,
      discountType: _discountType == SalesDiscountType.percentage
          ? 'percentage'
          : 'flat',
      discountRate: _discountInputValue,
      tax: _taxAmount,
      total: _totalAmount,
      currencyCode:
          CurrentBusinessService.instance.currentBusiness?.currencyCode ??
          'INR',
      note: _saleNote,
      items: _buildItemsPayload(),
    );

    if (!mounted) return;
    if (!result.success) {
      _updateState(() => _isHoldingSale = false);
      _showToast(
        result.errorMessage ?? 'Could not hold this sale.',
        isError: true,
      );
      return;
    }

    _updateState(() {
      _clearActiveSaleState();
      _isHoldingSale = false;
    });
    _showToast(
      'Sale held successfully',
      detail: 'Resume it anytime from Sales → Held Sales.',
    );
  }

  void _showSplitPaymentDialog({VoidCallback? onConfirmed}) {
    if (_cartItems.isEmpty) {
      _showToast('Add items to cart before configuring split payment.');
      return;
    }

    if (!_hasValidQuote) {
      _showToast(
        _quoteErrorMessage ??
            'Calculating taxes… please wait before configuring payment.',
        isError: true,
      );
      if (_quoteState == QuoteState.error) _triggerTaxQuote(immediate: true);
      return;
    }
    final paymentQuoteRevision = _quoteRevision;
    final totalPayableMinor = _totalAmountMinor;

    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => _SplitPaymentDialog(
        totalPayableMinor: totalPayableMinor,
        existingAllocations: _paymentState.allocations,
        cartHasDecimals: _cartHasDecimals,
        onConfirmed: (allocations) {
          if (!_hasValidQuote || paymentQuoteRevision != _quoteRevision) {
            _showToast(
              'The tax quote changed. Review the total and configure split payment again.',
              isError: true,
            );
            return;
          }
          _updateState(() {
            _paymentState = CartPaymentState(
              mode: PaymentMode.split,
              allocations: allocations,
              isConfirmed: true,
              confirmedTotalMinor: totalPayableMinor,
            );
            _persistActiveSession();
          });
          onConfirmed?.call();
          _showToast('Split payment configured');
        },
      ),
    );
  }

  void _showPaymentSelectionDialog() {
    final paymentQuoteRevision = _quoteRevision;
    String selectedMethod = 'cash'; // 'cash', 'card', 'upi', 'split'
    final refCtrl = TextEditingController();
    String? paymentError;

    showDialog(
      context: context,
      barrierDismissible: !_isProcessingSale,
      builder: (ctx) => DialogControllerScope(
        onDispose: refCtrl.dispose,
        child: StatefulBuilder(
        builder: (context, setModalState) {
          final isSplitConfigured =
              _paymentState.mode == PaymentMode.split &&
              _paymentState.isConfirmed;
          final currentTotalMinor = _totalAmountMinor;
          final isStale =
              isSplitConfigured && _paymentState.isStale(currentTotalMinor);
          final allocatedMinor = isSplitConfigured
              ? _paymentState.totalAllocatedMinor
              : currentTotalMinor;
          final remainingMinor = currentTotalMinor - allocatedMinor;
          final remainingAmount = (remainingMinor.abs()) / 100;

          return AlertDialog(
            backgroundColor: const Color(0xFFFAF7F2),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: Color(0xFFDFD4C5)),
            ),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFAF0E4),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.payments_outlined,
                    color: Color(0xFFBA8A55),
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Complete Sale — Payment',
                    style: GoogleFonts.inter(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF181513),
                    ),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Order Summary Card
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3ECE1),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFDFD4C5)),
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Items (${_cartItems.length}):',
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  color: const Color(0xFF6B6358),
                                ),
                              ),
                              Text(
                                '₹${_formatCurrency(_quotedSubtotal, showDecimals: _cartHasDecimals)}',
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          if (_quotedDiscount > 0) ...[
                            const SizedBox(height: 6),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  _discountType == SalesDiscountType.percentage
                                      ? 'Discount (${_formatInputValue(_discountInputValue)}%):'
                                      : 'Discount:',
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    color: const Color(0xFF1E7E34),
                                  ),
                                ),
                                Text(
                                  '-₹${_formatCurrency(_quotedDiscount, showDecimals: _cartHasDecimals)}',
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF1E7E34),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 8),
                          const Divider(height: 1, color: Color(0xFFDFD4C5)),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Total Payable',
                                style: GoogleFonts.inter(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF181513),
                                ),
                              ),
                              Text(
                                '₹${_formatCurrency(_totalAmount, showDecimals: _cartHasDecimals)}',
                                style: GoogleFonts.inter(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  color: const Color(0xFF181513),
                                ),
                              ),
                            ],
                          ),
                          if (_selectedCustomer != null) ...[
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                const Icon(
                                  Icons.person_outline,
                                  size: 14,
                                  color: Color(0xFF8C8275),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  _selectedCustomer!,
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    color: const Color(0xFF6B6358),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    if (isSplitConfigured) ...[
                      // Confirmed Split Breakdown (Reused directly, no need to click Split again)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isStale
                                ? const Color(0xFFE07A5F)
                                : const Color(0xFFDFD4C5),
                            width: isStale ? 1.5 : 1.0,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      isStale
                                          ? Icons.warning_amber_rounded
                                          : Icons.call_split_rounded,
                                      size: 16,
                                      color: isStale
                                          ? const Color(0xFFC84C0C)
                                          : const Color(0xFFBA8A55),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      'Split Payment',
                                      style: GoogleFonts.inter(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: isStale
                                            ? const Color(0xFFC84C0C)
                                            : const Color(0xFF181513),
                                      ),
                                    ),
                                  ],
                                ),
                                if (isStale)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFFF4E5),
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(
                                        color: const Color(0xFFE07A5F),
                                      ),
                                    ),
                                    child: Text(
                                      'Needs Update',
                                      style: GoogleFonts.inter(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: const Color(0xFFC84C0C),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            const Divider(height: 1, color: Color(0xFFDFD4C5)),
                            const SizedBox(height: 8),

                            // Allocations breakdown
                            ..._paymentState.allocations.map((alloc) {
                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 4,
                                ),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      alloc.displayName,
                                      style: GoogleFonts.inter(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500,
                                        color: const Color(0xFF181513),
                                      ),
                                    ),
                                    Text(
                                      '₹${_formatCurrency(alloc.amount, showDecimals: _cartHasDecimals)}',
                                      style: GoogleFonts.inter(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: const Color(0xFF181513),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }),

                            const SizedBox(height: 8),
                            const Divider(height: 1, color: Color(0xFFDFD4C5)),
                            const SizedBox(height: 8),

                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  isStale
                                      ? 'Previous Allocation'
                                      : 'Total Allocated',
                                  style: GoogleFonts.inter(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF6B6358),
                                  ),
                                ),
                                Text(
                                  '₹${_formatCurrency(_paymentState.totalAllocated, showDecimals: _cartHasDecimals)}',
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF181513),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Remaining',
                                  style: GoogleFonts.inter(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: isStale
                                        ? const Color(0xFFC84C0C)
                                        : const Color(0xFF6B6358),
                                  ),
                                ),
                                Text(
                                  '₹${_formatCurrency(remainingAmount, showDecimals: _cartHasDecimals)}',
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: isStale
                                        ? const Color(0xFFC84C0C)
                                        : const Color(0xFF1E7E34),
                                  ),
                                ),
                              ],
                            ),

                            if (isStale) ...[
                              const SizedBox(height: 10),
                              Text(
                                'Total Payable changed. Please update payment allocations before completing.',
                                style: GoogleFonts.inter(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                  color: const Color(0xFFC84C0C),
                                ),
                              ),
                            ],

                            const SizedBox(height: 12),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: const Color(0xFFBA8A55),
                                    side: const BorderSide(
                                      color: Color(0xFFBA8A55),
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 8,
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.edit_outlined,
                                    size: 14,
                                  ),
                                  label: const Text('Edit Split'),
                                  onPressed: () {
                                    _showSplitPaymentDialog(
                                      onConfirmed: () {
                                        setModalState(() {});
                                      },
                                    );
                                  },
                                ),
                                TextButton(
                                  onPressed: () {
                                    setModalState(() {
                                      _paymentState = const CartPaymentState();
                                      selectedMethod = 'cash';
                                      _persistActiveSession();
                                    });
                                  },
                                  child: Text(
                                    'Switch to Single Payment',
                                    style: GoogleFonts.inter(
                                      fontSize: 11.5,
                                      color: const Color(0xFF8C8275),
                                      decoration: TextDecoration.underline,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ] else ...[
                      // Normal Payment-Method Selection: Cash, Card, UPI, Split
                      Text(
                        'Select Payment Method',
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF6B6358),
                        ),
                      ),
                      const SizedBox(height: 8),

                      Row(
                        children: [
                          _buildPaymentMethodOption(
                            label: 'Cash',
                            icon: Icons.payments_outlined,
                            isSelected: selectedMethod == 'cash',
                            onTap: () => setModalState(() {
                              selectedMethod = 'cash';
                              paymentError = null;
                            }),
                          ),
                          const SizedBox(width: 8),
                          _buildPaymentMethodOption(
                            label: 'Card',
                            icon: Icons.credit_card_rounded,
                            isSelected: selectedMethod == 'card',
                            onTap: () => setModalState(() {
                              selectedMethod = 'card';
                              paymentError = null;
                            }),
                          ),
                          const SizedBox(width: 8),
                          _buildPaymentMethodOption(
                            label: 'UPI',
                            icon: Icons.qr_code_rounded,
                            isSelected: selectedMethod == 'upi',
                            onTap: () => setModalState(() {
                              selectedMethod = 'upi';
                              paymentError = null;
                            }),
                          ),
                          const SizedBox(width: 8),
                          _buildPaymentMethodOption(
                            label: 'Split',
                            icon: Icons.call_split_rounded,
                            isSelected: false,
                            onTap: () {
                              _showSplitPaymentDialog(
                                onConfirmed: () {
                                  setModalState(() {});
                                },
                              );
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      if (selectedMethod == 'card') ...[
                        TextField(
                          controller: refCtrl,
                          decoration: InputDecoration(
                            labelText:
                                'Card Reference / Last 4 Digits (Optional)',
                            hintText: 'e.g. 4242 or AUTH123',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                            filled: true,
                            fillColor: Colors.white,
                          ),
                        ),
                      ] else if (selectedMethod == 'upi') ...[
                        TextField(
                          controller: refCtrl,
                          decoration: InputDecoration(
                            labelText: 'UPI Transaction Reference (Optional)',
                            hintText: 'e.g. UPI Ref / GooglePay / PhonePe ID',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                            filled: true,
                            fillColor: Colors.white,
                          ),
                        ),
                      ],
                    ],

                    if (paymentError != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        paymentError!,
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFFB3261E),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: _isProcessingSale ? null : () => Navigator.pop(ctx),
                child: Text(
                  'Cancel',
                  style: GoogleFonts.inter(color: const Color(0xFF6B6358)),
                ),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1E1C1A),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 12,
                  ),
                  disabledBackgroundColor: const Color(0xFF7A7065),
                ),
                onPressed: (_isProcessingSale || (isSplitConfigured && isStale))
                    ? null
                    : () async {
                        await _processConfirmedSale(
                          dialogContext: ctx,
                          paymentQuoteRevision: paymentQuoteRevision,
                          selectedMethod: isSplitConfigured
                              ? 'split'
                              : selectedMethod,
                          referenceNumber: refCtrl.text.trim(),
                          setModalError: (err) =>
                              setModalState(() => paymentError = err),
                        );
                      },
                child: _isProcessingSale
                    ? const SizedBox(
                        height: 16,
                        width: 16,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    : Text(
                        'Confirm & Complete ₹${_formatCurrency(_totalAmount, showDecimals: _cartHasDecimals)}',
                        style: GoogleFonts.inter(fontWeight: FontWeight.w600),
                      ),
              ),
            ],
          );
        },
      ),
      ),
    );
  }
}
