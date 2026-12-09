import 'package:flutter/widgets.dart';

/// Executes [onDispose] inside [State.dispose] when a dialog route finishes
/// unmounting after its closing animation completes.
///
/// Use this wrapper around dialog widgets that own local [TextEditingController]
/// or [FocusNode] instances so they are neither leaked nor prematurely disposed
/// during the dialog pop transition.
class DialogControllerScope extends StatefulWidget {
  const DialogControllerScope({
    super.key,
    required this.onDispose,
    required this.child,
  });

  final VoidCallback onDispose;
  final Widget child;

  @override
  State<DialogControllerScope> createState() => _DialogControllerScopeState();
}

class _DialogControllerScopeState extends State<DialogControllerScope> {
  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
