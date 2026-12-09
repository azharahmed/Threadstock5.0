// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../settings_page.dart';

class _SettingsNavItem {
  const _SettingsNavItem({required this.label, required this.icon});

  final String label;
  final IconData icon;
}

class _SubNavItemWidget extends StatefulWidget {
  const _SubNavItemWidget({
    required this.item,
    required this.isSelected,
    required this.onTap,
  });

  final _SettingsNavItem item;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  State<_SubNavItemWidget> createState() => _SubNavItemWidgetState();
}

class _SubNavItemWidgetState extends State<_SubNavItemWidget> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final bg = widget.isSelected
        ? const Color(0xFFF3ECE2)
        : (_isHovered ? const Color(0xFFF8F4ED) : Colors.transparent);

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Icon(
                widget.item.icon,
                size: 18,
                color: widget.isSelected
                    ? const Color(0xFF1E1C1A)
                    : (_isHovered
                          ? const Color(0xFF3E3831)
                          : const Color(0xFF6B6358)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  widget.item.label,
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    fontWeight: widget.isSelected
                        ? FontWeight.w600
                        : (_isHovered ? FontWeight.w500 : FontWeight.w400),
                    color: widget.isSelected
                        ? const Color(0xFF1E1C1A)
                        : (_isHovered
                              ? const Color(0xFF2C2721)
                              : const Color(0xFF4E473E)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
