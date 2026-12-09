// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../create_new_product_view.dart';

class _SuggestedTagChip extends StatefulWidget {
  final String tag;
  final VoidCallback onTap;

  const _SuggestedTagChip({required this.tag, required this.onTap});

  @override
  State<_SuggestedTagChip> createState() => _SuggestedTagChipState();
}

class _SuggestedTagChipState extends State<_SuggestedTagChip> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: _isHovered ? const Color(0xFFFFFBEB) : Colors.white,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: _isHovered
                  ? const Color(0xFFF59E0B)
                  : const Color(0xFFE5E7EB),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.add_rounded,
                size: 13,
                color: _isHovered
                    ? const Color(0xFFB45309)
                    : const Color(0xFF9CA3AF),
              ),
              const SizedBox(width: 4),
              Text(
                widget.tag,
                style: GoogleFonts.inter(
                  fontSize: 12,
                  color: _isHovered
                      ? const Color(0xFF92400E)
                      : const Color(0xFF4B5563),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InventoryTrackingCard extends StatelessWidget {
  const _InventoryTrackingCard({
    required this.selected,
    required this.icon,
    required this.title,
    required this.description,
    required this.onTap,
  });

  final bool selected;
  final IconData icon;
  final String title;
  final String description;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const amber = Color(0xFFB45309);
    const amberLight = Color(0xFFFEF3C7);
    const amberBorder = Color(0xFFFCD34D);

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeInOut,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? amberLight : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? amberBorder : const Color(0xFFD1D5DB),
            width: selected ? 1.5 : 1.0,
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: amber.withValues(alpha: 0.10),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : [],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: selected
                        ? amber.withValues(alpha: 0.12)
                        : const Color(0xFFF3F4F6),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    icon,
                    size: 17,
                    color: selected ? amber : const Color(0xFF6B7280),
                  ),
                ),
                const Spacer(),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected ? amber : Colors.transparent,
                    border: Border.all(
                      color: selected ? amber : const Color(0xFFD1D5DB),
                      width: 1.5,
                    ),
                  ),
                  child: selected
                      ? const Icon(Icons.check, size: 11, color: Colors.white)
                      : null,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              title,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: selected
                    ? const Color(0xFF78350F)
                    : const Color(0xFF111827),
              ),
            ),
            const SizedBox(height: 3),
            Text(
              description,
              style: GoogleFonts.inter(
                fontSize: 11.5,
                color: selected
                    ? const Color(0xFF92400E)
                    : const Color(0xFF6B7280),
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VariantInventoryMatrix extends StatefulWidget {
  const _VariantInventoryMatrix({
    required this.colors,
    required this.sizes,
    required this.stagedVariants,
    required this.getColorDot,
    required this.findVariant,
    required this.onVariantChanged,
  });

  final List<String> colors;
  final List<String> sizes;
  final List<StagedVariantItem> stagedVariants;
  final Color Function(String colorName) getColorDot;
  final StagedVariantItem? Function(String color, String size) findVariant;
  final VoidCallback onVariantChanged;

  @override
  State<_VariantInventoryMatrix> createState() =>
      _VariantInventoryMatrixState();
}

class _VariantInventoryMatrixState extends State<_VariantInventoryMatrix> {
  final ScrollController _scrollController = ScrollController();
  bool _canScrollLeft = false;
  bool _canScrollRight = false;
  bool _hasOverflow = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    final maxScroll = pos.maxScrollExtent;
    final px = pos.pixels;
    final canLeft = px > 2.0;
    final canRight = px < maxScroll - 2.0;
    if (canLeft != _canScrollLeft || canRight != _canScrollRight) {
      setState(() {
        _canScrollLeft = canLeft;
        _canScrollRight = canRight;
      });
    }
  }

  void _scrollLeft(double colWidth) {
    if (!_scrollController.hasClients) return;
    final target = (_scrollController.offset - colWidth * 2).clamp(
      0.0,
      _scrollController.position.maxScrollExtent,
    );
    _scrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
    );
  }

  void _scrollRight(double colWidth) {
    if (!_scrollController.hasClients) return;
    final target = (_scrollController.offset + colWidth * 2).clamp(
      0.0,
      _scrollController.position.maxScrollExtent,
    );
    _scrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
    );
  }

  Widget _buildCell(StagedVariantItem? v, {required double width}) {
    if (v == null) {
      return Container(
        width: width,
        height: 38,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: const Text('—', style: TextStyle(color: Color(0xFFCBD5E1))),
      );
    }

    if (!v.isEnabled) {
      return InkWell(
        key: ValueKey('enable_matrix_${v.color}_${v.size}'),
        onTap: () {
          setState(() {
            v.isEnabled = true;
          });
          widget.onVariantChanged();
        },
        borderRadius: BorderRadius.circular(6),
        child: Container(
          width: width,
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '—',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF94A3B8),
                ),
              ),
              const SizedBox(width: 3),
              Tooltip(
                message: 'Click to enable variant',
                child: Icon(
                  Icons.add_circle_outline,
                  size: 13,
                  color: const Color(0xFFB45309).withValues(alpha: 0.8),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      width: width,
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFFCBD5E1)),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              key: ValueKey('matrix_stock_${v.color}_${v.size}'),
              controller: v.stockController,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF1E293B),
              ),
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  vertical: 4,
                  horizontal: 1,
                ),
                border: InputBorder.none,
                hintText: '0',
                hintStyle: TextStyle(color: Color(0xFF9CA3AF)),
              ),
              onChanged: (val) {
                final qty = int.tryParse(val.trim()) ?? 0;
                v.openingStock = qty < 0 ? 0 : qty;
                widget.onVariantChanged();
              },
            ),
          ),
          Tooltip(
            message: 'Disable (Not sold)',
            child: InkWell(
              key: ValueKey('disable_matrix_${v.color}_${v.size}'),
              onTap: () {
                setState(() {
                  v.isEnabled = false;
                });
                widget.onVariantChanged();
              },
              borderRadius: BorderRadius.circular(4),
              child: const Padding(
                padding: EdgeInsets.all(2),
                child: Icon(
                  Icons.remove_circle_outline,
                  size: 14,
                  color: Color(0xFF94A3B8),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.colors.isEmpty || widget.sizes.isEmpty) {
      return const SizedBox.shrink();
    }

    const double colorColWidth = 96.0;
    const double headerHeight = 38.0;
    const double rowHeight = 48.0;
    const double minColWidth = 72.0;
    const double maxColWidth = 100.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.maxWidth;
        // Remaining width after sticky color column and vertical separator (1px)
        final availableSizeArea = (availableWidth - colorColWidth - 1.0).clamp(
          0.0,
          double.infinity,
        );
        final nSizes = widget.sizes.length;

        final double equalWidth = nSizes > 0
            ? availableSizeArea / nSizes
            : minColWidth;
        final bool overflow = equalWidth < minColWidth;
        final double colWidth = overflow
            ? minColWidth
            : equalWidth.clamp(minColWidth, maxColWidth);
        final double totalSizesWidth = nSizes * colWidth;

        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_scrollController.hasClients) return;
          final pos = _scrollController.position;
          final maxScroll = pos.maxScrollExtent;
          final px = pos.pixels;
          final canLeft = px > 2.0;
          final canRight = maxScroll > 2.0 && px < maxScroll - 2.0;
          final hasOf = maxScroll > 2.0 || overflow;
          if (canLeft != _canScrollLeft ||
              canRight != _canScrollRight ||
              hasOf != _hasOverflow) {
            setState(() {
              _canScrollLeft = canLeft;
              _canScrollRight = canRight;
              _hasOverflow = hasOf;
            });
          }
        });

        final showCue = _hasOverflow || overflow;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Top overflow navigation cue (Shown only when overflow exists)
            if (showCue) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    const Icon(
                      Icons.swap_horiz_rounded,
                      size: 15,
                      color: Color(0xFFB45309),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${widget.sizes.length} sizes selected • Scroll to view all →',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFFB45309),
                      ),
                    ),
                    const Spacer(),
                    // Left Chevron button
                    InkWell(
                      key: const ValueKey('matrix_scroll_left_btn'),
                      onTap: _canScrollLeft
                          ? () => _scrollLeft(colWidth)
                          : null,
                      borderRadius: BorderRadius.circular(4),
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: _canScrollLeft
                                ? const Color(0xFFCBD5E1)
                                : const Color(0xFFE2E8F0),
                          ),
                          borderRadius: BorderRadius.circular(4),
                          color: _canScrollLeft
                              ? Colors.white
                              : const Color(0xFFF8FAFC),
                        ),
                        child: Icon(
                          Icons.chevron_left_rounded,
                          size: 16,
                          color: _canScrollLeft
                              ? const Color(0xFF1E293B)
                              : const Color(0xFFCBD5E1),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    // Right Chevron button
                    InkWell(
                      key: const ValueKey('matrix_scroll_right_btn'),
                      onTap: _canScrollRight
                          ? () => _scrollRight(colWidth)
                          : null,
                      borderRadius: BorderRadius.circular(4),
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: _canScrollRight
                                ? const Color(0xFFCBD5E1)
                                : const Color(0xFFE2E8F0),
                          ),
                          borderRadius: BorderRadius.circular(4),
                          color: _canScrollRight
                              ? Colors.white
                              : const Color(0xFFF8FAFC),
                        ),
                        child: Icon(
                          Icons.chevron_right_rounded,
                          size: 16,
                          color: _canScrollRight
                              ? const Color(0xFF1E293B)
                              : const Color(0xFFCBD5E1),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // Main Matrix Table Container
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 1. Sticky First Column (Color / Size)
                    Container(
                      width: colorColWidth,
                      decoration: const BoxDecoration(
                        border: Border(
                          right: BorderSide(color: Color(0xFFE2E8F0)),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Header cell
                          Container(
                            height: headerHeight,
                            color: const Color(0xFFF8FAFC),
                            alignment: Alignment.centerLeft,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Text(
                              'Color \\ Size',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF64748B),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const Divider(
                            height: 1,
                            thickness: 1,
                            color: Color(0xFFE2E8F0),
                          ),
                          // Data rows
                          for (int i = 0; i < widget.colors.length; i++) ...[
                            Container(
                              height: rowHeight,
                              color: Colors.white,
                              alignment: Alignment.centerLeft,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: widget.getColorDot(
                                        widget.colors[i],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      widget.colors[i],
                                      style: GoogleFonts.inter(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: const Color(0xFF1E293B),
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (i < widget.colors.length - 1)
                              const Divider(
                                height: 1,
                                thickness: 1,
                                color: Color(0xFFE2E8F0),
                              ),
                          ],
                          if (showCue) const SizedBox(height: 4),
                        ],
                      ),
                    ),

                    // 2. Horizontally scrollable Size Columns
                    Expanded(
                      child: Stack(
                        children: [
                          Theme(
                            data: Theme.of(context).copyWith(
                              scrollbarTheme: ScrollbarThemeData(
                                thumbColor: WidgetStateProperty.resolveWith((
                                  states,
                                ) {
                                  if (states.contains(WidgetState.hovered) ||
                                      states.contains(WidgetState.dragged)) {
                                    return const Color(0xFFB45309);
                                  }
                                  return const Color(0xFFCBD5E1);
                                }),
                                trackColor: WidgetStateProperty.all(
                                  const Color(0xFFF1F5F9),
                                ),
                                trackBorderColor: WidgetStateProperty.all(
                                  Colors.transparent,
                                ),
                                thickness: WidgetStateProperty.all(4.5),
                                radius: const Radius.circular(3),
                              ),
                            ),
                            child: Scrollbar(
                              controller: _scrollController,
                              thumbVisibility: showCue,
                              trackVisibility: showCue,
                              child: SingleChildScrollView(
                                controller: _scrollController,
                                scrollDirection: Axis.horizontal,
                                physics: const ClampingScrollPhysics(),
                                child: SizedBox(
                                  width: totalSizesWidth,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      // Header row: sizes
                                      Container(
                                        height: headerHeight,
                                        color: const Color(0xFFF8FAFC),
                                        child: Row(
                                          children: [
                                            for (final size in widget.sizes)
                                              SizedBox(
                                                width: colWidth,
                                                child: Center(
                                                  child: Text(
                                                    size,
                                                    style: GoogleFonts.inter(
                                                      fontSize: 11.5,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: const Color(
                                                        0xFF64748B,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      const Divider(
                                        height: 1,
                                        thickness: 1,
                                        color: Color(0xFFE2E8F0),
                                      ),
                                      // Rows
                                      for (
                                        int i = 0;
                                        i < widget.colors.length;
                                        i++
                                      ) ...[
                                        Container(
                                          height: rowHeight,
                                          color: Colors.white,
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 5,
                                          ),
                                          child: Row(
                                            children: [
                                              for (final size in widget.sizes)
                                                SizedBox(
                                                  width: colWidth,
                                                  child: Center(
                                                    child: _buildCell(
                                                      widget.findVariant(
                                                        widget.colors[i],
                                                        size,
                                                      ),
                                                      width: (colWidth - 6)
                                                          .clamp(64.0, 94.0),
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                        if (i < widget.colors.length - 1)
                                          const Divider(
                                            height: 1,
                                            thickness: 1,
                                            color: Color(0xFFE2E8F0),
                                          ),
                                      ],
                                      if (showCue) const SizedBox(height: 4),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),

                          // Left edge fade (when scrolled right)
                          if (_canScrollLeft && showCue)
                            Positioned(
                              top: 0,
                              bottom: 0,
                              left: 0,
                              width: 24,
                              child: IgnorePointer(
                                child: Container(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.centerLeft,
                                      end: Alignment.centerRight,
                                      colors: [
                                        Colors.white.withValues(alpha: 0.92),
                                        Colors.white.withValues(alpha: 0.0),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),

                          // Right edge fade (when hidden columns exist to right)
                          if (_canScrollRight && showCue)
                            Positioned(
                              top: 0,
                              bottom: 0,
                              right: 0,
                              width: 28,
                              child: IgnorePointer(
                                child: Container(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.centerRight,
                                      end: Alignment.centerLeft,
                                      colors: [
                                        Colors.white.withValues(alpha: 0.95),
                                        Colors.white.withValues(alpha: 0.0),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),

                          // Small right-chevron indicator on edge
                          if (_canScrollRight && showCue)
                            Positioned(
                              right: 2,
                              top: (headerHeight - 20) / 2,
                              child: Material(
                                color: Colors.white,
                                shape: const CircleBorder(),
                                elevation: 2,
                                shadowColor: Colors.black26,
                                child: InkWell(
                                  customBorder: const CircleBorder(),
                                  onTap: () => _scrollRight(colWidth),
                                  child: const Padding(
                                    padding: EdgeInsets.all(2),
                                    child: Icon(
                                      Icons.chevron_right_rounded,
                                      size: 14,
                                      color: Color(0xFFB45309),
                                    ),
                                  ),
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
          ],
        );
      },
    );
  }
}
