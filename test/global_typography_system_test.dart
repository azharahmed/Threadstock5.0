import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/app/theme/app_theme.dart';
import 'package:threadstock/core/theme/threadstock_typography.dart';
import 'package:threadstock/core/widgets/threadstock_page_header.dart';

void main() {
  group('ThreadStock Authoritative Typography System', () {
    test(
      'Font families are clearly partitioned between functional UI and editorial moments',
      () {
        expect(ThreadStockTypography.primaryFont, equals('Inter'));
        expect(
          ThreadStockTypography.editorialFont,
          equals('Cormorant Garamond'),
        );
      },
    );

    testWidgets('Responsive page title sizing complies with breakpoints', (
      tester,
    ) async {
      // 1. Mobile viewport (< 600 px)
      tester.view.physicalSize = const Size(500, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MaterialApp(
          theme: ThreadStockTheme.light(),
          home: Builder(
            builder: (context) {
              final style = ThreadStockTypography.pageTitle(context);
              expect(style.fontSize, equals(24.0));
              expect(style.fontWeight, equals(FontWeight.w700));
              expect(style.letterSpacing, equals(-0.4));
              expect(style.height, equals(1.15));
              expect(style.fontFamily, contains('Inter'));
              return const SizedBox();
            },
          ),
        ),
      );

      // 2. Tablet viewport (600 - 1099 px)
      tester.view.physicalSize = const Size(800, 1000);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThreadStockTheme.light(),
          home: Builder(
            builder: (context) {
              final style = ThreadStockTypography.pageTitle(context);
              expect(style.fontSize, equals(28.0));
              expect(style.fontWeight, equals(FontWeight.w700));
              return const SizedBox();
            },
          ),
        ),
      );

      // 3. Desktop viewport (>= 1100 px)
      tester.view.physicalSize = const Size(1440, 900);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThreadStockTheme.light(),
          home: Builder(
            builder: (context) {
              final style = ThreadStockTypography.pageTitle(context);
              expect(style.fontSize, equals(30.0));
              expect(style.fontWeight, equals(FontWeight.w700));
              return const SizedBox();
            },
          ),
        ),
      );
    });

    testWidgets('All functional tokens use Inter sans-serif', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThreadStockTheme.light(),
          home: Builder(
            builder: (context) {
              final subtitle = ThreadStockTypography.pageSubtitle(context);
              expect(subtitle.fontSize, equals(15.0));
              expect(subtitle.fontWeight, equals(FontWeight.w400));
              expect(subtitle.height, equals(1.4));
              expect(subtitle.fontFamily, contains('Inter'));

              final section = ThreadStockTypography.sectionTitle(context);
              expect(section.fontSize, equals(17.0));
              expect(section.fontWeight, equals(FontWeight.w600));
              expect(section.fontFamily, contains('Inter'));

              final card = ThreadStockTypography.cardTitle(context);
              expect(card.fontSize, equals(15.5));
              expect(card.fontWeight, equals(FontWeight.w600));
              expect(card.fontFamily, contains('Inter'));

              final modal = ThreadStockTypography.modalTitle(context);
              expect(modal.fontSize, equals(22.0));
              expect(modal.fontWeight, equals(FontWeight.w700));
              expect(modal.fontFamily, contains('Inter'));

              final tableHeader = ThreadStockTypography.tableHeader(context);
              expect(tableHeader.fontSize, equals(12.0));
              expect(tableHeader.fontWeight, equals(FontWeight.w600));
              expect(tableHeader.fontFamily, contains('Inter'));

              final kpi = ThreadStockTypography.kpiNumber(context);
              expect(kpi.fontSize, equals(26.0));
              expect(kpi.fontWeight, equals(FontWeight.w700));
              expect(kpi.fontFamily, contains('Inter'));

              return const SizedBox();
            },
          ),
        ),
      );
    });

    test('Editorial display token uses Cormorant Garamond', () {
      final editorial = ThreadStockTypography.editorialDisplay(fontSize: 40);
      expect(editorial.fontFamily, contains('CormorantGaramond'));
      expect(editorial.fontSize, equals(40));
    });

    testWidgets(
      'ThreadStockTextStyles ThemeExtension is registered and accessible via context',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThreadStockTheme.light(),
            home: Builder(
              builder: (context) {
                final ext = context.threadStockText;
                expect(ext.pageTitle.fontFamily, contains('Inter'));
                expect(ext.pageTitle.fontSize, equals(30.0));
                expect(ext.pageTitle.fontWeight, equals(FontWeight.w700));

                expect(ext.pageSubtitle.fontFamily, contains('Inter'));
                expect(ext.sectionTitle.fontFamily, contains('Inter'));
                expect(ext.cardTitle.fontFamily, contains('Inter'));
                expect(ext.modalTitle.fontFamily, contains('Inter'));
                expect(ext.tableHeader.fontFamily, contains('Inter'));
                expect(ext.kpiNumber.fontFamily, contains('Inter'));

                return const SizedBox();
              },
            ),
          ),
        );
      },
    );
  });

  group('Global TextTheme & ThreadStockTheme Helpers', () {
    test('Light & Dark themes map functional headings to Inter', () {
      final lightTheme = ThreadStockTheme.light();
      expect(lightTheme.textTheme.headlineLarge?.fontFamily, contains('Inter'));
      expect(lightTheme.textTheme.headlineLarge?.fontSize, equals(30.0));
      expect(
        lightTheme.textTheme.headlineLarge?.fontWeight,
        equals(FontWeight.w700),
      );

      expect(
        lightTheme.textTheme.headlineMedium?.fontFamily,
        contains('Inter'),
      );
      expect(lightTheme.textTheme.titleLarge?.fontFamily, contains('Inter'));

      // Editorial remains Cormorant Garamond
      expect(
        lightTheme.textTheme.displayLarge?.fontFamily,
        contains('CormorantGaramond'),
      );
      expect(
        lightTheme.textTheme.displayMedium?.fontFamily,
        contains('CormorantGaramond'),
      );

      final darkTheme = ThreadStockTheme.dark();
      expect(darkTheme.textTheme.headlineLarge?.fontFamily, contains('Inter'));
      expect(darkTheme.textTheme.headlineMedium?.fontFamily, contains('Inter'));
      expect(darkTheme.textTheme.titleLarge?.fontFamily, contains('Inter'));
      expect(
        darkTheme.textTheme.displayLarge?.fontFamily,
        contains('CormorantGaramond'),
      );
    });

    test('ThreadStockTheme canonical helpers map to functional Inter', () {
      final pageTitleStyle = ThreadStockTheme.pageTitle();
      expect(pageTitleStyle.fontFamily, contains('Inter'));
      expect(pageTitleStyle.fontSize, equals(30.0));
      expect(pageTitleStyle.fontWeight, equals(FontWeight.w700));

      final kpiStyle = ThreadStockTheme.kpiValue();
      expect(kpiStyle.fontFamily, contains('Inter'));
      expect(kpiStyle.fontSize, equals(28.0));
      expect(kpiStyle.fontWeight, equals(FontWeight.w700));

      final cardHeadingStyle = ThreadStockTheme.cardHeading();
      expect(cardHeadingStyle.fontFamily, contains('Inter'));
      expect(cardHeadingStyle.fontSize, equals(16.0));
      expect(cardHeadingStyle.fontWeight, equals(FontWeight.w600));

      final chartTitleStyle = ThreadStockTheme.chartTitle();
      expect(chartTitleStyle.fontFamily, contains('Inter'));
      expect(chartTitleStyle.fontSize, equals(15.5));
      expect(chartTitleStyle.fontWeight, equals(FontWeight.w600));
    });
  });

  group('ThreadStockPageHeader Component', () {
    testWidgets('Renders title, subtitle, breadcrumb, and actions cleanly', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThreadStockTheme.light(),
          home: Scaffold(
            body: ThreadStockPageHeader(
              title: 'Inventory',
              subtitle: 'Viewing inventory across all active locations',
              breadcrumb: const Text('Catalog > Inventory'),
              actions: [
                ElevatedButton(
                  onPressed: () {},
                  child: const Text('Add Product'),
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('Inventory'), findsOneWidget);
      expect(
        find.text('Viewing inventory across all active locations'),
        findsOneWidget,
      );
      expect(find.text('Catalog > Inventory'), findsOneWidget);
      expect(find.text('Add Product'), findsOneWidget);

      final titleWidget = tester.widget<Text>(find.text('Inventory'));
      expect(titleWidget.style?.fontFamily, contains('Inter'));
      expect(titleWidget.style?.fontWeight, equals(FontWeight.w700));

      final subtitleWidget = tester.widget<Text>(
        find.text('Viewing inventory across all active locations'),
      );
      expect(subtitleWidget.style?.fontFamily, contains('Inter'));
      expect(subtitleWidget.style?.fontWeight, equals(FontWeight.w400));
    });

    testWidgets('Wraps actions cleanly without overflow on narrow screens', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(500, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MaterialApp(
          theme: ThreadStockTheme.light(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: ThreadStockPageHeader(
                title: 'Stock Transfers',
                subtitle: 'Manage cross-store cargo movements.',
                actions: [
                  ElevatedButton(
                    onPressed: () {},
                    child: const Text('New Transfer'),
                  ),
                  ElevatedButton(onPressed: () {}, child: const Text('Export')),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.text('Stock Transfers'), findsOneWidget);
      expect(find.text('New Transfer'), findsOneWidget);
      expect(find.text('Export'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
