import 'package:flutter/material.dart';

import '../../../../core/auth/auth_service.dart';
import '../../../../core/business/current_business_service.dart';

/// Invalidates reads when a Settings view stays mounted during a workspace change.
mixin SettingsReadScope<T extends StatefulWidget> on State<T> {
  int _readRevision = 0;
  late (String?, String?) _observedScope;

  String? get settingsBusinessId =>
      CurrentBusinessService.instance.currentBusinessId;

  (String?, String?) get _scope =>
      (settingsBusinessId, AuthService.instance.currentUser?.id);

  @override
  void initState() {
    super.initState();
    _observedScope = _scope;
    CurrentBusinessService.instance.addListener(_scopeChanged);
    AuthService.instance.addListener(_scopeChanged);
  }

  void _scopeChanged() {
    if (!mounted || _observedScope == _scope) return;
    _observedScope = _scope;
    beginSettingsRead();
    reloadSettingsScope();
  }

  void reloadSettingsScope();

  int beginSettingsRead() => ++_readRevision;

  bool isCurrentSettingsRead(int revision) =>
      mounted && _readRevision == revision && _observedScope == _scope;

  @override
  void dispose() {
    CurrentBusinessService.instance.removeListener(_scopeChanged);
    AuthService.instance.removeListener(_scopeChanged);
    super.dispose();
  }
}
