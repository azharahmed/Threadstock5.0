// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/auth/authorization_service.dart';
import '../../domain/dashboard_layout_service.dart';
import '../../domain/dashboard_widget_config.dart';

/// Bottom sheet modal catalog for adding operational widgets to the dashboard.
///
/// Features:
/// - Top instant search ("Search widgets...")
/// - Horizontally scrollable category tabs including "All" + all 10 domain categories
/// - Permission-aware filtering (e.g. hides Team widgets without team.view)
/// - Multi-item list per category showing icon, title, description, and size badge
/// - Real-time "+ Add" vs "Added" button status
/// - Explicit notices for requirements like historical COGS snapshots
class DashboardAddWidgetDrawer extends StatefulWidget {
  const DashboardAddWidgetDrawer({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => const DashboardAddWidgetDrawer(),
    );
  }

  @override
  State<DashboardAddWidgetDrawer> createState() =>
      _DashboardAddWidgetDrawerState();
}

class _DashboardAddWidgetDrawerState extends State<DashboardAddWidgetDrawer> {
  String? _selectedCategoryKey; // null means 'All'
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  IconData _getWidgetIcon(
    DashboardWidgetCategory category,
    DashboardWidgetType type,
  ) {
    switch (category) {
      case DashboardWidgetCategory.search:
        return Icons.search_rounded;
      case DashboardWidgetCategory.sales:
        return Icons.trending_up_rounded;
      case DashboardWidgetCategory.inventory:
        return Icons.inventory_2_outlined;
      case DashboardWidgetCategory.locations:
        return Icons.store_outlined;
      case DashboardWidgetCategory.team:
        return Icons.people_outline_rounded;
      case DashboardWidgetCategory.customers:
        return Icons.person_outline_rounded;
      case DashboardWidgetCategory.purchasing:
        return Icons.local_shipping_outlined;
      case DashboardWidgetCategory.operations:
        return Icons.swap_horiz_rounded;
      case DashboardWidgetCategory.performance:
        return Icons.analytics_outlined;
      case DashboardWidgetCategory.ai:
        return Icons.auto_awesome_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final layoutService = DashboardLayoutService.instance;
    final auth = AuthorizationService.instance;

    // Filter available widgets by permissions, selected category, and search text
    final availableEntries = DashboardWidgetRegistry.entries.entries.where((e) {
      final meta = e.value;

      // 1. Permission check
      if (meta.requiredPermission != null &&
          !auth.can(meta.requiredPermission!)) {
        return false;
      }

      // 2. Category filter
      if (_selectedCategoryKey != null &&
          meta.category.name != _selectedCategoryKey) {
        return false;
      }

      // 3. Search query filter
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final matchTitle = meta.title.toLowerCase().contains(q);
        final matchSubtitle = meta.subtitle.toLowerCase().contains(q);
        final matchCategory = meta.category.label.toLowerCase().contains(q);
        if (!matchTitle && !matchSubtitle && !matchCategory) {
          return false;
        }
      }

      return true;
    }).toList();

    // Check active widgets in current layout / draft
    final activeTypes = layoutService.currentLayout
        .where((c) => c.visible)
        .map((c) => c.type)
        .toSet();

    return Container(
      height: MediaQuery.of(context).size.height * 0.75,
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        boxShadow: [
          BoxShadow(
            color: Colors.black12,
            blurRadius: 24,
            offset: Offset(0, -4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Drawer Header
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 20, 20, 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Widget Catalog',
                      style: GoogleFonts.inter(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF1E1C1A),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Browse and add live operational modules to your dashboard',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        color: const Color(0xFF6B7280),
                      ),
                    ),
                  ],
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 20),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFE5DACD)),

          // Search Field
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
            child: TextField(
              controller: _searchController,
              onChanged: (val) => setState(() => _searchQuery = val.trim()),
              style: GoogleFonts.inter(fontSize: 13.5),
              decoration: InputDecoration(
                hintText:
                    'Search widgets... (e.g. sales, stock, team, profit, warehouse)',
                hintStyle: GoogleFonts.inter(
                  fontSize: 13,
                  color: const Color(0xFF9CA3AF),
                ),
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  size: 18,
                  color: Color(0xFF8D6433),
                ),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded, size: 16),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        },
                      )
                    : null,
                filled: true,
                fillColor: const Color(0xFFFAF7F2),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: Color(0xFFE5DACD)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(
                    color: Color(0xFFBA8A55),
                    width: 1.5,
                  ),
                ),
              ),
            ),
          ),

          // Horizontal Category Tabs
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Row(
              children: [
                // "All" chip
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: const Text('All'),
                    selected: _selectedCategoryKey == null,
                    onSelected: (selected) {
                      if (selected) setState(() => _selectedCategoryKey = null);
                    },
                    selectedColor: const Color(0xFF1E1C1A),
                    backgroundColor: const Color(0xFFF3F4F6),
                    labelStyle: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: _selectedCategoryKey == null
                          ? FontWeight.w600
                          : FontWeight.w500,
                      color: _selectedCategoryKey == null
                          ? Colors.white
                          : const Color(0xFF4B5563),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                    showCheckmark: false,
                  ),
                ),
                // Category chips
                ...DashboardWidgetCategory.values.map((cat) {
                  final isSelected = _selectedCategoryKey == cat.name;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(cat.label),
                      selected: isSelected,
                      onSelected: (selected) {
                        if (selected)
                          setState(() => _selectedCategoryKey = cat.name);
                      },
                      selectedColor: const Color(0xFF1E1C1A),
                      backgroundColor: const Color(0xFFF3F4F6),
                      labelStyle: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: isSelected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: isSelected
                            ? Colors.white
                            : const Color(0xFF4B5563),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                      ),
                      showCheckmark: false,
                    ),
                  );
                }),
              ],
            ),
          ),

          const SizedBox(height: 4),

          // Widget Cards List
          Expanded(
            child: availableEntries.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.search_off_rounded,
                            size: 36,
                            color: Color(0xFFD1D5DB),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            _searchQuery.isNotEmpty
                                ? 'No widgets found matching "$_searchQuery".'
                                : 'No widgets available in this category.',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.inter(
                              fontSize: 13.5,
                              color: const Color(0xFF6B7280),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    itemCount: availableEntries.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, idx) {
                      final entry = availableEntries[idx];
                      final type = entry.key;
                      final meta = entry.value;
                      final isAlreadyAdded = activeTypes.contains(type);
                      final icon = _getWidgetIcon(meta.category, type);
                      final isCogsRequired =
                          type == DashboardWidgetType.locationProfitability ||
                          type == DashboardWidgetType.grossProfit ||
                          type == DashboardWidgetType.grossMargin ||
                          type == DashboardWidgetType.profitByLocation;

                      return Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isAlreadyAdded
                                ? const Color(0xFFE5DACD)
                                : const Color(0xFFE2E8F0),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: const Color(0xFFFAF7F2),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Icon(
                                icon,
                                size: 18,
                                color: const Color(0xFFBA8A55),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    spacing: 8,
                                    runSpacing: 4,
                                    children: [
                                      Text(
                                        meta.title,
                                        style: GoogleFonts.inter(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: const Color(0xFF1E1C1A),
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF3F4F6),
                                          borderRadius: BorderRadius.circular(
                                            4,
                                          ),
                                        ),
                                        child: Text(
                                          '${meta.size.label} • ${meta.defaultColumns} cols',
                                          style: GoogleFonts.inter(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w500,
                                            color: const Color(0xFF6B7280),
                                          ),
                                        ),
                                      ),
                                      if (isCogsRequired)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFFEF3C7),
                                            borderRadius: BorderRadius.circular(
                                              4,
                                            ),
                                          ),
                                          child: Text(
                                            'Requires COGS',
                                            style: GoogleFonts.inter(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w600,
                                              color: const Color(0xFFB45309),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    meta.subtitle,
                                    style: GoogleFonts.inter(
                                      fontSize: 12,
                                      color: const Color(0xFF6B7280),
                                      height: 1.3,
                                    ),
                                  ),
                                  if (isCogsRequired) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      'Requires historical item cost tracking. Live calculations disabled until valuation data is recorded.',
                                      style: GoogleFonts.inter(
                                        fontSize: 11,
                                        color: const Color(0xFFB45309),
                                        fontStyle: FontStyle.italic,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            if (isAlreadyAdded)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF3F4F6),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  'Added',
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: const Color(0xFF9CA3AF),
                                  ),
                                ),
                              )
                            else
                              ElevatedButton(
                                onPressed: () async {
                                  await layoutService.addWidget(type);
                                  if (mounted) setState(() {});
                                },
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF1E1C1A),
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 8,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                ),
                                child: Text(
                                  '+ Add',
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
