// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../domain/dashboard_layout_service.dart';
import 'dashboard_customize_sheet.dart';

/// Explicit sticky toolbar for Customize Dashboard mode.
///
/// Features:
/// - Controls: '+ Add Widget', 'Reset to Default', 'Cancel', 'Save Layout'.
/// - 'Save Layout' is the primary dark button, disabled until changes are made (isDirty == true).
/// - Shows saving progress indicator and floating toast on completion.
/// - 'Cancel' confirms discard if changes are unsaved, or exits customize mode.
/// - 'Reset to Default' modifies draft layout only, requiring 'Save Layout' to persist.
class DashboardCustomizeToolbar extends StatelessWidget {
  const DashboardCustomizeToolbar({super.key});

  Future<void> _handleCancel(
    BuildContext context,
    DashboardLayoutService layoutService,
  ) async {
    if (layoutService.isDirty) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            'Discard unsaved dashboard changes?',
            style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          content: Text(
            'You have modified your dashboard layout. If you cancel, your changes will not be saved.',
            style: GoogleFonts.inter(
              fontSize: 13,
              color: const Color(0xFF4B5563),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(
                'Keep Editing',
                style: GoogleFonts.inter(fontWeight: FontWeight.w500),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFFDC2626),
              ),
              child: Text(
                'Discard',
                style: GoogleFonts.inter(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      );
      if (discard == true) {
        layoutService.cancelCustomizing();
      }
    } else {
      layoutService.cancelCustomizing();
    }
  }

  Future<void> _handleSave(
    BuildContext context,
    DashboardLayoutService layoutService,
  ) async {
    final success = await layoutService.saveCurrentLayout();
    if (!context.mounted) return;
    if (success) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Layout saved',
            style: GoogleFonts.inter(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
            ),
          ),
          duration: const Duration(seconds: 3),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } else {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            "We couldn't save your dashboard layout. Please try again.",
            style: GoogleFonts.inter(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
            ),
          ),
          backgroundColor: const Color(0xFFDC2626),
          duration: const Duration(seconds: 4),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final layoutService = DashboardLayoutService.instance;

    return ListenableBuilder(
      listenable: layoutService,
      builder: (context, _) {
        final isDirty = layoutService.isDirty;
        final isSaving = layoutService.isSaving;

        return LayoutBuilder(
          builder: (context, constraints) {
            final isCompact = constraints.maxWidth < 750;

            final addWidgetButton = OutlinedButton.icon(
              onPressed: () => DashboardAddWidgetDrawer.show(context),
              icon: const Icon(Icons.add_rounded, size: 16),
              label: Text(
                'Add Widget',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF8D6433),
                side: const BorderSide(color: Color(0xFFE5DACD)),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            );

            final resetButton = TextButton(
              onPressed: () async {
                final ok = await layoutService.resetToDefault();
                if (!context.mounted) return;
                if (!ok) {
                  ScaffoldMessenger.of(context).hideCurrentSnackBar();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        "We couldn't reset your dashboard layout. Please try again.",
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      backgroundColor: const Color(0xFFDC2626),
                      duration: const Duration(seconds: 4),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              },
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF6B7280),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
              ),
              child: Text(
                'Reset to Default',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            );

            final cancelButton = TextButton(
              key: const ValueKey('customize_toolbar_cancel_button'),
              onPressed: () => _handleCancel(context, layoutService),
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF9CA3AF),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
              ),
              child: Text(
                'Cancel',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            );

            final saveButton = ElevatedButton(
              key: const ValueKey('customize_toolbar_save_button'),
              onPressed: (isDirty && !isSaving)
                  ? () => _handleSave(context, layoutService)
                  : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF1E1C1A),
                foregroundColor: Colors.white,
                disabledBackgroundColor: const Color(0xFFE5E7EB),
                disabledForegroundColor: const Color(0xFF9CA3AF),
                elevation: 0,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              child: isSaving
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Saving...',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    )
                  : Text(
                      'Save Layout',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
            );

            final headerIcon = Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: const Color(0xFFF1EADF),
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Icon(
                Icons.tune_rounded,
                size: 16,
                color: Color(0xFF8D6433),
              ),
            );

            final titleColumn = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Customize Overview Dashboard',
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF1E1C1A),
                  ),
                ),
                Text(
                  'Drag cards by handles to rearrange. Save layout to commit changes.',
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    color: const Color(0xFF6B7280),
                  ),
                ),
              ],
            );

            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFFFAF7F2),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE5DACD)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.03),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: isCompact
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            headerIcon,
                            const SizedBox(width: 10),
                            Expanded(child: titleColumn),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            addWidgetButton,
                            resetButton,
                            cancelButton,
                            saveButton,
                          ],
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        headerIcon,
                        const SizedBox(width: 10),
                        Expanded(child: titleColumn),
                        const SizedBox(width: 12),
                        addWidgetButton,
                        const SizedBox(width: 8),
                        resetButton,
                        const SizedBox(width: 8),
                        cancelButton,
                        const SizedBox(width: 8),
                        saveButton,
                      ],
                    ),
            );
          },
        );
      },
    );
  }
}
