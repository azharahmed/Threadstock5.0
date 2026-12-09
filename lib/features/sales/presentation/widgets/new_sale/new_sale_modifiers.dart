// ignore_for_file: deprecated_member_use, unused_field, use_build_context_synchronously
part of '../new_sale_view.dart';

extension _NewSaleModifiers on _NewSaleViewState {
  int get _calculatedDiscountMinor {
    return SalesDiscountCalculator.calculateDiscountMinor(
      subtotalMinor: _subtotalMinor,
      type: _discountType,
      inputValue: _discountInputValue,
    );
  }

  double get _calculatedDiscountAmount =>
      MoneyMinor.toMajorDouble(_calculatedDiscountMinor);

  void _addCustomItemInternal({
    required String name,
    required int priceMinor,
    int quantity = 1,
  }) {
    if (_locationId == null) {
      _showToast(
        'Cannot add items: No location configured for this business.',
        isError: true,
      );
      return;
    }
    final title = name.trim();
    if (title.isEmpty || priceMinor <= 0 || quantity <= 0) return;
    final displayPrice = (priceMinor / 100).round();
    final customProduct = PosProduct(
      id: 'CUSTOM-${DateTime.now().microsecondsSinceEpoch}',
      title: title,
      variantSubtitle: 'Custom item',
      imageAsset: '',
      price: displayPrice,
      priceMinor: priceMinor,
      stockCount: 999999,
      isCustom: true,
      normalTags: const ['Custom'],
      highlightTag: 'Special',
    );
    _mutateCart(() {
      _cartItems.add(PosCartItem(product: customProduct, quantity: quantity));
    });
    _showToast('Custom item added to cart');
  }

  void _handleApplyDiscount({
    required BuildContext ctx,
    required SalesDiscountType selectedType,
    required String rawText,
    required void Function(String?) setError,
  }) {
    final validationError = SalesDiscountCalculator.validateDiscount(
      subtotal: _subtotal,
      type: selectedType,
      text: rawText,
    );

    if (validationError != null) {
      setError(validationError);
      return;
    }

    final parsed = double.tryParse(rawText.trim()) ?? 0.0;
    if (parsed == 0.0) {
      Navigator.pop(ctx);
      _mutateCart(() {
        _discountInputValue = 0.0;
      });
      _showToast('Discount removed');
      return;
    }

    if (selectedType == SalesDiscountType.percentage) {
      Navigator.pop(ctx);
      _mutateCart(() {
        _discountType = SalesDiscountType.percentage;
        _discountInputValue = parsed;
      });
      _showToast('${_formatInputValue(parsed)}% discount applied');
    } else {
      final calculated = SalesDiscountCalculator.calculateDiscountAmount(
        subtotal: _subtotal,
        type: selectedType,
        inputValue: parsed,
      );
      Navigator.pop(ctx);
      _mutateCart(() {
        _discountType = SalesDiscountType.flat;
        _discountInputValue = calculated;
      });
      _showToast('₹${_formatCurrency(calculated)} discount applied');
    }
  }

  void _showCreateCustomItemDialog() {
    final titleCtrl = TextEditingController();
    final priceCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '1');
    bool isTouched = false;

