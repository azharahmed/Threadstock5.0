// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../transfer_order_detail_view.dart';

extension _TransferDetailCardsAndItems on _TransferOrderDetailViewState {
  bool _hasLocationAccess(String? targetLocationId) {
    // Fail closed: Missing or null target location denies mutation eligibility until established
    if (targetLocationId == null || targetLocationId.trim().isEmpty) {
      return false;
    }
    final bizId = CurrentBusinessService.instance.currentBusinessId;
    if (bizId == null || bizId.trim().isEmpty) {
      return false;
    }

    // Delegate to established authoritative authorization service:
    // Follows Migration 057/070 (check_caller_location_access & require_location_access).
    // Uses tenant-scoped role/assignment evidence (Owner, all-location role, or selected-location role).
    // Never infers access from currentLocationId, inventory display filters, or "All Locations" selection.
    return AuthorizationService.instance.hasLocationAccess(
      targetLocationId,
      businessId: bizId,
    );
  }

  Future<void> _loadTransferDetails() async {
    final tid = widget.transferId.trim();
    if (tid.isEmpty || !TransfersRepository.canonicalUuidRegex.hasMatch(tid)) {
      return;
    }
    final bizId = CurrentBusinessService.instance.currentBusinessId ?? '';
    if (bizId.isEmpty) {
      if (mounted) {
        _updateState(() {
          _items = [];
          _rawLines = [];
          _sourceLocationId = null;
          _destinationLocationId = null;
          _isLoadingDetails = false;
          _detailsRecordMissing = true;
          _detailsErrorMessage = null;
        });
      }
      return;
    }

    final uid = AuthService.instance.currentUser?.id ?? '';
    final locGen = CurrentBusinessService.instance.locationGeneration;
    final startCtxGen = _contextGeneration;
    final reqSeq = ++_loadDetailsRequestId;

    _updateState(() {
      _isLoadingDetails = true;
      _detailsErrorMessage = null;
      _detailsRecordMissing = false;
    });

    try {
      final details = await _transfersRepo.getTransferDetails(
        transferId: tid,
        businessId: bizId,
      );

      // Verify tenant, actor, location/context generation and request identity before publishing results
      if (!mounted ||
          widget.transferId.trim() != tid ||
          CurrentBusinessService.instance.currentBusinessId != bizId ||
          AuthService.instance.currentUser?.id != uid ||
          CurrentBusinessService.instance.locationGeneration != locGen ||
          _contextGeneration != startCtxGen ||
          reqSeq != _loadDetailsRequestId) {
        return;
      }

      if (details != null) {
        final retBiz = details['business_id']?.toString();
        if (retBiz != null && retBiz.isNotEmpty && retBiz != bizId) {
          // Cross-tenant record rejected
          if (mounted) {
            _updateState(() {
              _items = [];
              _rawLines = [];
              _sourceLocationId = null;
              _destinationLocationId = null;
              _isLoadingDetails = false;
              _detailsRecordMissing = true;
              _detailsErrorMessage = null;
            });
          }
          return;
        }
        final rawLines = details['lines'] as List? ?? [];
        _updateState(() {
          _isLoadingDetails = false;
          _detailsRecordMissing = false;
          _detailsErrorMessage = null;
          _sourceLocationId = details['source_location_id']?.toString() ?? widget.sourceLocationId;
          _destinationLocationId = details['destination_location_id']?.toString() ?? widget.destinationLocationId;
          _currentStatus = details['status']?.toString() ?? widget.status;
          _hasDiscrepancy = details['has_discrepancy'] == true;
          _discrepancyResolved = details['discrepancy_resolved'] == true;
          _discrepancyResolvedAt = details['discrepancy_resolved_at']?.toString();
          _discrepancyResolvedBy = details['discrepancy_resolved_by']?.toString();
          _discrepancyResolutionNotes = details['discrepancy_resolution_notes']?.toString();
          _rawLines = rawLines.map((l) => Map<String, dynamic>.from(l as Map)).toList();
          if (_rawLines.isNotEmpty) {
            _items = _rawLines.map((line) {
              final sent = (line['quantity'] as num?)?.toInt() ?? 0;
              final rec = (line['received_quantity'] as num?)?.toInt() ?? 0;
              final recov = (line['recovered_quantity'] as num?)?.toInt() ?? 0;
              return TransferOrderItemData(
                lineId: line['id']?.toString() ?? '',
                name: line['product_name']?.toString() ?? 'Item',
                sku: line['sku']?.toString() ?? '',
                variant: line['variant_id']?.toString() ?? '',
                requestedQty: sent,
                sentQty: sent,
                receivedQty: rec,
                recoveredQty: recov,
                status: (rec + recov) >= sent ? 'Received' : (rec > 0 ? 'Partially Received' : 'In Transit'),
                imageAsset: 'assets/images/sample_product.png',
              );
            }).toList();
          } else {
            _items = [];
          }
        });
      } else {
        // Missing or inaccessible record: invalidate old action data
        _updateState(() {
          _isLoadingDetails = false;
          _detailsRecordMissing = true;
          _detailsErrorMessage = null;
          _items = [];
          _rawLines = [];
          _sourceLocationId = null;
          _destinationLocationId = null;
        });
      }
    } catch (e) {
      AppLogger.warn('TransferOrderDetailView', '_loadTransferDetails error: $e');
      if (mounted &&
          CurrentBusinessService.instance.currentBusinessId == bizId &&
          AuthService.instance.currentUser?.id == uid &&
          CurrentBusinessService.instance.locationGeneration == locGen &&
          _contextGeneration == startCtxGen &&
          reqSeq == _loadDetailsRequestId) {
        _updateState(() {
          _isLoadingDetails = false;
          _detailsErrorMessage = e.toString().replaceAll('Exception: ', '');
          _items = [];
          _rawLines = [];
          _sourceLocationId = null;
          _destinationLocationId = null;
        });
      }
    }
  }

