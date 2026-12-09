import 'package:flutter/material.dart';

import '../widgets/auth_mode_switcher.dart';
import 'login_page.dart';

/// Signup page routed under [AppRoutes.signup].
/// Renders the unified authentication experience in [AuthMode.createAccount] mode.
class SignupPage extends StatelessWidget {
  const SignupPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const LoginPage(initialMode: AuthMode.createAccount);
  }
}
