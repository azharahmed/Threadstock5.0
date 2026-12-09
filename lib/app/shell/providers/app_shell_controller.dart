import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

@immutable
class AppShellState {
  const AppShellState({
    this.activeRouteKey = 'dashboard',
    this.isSidebarCollapsed = false,
    this.isGlobalSearchOpen = false,
    this.heldSalesCount = 0,
  });

  final String activeRouteKey;
  final bool isSidebarCollapsed;
  final bool isGlobalSearchOpen;
  final int heldSalesCount;

  AppShellState copyWith({
    String? activeRouteKey,
    bool? isSidebarCollapsed,
    bool? isGlobalSearchOpen,
    int? heldSalesCount,
  }) {
    return AppShellState(
      activeRouteKey: activeRouteKey ?? this.activeRouteKey,
      isSidebarCollapsed: isSidebarCollapsed ?? this.isSidebarCollapsed,
      isGlobalSearchOpen: isGlobalSearchOpen ?? this.isGlobalSearchOpen,
      heldSalesCount: heldSalesCount ?? this.heldSalesCount,
    );
  }
}

/// Lightweight Riverpod controller managing shell-level navigation, sidebar
/// collapse state, global search overlay, and held-sales counter.
class AppShellController extends Notifier<AppShellState> {
  @override
  AppShellState build() => const AppShellState();

  void setActiveRoute(String routeKey) {
    if (routeKey == state.activeRouteKey) return;
    state = state.copyWith(
      activeRouteKey: routeKey,
      isGlobalSearchOpen: false,
    );
  }

  void toggleSidebar() {
    state = state.copyWith(isSidebarCollapsed: !state.isSidebarCollapsed);
  }

  void setGlobalSearchOpen(bool open) {
    if (open == state.isGlobalSearchOpen) return;
    state = state.copyWith(isGlobalSearchOpen: open);
  }

  void setHeldSalesCount(int count) {
    final safe = count < 0 ? 0 : count;
    if (safe == state.heldSalesCount) return;
    state = state.copyWith(heldSalesCount: safe);
  }
}

final appShellControllerProvider =
    NotifierProvider<AppShellController, AppShellState>(AppShellController.new);