    showDialog(
      context: context,
      builder: (ctx) => DialogControllerScope(
        onDispose: () {
          titleCtrl.dispose();
          priceCtrl.dispose();
          qtyCtrl.dispose();
        },
        child: StatefulBuilder(
        builder: (context, setModalState) {
          final rawName = titleCtrl.text.trim();
          final rawPrice = priceCtrl.text.trim();
          final rawQty = qtyCtrl.text.trim();

          final parsedQty = int.tryParse(rawQty);
          final isQtyValid =
              parsedQty != null && parsedQty >= 1 && parsedQty <= 10000;

          final priceMinor = MoneyParser.parseRupeesToMinor(rawPrice);
          final priceError = isTouched
              ? MoneyParser.validateRupeeInput(rawPrice)
              : null;
          final nameError = isTouched && rawName.isEmpty
              ? 'Item name cannot be blank'
              : null;
          final qtyError = isTouched && !isQtyValid
              ? 'Quantity must be at least 1'
              : null;

          final isFormValid =
              rawName.isNotEmpty &&
              priceMinor != null &&
              priceMinor > 0 &&
              isQtyValid;

          return AlertDialog(
            backgroundColor: const Color(0xFFFAF7F2),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: Color(0xFFDFD4C5)),
            ),
            titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 12),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 24,
              vertical: 8,
            ),
            actionsPadding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
            title: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF3ECE0),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.receipt_long_rounded,
                    size: 18,
                    color: Color(0xFF8A5A2B),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  'Create Custom Item',
                  style: GoogleFonts.inter(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF181513),
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: SizedBox(
                width: 380,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Non-catalog sale item for custom charges or tailored services.',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        color: const Color(0xFF756D62),
                      ),
                    ),
                    const SizedBox(height: 18),
                    // Item Name
                    Text(
                      'Item Name / Description *',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF2C2720),
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      key: const Key('custom_item_name_field'),
                      controller: titleCtrl,
                      autofocus: true,
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        color: const Color(0xFF181513),
                      ),
                      decoration: InputDecoration(
                        hintText: 'e.g. Alteration charge, Gift wrapping',
                        hintStyle: GoogleFonts.inter(
                          fontSize: 13.5,
                          color: const Color(0xFFA1978A),
                        ),
                        errorText: nameError,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(
                            color: Color(0xFFDFD4C5),
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(
                            color: Color(0xFFDFD4C5),
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(
                            color: Color(0xFF181513),
                            width: 1.5,
                          ),
                        ),
                      ),
                      onChanged: (_) {
                        setModalState(() {
                          isTouched = true;
                        });
                      },
                    ),
                    const SizedBox(height: 16),
                    // Price and Quantity in Row
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Price
                        Expanded(
                          flex: 3,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Price (₹) *',
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF2C2720),
                                ),
                              ),
                              const SizedBox(height: 6),
                              TextField(
                                key: const Key('custom_item_price_field'),
                                controller: priceCtrl,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                style: GoogleFonts.inter(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF181513),
                                ),
                                decoration: InputDecoration(
                                  prefixText: '₹ ',
                                  prefixStyle: GoogleFonts.inter(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF5A5248),
                                  ),
                                  hintText: '0.00',
                                  hintStyle: GoogleFonts.inter(
                                    fontSize: 13.5,
                                    color: const Color(0xFFA1978A),
                                  ),
                                  errorText: priceError,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 12,
                                  ),
                                  filled: true,
                                  fillColor: Colors.white,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    borderSide: const BorderSide(
                                      color: Color(0xFFDFD4C5),
                                    ),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    borderSide: const BorderSide(
                                      color: Color(0xFFDFD4C5),
                                    ),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    borderSide: const BorderSide(
                                      color: Color(0xFF181513),
                                      width: 1.5,
                                    ),
                                  ),
                                ),
                                onChanged: (_) {
                                  setModalState(() {
                                    isTouched = true;
                                  });
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        // Quantity
                        Expanded(
                          flex: 2,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Quantity',
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF2C2720),
                                ),
                              ),
                              const SizedBox(height: 6),
                              TextField(
                                key: const Key('custom_item_quantity_field'),
                                controller: qtyCtrl,
                                keyboardType: TextInputType.number,
                                style: GoogleFonts.inter(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF181513),
                                ),
                                decoration: InputDecoration(
                                  errorText: qtyError,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 12,
                                  ),
                                  filled: true,
                                  fillColor: Colors.white,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    borderSide: const BorderSide(
                                      color: Color(0xFFDFD4C5),
                                    ),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    borderSide: const BorderSide(
                                      color: Color(0xFFDFD4C5),
                                    ),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    borderSide: const BorderSide(
                                      color: Color(0xFF181513),
                                      width: 1.5,
                                    ),
                                  ),
                                ),
                                onChanged: (_) {
                                  setModalState(() {
                                    isTouched = true;
                                  });
                                },
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // Informative helper text
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF7F4EE),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFE8E2D6)),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.info_outline_rounded,
                            size: 15,
                            color: Color(0xFF8A8276),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Custom items do not decrement inventory and appear as distinct lines on invoices.',
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                height: 1.35,
                                color: const Color(0xFF6B6358),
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
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF5A5248),
                ),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                key: const Key('custom_item_add_button'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1E1C1A),
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: const Color(0xFFE8E3DC),
                  disabledForegroundColor: const Color(0xFFA89F91),
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onPressed: isFormValid
                    ? () {
                        Navigator.pop(ctx);
                        _addCustomItemInternal(
                          name: rawName,
                          priceMinor: priceMinor,
                          quantity: parsedQty,
                        );
                      }
                    : null,
                child: Text(
                  'Add to Cart',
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

  void _showApplyDiscountDialog() {
    var selectedType = _discountType;
    final initialText = _discountInputValue > 0
        ? _formatInputValue(_discountInputValue)
        : '';
    final discountCtrl = TextEditingController(text: initialText);
    String? errorText;

    showDialog(
      context: context,
      builder: (ctx) => DialogControllerScope(
        onDispose: discountCtrl.dispose,
        child: StatefulBuilder(
        builder: (context, setDialogState) {
          void setLocalError(String? message) {
            setDialogState(() {
              errorText = message;
            });
          }

          final currentInput = discountCtrl.text.trim();
          final parsed = double.tryParse(currentInput);
          double? previewDiscount;
          double? previewTotal;
          if (parsed != null && parsed >= 0) {
            final calc = SalesDiscountCalculator.calculateDiscountAmount(
              subtotal: _subtotal,
              type: selectedType,
              inputValue: parsed,
            );
            if (calc <= _subtotal &&
                (selectedType != SalesDiscountType.percentage ||
                    parsed <= 100)) {
              previewDiscount = calc;
              previewTotal = (_subtotal - calc).clamp(0.0, double.infinity);
            }
          }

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
                    Icons.percent_rounded,
                    color: Color(0xFFBA8A55),
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  'Apply Discount',
                  style: GoogleFonts.inter(
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF181513),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Discount Type',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF756C60),
                      letterSpacing: 0.3,
                    ),
                  ),
                  const SizedBox(height: 8),

                  // Segmented Type Selector: [ Percentage % ] [ Flat Amount ]
                  Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFFECE4D8),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.all(3),
                    child: Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () {
                              setDialogState(() {
                                selectedType = SalesDiscountType.percentage;
                                errorText = null;
                              });
                            },
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color:
                                    selectedType == SalesDiscountType.percentage
                                    ? const Color(0xFF1E1C1A)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                'Percentage %',
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color:
                                      selectedType ==
                                          SalesDiscountType.percentage
                                      ? Colors.white
                                      : const Color(0xFF5E5448),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: InkWell(
                            onTap: () {
                              setDialogState(() {
                                selectedType = SalesDiscountType.flat;
                                errorText = null;
                              });
                            },
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color: selectedType == SalesDiscountType.flat
                                    ? const Color(0xFF1E1C1A)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                'Flat Amount',
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: selectedType == SalesDiscountType.flat
                                      ? Colors.white
                                      : const Color(0xFF5E5448),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  Text(
                    selectedType == SalesDiscountType.percentage
                        ? 'Enter percentage to discount from subtotal:'
                        : 'Enter flat amount in rupees to discount:',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      color: const Color(0xFF6B6358),
                    ),
                  ),
                  const SizedBox(height: 8),

                  TextField(
                    controller: discountCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: selectedType == SalesDiscountType.percentage
                          ? 'Discount (%)'
                          : 'Discount (₹)',
                      prefixText: selectedType == SalesDiscountType.flat
                          ? '₹ '
                          : null,
                      hintText: selectedType == SalesDiscountType.percentage
                          ? 'e.g. 0.1, 10'
                          : 'e.g. 0.50, 50',
                      errorText: errorText,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: const BorderSide(color: Color(0xFFDFD4C5)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: const BorderSide(color: Color(0xFFDFD4C5)),
                      ),
                      focusedBorder: const OutlineInputBorder(
                        borderRadius: BorderRadius.all(Radius.circular(8)),
                        borderSide: BorderSide(
                          color: Color(0xFFBA8A55),
                          width: 1.5,
                        ),
                      ),
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                    ),
                    onChanged: (_) {
                      if (errorText != null) {
                        setLocalError(null);
                      } else {
                        setDialogState(() {});
                      }
                    },
                    onSubmitted: (_) {
                      _handleApplyDiscount(
                        ctx: ctx,
                        selectedType: selectedType,
                        rawText: discountCtrl.text,
                        setError: setLocalError,
                      );
                    },
                  ),

                  if (previewDiscount != null && previewTotal != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3ECE1),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFE2D6C5)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Preview Total:',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              color: const Color(0xFF6B6358),
                            ),
                          ),
                          Text(
                            '₹${_formatCurrency(previewTotal, showDecimals: previewDiscount % 1 != 0 || previewTotal % 1 != 0)}  (-₹${_formatCurrency(previewDiscount, showDecimals: previewDiscount % 1 != 0)})',
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF1E7E34),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              if (_discountInputValue > 0)
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFB3261E),
                  ),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _mutateCart(() {
                      _discountInputValue = 0.0;
                    });
                    _showToast('Discount removed');
                  },
                  child: Text(
                    'Remove Discount',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(
                  'Cancel',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: const Color(0xFF6B6358),
                  ),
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
                  _handleApplyDiscount(
                    ctx: ctx,
                    selectedType: selectedType,
                    rawText: discountCtrl.text,
                    setError: setLocalError,
                  );
                },
                child: Text(
                  'Apply',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          );
        },
      ),
      ),
    );
  }

  void _showAddNoteDialog() {
    final noteCtrl = TextEditingController(text: _saleNote ?? '');

    showDialog(
      context: context,
      builder: (ctx) => DialogControllerScope(
        onDispose: noteCtrl.dispose,
        child: AlertDialog(
        backgroundColor: const Color(0xFFFAF7F2),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: Color(0xFFDFD4C5)),
        ),
        title: Text(
          'Order Note',
          style: GoogleFonts.inter(fontSize: 22, fontWeight: FontWeight.w600),
        ),
        content: TextField(
          controller: noteCtrl,
          maxLines: 3,
          decoration: const InputDecoration(
            hintText: 'e.g. Gift wrapping requested, delivery by evening',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1E1C1A),
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              Navigator.pop(ctx);
              _updateState(() {
                _saleNote = noteCtrl.text.trim();
              });
              _showToast('Note attached to sale');
            },
            child: const Text('Save Note'),
          ),
        ],
      ),
      ),
    );
  }
}
