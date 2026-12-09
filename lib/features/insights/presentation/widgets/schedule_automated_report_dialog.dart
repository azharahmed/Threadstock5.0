// ignore_for_file: deprecated_member_use
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/business/current_business_service.dart';
import '../../../inventory/data/location_repository.dart';
import '../../../inventory/domain/models/stock_location.dart';

class ScheduleAutomatedReportDialog extends StatefulWidget {
  final VoidCallback? onScheduled;
  final List<StockLocation>? availableLocations;
  final LocationRepository? locationRepository;
  final bool isModalRoute;

  const ScheduleAutomatedReportDialog({
    super.key,
    this.onScheduled,
    this.availableLocations,
    this.locationRepository,
    this.isModalRoute = false,
  });

  static Future<void> show(
    BuildContext context, {
    VoidCallback? onScheduled,
    List<StockLocation>? availableLocations,
    LocationRepository? locationRepository,
  }) {
    return showDialog(
      context: context,
      barrierColor: Colors.black.withOpacity(0.38),
      builder: (_) => ScheduleAutomatedReportDialog(
        onScheduled: onScheduled,
        availableLocations: availableLocations,
        locationRepository: locationRepository,
        isModalRoute: true,
      ),
    );
  }

  @override
  State<ScheduleAutomatedReportDialog> createState() =>
      _ScheduleAutomatedReportDialogState();
}

