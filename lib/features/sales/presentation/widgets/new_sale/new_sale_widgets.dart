// ignore_for_file: deprecated_member_use, unused_field, use_build_context_synchronously
part of '../new_sale_view.dart';

class _SplitPaymentDialog extends StatefulWidget {
  final int totalPayableMinor;
  final List<PaymentAllocation> existingAllocations;
  final bool cartHasDecimals;
  final ValueChanged<List<PaymentAllocation>> onConfirmed;

  const _SplitPaymentDialog({
    required this.totalPayableMinor,
    required this.existingAllocations,
    required this.cartHasDecimals,
    required this.onConfirmed,
  });

  @override
  State<_SplitPaymentDialog> createState() => _SplitPaymentDialogState();
}

class _SplitRowItem {
  String group; // 'Cash' or 'Online'
  String method; // 'cash', 'upi', 'card', 'bank_transfer', 'other'
  final TextEditingController controller;

  _SplitRowItem({
    required this.group,
    required this.method,
    required String initialValue,
  }) : controller = TextEditingController(text: initialValue);

  void dispose() {
    controller.dispose();
  }
}

class _SplitPaymentDialogState extends State<_SplitPaymentDialog> {
  final List<_SplitRowItem> _rows = [];

  @override
  void initState() {
    super.initState();
    if (widget.existingAllocations.isNotEmpty) {
      for (final alloc in widget.existingAllocations) {
        final isCash = alloc.method.toLowerCase() == 'cash';
        final initial = (alloc.amountMinor / 100).toStringAsFixed(
          widget.cartHasDecimals ? 2 : 0,
        );
        final row = _SplitRowItem(
          group: isCash ? 'Cash' : 'Online',
          method: isCash ? 'cash' : alloc.method,
          initialValue: initial,
        );
        row.controller.addListener(_onAmountChanged);
        _rows.add(row);
      }
    } else {
      // Default initial split: roughly half Cash, other half Online (UPI)
      final halfMinor = (widget.totalPayableMinor / 2).floor();
      final otherHalfMinor = widget.totalPayableMinor - halfMinor;
      final halfStr = (halfMinor / 100).toStringAsFixed(
        widget.cartHasDecimals ? 2 : 0,
      );
      final otherHalfStr = (otherHalfMinor / 100).toStringAsFixed(
        widget.cartHasDecimals ? 2 : 0,
      );

      final row1 = _SplitRowItem(
        group: 'Cash',
        method: 'cash',
        initialValue: halfStr,
      );
      row1.controller.addListener(_onAmountChanged);
      _rows.add(row1);

      final row2 = _SplitRowItem(
        group: 'Online',
        method: 'upi',
        initialValue: otherHalfStr,
      );
      row2.controller.addListener(_onAmountChanged);
      _rows.add(row2);
    }
  }

  void _onAmountChanged() {
    setState(() {});
  }

  @override
  void dispose() {
    for (final row in _rows) {
      row.controller.removeListener(_onAmountChanged);
      row.dispose();
    }
    super.dispose();
  }

  int get _allocatedMinor {
    int sum = 0;
    for (final row in _rows) {
      final clean = row.controller.text
          .replaceAll(',', '')
          .replaceAll(' ', '')
          .trim();
      final val = double.tryParse(clean);
      if (val != null && val > 0) {
        sum += (val * 100).round();
      }
    }
    return sum;
  }

  int get _remainingMinor => widget.totalPayableMinor - _allocatedMinor;

  bool get _canConfirm =>
      _allocatedMinor == widget.totalPayableMinor &&
      widget.totalPayableMinor > 0;

  String _formatAmount(num amount) {
    if (widget.cartHasDecimals) {
      return amount.toStringAsFixed(2);
    }
    return amount.round().toString();
  }

  void _addRow() {
    setState(() {
      final hasCash = _rows.any((r) => r.group == 'Cash');
      final remainingAmount = _remainingMinor > 0
          ? (_remainingMinor / 100).toStringAsFixed(
              widget.cartHasDecimals ? 2 : 0,
            )
          : '0';

      if (!hasCash) {
        final row = _SplitRowItem(
          group: 'Cash',
          method: 'cash',
          initialValue: remainingAmount,
        );
        row.controller.addListener(_onAmountChanged);
        _rows.add(row);
      } else {
        final usedOnlineMethods = _rows
            .where((r) => r.group == 'Online')
            .map((r) => r.method)
            .toSet();
        String nextMethod = 'card';
        if (usedOnlineMethods.contains('card')) {
          if (!usedOnlineMethods.contains('bank_transfer')) {
            nextMethod = 'bank_transfer';
          } else if (!usedOnlineMethods.contains('upi')) {
            nextMethod = 'upi';
          } else {
            nextMethod = 'other';
          }
        }
        final row = _SplitRowItem(
          group: 'Online',
          method: nextMethod,
          initialValue: remainingAmount,
        );
        row.controller.addListener(_onAmountChanged);
        _rows.add(row);
      }
    });
  }

