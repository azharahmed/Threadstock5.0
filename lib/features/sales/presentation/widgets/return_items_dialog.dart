import 'dart:math';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../app/widgets/threadstock_dropdown.dart';
import '../../../../core/auth/auth_service.dart';
import '../../../../core/auth/authorization_service.dart';
import '../../../../core/events/reporting_refresh_coordinator.dart';
import '../../../../core/widgets/safe_image.dart';
import '../../../inventory/domain/inventory_change_notifier.dart';
import '../../data/pending_sale_operation_store.dart';
import '../../data/sales_repository.dart';
import '../../domain/models/sale_return.dart';
import '../../domain/services/return_authorization_policy.dart';
import 'package:threadstock/core/logging/app_logger.dart';

class ReturnItemsDialog extends StatefulWidget {
  const ReturnItemsDialog({
    super.key,
    required this.businessId,
    required this.saleId,
    this.repository,
  });

  final String businessId;
  final String saleId;
  final SalesRepository? repository;

  static Future<Map<String, dynamic>?> show(
    BuildContext context, {
    required String businessId,
    required String saleId,
    SalesRepository? repository,
  }) async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ReturnItemsDialog(
        businessId: businessId,
        saleId: saleId,
        repository: repository,
      ),
    );
    if (context.mounted && result != null) {
      final money = formatReturnMoney(
        (result['refund_total_minor'] as num).toInt(),
        result['currency_code'] as String? ?? 'INR',
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Return completed\nReturn ${result['return_number']} · Refund $money recorded',
          ),
        ),
      );
    }
    return result;
  }

  @override
  State<ReturnItemsDialog> createState() => _ReturnItemsDialogState();
}

String formatReturnMoney(int minor, String currency) => NumberFormat.currency(
  locale: currency == 'INR' ? 'en_IN' : 'en_US',
  symbol: currency == 'INR' ? '₹' : '$currency ',
  decimalDigits: minor % 100 == 0 ? 0 : 2,
).format(minor / 100);

class _ReturnItemsDialogState extends State<ReturnItemsDialog> {
  SalesRepository get _repository =>
      widget.repository ?? SalesRepository.instance;
  SaleReturnQuote? _contextQuote;
  SaleReturnQuote? _quote;
  final Map<String, int> _selected = {};
  final Map<String, String> _conditions = {};
  Map<String, String> _images = {};
  final _note = TextEditingController();
  String _reason = '';
  String? _error;
  String? _requestKey;
  int _revision = 0;
  bool _loading = true;
  bool _quoting = false;
  bool _submitting = false;

  static const _reasons = [
    'Wrong size',
    'Wrong item',
    'Defective / damaged',
    'Customer changed mind',
    'Fit issue',
    'Other',
  ];
  static const _restock = [
    ThreadStockDropdownItem(
      value: 'available',
      title: 'Return to Stock',
      subtitle: 'Sellable stock at the original sale location',
    ),
    ThreadStockDropdownItem(
      value: 'damaged',
      title: 'Damaged',
      subtitle: 'Quarantine as damaged, not available to sell',
    ),
    ThreadStockDropdownItem(
      value: 'none',
      title: 'Do Not Restock',
      subtitle: 'Record the refund without changing stock',
    ),
  ];

