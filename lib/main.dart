import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import 'app/router/app_router.dart';
import 'app/theme/app_theme.dart';
import 'core/auth/auth_network_utils.dart';
import 'core/business/app_bootstrap_service.dart';
import 'core/config/app_environment.dart';
import 'core/config/app_runtime_storage.dart';
import 'core/logging/app_logger.dart';
import 'core/logging/http_telemetry_sink.dart';
import 'core/navigation/navigation_guard.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  AppLogger.setConsolePrinter(debugPrint);
  final telemetrySink = HttpTelemetrySink.fromEnvironment();
  if (telemetrySink != null) {
    AppLogger.setCrashReporter(telemetrySink);
  }
  await AppRuntimeStorage.initialize(
    appSupportDirectoryResolver: getApplicationSupportDirectory,
  );
  NavigationGuard.initializeAuthRedirect();

  FlutterError.onError = (FlutterErrorDetails details) {
    if (AuthNetworkUtils.isNetworkError(details.exception)) {
      AppLogger.warn(
        'NetworkError',
        'Caught FlutterError network exception',
        error: details.exception,
        stackTrace: details.stack,
      );
      return;
    }
    AppLogger.reportUnhandled(
      details.exception,
      details.stack,
      tag: 'FlutterError',
      reason: details.context?.toDescription(),
    );
    FlutterError.presentError(details);
  };

  PlatformDispatcher.instance.onError = (error, stack) {
    if (AuthNetworkUtils.isNetworkError(error)) {
      AppLogger.warn(
        'NetworkError',
        'Caught platform async network exception',
        error: error,
        stackTrace: stack,
      );
      return true;
    }
    AppLogger.reportUnhandled(
      error,
      stack,
      tag: 'PlatformDispatcher',
      reason: 'Unhandled platform async error',
      fatal: true,
    );
    return false;
  };

  try {
    await AppEnvironment.initializeSupabase();
    if (AppEnvironment.isVerificationMode) {
      AppLogger.debug('VerificationMode', 'ACTIVE: Read-only transfer guard engaged for local QA target (${AppEnvironment.supabaseUrl}).');
    }
    final bootstrapResult = await AppBootstrapService.bootstrap();
    runApp(ThreadStockApp(initialRoute: bootstrapResult.initialRoute));
  } catch (error, stackTrace) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        library: 'ThreadStock startup',
        context: ErrorDescription(
          'Failed to initialize the application configuration.',
        ),
      ),
    );

    final message = error is AppConfigurationException
        ? error.message
        : 'ThreadStock configuration is invalid.\n'
              'Check the workspace connection settings and restart the application.';

    runApp(ThreadStockConfigErrorApp(message: message));
  }
}

class ThreadStockApp extends StatelessWidget {
  const ThreadStockApp({
    this.initialRoute,
    this.providerOverrides = const <Override>[],
    super.key,
  });

  final String? initialRoute;
  final List<Override> providerOverrides;

  @override
  Widget build(BuildContext context) {
    NavigationGuard.initializeAuthRedirect();
    // The initialRoute from AppBootstrapService.bootstrap() is always
    // authoritative — it was determined by a fresh Supabase query scoped
    // to the resolved current business.
    //
    // The fallback (initialRoute == null) should only trigger if bootstrap
    // failed catastrophically, in which case we route to login so the user
    // can re-authenticate and get a fresh authoritative state. We never use
    // the disk-cached onboarding progress as a fallback authority here,
    // because the cache may belong to a different business.
    final effectiveRoute = initialRoute ?? AppRoutes.login;

    return ProviderScope(
      overrides: providerOverrides,
      child: MaterialApp(
        navigatorKey: NavigationGuard.navigatorKey,
        title: 'ThreadStock',
        debugShowCheckedModeBanner: false,
        theme: ThreadStockTheme.light(),
        darkTheme: ThreadStockTheme.dark(),
        themeMode: ThemeMode.system,
        initialRoute: effectiveRoute,
        onGenerateRoute: AppRouter.onGenerateRoute,
        navigatorObservers: [NavigationGuard.observer],
      ),
    );
  }
}

class ThreadStockConfigErrorApp extends StatelessWidget {
  const ThreadStockConfigErrorApp({required this.message, super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ThreadStock',
      debugShowCheckedModeBanner: false,
      theme: ThreadStockTheme.light(),
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18),
            ),
          ),
        ),
      ),
    );
  }
}