  void _handleBusinessServiceChange() {
    if (mounted) {
      _updateState(() {
        _contextGeneration++;
        _items = [];
        _rawLines = [];
        _sourceLocationId = null;
        _destinationLocationId = null;
        _isActionInProgress = false;
        _isLoadingDetails = false;
        _detailsRecordMissing = true;
        _detailsErrorMessage = null;
        _checkUnresolvedOperation();
      });
      _loadTransferDetails();
    }
  }

  void _toggleSelectAll(bool? val) {
    _updateState(() {
      _selectAll = val ?? false;
      for (final item in _items) {
        item.isSelected = _selectAll;
      }
    });
  }

  // 1. Header: Transfer Order, TR-1042 In Transit, and Track Shipment button
  Widget _buildHeader() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Transfer Order',
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFF64748B),
                ),
              ),
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      widget.transferId,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                      style: GoogleFonts.inter(
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF181513),
                        letterSpacing: -0.5,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFDBEAFE)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: const BoxDecoration(
                            color: Color(0xFF2563EB),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          widget.status,
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF2563EB),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Movement of inventory between warehouse locations.',
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF64748B),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 16),
        InkWell(
          onTap: widget.onTrackShipment ?? _showTrackShipmentModal,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8.5),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFCBD5E1)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.local_shipping_outlined,
                  size: 16,
                  color: Color(0xFF181513),
                ),
                const SizedBox(width: 7),
                Text(
                  'Track Shipment',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF181513),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // 2. Source -> Destination Card
  Widget _buildSourceDestinationCard() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.015),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          // Source
          Expanded(
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.warehouse_outlined,
                    size: 20,
                    color: Color(0xFFB45309),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'SOURCE',
                        style: GoogleFonts.inter(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.6,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.sourceName,
                        style: GoogleFonts.inter(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF181513),
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        widget.sourceDetails,
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w400,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Center Arrow
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Icon(
              Icons.arrow_forward_rounded,
              size: 22,
              color: const Color(0xFF64748B).withOpacity(0.8),
            ),
          ),

          // Destination
          Expanded(
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.storefront_outlined,
                    size: 20,
                    color: Color(0xFFB45309),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'DESTINATION',
                        style: GoogleFonts.inter(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.6,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.destName,
                        style: GoogleFonts.inter(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF181513),
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        widget.destDetails,
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w400,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // 3. 3 Status Timeline / Milestone Cards (APPROVED, DISPATCHED, EXPECTED ARRIVAL)
  Widget _buildMilestonesRow() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 640;

        if (isNarrow) {
          return Column(
            children: [
              _buildMilestoneCard(
                icon: Icons.check_rounded,
                iconColor: const Color(0xFF16A34A),
                iconBg: const Color(0xFFDCFCE7),
                label: 'APPROVED',
                title: widget.approvalTime,
                subtitle: widget.approvedBy,
              ),
              const SizedBox(height: 10),
              _buildMilestoneCard(
                icon: Icons.check_rounded,
                iconColor: const Color(0xFF16A34A),
                iconBg: const Color(0xFFDCFCE7),
                label: 'DISPATCHED',
                title: widget.dispatchTime,
                subtitle: widget.dispatchedVia,
              ),
              const SizedBox(height: 10),
              _buildMilestoneCard(
                icon: Icons.local_shipping_outlined,
                iconColor: const Color(0xFF2563EB),
                iconBg: const Color(0xFFEFF6FF),
                label: 'EXPECTED ARRIVAL',
                title: widget.eta,
                subtitle: widget.etaStatus,
              ),
            ],
          );
        }

        return Row(
          children: [
            Expanded(
              child: _buildMilestoneCard(
                icon: Icons.check_rounded,
                iconColor: const Color(0xFF16A34A),
                iconBg: const Color(0xFFDCFCE7),
                label: 'APPROVED',
                title: widget.approvalTime,
                subtitle: widget.approvedBy,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _buildMilestoneCard(
                icon: Icons.check_rounded,
                iconColor: const Color(0xFF16A34A),
                iconBg: const Color(0xFFDCFCE7),
                label: 'DISPATCHED',
                title: widget.dispatchTime,
                subtitle: widget.dispatchedVia,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _buildMilestoneCard(
                icon: Icons.local_shipping_outlined,
                iconColor: const Color(0xFF2563EB),
                iconBg: const Color(0xFFEFF6FF),
                label: 'EXPECTED ARRIVAL',
                title: widget.eta,
                subtitle: widget.etaStatus,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildMilestoneCard({
    required IconData icon,
    required Color iconColor,
    required Color iconBg,
    required String label,
    required String title,
    required String subtitle,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.015),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: iconBg, shape: BoxShape.circle),
            child: Icon(icon, size: 18, color: iconColor),
          ),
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
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.5,
                    color: const Color(0xFF64748B),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF181513),
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                    color: const Color(0xFF64748B),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // 4. Tabs & Manifest Bar
  Widget _buildTabsAndAddItemsBar() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            _buildUnderlineTab('Items (${_items.length})', 0),
            const SizedBox(width: 24),
            _buildUnderlineTab('Shipment', 1),
            const SizedBox(width: 24),
            _buildUnderlineTab('Activity Log', 2),
          ],
        ),
      ],
    );
  }

  Widget _buildUnderlineTab(String label, int index) {
    final isActive = _activeTabIndex == index;

    return InkWell(
      onTap: () => _updateState(() => _activeTabIndex = index),
      child: Container(
        padding: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: isActive ? const Color(0xFFD97706) : Colors.transparent,
              width: 2.5,
            ),
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 14,
            fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
            color: isActive ? const Color(0xFF181513) : const Color(0xFF64748B),
          ),
        ),
      ),
    );
  }

  // 5. Items Table
  Widget _buildItemsTable() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.015),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          // Table Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 28,
                  height: 28,
                  child: Checkbox(
                    value: _selectAll,
                    onChanged: _toggleSelectAll,
                    activeColor: const Color(0xFF181513),
                    side: const BorderSide(
                      color: Color(0xFFCBD5E1),
                      width: 1.5,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 4,
                  child: Text(
                    'Product',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Text(
                    'Variant / SKU',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Requested',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Sent',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Received',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Recovered',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Short',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Status',
                    textAlign: TextAlign.right,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Rows
          if (_items.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 40),
              alignment: Alignment.center,
              child: Column(
                children: [
                  const Icon(
                    Icons.swap_horiz_rounded,
                    size: 36,
                    color: Color(0xFFCBD5E1),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _isLoadingDetails
                        ? 'Loading transfer order details...'
                        : (_detailsErrorMessage != null
                            ? 'Failed to load authoritative transfer details'
                            : (_detailsRecordMissing
                                ? 'Transfer record not found or inaccessible in current business context.'
                                : 'No items on this transfer order')),
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: _detailsErrorMessage != null
                          ? const Color(0xFFDC2626)
                          : const Color(0xFF475569),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _isLoadingDetails
                        ? 'Fetching latest verified line items from database...'
                        : (_detailsErrorMessage != null
                            ? '$_detailsErrorMessage. Actions disabled to prevent unauthorized operations.'
                            : (_detailsRecordMissing
                                ? 'The requested transfer was not found or belongs to a different business context.'
                                : 'Items scheduled for relocation between locations will appear here.')),
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      color: const Color(0xFF94A3B8),
                    ),
                  ),
                ],
              ),
            )
          else
            ...List.generate(_items.length, (index) {
              final item = _items[index];
              final isLast = index == _items.length - 1;

              return ThreadStockHoverRow(
                isSelected: item.isSelected,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                border: isLast
                    ? null
                    : const Border(
                        bottom: BorderSide(color: Color(0xFFF1F5F9)),
                      ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 28,
                      height: 28,
                      child: Checkbox(
                        value: item.isSelected,
                        onChanged: (val) {
                          _updateState(() {
                            item.isSelected = val ?? false;
                            _selectAll = _items.every((i) => i.isSelected);
                          });
                        },
                        activeColor: const Color(0xFF181513),
                        side: const BorderSide(
                          color: Color(0xFFCBD5E1),
                          width: 1.5,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),

                    // Product thumbnail + Name + SKU
                    Expanded(
                      flex: 5,
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              width: 42,
                              height: 42,
                              color: const Color(0xFFF1F5F9),
                              child: Image.asset(
                                item.imageAsset,
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stackTrace) =>
                                    const Icon(
                                      Icons.image_not_supported_outlined,
                                      size: 20,
                                      color: Color(0xFF94A3B8),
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
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF181513),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  item.sku,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w400,
                                    color: const Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Variant / SKU
                    Expanded(
                      flex: 3,
                      child: Text(
                        item.variant,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF1E293B),
                        ),
                      ),
                    ),

                    // Requested
                    Expanded(
                      flex: 2,
                      child: Text(
                        '${item.requestedQty}',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF181513),
                        ),
                      ),
                    ),

                    // Sent
                    Expanded(
                      flex: 2,
                      child: Text(
                        '${item.sentQty}',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF181513),
                        ),
                      ),
                    ),

                    // Received
                    Expanded(
                      flex: 2,
                      child: Text(
                        item.receivedQty != null ? '${item.receivedQty}' : '—',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                    ),

                    // Recovered
                    Expanded(
                      flex: 2,
                      child: Text(
                        '${item.recoveredQty}',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: item.recoveredQty > 0
                              ? const Color(0xFF16A34A)
                              : const Color(0xFF64748B),
                        ),
                      ),
                    ),

                    // Remaining Shortage
                    Expanded(
                      flex: 2,
                      child: Text(
                        '${item.shortage}',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: item.shortage > 0
                              ? const Color(0xFFDC2626)
                              : const Color(0xFF16A34A),
                        ),
                      ),
                    ),

                    // Status
                    Expanded(
                      flex: 2,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEFF6FF),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            item.status,
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF2563EB),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  // 6. Right Column: Transfer Details Card
  Widget _buildTransferDetailsCard() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.015),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Transfer Details',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF181513),
                ),
              ),
              InkWell(
                onTap: () {
                  Clipboard.setData(ClipboardData(text: widget.transferId));
                  ScaffoldMessenger.of(context).hideCurrentSnackBar();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        'Transfer ID ${widget.transferId} copied to clipboard.',
                      ),
                    ),
                  );
                },
                borderRadius: BorderRadius.circular(4),
                child: const Padding(
                  padding: EdgeInsets.all(4),
                  child: Icon(
                    Icons.more_vert_rounded,
                    size: 18,
                    color: Color(0xFF64748B),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _buildDetailRow('Transfer ID', widget.transferId, isBold: true),
          const SizedBox(height: 10),
          _buildStatusRow('Status', widget.status),
          const SizedBox(height: 10),
          _buildDetailRow('Total Units', widget.totalUnits, isBold: true),
          const SizedBox(height: 10),
          _buildDetailRow('Variants', widget.variantCount),
          const SizedBox(height: 10),
          _buildDetailRow('Total Value', widget.totalValue, isBold: true),
          const SizedBox(height: 10),
          _buildDetailRow('Created By', widget.createdBy),
          const SizedBox(height: 10),
          _buildDetailRow('Created On', widget.createdOn),
          const SizedBox(height: 10),
          _buildDetailRow('Reference', widget.reference),
        ],
      ),
    );
  }

  Widget _buildDetailRow(String label, String value, {bool isBold = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w400,
              color: const Color(0xFF64748B),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          flex: 2,
          child: Text(
            value,
            textAlign: TextAlign.right,
            overflow: TextOverflow.ellipsis,
            maxLines: 1,
            style: GoogleFonts.inter(
              fontSize: 13.5,
              fontWeight: isBold ? FontWeight.w700 : FontWeight.w500,
              color: const Color(0xFF181513),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStatusRow(String label, String status) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 13,
            fontWeight: FontWeight.w400,
            color: const Color(0xFF64748B),
          ),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: const BoxDecoration(
                color: Color(0xFF2563EB),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              status,
              style: GoogleFonts.inter(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF2563EB),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // 7. Right Column: Shipment Information Card
  Widget _buildShipmentInformationCard() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.015),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Shipment Information',
            style: GoogleFonts.inter(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF181513),
            ),
          ),
          const SizedBox(height: 14),
          _buildDetailRow('Carrier', widget.carrier),
          const SizedBox(height: 10),
          _buildDetailRow('Tracking ID', widget.trackingId),
          const SizedBox(height: 10),
          _buildDetailRow('Dispatched On', widget.dispatchTime),
          const SizedBox(height: 14),
          Align(
            alignment: Alignment.centerRight,
            child: InkWell(
              onTap: widget.onTrackShipment ?? _showTrackShipmentModal,
              borderRadius: BorderRadius.circular(6),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Track Shipment',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF181513),
                      ),
                    ),
                    const SizedBox(width: 5),
                    const Icon(
                      Icons.open_in_new_rounded,
                      size: 13,
                      color: Color(0xFF64748B),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // 8. Right Column: Action Buttons (Dispatch Transfer, Receive Transfer, Print Transfer Docket, Cancel Transfer)
  Widget _buildActionButtons() {
    final normStatus = _currentStatus.trim().toLowerCase();
    final isDraft = normStatus == 'draft';
    final isInTransit = normStatus == 'in_transit' || normStatus == 'in transit';
    final canManage =
        AuthorizationService.instance.can('transfers.manage') &&
        _unresolvedOp == null &&
        !_hasForeignLock;

    return Column(
      children: [
        if (isDraft) ...[
          // Primary: Dispatch Transfer
          SizedBox(
            width: double.infinity,
            height: 42,
            child: ElevatedButton(
              key: const ValueKey('detail_dispatch_transfer_btn'),
              onPressed: canManage ? (widget.onDispatchTransfer ?? _showShipConfirmationDialog) : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF181513),
                foregroundColor: Colors.white,
                disabledBackgroundColor: const Color(0xFFE2E8F0),
                disabledForegroundColor: const Color(0xFF94A3B8),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.send_rounded,
                    size: 16,
                    color: canManage ? Colors.white : const Color(0xFF94A3B8),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Dispatch Transfer',
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: canManage ? Colors.white : const Color(0xFF94A3B8),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
        ] else if (isInTransit) ...[
          // Primary: Receive Transfer
          SizedBox(
            width: double.infinity,
            height: 42,
            child: ElevatedButton(
              onPressed: canManage
                  ? (widget.onReceiveTransfer ?? _showReceiveConfirmationDialog)
                  : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF181513),
                foregroundColor: Colors.white,
                disabledBackgroundColor: const Color(0xFFE2E8F0),
                disabledForegroundColor: const Color(0xFF94A3B8),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.check_circle_outline_rounded,
                    size: 16,
                    color: canManage ? Colors.white : const Color(0xFF94A3B8),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Receive Transfer',
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: canManage ? Colors.white : const Color(0xFF94A3B8),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],

        if (_hasDiscrepancy && !_discrepancyResolved && isInTransit) ...[
          SizedBox(
            width: double.infinity,
            height: 42,
            child: ElevatedButton(
              key: const Key('sidebar-resolve-discrepancy-button'),
              onPressed: _canResolveDiscrepancy && !_isActionInProgress
                  ? _showResolveDiscrepancyDialog
                  : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD97706),
                foregroundColor: Colors.white,
                disabledBackgroundColor: const Color(0xFFE2E8F0),
                disabledForegroundColor: const Color(0xFF94A3B8),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.warning_amber_rounded, size: 16),
                  const SizedBox(width: 8),
                  Text(
                    'Resolve Discrepancy',
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
        ] else if (_discrepancyResolved && _items.any((i) => i.shortage > 0)) ...[
          SizedBox(
            width: double.infinity,
            height: 42,
            child: ElevatedButton(
              key: const Key('sidebar-recover-stock-button'),
              onPressed: _canRecoverStock && !_isActionInProgress
                  ? _showRecoverStockDialog
                  : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF181513),
                foregroundColor: Colors.white,
                disabledBackgroundColor: const Color(0xFFE2E8F0),
                disabledForegroundColor: const Color(0xFF94A3B8),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.add_task_rounded, size: 16),
                  const SizedBox(width: 8),
                  Text(
                    'Recover Stock',
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],

        // Secondary: Print Transfer Docket
        SizedBox(
          width: double.infinity,
          height: 42,
          child: OutlinedButton(
            onPressed:
                widget.onPrintDocket ??
                () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Generating printable transfer docket...'),
                      duration: Duration(seconds: 1),
                    ),
                  );
                },
            style: OutlinedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: const Color(0xFF181513),
              side: const BorderSide(color: Color(0xFFE2E8F0)),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.article_outlined,
                  size: 16,
                  color: Color(0xFF181513),
                ),
                const SizedBox(width: 8),
                Text(
                  'Print Transfer Docket',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF181513),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (isDraft) ...[
          const SizedBox(height: 10),

          // Safe: Cancel Draft Transfer
          SizedBox(
            width: double.infinity,
            height: 42,
            child: OutlinedButton(
              onPressed: canManage ? _showCancelConfirmationDialog : null,
              style: OutlinedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: const Color(0xFFDC2626),
                disabledForegroundColor: const Color(0xFF94A3B8),
                side: BorderSide(
                  color: canManage
                      ? const Color(0xFFFECACA)
                      : const Color(0xFFE2E8F0),
                ),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.close_rounded,
                    size: 16,
                    color: canManage
                        ? const Color(0xFFDC2626)
                        : const Color(0xFF94A3B8),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Cancel Draft',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: canManage
                          ? const Color(0xFFDC2626)
                          : const Color(0xFF94A3B8),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ] else if (isInTransit) ...[
          const SizedBox(height: 10),

          // Blocked: In-transit requires physical return workflow
          SizedBox(
            width: double.infinity,
            height: 42,
            child: OutlinedButton(
              onPressed: _showCancelConfirmationDialog,
              style: OutlinedButton.styleFrom(
                backgroundColor: const Color(0xFFF9FAFB),
                foregroundColor: const Color(0xFF9CA3AF),
                side: const BorderSide(color: Color(0xFFE5E7EB)),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.block_rounded,
                    size: 16,
                    color: Color(0xFF9CA3AF),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'In-Transit (Cancellation Locked)',
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF9CA3AF),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        if (!canManage) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFFAF7F2),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFFE8DFD3)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.lock_outline_rounded,
                  size: 14,
                  color: Color(0xFF9E7036),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Transfer management permissions required to modify transfer orders.',
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      color: const Color(0xFF7E766B),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  // 9. Right Column: Note Card
  Widget _buildNoteCard() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFDF8),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(
              Icons.info_outline_rounded,
              size: 18,
              color: Color(0xFFB45309),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Note',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF181513),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'You can receive items once they arrive at the destination location.',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                    color: const Color(0xFF64748B),
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
