import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'harness/recorder.dart';
import 'suites/actors.dart' show waitForDatabase;
import 'suites/app_suite.dart';
import 'suites/auth_suite.dart';
import 'suites/backend_suite.dart';
import 'suites/import_suite.dart';
import 'suites/layout_suite.dart';
import 'suites/lifecycle_suite.dart';
import 'suites/logistics_suite.dart';
import 'suites/masterdata_suite.dart';
import 'suites/onboarding_suite.dart';
import 'suites/scenario_suite.dart';
import 'suites/session.dart';

/// One-click end-to-end run. Started by RUN_TESTS.bat (see tool/run_tests.ps1).
///
/// Order: start app -> login / sign-up screens -> create account & onboarding
/// -> crawl every main screen -> database business rules.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'ThreadStock full automated test run',
    (tester) async {
      final rec = Recorder.instance..init();
      final session = TestSession(tester);
      rec.meta['testAccount'] = session.email;
      try {
        final booted = await bootApp(session);
        if (booted && session.canUseBackend && !await waitForDatabase(tester, maxMinutes: 4)) {
          rec.skip('Startup', 'BOOT-04', 'Test database is reachable',
              'The Supabase test project is not answering (PGRST002/PGRST003 "schema cache" or "connection pool" '
              'errors). Open the Supabase dashboard, wait until the project shows Healthy (or use Settings > '
              'General > Restart project), then run again. Nothing was tested.');
        } else if (booted) {
          if (RunSettings.suiteEnabled('auth')) await runAuthSuite(session);
          if (RunSettings.suiteEnabled('onboarding')) {
            await runSignupAndOnboarding(session);
          }
          if (RunSettings.suiteEnabled('import')) await runImportSuite(session);
          if (RunSettings.suiteEnabled('scenario')) await runScenarioSuite(session);
          if (RunSettings.suiteEnabled('masterdata')) await runMasterDataSuite(session);
          if (RunSettings.suiteEnabled('logistics')) await runLogisticsSuite(session);
          if (RunSettings.suiteEnabled('app')) await runAppSuite(session);
          if (RunSettings.suiteEnabled('layout')) await runLayoutSuite(session);
          if (RunSettings.suiteEnabled('backend') && session.canUseBackend) await waitForDatabase(tester);
          if (RunSettings.suiteEnabled('backend')) await runBackendSuite(session);
          if (RunSettings.suiteEnabled('lifecycle') && session.canUseBackend) await waitForDatabase(tester);
          if (RunSettings.suiteEnabled('lifecycle')) await runLifecycleSuite(session);
        }
      } finally {
        rec.dispose();
      }
    },
    timeout: const Timeout(Duration(hours: 3)),
  );
}