  @override
  void initState() {
    super.initState();
    final unresolved = PendingSaleOperationStore.instance.getUnresolvedReturn(
      businessId: widget.businessId,
      saleId: widget.saleId,
    );
    if (unresolved != null) {
      _requestKey = unresolved.operationId;
    }
    _load();
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  String _message(Object error) {
    if (error is PostgrestException) {
      if (error.code == '42501') {
        if (error.message.contains('sales.refund')) {
          return "Your role doesn't have permission to process returns.";
        }
        return 'Server permission denied: ${error.message}';
      }
      if (error.code == '40001' || error.code == 'P0001') return error.message;
      if (error.code == 'PGRST202' ||
          error.code == '42883' ||
          error.code == '42703')
        return 'The server return repair is not available yet. Contact your administrator.';
    }
    if (error is StateError) return error.message.toString();
    return 'Unable to reach the return service. Check your connection and retry.';
  }

  Future<void> _load() async {
    final revision = ++_revision;
    final policyStatus =
        ReturnAuthorizationPolicy.instance.evaluatePermission();

    if (policyStatus == ReturnPermissionStatus.unauthorized) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = "Your role doesn't have permission to process returns.";
        });
      }
      return;
    }

    if (policyStatus == ReturnPermissionStatus.error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Unable to verify return permission. Retry.';
        });
      }
      return;
    }

    setState(() {
      _loading = true;
      _quote = null;
      _error = null;
    });
    try {
      final result = await _repository.quoteSaleReturn(
        businessId: widget.businessId,
        saleId: widget.saleId,
        items: [],
      );
      if (!mounted || revision != _revision) return;
      setState(() {
        _contextQuote = result;
        _selected.clear();
        _conditions.clear();
        _requestKey = null;
        _loading = false;
      });
      try {
        final images = await _repository.getReturnProductImages(
          businessId: widget.businessId,
          productIds: result.items
              .map((line) => line.item.productId)
              .nonNulls
              .toSet()
              .toList(),
        );
        if (mounted && revision == _revision) setState(() => _images = images);
      } catch (error, stackTrace) {
        AppLogger.swallowed('ReturnItemsDialog', 'Handled exception in _load', error, stackTrace);
      }
    } catch (error) {
      if (mounted && revision == _revision)
        setState(() {
          _loading = false;
          _error = _message(error);
        });
    }
  }

  List<Map<String, dynamic>> get _payload => _contextQuote!.items
      .where((line) => _selected.containsKey(line.item.id))
      .map(
        (line) => {
          'sale_item_id': line.item.id,
          'variant_id': line.item.variantId,
          'quantity': _selected[line.item.id],
          'restock_condition': _conditions[line.item.id] ?? 'available',
        },
      )
      .toList();

  Future<void> _refreshQuote() async {
    final revision = ++_revision;
    setState(() {
      _quote = null;
      _error = null;
      _requestKey = null;
      _quoting = _selected.isNotEmpty;
    });
    if (_selected.isEmpty) return;
    try {
      final result = await _repository.quoteSaleReturn(
        businessId: widget.businessId,
        saleId: widget.saleId,
        items: _payload,
      );
      if (mounted && revision == _revision)
        setState(() {
          _contextQuote = result;
          _quote = result;
          _quoting = false;
        });
    } catch (error) {
      if (mounted && revision == _revision)
        setState(() {
          _error = _message(error);
          _quoting = false;
        });
    }
  }

  bool get _canSubmit =>
      !_submitting &&
      !_quoting &&
      _quote != null &&
      _selected.isNotEmpty &&
      _reason.isNotEmpty &&
      ReturnAuthorizationPolicy.instance.evaluatePermission() ==
          ReturnPermissionStatus.authorized &&
      _contextQuote!.items
          .where((line) => _selected.containsKey(line.item.id))
          .every(
            (line) =>
                _selected[line.item.id]! > 0 &&
                _selected[line.item.id]! <= line.returnableQuantity &&
                _restock.any(
                  (r) => r.value == (_conditions[line.item.id] ?? 'available'),
                ),
          );

  Future<void> _submit() async {
    if (!_canSubmit) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    _requestKey ??=
        '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 32)}-${Random.secure().nextInt(1 << 32)}';

    try {
      await PendingSaleOperationStore.instance.recordReturnInFlight(
        operationId: _requestKey!,
        businessId: widget.businessId,
        userId: AuthService.instance.currentUser?.id,
        saleId: widget.saleId,
        items: _payload,
        reason: _reason,
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _error =
              'Failed to persist return operation to durable storage: $e. Unsafe to proceed without transaction identity.';
        });
      }
      return;
    }

    try {
      final result = await _repository.processSaleReturn(
        businessId: widget.businessId,
        saleId: widget.saleId,
        reason: _reason == 'Other' && _note.text.trim().isNotEmpty
            ? 'Other: ${_note.text.trim()}'
            : _reason,
        items: _payload,
        quoteToken: _quote!.token,
        idempotencyKey: _requestKey!,
      );
      if (result['success'] != true || result['return_id'] == null) {
        throw StateError('The server did not confirm the return.');
      }

      await PendingSaleOperationStore.instance.markReturnResolved(
        _requestKey!,
        serverReturnId: result['return_id']?.toString(),
        serverReturnNumber: result['return_number']?.toString(),
      );

      // Broadcast inventory & reporting changes
      InventoryChangeNotifier.instance.notifyInventoryChanged();
      if (widget.businessId.isNotEmpty) {
        ReportingRefreshCoordinator.instance.notifySalesDataChanged(
          businessId: widget.businessId,
        );
      }

      if (mounted) Navigator.of(context).pop(result);
    } catch (error) {
      final msg = _message(error);
      final isDefinitive = error is PostgrestException &&
          (error.code == 'P0001' || error.code == '42501' || error.code == '23503');
      if (isDefinitive) {
        await PendingSaleOperationStore.instance.markReturnRejected(
          _requestKey!,
          msg,
        );
      } else {
        await PendingSaleOperationStore.instance.markReturnUncertain(
          _requestKey!,
          msg,
        );
      }
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = msg;
      });
      if (error is PostgrestException &&
          (error.code == '40001' || error.code == 'P0001')) {
        final message = _message(error);
        await _load();
        if (mounted) setState(() => _error = message);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _contextQuote;
    final returnable =
        data?.items
            .where(
              (line) =>
                  line.returnableQuantity > 0 && line.item.variantId != null,
            )
            .toList() ??
        [];
    return PopScope(
      canPop: !_submitting,
      child: Dialog(
        backgroundColor: const Color(0xFFFAF7F2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760, maxHeight: 850),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Return Items',
                        style: GoogleFonts.inter(
                          fontSize: 26,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: _submitting
                          ? null
                          : () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                      tooltip: 'Close return',
                    ),
                  ],
                ),
                if (data != null)
                  Text(
                    'Sale ${data.saleNumber}',
                    style: GoogleFonts.inter(fontSize: 14),
                  ),
                const SizedBox(height: 12),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                if (!_loading && data != null)
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (returnable.length > 1)
                            CheckboxListTile(
                              title: const Text('Select All'),
                              value: returnable.every(
                                (line) => _selected.containsKey(line.item.id),
                              ),
                              onChanged: _submitting
                                  ? null
                                  : (value) {
                                      setState(() {
                                        _selected.clear();
                                        if (value == true) {
                                          for (final line in returnable) {
                                            _selected[line.item.id] = 1;
                                          }
                                        }
                                      });
                                      _refreshQuote();
                                    },
                            ),
                          for (final line in data.items)
                            _buildLine(line, data.currencyCode),
                          if (returnable.isEmpty)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 12),
                              child: Text(
                                'Fully returned — no returnable items remain.',
                              ),
                            ),
                          const SizedBox(height: 16),
                          const Text('Reason *'),
                          const SizedBox(height: 6),
                          IgnorePointer(
                            ignoring: _submitting,
                            child: ThreadStockDropdown<String>(
                              key: const Key('return-reason'),
                              value: _reason,
                              items: [
                                const ThreadStockDropdownItem(
                                  value: '',
                                  title: 'Select a reason',
                                ),
                                ..._reasons.map(
                                  (reason) => ThreadStockDropdownItem(
                                    value: reason,
                                    title: reason,
                                  ),
                                ),
                              ],
                              onChanged: (value) => setState(() {
                                _reason = value;
                                _requestKey = null;
                              }),
                            ),
                          ),
                          if (_reason == 'Other')
                            TextField(
                              controller: _note,
                              enabled: !_submitting,
                              maxLength: 400,
                              decoration: const InputDecoration(
                                labelText: 'Short note (optional)',
                              ),
                              onChanged: (_) => _requestKey = null,
                            ),
                          const SizedBox(height: 16),
                          const Text(
                            'Refund Method',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            'Original payment method${data.paymentMethods.isEmpty ? '' : ' · ${data.paymentMethods.join(' / ').toUpperCase()}'}',
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Record Refund: ThreadStock records refund accounting only. No payment-provider refund is issued automatically.',
                            style: TextStyle(
                              color: Color(0xFF7A7268),
                              fontSize: 12,
                            ),
                          ),
                          const Divider(height: 28),
                          Text(
                            'RETURN SUMMARY · ${_selected.length} line${_selected.length == 1 ? '' : 's'} selected',
                          ),
                          if (_quoting)
                            const Padding(
                              padding: EdgeInsets.all(12),
                              child: Text('Calculating server refund…'),
                            ),
                          if (_quote != null) ...[
                            _summary('Merchandise', _quote!.subtotalMinor),
                            _summary(
                              'Tax (original snapshot)',
                              _quote!.taxMinor,
                            ),
                            _summary('Refund Total', _quote!.totalMinor),
                          ],
                        ],
                      ),
                    ),
                  ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: Color(0xFF9A3412)),
                    ),
                  ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  alignment: WrapAlignment.end,
                  children: [
                    if (_error != null)
                      TextButton(
                        onPressed: _submitting
                            ? null
                            : () async {
                                if (_error ==
                                    'Unable to verify return permission. Retry.') {
                                  await AuthorizationService.instance
                                      .refreshAuthorization(
                                    forceRefresh: true,
                                    businessId: widget.businessId,
                                  );
                                }
                                await _load();
                              },
                        child: Text(
                          _error ==
                                  'Unable to verify return permission. Retry.'
                              ? 'Retry verification'
                              : 'Reload returnable items',
                        ),
                      ),
                    OutlinedButton(
                      onPressed: _submitting
                          ? null
                          : () => Navigator.of(context).pop(),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      key: const Key('confirm-return'),
                      onPressed: _canSubmit ? _submit : null,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF382718),
                      ),
                      child: Text(
                        _submitting
                            ? 'Recording return…'
                            : _quote == null
                            ? 'Confirm Return'
                            : 'Confirm Return — ${formatReturnMoney(_quote!.totalMinor, _quote!.currencyCode)}',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _summary(String label, int amount) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label),
        Text(formatReturnMoney(amount, _quote!.currencyCode)),
      ],
    ),
  );

  Widget _buildLine(ReturnableSaleItem line, String currency) {
    final item = line.item;
    final selected = _selected.containsKey(item.id);
    return Container(
      key: ValueKey('return-line-${item.id}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: const Color(0xFFE5DACD)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Checkbox(
                key: ValueKey('select-${item.id}'),
                value: selected,
                onChanged:
                    _submitting ||
                        line.returnableQuantity <= 0 ||
                        item.variantId == null
                    ? null
                    : (value) {
                        setState(() {
                          if (value == true) {
                            _selected[item.id] = 1;
                          } else {
                            _selected.remove(item.id);
                          }
                        });
                        _refreshQuote();
                      },
              ),
              SafeImage(
                source: _images[item.productId],
                width: 56,
                height: 64,
                borderRadius: BorderRadius.circular(6),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.productNameSnapshot,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      item.variantTitleSnapshot?.isNotEmpty == true
                          ? item.variantTitleSnapshot!
                          : item.skuSnapshot,
                    ),
                    Text(
                      'SKU: ${item.skuSnapshot}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF7A7268),
                      ),
                    ),
                    Text(
                      'Purchased: ${item.quantity} · Already returned: ${line.returnedQuantity} · Returnable: ${line.returnableQuantity}',
                    ),
                    Text(
                      '${formatReturnMoney(item.lineTotalMinor, currency)} original line total',
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (selected) ...[
            Row(
              children: [
                const Text('Return quantity'),
                IconButton(
                  key: ValueKey('minus-${item.id}'),
                  tooltip: 'Decrease return quantity',
                  onPressed: _submitting || _selected[item.id]! <= 1
                      ? null
                      : () {
                          setState(
                            () => _selected[item.id] = _selected[item.id]! - 1,
                          );
                          _refreshQuote();
                        },
                  icon: const Icon(Icons.remove),
                ),
                Text('${_selected[item.id]}'),
                IconButton(
                  key: ValueKey('plus-${item.id}'),
                  tooltip: 'Increase return quantity',
                  onPressed:
                      _submitting ||
                          _selected[item.id]! >= line.returnableQuantity
                      ? null
                      : () {
                          setState(
                            () => _selected[item.id] = _selected[item.id]! + 1,
                          );
                          _refreshQuote();
                        },
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
            IgnorePointer(
              ignoring: _submitting,
              child: ThreadStockDropdown<String>(
                key: ValueKey('restock-${item.id}'),
                value: _conditions[item.id] ?? 'available',
                items: _restock,
                triggerLabel: (entry) => entry.title,
                menuWidth: 340,
                onChanged: (value) {
                  setState(() => _conditions[item.id] = value);
                  _refreshQuote();
                },
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _restock
                  .firstWhere(
                    (entry) =>
                        entry.value == (_conditions[item.id] ?? 'available'),
                  )
                  .subtitle!,
              style: const TextStyle(fontSize: 12, color: Color(0xFF7A7268)),
            ),
          ],
        ],
      ),
    );
  }
}
