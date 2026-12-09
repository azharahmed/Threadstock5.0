import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:threadstock/core/business/current_business_service.dart';

/// Prominent Global Search widget for the ThreadStock Overview dashboard.
///
/// Fully interactive normal-mode search input with:
/// - Real interactive TextField supporting typing, click, backspace, arrow keys, Enter, Escape.
/// - Keyboard shortcuts for Ctrl+K / Cmd+K.
/// - Clear button when query is present.
/// - Category quick filters (Products, Customers, Sales, Suppliers, Transfers).
/// - Localized state: typing does not trigger dashboard re-placement or rebuild.
class GlobalSearchWidget extends StatefulWidget {
  final ValueChanged<String>? onSearch;
  final ValueChanged<String>? onFilterSelected;

  const GlobalSearchWidget({super.key, this.onSearch, this.onFilterSelected});

  @override
  State<GlobalSearchWidget> createState() => _GlobalSearchWidgetState();
}

class _GlobalSearchWidgetState extends State<GlobalSearchWidget> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
    _focusNode = FocusNode();
    CurrentBusinessService.instance.addListener(_handleContextChanged);
  }

  void _handleContextChanged() {
    if (mounted && _controller.text.isNotEmpty) {
      _controller.clear();
    }
  }

  @override
  void dispose() {
    CurrentBusinessService.instance.removeListener(_handleContextChanged);
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _handleFocusSearch() {
    if (!_focusNode.hasFocus) {
      _focusNode.requestFocus();
    }
  }

  void _handleClearSearch() {
    _controller.clear();
    _handleFocusSearch();
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true):
            _handleFocusSearch,
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true):
            _handleFocusSearch,
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_controller.text.isNotEmpty) {
            _controller.clear();
          } else {
            _focusNode.unfocus();
          }
        },
      },
      child: Container(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFBF8F4),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFE5DACD)),
                  ),
                  child: const Icon(
                    Icons.search_rounded,
                    size: 18,
                    color: Color(0xFFBA8A55),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Search ThreadStock',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF1E1C1A),
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        'Find catalog products, variants and SKUs',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: const Color(0xFF6B7280),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Search Field Container (pure interactive input, never wrapped by tap navigation)
            Container(
              height: 42,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: const Color(0xFFF9FAFB),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE5E7EB)),
              ),
              child: Row(
                children: [
                  MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: _handleFocusSearch,
                      child: const Icon(
                        Icons.search_rounded,
                        size: 18,
                        color: Color(0xFF9CA3AF),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      focusNode: _focusNode,
                      mouseCursor: SystemMouseCursors.text,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (val) {
                        widget.onSearch?.call(val.trim());
                      },
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        color: const Color(0xFF111827),
                      ),
                      decoration: InputDecoration(
                        isDense: true,
                        contentPadding: EdgeInsets.zero,
                        hintText:
                            'Search catalog by product name, SKU, or barcode (Ctrl+K)...',
                        hintStyle: GoogleFonts.inter(
                          fontSize: 13,
                          color: const Color(0xFF9CA3AF),
                        ),
                        border: InputBorder.none,
                      ),
                    ),
                  ),
                  ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _controller,
                    builder: (context, value, _) {
                      if (value.text.isNotEmpty) {
                        return MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: GestureDetector(
                            onTap: _handleClearSearch,
                            child: const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 4),
                              child: Icon(
                                Icons.close_rounded,
                                size: 16,
                                color: Color(0xFF9CA3AF),
                              ),
                            ),
                          ),
                        );
                      }
                      return MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          onTap: _handleFocusSearch,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: const Color(0xFFE5E7EB),
                              ),
                            ),
                            child: Text(
                              'Ctrl+K',
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF6B7280),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Truthful Search Instruction
            Row(
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  size: 13,
                  color: Color(0xFF9CA3AF),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Press Enter to search catalog products, variants and SKUs in Inventory',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      color: const Color(0xFF6B7280),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
