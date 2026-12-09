import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:threadstock/features/auth/presentation/pages/login_page.dart';
import 'package:threadstock/features/auth/presentation/widgets/auth_background_layer.dart';
import 'package:threadstock/features/auth/presentation/widgets/auth_error_formatter.dart';
import 'package:threadstock/features/auth/presentation/widgets/auth_feature_cards.dart';
import 'package:threadstock/features/auth/presentation/widgets/auth_glass_panel.dart';
import 'package:threadstock/features/auth/presentation/widgets/auth_marketing_panel.dart';
import 'package:threadstock/features/auth/presentation/widgets/auth_mode_switcher.dart';
import 'package:threadstock/features/auth/presentation/widgets/auth_parallax.dart';
import 'package:threadstock/features/onboarding/data/onboarding_repository.dart';

void main() {
  setUp(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  Widget buildApp({
    Size size = const Size(1920, 1080),
    bool disableAnimations = false,
    AuthMode initialMode = AuthMode.signIn,
  }) {
    return MediaQuery(
      data: MediaQueryData(size: size, disableAnimations: disableAnimations),
      child: MaterialApp(home: LoginPage(initialMode: initialMode)),
    );
  }

  group('ThreadStock Auth Redesign — Layered Composition & Assets', () {
    testWidgets('renders all three independent visual layers in Stack', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      // Layer 1: Background Layer
      expect(find.byType(AuthBackgroundLayer), findsOneWidget);
      // Requirement 2: NO character layer / lady PNG rendered in this auth layout
      final ladyImages = tester.widgetList<Image>(find.byType(Image)).where((
        img,
      ) {
        final provider = img.image;
        return provider is AssetImage &&
            provider.assetName == 'Assets/loginBG/Lady.png';
      });
      expect(ladyImages, isEmpty);
      // Layer 2: Foreground UI (Marketing Panel + Glass Panel)
      expect(find.byType(AuthMarketingPanel), findsOneWidget);
      expect(find.byType(AuthGlassPanel), findsOneWidget);
    });

    testWidgets('background layer references Assets/loginBG/BG.png', (
      tester,
    ) async {
      expect(AuthBackgroundLayer.assetPath, 'Assets/loginBG/BG.png');
    });

    test('lady layer asset preserved in project Assets/loginBG/Lady.png', () {
      expect(File('Assets/loginBG/Lady.png').existsSync(), isTrue);
    });
  });

  group('ThreadStock Auth Redesign — Parallax Controller & Reduced Motion', () {
    testWidgets(
      'parallax coordinates are disabled when disableAnimations is true',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(buildApp(disableAnimations: true));
        await tester.pumpAndSettle();

        final scope = tester.widget<ParallaxScope>(find.byType(ParallaxScope));
        expect(scope.isMotionEnabled, isFalse);
        expect(scope.backgroundOffset, Offset.zero);
        expect(scope.ladyOffset, Offset.zero);
        expect(scope.leftContentOffset, Offset.zero);
        expect(scope.loginPanelOffset, Offset.zero);
      },
    );

    test('parallax offsets remain static (Offset.zero)', () {
      const scope = ParallaxScope(
        normalizedOffset: Offset(1.0, 0.5),
        isMotionEnabled: true,
        child: SizedBox(),
      );

      expect(scope.backgroundOffset, Offset.zero);
      expect(scope.ladyOffset, Offset.zero);
      expect(scope.leftContentOffset, Offset.zero);
      expect(scope.loginPanelOffset, Offset.zero);
    });
  });

  group('ThreadStock Auth Redesign — Left Marketing Content', () {
    testWidgets(
      'displays hero with gold clarity and 3 updated product-driven feature cards without wordmark or footer',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(buildApp());
        await tester.pumpAndSettle();

        // Requirement 1: ThreadStock wordmark removed from left side and login card
        expect(
          find.descendant(
            of: find.byType(AuthMarketingPanel),
            matching: find.text('ThreadStock'),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byType(AuthGlassPanel),
            matching: find.text('ThreadStock'),
          ),
          findsNothing,
        );

        // Requirement 3: Footer tagline removed completely
        expect(
          find.text('BEAUTIFUL  ·  POWERFUL  ·  BUILT FOR RETAIL'),
          findsNothing,
        );

        expect(find.textContaining('Run your retail'), findsOneWidget);
        expect(find.textContaining('clarity.'), findsOneWidget);

        // 3 Updated Feature Cards
        expect(find.byType(AuthFeatureCards), findsOneWidget);
        expect(find.text('Live\nInventory'), findsOneWidget);
        expect(find.text('Find\nDeadstock'), findsOneWidget);
        expect(find.text('AI-Powered\nInsights'), findsOneWidget);

        // Verify the 3 feature card illustrations reference the new assets
        final liveInventoryImg = tester.widget<Image>(
          find.byKey(const Key('auth_card_image_live_inventory')),
        );
        expect(
          (liveInventoryImg.image as AssetImage).assetName,
          AuthFeatureCards.liveInventoryAssetPath,
        );

        final deadstockImg = tester.widget<Image>(
          find.byKey(const Key('auth_card_image_deadstock')),
        );
        expect(
          (deadstockImg.image as AssetImage).assetName,
          AuthFeatureCards.deadstockAssetPath,
        );

        final aiInsightsImg = tester.widget<Image>(
          find.byKey(const Key('auth_card_image_ai_insights')),
        );
        expect(
          (aiInsightsImg.image as AssetImage).assetName,
          AuthFeatureCards.aiInsightsAssetPath,
        );

        // Old card names are NOT present
        expect(find.text('Faster\nSales'), findsNothing);
        expect(find.text('Smarter\nDecisions'), findsNothing);
      },
    );
  });

  group('ThreadStock Auth Redesign — Glass Panel & Mode Switcher', () {
    testWidgets('glass panel includes real BackdropFilter and golden glow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      expect(find.byType(BackdropFilter), findsWidgets);
      expect(find.byType(AuthGlassPanel), findsOneWidget);
      expect(find.byType(AuthModeSwitcher), findsOneWidget);
    });

    testWidgets(
      'switches seamlessly between Sign In and Create Account inside same panel',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(buildApp());
        await tester.pumpAndSettle();

        // Sign In mode is default
        expect(find.byKey(const Key('login_email_input')), findsOneWidget);
        expect(find.byKey(const Key('login_password_input')), findsOneWidget);
        expect(find.byKey(const Key('login_submit_button')), findsOneWidget);
        expect(
          find.byKey(const Key('signup_business_name_input')),
          findsNothing,
        );
        expect(find.byKey(const Key('signup_username_input')), findsNothing);
        expect(find.byKey(const Key('signup_fullname_input')), findsNothing);

        // Tap Create Account
        await tester.tap(find.text('Create Account'));
        await tester.pumpAndSettle();

        // Create Account form is displayed with Business Name, Email, Password, Confirm Password
        expect(
          find.byKey(const Key('signup_business_name_input')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('signup_username_input')), findsNothing);
        expect(find.byKey(const Key('signup_fullname_input')), findsNothing);
        expect(find.byKey(const Key('signup_email_input')), findsOneWidget);
        expect(find.byKey(const Key('signup_password_input')), findsOneWidget);
        expect(
          find.byKey(const Key('signup_confirm_password_input')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('signup_submit_button')), findsOneWidget);

        // Verify duplicate footer link is removed: exactly one instance of 'Already have an account?'
        expect(find.textContaining('Already have an account?'), findsOneWidget);
        expect(find.byKey(const Key('signup_login_link')), findsOneWidget);

        // Switch back to Sign In via the signup link below button
        await tester.tap(find.byKey(const Key('signup_login_link')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('login_email_input')), findsOneWidget);
        expect(
          find.byKey(const Key('signup_business_name_input')),
          findsNothing,
        );
      },
    );
  });

  group('ThreadStock Auth Redesign — Error Formatter', () {
    test('formats invalid credentials into friendly message', () {
      final msg = AuthErrorFormatter.format('Invalid login credentials');
      expect(msg, 'Email or password is incorrect.');
    });

    test('formats network disconnect into friendly message', () {
      final msg = AuthErrorFormatter.format(
        'SocketException: Failed host lookup',
      );
      expect(
        msg,
        "We couldn't reach ThreadStock. Check your connection and try again.",
      );
    });

    test('formats expired session into friendly message', () {
      final msg = AuthErrorFormatter.format('JWT token expired');
      expect(msg, 'Your session has expired. Please sign in again.');
    });
  });

  group('ThreadStock Auth Redesign — Desktop Viewports (No Overflow)', () {
    testWidgets('renders cleanly on 1920x1080', (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(buildApp(size: const Size(1920, 1080)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders cleanly on 1600x900', (tester) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(buildApp(size: const Size(1600, 900)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders cleanly on 1366x768', (tester) async {
      tester.view.physicalSize = const Size(1366, 768);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(buildApp(size: const Size(1366, 768)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders cleanly on narrow desktop (420x700)', (tester) async {
      tester.view.physicalSize = const Size(420, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(buildApp(size: const Size(420, 700)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('ThreadStock Signup Form Cleanup — Verification', () {
    testWidgets(
      'Signup form displays Business Name, Email, Password, Confirm Password without Username or duplicate links',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(buildApp(initialMode: AuthMode.createAccount));
        await tester.pumpAndSettle();

        // 1. Business Name field present with placeholder and storefront icon
        final bizInput = find.byKey(const Key('signup_business_name_input'));
        expect(bizInput, findsOneWidget);
        expect(find.text('Business Name'), findsOneWidget);
        expect(find.text('e.g. Azhar Retail'), findsOneWidget);
        expect(find.byIcon(Icons.storefront_outlined), findsOneWidget);

        // 2. Username field completely removed (no '@' icon, no 'azhar_retail' hint, no username input)
        expect(find.byKey(const Key('signup_username_input')), findsNothing);
        expect(find.text('Username'), findsNothing);
        expect(find.text('e.g. azhar_retail'), findsNothing);
        expect(find.byIcon(Icons.alternate_email_rounded), findsNothing);

        // 3. Other fields preserved
        expect(find.byKey(const Key('signup_email_input')), findsOneWidget);
        expect(find.byKey(const Key('signup_password_input')), findsOneWidget);
        expect(
          find.byKey(const Key('signup_confirm_password_input')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('signup_submit_button')), findsOneWidget);

        // 4. Duplicate Sign In link removed: exactly ONE 'Already have an account? Sign in'
        final alreadyHaveText = find.textContaining('Already have an account?');
        expect(alreadyHaveText, findsOneWidget);

        // 5. Validation on blank business name
        await tester.tap(find.byKey(const Key('signup_submit_button')));
        await tester.pumpAndSettle();
        expect(find.text('Enter your business name.'), findsOneWidget);

        // 6. Leading/trailing space trimming and whitespace-only rejection
        await tester.enterText(bizInput, '     ');
        await tester.tap(find.byKey(const Key('signup_submit_button')));
        await tester.pumpAndSettle();
        expect(find.text('Enter your business name.'), findsOneWidget);

        // 7. Onboarding pending business name capture
        await tester.enterText(bizInput, '   Azhar Boutique   ');
        await tester.enterText(
          find.byKey(const Key('signup_email_input')),
          'test@example.com',
        );
        await tester.enterText(
          find.byKey(const Key('signup_password_input')),
          'password123',
        );
        await tester.enterText(
          find.byKey(const Key('signup_confirm_password_input')),
          'password123',
        );

        // Submit form triggers setPendingBusinessName
        await tester.tap(find.byKey(const Key('signup_submit_button')));
        await tester.pump();

        expect(
          OnboardingRepository.instance.currentProgress.businessName,
          'Azhar Boutique',
        );
      },
    );
  });
}
