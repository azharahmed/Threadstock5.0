import 'package:flutter/material.dart';
import 'authorization_service.dart';

/// Defines how inaccessible elements should be rendered.
enum PermissionGateBehavior {
  /// Completely hides the child (renders fallback or [SizedBox.shrink]).
  hidden,

  /// Renders the child as disabled (opaque, ignoring pointer events, with an explanatory tooltip).
  disabled,
}

/// A reusable widget that conditionally renders [child] based on the user's permissions.
///
/// It listens to [AuthorizationService.instance] and rebuilds automatically whenever
/// permissions are updated, refreshed, or changed.
class PermissionGate extends StatelessWidget {
  const PermissionGate({
    super.key,
    required this.permission,
    required this.child,
    this.fallback,
    this.behavior = PermissionGateBehavior.hidden,
    this.disabledReason,
  }) : permissions = null,
       _mode = _PermissionMode.single;

  const PermissionGate.any({
    super.key,
    required List<String> this.permissions,
    required this.child,
    this.fallback,
    this.behavior = PermissionGateBehavior.hidden,
    this.disabledReason,
  }) : permission = null,
       _mode = _PermissionMode.any;

  const PermissionGate.all({
    super.key,
    required List<String> this.permissions,
    required this.child,
    this.fallback,
    this.behavior = PermissionGateBehavior.hidden,
    this.disabledReason,
  }) : permission = null,
       _mode = _PermissionMode.all;

  final String? permission;
  final List<String>? permissions;
  final Widget child;
  final Widget? fallback;
  final PermissionGateBehavior behavior;
  final String? disabledReason;
  final _PermissionMode _mode;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AuthorizationService.instance,
      builder: (context, _) {
        final auth = AuthorizationService.instance;
        final bool isAllowed;

        switch (_mode) {
          case _PermissionMode.single:
            isAllowed = auth.can(permission!);
            break;
          case _PermissionMode.any:
            isAllowed =
                permissions != null &&
                permissions!.any((code) => auth.can(code));
            break;
          case _PermissionMode.all:
            isAllowed =
                permissions != null &&
                permissions!.every((code) => auth.can(code));
            break;
        }

        if (isAllowed) {
          return child;
        }

        if (behavior == PermissionGateBehavior.hidden) {
          return fallback ?? const SizedBox.shrink();
        }

        // Disabled behavior: lower opacity, ignore interaction, show tooltip
        final tooltipMessage =
            disabledReason ??
            'You do not have permission to perform this action.';
        return Opacity(
          opacity: 0.45,
          child: IgnorePointer(
            child: Tooltip(message: tooltipMessage, child: child),
          ),
        );
      },
    );
  }
}

enum _PermissionMode { single, any, all }