class _ScheduleAutomatedReportDialogState
    extends State<ScheduleAutomatedReportDialog> {
  String _selectedTemplate = 'Weekly Sales Summary';
  String _selectedFrequency = 'Weekly';
  String _dayAndTime = 'Monday at 8:00 AM';
  bool _includeAiCommentary = true;
  final List<String> _recipients = [];
  String? _selectedLocationId;
  List<StockLocation> _locations = [];
  String? _lastObservedBusinessId;
  ModalRoute<dynamic>? _dialogRoute;
  final Set<Route<dynamic>> _ownedChildRoutes = {};
  bool _isInvalidated = false;

  @override
  void initState() {
    super.initState();
    _lastObservedBusinessId = CurrentBusinessService.instance.currentBusinessId;
    CurrentBusinessService.instance.addListener(_onBusinessContextChanged);
    _initLocations();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.isModalRoute) {
      _dialogRoute ??= ModalRoute.of(context);
    } else {
      _dialogRoute = null;
    }
  }

  @override
  void dispose() {
    CurrentBusinessService.instance.removeListener(_onBusinessContextChanged);
    super.dispose();
  }

  void _onBusinessContextChanged() {
    final currentBiz = CurrentBusinessService.instance.currentBusinessId;
    if (currentBiz != _lastObservedBusinessId) {
      _lastObservedBusinessId = currentBiz;
      _invalidateAndDismiss();
    }
  }

  void _registerChildRoute(BuildContext ctx) {
    final route = ModalRoute.of(ctx);
    if (route != null && route != _dialogRoute) {
      _ownedChildRoutes.add(route);
    }
  }

  void _invalidateAndDismiss() {
    _isInvalidated = true;
    _locations = [];
    _selectedLocationId = null;
    _recipients.clear();

    if (!mounted) return;

    final navigator = Navigator.maybeOf(context);

    // 1. Remove all active child routes (subdialogs, popups) explicitly owned by this dialog flow
    for (final childRoute in _ownedChildRoutes.toList()) {
      if (childRoute.isActive && navigator != null) {
        navigator.removeRoute(childRoute);
      }
    }
    _ownedChildRoutes.clear();

    // 2. If opened via show(), remove this dialog route itself without touching unrelated routes above it
    final route = _dialogRoute;
    if (widget.isModalRoute && route != null && route.isActive && navigator != null) {
      navigator.removeRoute(route);
    } else if (mounted && !widget.isModalRoute) {
      // 3. In embedded mode, refresh for new business context without restoring previous tenant injected locations
      setState(() {
        _isInvalidated = false;
        _initLocations();
      });
    }
  }

  @override
  void didUpdateWidget(ScheduleAutomatedReportDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_isInvalidated) return;
    if (widget.availableLocations != oldWidget.availableLocations ||
        widget.locationRepository != oldWidget.locationRepository) {
      setState(() {
        _initLocations();
      });
    }
  }

  void _initLocations() {
    final previousSelection = _selectedLocationId;
    _locations = [];
    _selectedLocationId = null;

    final currentBizId = CurrentBusinessService.instance.currentBusinessId;
    if (currentBizId == null || currentBizId.isEmpty) {
      _locations = [];
      return;
    }

    if (widget.availableLocations != null) {
      _locations = widget.availableLocations!
          .where((l) => l.businessId == currentBizId)
          .toList();
    } else {
      final repo = widget.locationRepository ?? LocationRepository();
      try {
        final cached = repo.getCachedLocations(
          businessId: currentBizId,
          onlyActive: true,
        );
        _locations = cached;
      } catch (_) {
        _locations = [];
      }
    }

    if (_locations.isNotEmpty) {
      if (previousSelection != null &&
          _locations.any((l) => l.id == previousSelection)) {
        _selectedLocationId = previousSelection;
      } else {
        _selectedLocationId = _locations.first.id;
      }
    } else {
      _selectedLocationId = null;
    }
  }

  void _addRecipientDialog() {
    final controller = TextEditingController();
    final route = DialogRoute<void>(
      context: context,
      barrierColor: Colors.black.withOpacity(0.38),
      builder: (ctx) {
        _registerChildRoute(ctx);
        return AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: Color(0xFFEADBCA)),
        ),
        title: Text(
          'Add Recipient Email',
          style: GoogleFonts.inter(
            fontSize: 20,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF181513),
          ),
        ),
        content: TextField(
          controller: controller,
          decoration: InputDecoration(
            hintText: 'e.g. director@threadstock.com',
            hintStyle: GoogleFonts.inter(
              fontSize: 13,
              color: const Color(0xFF8C8377),
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 10,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Color(0xFFDFD5C6)),
            ),
          ),
        ),
        actions: [
          TextButton(
            key: const ValueKey('add_recipient_cancel_button'),
            onPressed: () => Navigator.of(ctx).pop(),
            style: ButtonStyle(
              foregroundColor: MaterialStateProperty.resolveWith<Color>((states) {
                if (states.contains(MaterialState.focused)) {
                  return const Color(0xFF7A481B);
                }
                return const Color(0xFF6B6357);
              }),
              backgroundColor: MaterialStateProperty.resolveWith<Color>((states) {
                if (states.contains(MaterialState.focused)) {
                  return const Color(0xFF7A481B).withOpacity(0.08);
                }
                return Colors.transparent;
              }),
              side: MaterialStateProperty.resolveWith<BorderSide>((states) {
                if (states.contains(MaterialState.focused)) {
                  return const BorderSide(color: Color(0xFF7A481B), width: 2.0);
                }
                return BorderSide.none;
              }),
              shape: MaterialStateProperty.all<RoundedRectangleBorder>(
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
            ),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF7A481B),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () {
              if (_isInvalidated || !mounted) return;
              final text = controller.text.trim();
              if (text.isNotEmpty && text.contains('@')) {
                setState(() => _recipients.add(text));
              }
              Navigator.of(ctx).pop();
            },
            child: Text(
              'Add',
              style: GoogleFonts.inter(fontWeight: FontWeight.w500),
            ),
          ),
        ],
      );
    },
  );
  _ownedChildRoutes.add(route);
    Navigator.of(context).push(route).then((_) {
      _ownedChildRoutes.remove(route);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 4, sigmaY: 4),
        child: Container(
          width: 580,
          padding: const EdgeInsets.all(26),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFEADBCA), width: 1.0),
            boxShadow: const [
              BoxShadow(
                color: Color(0x1A000000),
                blurRadius: 32,
                offset: Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Dialog Header
              _buildHeader(),
              const SizedBox(height: 16),

              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Field 1: Report Template Type
                      _buildReportTemplateField(),
                      const SizedBox(height: 14),

                      // Field 2: Frequency & Day & Time (IST)
                      _buildFrequencyAndTimeField(),
                      const SizedBox(height: 14),

                      // Field 3: Include AI Studio Commentary (Switch Banner Card)
                      _buildAiCommentaryField(),
                      const SizedBox(height: 14),

                      // Field 4: Email Recipients
                      _buildEmailRecipientsField(),
                      const SizedBox(height: 14),

                      // Field 5: Locations Included
                      _buildLocationsField(),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),

              // Footer Bar
              _buildFooter(),
            ],
          ),
        ),
      ),
    );
  }

  // ==========================================
  // HEADER
  // ==========================================
  Widget _buildHeader() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Square Icon Badge
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: const Color(0xFFFBF5EE),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFF0E5D4), width: 1.0),
          ),
          child: const Center(
            child: Icon(
              Icons.calendar_month_outlined,
              size: 22,
              color: Color(0xFF8D6433),
            ),
          ),
        ),
        const SizedBox(width: 14),

        // Title and subtitle
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Schedule Automated Report',
                style: GoogleFonts.inter(
                  fontSize: 24,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF181513),
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                'Automate execution and delivery of customized report templates.',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF6B6357),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),

        // Close Button
        InkWell(
          onTap: () => Navigator.of(context).pop(),
          borderRadius: BorderRadius.circular(20),
          child: const Padding(
            padding: EdgeInsets.all(4),
            child: Icon(
              Icons.close_rounded,
              size: 20,
              color: Color(0xFF7E766B),
            ),
          ),
        ),
      ],
    );
  }

  // ==========================================
  // FIELD 1: REPORT TEMPLATE TYPE
  // ==========================================
  Widget _buildReportTemplateField() {
    final templates = [
      'Weekly Sales Summary',
      'Monthly Inventory Health',
      'Quarterly P&L Projections',
      'Supplier Audit Report',
    ];

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildIconBadge(Icons.description_outlined),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Report Template Type',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF5E574E),
                ),
              ),
              const SizedBox(height: 6),
              PopupMenuButton<String>(
                tooltip: 'Select Report Template',
                initialValue: _selectedTemplate,
                color: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                  side: const BorderSide(color: Color(0xFFDFD5C6)),
                ),
                onSelected: (val) {
                  if (_isInvalidated || !mounted) return;
                  setState(() => _selectedTemplate = val);
                },
                itemBuilder: (ctx) => templates
                    .map(
                      (t) => PopupMenuItem(
                        value: t,
                        height: 38,
                        child: Builder(
                          builder: (itemCtx) {
                            _registerChildRoute(itemCtx);
                            return Text(t, style: GoogleFonts.inter(fontSize: 13));
                          },
                        ),
                      ),
                    )
                    .toList(),
                child: Container(
                  height: 42,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: const Color(0xFFDFD5C6),
                      width: 1.0,
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _selectedTemplate,
                        style: GoogleFonts.inter(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF181513),
                        ),
                      ),
                      const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 18,
                        color: Color(0xFF6B6357),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ==========================================
  // FIELD 2: FREQUENCY & DAY & TIME
  // ==========================================
  Widget _buildFrequencyAndTimeField() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Frequency Column (Left)
        Expanded(
          flex: 5,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildIconBadge(Icons.access_time_rounded),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Frequency',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF5E574E),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      height: 40,
                      padding: const EdgeInsets.all(2.5),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFAF8F5),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: const Color(0xFFDFD5C6),
                          width: 1.0,
                        ),
                      ),
                      child: Row(
                        children: [
                          _buildFrequencyTab('Weekly'),
                          _buildFrequencyTab('Monthly'),
                          _buildFrequencyTab('Quarterly'),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 16),

        // Day & Time Column (Right)
        Expanded(
          flex: 5,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildIconBadge(Icons.calendar_today_outlined),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Day & Time (IST)',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF5E574E),
                      ),
                    ),
                    const SizedBox(height: 6),
                    PopupMenuButton<String>(
                      tooltip: 'Select schedule time',
                      initialValue: _dayAndTime,
                      color: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                        side: const BorderSide(color: Color(0xFFDFD5C6)),
                      ),
                      onSelected: (val) {
                        if (_isInvalidated || !mounted) return;
                        setState(() => _dayAndTime = val);
                      },
                      itemBuilder: (ctx) =>
                          [
                                'Monday at 8:00 AM',
                                'Monday at 9:30 AM',
                                'Friday at 6:00 PM',
                                'Sunday at 11:00 PM',
                              ]
                              .map(
                                (t) => PopupMenuItem(
                                  value: t,
                                  height: 38,
                                  child: Builder(
                                    builder: (itemCtx) {
                                      _registerChildRoute(itemCtx);
                                      return Text(
                                        t,
                                        style: GoogleFonts.inter(fontSize: 13),
                                      );
                                    },
                                  ),
                                ),
                              )
                              .toList(),
                      child: Container(
                        height: 40,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFAF8F5),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: const Color(0xFFDFD5C6),
                            width: 1.0,
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                _dayAndTime,
                                overflow: TextOverflow.ellipsis,
                                maxLines: 1,
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: const Color(0xFF181513),
                                ),
                              ),
                            ),
                            const Icon(
                              Icons.calendar_month_outlined,
                              size: 16,
                              color: Color(0xFF6B6357),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildFrequencyTab(String label) {
    final isSelected = _selectedFrequency == label;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _selectedFrequency = label),
        borderRadius: BorderRadius.circular(6),
        child: Container(
          decoration: BoxDecoration(
            color: isSelected ? const Color(0xFFF5EBE0) : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
              color: isSelected
                  ? const Color(0xFF543210)
                  : const Color(0xFF6B6357),
            ),
          ),
        ),
      ),
    );
  }

  // ==========================================
  // FIELD 3: INCLUDE AI STUDIO COMMENTARY
  // ==========================================
  Widget _buildAiCommentaryField() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFDF9),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFF2E7D5), width: 1.0),
      ),
      child: Row(
        children: [
          // Sparkle Icon Badge
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: const Color(0xFFFAF4EC),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFF0E5D4)),
            ),
            child: const Center(
              child: Icon(
                Icons.auto_awesome_rounded,
                size: 18,
                color: Color(0xFF8D6433),
              ),
            ),
          ),
          const SizedBox(width: 12),

          // Title & Subtitle
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Include AI Studio Commentary',
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF181513),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Automatically generate insights on stockout risks and transfers.',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                    color: const Color(0xFF6B6357),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),

          // Custom Luxury Espresso Toggle Switch
          _buildPillToggle(
            value: _includeAiCommentary,
            onChanged: (val) {
              if (_isInvalidated || !mounted) return;
              setState(() => _includeAiCommentary = val);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildPillToggle({
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => onChanged(!value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeInOut,
          width: 44,
          height: 24,
          padding: const EdgeInsets.all(2.5),
          decoration: BoxDecoration(
            color: value ? const Color(0xFF7A481B) : const Color(0xFFE2D9CC),
            borderRadius: BorderRadius.circular(12),
          ),
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeInOut,
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 19,
              height: 19,
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Color(0x2A000000),
                    blurRadius: 4,
                    offset: Offset(0, 1.5),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ==========================================
  // FIELD 4: EMAIL RECIPIENTS
  // ==========================================
  Widget _buildEmailRecipientsField() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildIconBadge(Icons.mail_outline_rounded),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Email Recipients',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF5E574E),
                ),
              ),
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFFAF8F5),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: const Color(0xFFDFD5C6),
                    width: 1.0,
                  ),
                ),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (_recipients.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        child: Text(
                          'No recipients added (start typing to add)',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontStyle: FontStyle.italic,
                            color: const Color(0xFF8C8377),
                          ),
                        ),
                      ),
                    ..._recipients.map((email) {
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFDFD5C6)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              email,
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF181513),
                              ),
                            ),
                            const SizedBox(width: 6),
                            InkWell(
                              onTap: () {
                                setState(() => _recipients.remove(email));
                              },
                              child: const Icon(
                                Icons.close_rounded,
                                size: 13,
                                color: Color(0xFF7E766B),
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                    InkWell(
                      onTap: _addRecipientDialog,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        child: Text(
                          '+ Add Email',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFFA86718),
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
      ],
    );
  }

  // ==========================================
  // FIELD 5: LOCATIONS INCLUDED
  // ==========================================
  Widget _buildLocationsField() {
    final hasLocations = _locations.isNotEmpty;
    final selectedLoc = _locations.where((l) => l.id == _selectedLocationId).firstOrNull;
    final displayText = hasLocations
        ? (selectedLoc != null ? selectedLoc.name : _locations.first.name)
        : 'Locations unavailable / not configured';

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildIconBadge(Icons.location_on_outlined),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Locations Included',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF5E574E),
                ),
              ),
              const SizedBox(height: 6),
              if (hasLocations)
                PopupMenuButton<String>(
                  tooltip: 'Select Locations',
                  initialValue: _selectedLocationId,
                  color: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                    side: const BorderSide(color: Color(0xFFDFD5C6)),
                  ),
                  onSelected: (val) {
                    if (_isInvalidated || !mounted) return;
                    setState(() => _selectedLocationId = val);
                  },
                  itemBuilder: (ctx) => _locations
                      .map(
                        (l) => PopupMenuItem(
                          value: l.id,
                          height: 38,
                          child: Builder(
                            builder: (itemCtx) {
                              _registerChildRoute(itemCtx);
                              return Text(l.name, style: GoogleFonts.inter(fontSize: 13));
                            },
                          ),
                        ),
                      )
                      .toList(),
                  child: Container(
                    height: 42,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFAF8F5),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: const Color(0xFFDFD5C6),
                        width: 1.0,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            displayText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: const Color(0xFF181513),
                            ),
                          ),
                        ),
                        const Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 18,
                          color: Color(0xFF6B6357),
                        ),
                      ],
                    ),
                  ),
                )
              else
                Container(
                  height: 42,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFAF8F5),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: const Color(0xFFDFD5C6),
                      width: 1.0,
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.info_outline_rounded,
                        size: 16,
                        color: Color(0xFFBA8A55),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          displayText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontStyle: FontStyle.italic,
                            color: const Color(0xFF8C8377),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  // ==========================================
  // FOOTER
  // ==========================================
  Widget _buildFooter() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Informational notice row spanning full dialog width
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 1.5),
              child: Icon(
                Icons.info_outline_rounded,
                size: 16,
                color: Color(0xFF7E766B),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Automated report delivery is currently unavailable in this release.',
                softWrap: true,
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF7E766B),
                  height: 1.35,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // Action buttons aligned right
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            // Cancel Button
            InkWell(
              onTap: () => Navigator.of(context).pop(),
              borderRadius: BorderRadius.circular(8),
              child: Container(
                height: 38,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: const Color(0xFFDFD5C6),
                    width: 1.0,
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  'Cancel',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF181513),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),

            // Schedule Pipeline Button
            InkWell(
              onTap: () {
                if (_isInvalidated || !mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Row(
                      children: [
                        const Icon(
                          Icons.info_outline_rounded,
                          color: Color(0xFFBA8A55),
                          size: 18,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Automated report scheduling pipeline is not yet configured or supported in this release.',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                    backgroundColor: const Color(0xFF1E1C1A),
                    behavior: SnackBarBehavior.floating,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    duration: const Duration(seconds: 3),
                  ),
                );
              },
              borderRadius: BorderRadius.circular(8),
              child: Container(
                height: 38,
                padding: const EdgeInsets.symmetric(horizontal: 18),
                decoration: BoxDecoration(
                  color: const Color(0xFF7A481B),
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x18000000),
                      blurRadius: 6,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.play_arrow_rounded,
                      size: 16,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Schedule Pipeline',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildIconBadge(IconData icon) {
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: const Color(0xFFFBF5EE),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFF0E5D4), width: 1.0),
      ),
      child: Center(
        child: Icon(icon, size: 19, color: const Color(0xFF8D6433)),
      ),
    );
  }
}