  void _confirm() {
    if (!_canConfirm) return;
    final List<PaymentAllocation> allocations = [];
    for (final row in _rows) {
      final clean = row.controller.text
          .replaceAll(',', '')
          .replaceAll(' ', '')
          .trim();
      final val = double.tryParse(clean);
      final minor = (val != null && val > 0) ? (val * 100).round() : 0;
      if (minor > 0) {
        allocations.add(
          PaymentAllocation(
            method: row.group == 'Cash' ? 'cash' : row.method,
            amountMinor: minor,
          ),
        );
      }
    }
    Navigator.of(context).pop();
    widget.onConfirmed(allocations);
  }

  @override
  Widget build(BuildContext context) {
    final totalPayable = widget.totalPayableMinor / 100;
    final allocated = _allocatedMinor / 100;
    final remaining = (_remainingMinor.abs()) / 100;
    final isExact = _remainingMinor == 0;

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
              Icons.call_split_rounded,
              color: Color(0xFFBA8A55),
              size: 20,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Split Payment',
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
              // Total Payable Box
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF3ECE1),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFDFD4C5)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Total Payable',
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF6B6358),
                      ),
                    ),
                    Text(
                      '₹${_formatAmount(totalPayable)}',
                      style: GoogleFonts.inter(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF181513),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // Rows
              ..._rows.asMap().entries.map((entry) {
                final index = entry.key;
                final row = entry.value;
                final isCash = row.group == 'Cash';

                return Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Icon(
                                isCash
                                    ? Icons.payments_outlined
                                    : Icons.phonelink_ring_outlined,
                                size: 15,
                                color: isCash
                                    ? const Color(0xFF1E7E34)
                                    : const Color(0xFFBA8A55),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                row.group,
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF6B6358),
                                ),
                              ),
                            ],
                          ),
                          if (_rows.length > 2)
                            InkWell(
                              onTap: () {
                                setState(() {
                                  final removed = _rows.removeAt(index);
                                  removed.controller.removeListener(
                                    _onAmountChanged,
                                  );
                                  removed.dispose();
                                });
                              },
                              child: Padding(
                                padding: const EdgeInsets.all(2),
                                child: Text(
                                  'Remove',
                                  style: GoogleFonts.inter(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFFB3261E),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          if (!isCash) ...[
                            Container(
                              height: 44,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(0xFFDFD4C5),
                                ),
                              ),
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<String>(
                                  value: row.method,
                                  isDense: true,
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: const Color(0xFF181513),
                                  ),
                                  icon: const Icon(
                                    Icons.arrow_drop_down,
                                    color: Color(0xFF6B6358),
                                  ),
                                  items: const [
                                    DropdownMenuItem(
                                      value: 'upi',
                                      child: Text('UPI'),
                                    ),
                                    DropdownMenuItem(
                                      value: 'card',
                                      child: Text('Card'),
                                    ),
                                    DropdownMenuItem(
                                      value: 'bank_transfer',
                                      child: Text('Bank Transfer'),
                                    ),
                                    DropdownMenuItem(
                                      value: 'other',
                                      child: Text('Other'),
                                    ),
                                  ],
                                  onChanged: (newMethod) {
                                    if (newMethod != null) {
                                      setState(() {
                                        row.method = newMethod;
                                      });
                                    }
                                  },
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: TextField(
                              controller: row.controller,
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
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF6B6358),
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 12,
                                ),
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
                                    color: Color(0xFFBA8A55),
                                    width: 1.5,
                                  ),
                                ),
                                filled: true,
                                fillColor: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              }),

              // + Add Payment Method
              TextButton.icon(
                icon: const Icon(
                  Icons.add_rounded,
                  size: 16,
                  color: Color(0xFFBA8A55),
                ),
                label: Text(
                  '+ Add Payment Method',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFFBA8A55),
                  ),
                ),
                onPressed: _addRow,
              ),

              const SizedBox(height: 10),
              const Divider(height: 1, color: Color(0xFFDFD4C5)),
              const SizedBox(height: 12),

              // Live Summary: Allocated & Remaining
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Allocated',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF6B6358),
                    ),
                  ),
                  Text(
                    '₹${_formatAmount(allocated)}',
                    style: GoogleFonts.inter(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF181513),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Remaining',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: isExact
                          ? const Color(0xFF1E7E34)
                          : const Color(0xFFB3261E),
                    ),
                  ),
                  Text(
                    '₹${_formatAmount(remaining)}',
                    style: GoogleFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: isExact
                          ? const Color(0xFF1E7E34)
                          : const Color(0xFFB3261E),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            'Cancel',
            style: GoogleFonts.inter(color: const Color(0xFF6B6358)),
          ),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF1E1C1A),
            foregroundColor: Colors.white,
            disabledBackgroundColor: const Color(0xFF7A7065),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          ),
          onPressed: _canConfirm ? _confirm : null,
          child: Text(
            'Confirm Split',
            style: GoogleFonts.inter(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}
