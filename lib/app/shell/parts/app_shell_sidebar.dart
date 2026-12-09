// ignore_for_file: deprecated_member_use
part of '../app_shell.dart';

extension _AppShellSidebar on AppShellState {
  Widget _buildSidebar() {
    return Container(
      width: context.responsiveSidebarWidth,
      decoration: const BoxDecoration(
        color: Color(0xFFFAF7F2),
        border: Border(right: BorderSide(color: Color(0xFFEBE2D5), width: 1.0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Brand Monogram + Logo
          Padding(
            padding: EdgeInsets.only(
              left: context.isCompactDesktop ? 16 : 20,
              top: 22,
              bottom: 22,
              right: context.isCompactDesktop ? 12 : 18,
            ),
            child: Row(
              children: [
                ListenableBuilder(
                  listenable: _sidebarLogoChanges,
                  builder: (context, _) {
                    final businessId =
                        CurrentBusinessService.instance.currentBusinessId;
                    final canReadLogo =
                        _canReadSidebarLogo(businessId) ||
                        AppRouter.authOverrideForTesting == true;
                    final logoUrl = canReadLogo && businessId != null
                        ? AppPreferencesService.instance.getCompanyLogoUrl(
                            businessId,
                          )
                        : null;
                    return SafeImage(
                      source: logoUrl ?? 'Assets/logo_mark.png',
                      height: context.isCompactDesktop ? 30 : 34,
                      width: context.isCompactDesktop ? 30 : 34,
                      fit: BoxFit.contain,
                      borderRadius: BorderRadius.circular(4),
                    );
                  },
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      (_resolvedWorkspaceName != null &&
                              _resolvedWorkspaceName!.isNotEmpty)
                          ? _resolvedWorkspaceName!.toUpperCase()
                          : 'THREADSTOCK',
                      style: GoogleFonts.montserrat(
                        fontSize: 15,
                        letterSpacing: 15 * 0.20,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF1A1816),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Navigation Links
          Expanded(
            child: !AuthorizationService.instance.isLoaded
                ? _buildSidebarSkeleton()
                : SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: _buildSidebarSections(),
                  ),
          ),

          // Bottom Settings & Profile Row
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: const BoxDecoration(
              border: Border(
                top: BorderSide(color: Color(0xFFEBE2D5), width: 1.0),
              ),
            ),
            child: Column(
              children: [
                if (!AuthorizationService.instance.isLoaded) ...[
                  Container(
                    height: 36,
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF7F3ED),
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ] else ...[
                  if (AuthorizationService.instance.can('team.view')) ...[
                    _buildNavItem(
                      index: 16,
                      label: 'Team',
                      icon: Icons.badge_outlined,
                    ),
                    const SizedBox(height: 6),
                  ],
                  if (AuthorizationService.instance.can('settings.view')) ...[
                    _buildNavItem(
                      index: 9,
                      label: 'Settings',
                      icon: Icons.settings_outlined,
                    ),
                    const SizedBox(height: 8),
                  ],
                ],
                PopupMenuButton<String>(
                  tooltip: 'User menu',
                  offset: const Offset(0, -98),
                  color: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: const BorderSide(color: Color(0xFFEADBCA)),
                  ),
                  onSelected: (val) async {
                    if (val == 'profile') {
                      _updateState(() => _selectedIndex = 10);
                    } else if (val == 'shortcuts') {
                      KeyboardShortcutsDialog.show(context);
                    } else if (val == 'switch_business') {
                      if (_accessibleBusinessesError != null) {
                        debugPrint(
                          '[AppShell] Opening switch dialog after load error: $_accessibleBusinessesError',
                        );
                      }
                      if (_selectedIndex == 10 &&
                          (ProfilePage.checkUnsavedChanges?.call() ?? false)) {
                        final shouldDiscard =
                            await ProfilePage.confirmDiscardChanges?.call(context);
                        if (shouldDiscard != true) return;
                      }
                      if (!mounted) return;
                      SwitchBusinessDialog.show(
                        context,
                        onBusinessSelected: _handleBusinessSwitch,
                      );
                    } else if (val == 'sign_out') {
                      debugPrint('[Logout] tapped');
                      debugPrint('[Logout] calling Supabase signOut');
                      await AuthService.instance.signOut();
                      debugPrint('[Logout] Supabase signOut returned');
                    }
                  },
                  itemBuilder: (context) => [
                    if (_accessibleBusinessesState ==
                            AccessibleBusinessesState.failure ||
                        (_accessibleBusinessesState ==
                                AccessibleBusinessesState.success &&
                            _accessibleBusinessCount > 1)) ...[
                      PopupMenuItem<String>(
                        value: 'switch_business',
                        height: 38,
                        child: Row(
                          children: [
                            Icon(
                              Icons.apartment_rounded,
                              size: 17,
                              color: _accessibleBusinessesState ==
                                      AccessibleBusinessesState.failure
                                  ? const Color(0xFFC04438)
                                  : const Color(0xFF8D6433),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              _accessibleBusinessesState ==
                                      AccessibleBusinessesState.failure
                                  ? 'Switch Business (Retry)'
                                  : 'Switch Business',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF1E1C1A),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const PopupMenuDivider(height: 1),
                    ],
                    PopupMenuItem<String>(
                      value: 'profile',
                      height: 38,
                      child: Row(
                        children: [
                          const Icon(
                            Icons.person_outline_rounded,
                            size: 17,
                            color: Color(0xFF5E574E),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            'My Profile',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: const Color(0xFF1E1C1A),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const PopupMenuDivider(height: 1),
                    PopupMenuItem<String>(
                      value: 'shortcuts',
                      height: 38,
                      child: Row(
                        children: [
                          const Icon(
                            Icons.keyboard_outlined,
                            size: 17,
                            color: Color(0xFF5E574E),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            'Keyboard Shortcuts',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: const Color(0xFF1E1C1A),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const PopupMenuDivider(height: 1),
                    PopupMenuItem<String>(
                      value: 'sign_out',
                      height: 38,
                      child: Row(
                        children: [
                          const Icon(
                            Icons.logout_rounded,
                            size: 17,
                            color: Color(0xFF9E4738),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            'Sign Out',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: const Color(0xFF9E4738),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(17),
                          child: SizedBox(
                            width: 34,
                            height: 34,
                            child: Container(
                              decoration: const BoxDecoration(
                                color: Color(0xFF8D7B38),
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                _resolvedUserInitials ?? 'TS',
                                style: GoogleFonts.inter(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _resolvedUserName ?? 'Owner',
                                style: GoogleFonts.inter(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF1E1C1A),
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                _resolvedUsername != null
                                    ? '@$_resolvedUsername'
                                    : (_resolvedWorkspaceName ?? 'Workspace'),
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF7E766B),
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.unfold_more_rounded,
                          size: 16,
                          color: Color(0xFF9E958A),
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
    );
  }

  Widget _buildSidebarSections() {
    final auth = AuthorizationService.instance;
    final allowedItems = AppShellState._navItems.where((item) {
      if (item.permission == null) return true;
      if (auth.isLoading && !auth.isLoaded) {
        return true;
      }
      return auth.can(item.permission!);
    }).toList();

    final Map<String, List<AppNavItemConfig>> grouped = {};
    for (final item in allowedItems) {
      grouped.putIfAbsent(item.section, () => []).add(item);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final entry in grouped.entries) ...[
          if (entry.key != 'WORKSPACE') ...[
            const SizedBox(height: 14),
            _buildSectionHeader(entry.key),
          ],
          for (final item in entry.value) ...[
            _buildNavItem(
              index: item.index,
              label: item.label,
              icon: item.icon,
            ),
            const SizedBox(height: 2),
          ],
        ],
      ],
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 12, bottom: 8, top: 4),
      child: Text(
        title,
        style: GoogleFonts.inter(
          fontSize: 11,
          letterSpacing: 0.9,
          fontWeight: FontWeight.w600,
          color: const Color(0xFF8E867B),
        ),
      ),
    );
  }

  Future<void> _handleNavSelection(int index) async {
    if (_selectedIndex == index) return;
    if (_selectedIndex == 10 &&
        (ProfilePage.checkUnsavedChanges?.call() ?? false)) {
      final shouldDiscard =
          await ProfilePage.confirmDiscardChanges?.call(context);
      if (shouldDiscard != true) return;
    }
    if (!mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _updateState(() {
      _selectedIndex = index;
      _hoveredNavIndex = null;
      _focusedNavIndex = null;
      if (index == 1) {
        _inventoryTitle = 'Inventory';
      }
      if (index == 2) {
        _salesSubSection = 'overview';
        _salesTitle = 'Sales';
      }
      if (index == 5) {
        _suppliersTitle = 'Partner Directory';
      }
      if (index == 6) {
        _insightsTitle = 'Report Studio';
        _insightsSubSection = 'report_studio';
      }
      if (index == 9) {
        _settingsSection = 'settings_search';
        _settingsTitle = 'Settings Search';
        _settingsSubtitle = '';
      }
      if (index == 15) {
        _salesSubSection = 'customers';
        _salesTitle = 'Customers';
      }
      if (index == 16) {
        _settingsSection = 'team_directory';
        _settingsTitle = 'Team & Access';
        _settingsSubtitle = '';
      }
    });
  }

  Widget _buildNavItem({
    required int index,
    required String label,
    required IconData icon,
  }) {
    final isActive =
        _selectedIndex == index || (index == 9 && _selectedIndex == 10);
    final isHovered = !isActive && _hoveredNavIndex == index;
    final isFocused = !isActive && _focusedNavIndex == index;

    // Visual Hierarchy:
    // ACTIVE: Warm cream/taupe surface, luxury gold/brown text and icon (FontWeight.w600), distinct border
    // HOVER: Very subtle warm ivory/neutral tint (NOT gold!), dark neutral text (FontWeight.w500), transparent border (NO card border!)
    // FOCUSED: Very subtle neutral tint with dedicated focus ring outline (FontWeight.w500)
    // NORMAL: Transparent background, subdued neutral text/icon (FontWeight.w400), transparent border
    final Color backgroundColor;
    final Color textColor;
    final Color iconColor;
    final FontWeight fontWeight;
    final Border border;

    if (isActive) {
      backgroundColor = AppShell.navActiveBackgroundColor;
      textColor = AppShell.navActiveTextColor;
      iconColor = AppShell.navActiveIconColor;
      fontWeight = FontWeight.w600;
      border = Border.all(color: AppShell.navActiveBorderColor, width: 1.0);
    } else if (isHovered) {
      backgroundColor = AppShell.navHoverBackgroundColor;
      textColor = const Color(0xFF2A231A);
      iconColor = const Color(0xFF4C453C);
      fontWeight = FontWeight.w500;
      border = Border.all(color: Colors.transparent, width: 1.0);
    } else if (isFocused) {
      backgroundColor = const Color(0x33EDE6DA);
      textColor = const Color(0xFF2A231A);
      iconColor = const Color(0xFF4C453C);
      fontWeight = FontWeight.w500;
      border = Border.all(color: AppShell.navFocusBorderColor, width: 1.0);
    } else {
      backgroundColor = Colors.transparent;
      textColor = const Color(0xFF4C453C);
      iconColor = const Color(0xFF635C53);
      fontWeight = FontWeight.w400;
      border = Border.all(color: Colors.transparent, width: 1.0);
    }

    return Focus(
      onFocusChange: (hasFocus) {
        if (!mounted) return;
        _updateState(() {
          if (hasFocus) {
            _focusedNavIndex = index;
          } else if (_focusedNavIndex == index) {
            _focusedNavIndex = null;
          }
        });
      },
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.enter ||
             event.logicalKey == LogicalKeyboardKey.space)) {
          _handleNavSelection(index);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) {
          if (!mounted) return;
          if (_hoveredNavIndex != index) {
            _updateState(() => _hoveredNavIndex = index);
          }
        },
        onExit: (_) {
          if (!mounted) return;
          if (_hoveredNavIndex == index) {
            _updateState(() => _hoveredNavIndex = null);
          }
        },
        child: InkWell(
          key: ValueKey('nav_item_$index'),
          onTap: () => _handleNavSelection(index),
          borderRadius: BorderRadius.circular(8),
          canRequestFocus: false,
          focusColor: Colors.transparent,
          hoverColor: Colors.transparent,
          splashColor: const Color(0x10B37B42),
          highlightColor: const Color(0x08B37B42),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: backgroundColor,
              border: border,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                if (index == 7)
                  Container(
                    width: 20,
                    height: 18,
                    decoration: BoxDecoration(
                      color: isActive
                          ? AppShell.navActiveIconColor
                          : const Color(0xFF8E867B),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      'AI',
                      style: GoogleFonts.inter(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  )
                else
                  Icon(icon, size: 19, color: iconColor),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 14.5,
                      fontWeight: fontWeight,
                      color: textColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
