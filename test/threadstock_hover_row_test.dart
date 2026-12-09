import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/widgets/threadstock_hover_row.dart';

void main() {
  group('ThreadStockHoverRow Tests', () {
    testWidgets('renders child content at full opacity without layout shifts', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ThreadStockHoverRow(
              child: const Text(
                'Test Row Item',
                style: TextStyle(color: Colors.black),
              ),
            ),
          ),
        ),
      );

      expect(find.text('Test Row Item'), findsOneWidget);

      final animatedContainer = tester.widget<AnimatedContainer>(
        find.descendant(
          of: find.byType(ThreadStockHoverRow),
          matching: find.byType(AnimatedContainer),
        ),
      );

      final decoration = animatedContainer.decoration as BoxDecoration;
      // Default color before hover is transparent
      expect((decoration.color?.a ?? 1.0) * 255, 0);
      expect(animatedContainer.duration, const Duration(milliseconds: 150));
      expect(animatedContainer.curve, Curves.easeOut);
    });

    testWidgets(
      'hover activates subtle 4% warm gold tint and smoothly returns on exit',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 300,
                  height: 50,
                  child: ThreadStockHoverRow(child: const Text('Hover Me')),
                ),
              ),
            ),
          ),
        );

        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: Offset.zero);
        await tester.pump();

        // Move mouse over the row
        await gesture.moveTo(
          tester.getCenter(find.byType(ThreadStockHoverRow)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 160));

        final hoveredContainer = tester.widget<AnimatedContainer>(
          find.descendant(
            of: find.byType(ThreadStockHoverRow),
            matching: find.byType(AnimatedContainer),
          ),
        );

        final hoveredDecoration = hoveredContainer.decoration as BoxDecoration;
        final hoveredColor = hoveredDecoration.color!;
        // Should have warm gold champagne hue (0xFFC7A76B) with ~4% alpha (~10/255)
        expect((hoveredColor.r * 255.0).round(), 0xC7);
        expect((hoveredColor.g * 255.0).round(), 0xA7);
        expect((hoveredColor.b * 255.0).round(), 0x6B);
        expect((hoveredColor.a * 100).round(), 4);

        // Exit mouse
        await gesture.moveTo(const Offset(500, 500));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 160));

        final exitedContainer = tester.widget<AnimatedContainer>(
          find.descendant(
            of: find.byType(ThreadStockHoverRow),
            matching: find.byType(AnimatedContainer),
          ),
        );
        final exitedDecoration = exitedContainer.decoration as BoxDecoration;
        expect(((exitedDecoration.color?.a ?? 1.0) * 255).round(), 0);
      },
    );

    testWidgets(
      'selected state uses distinct 8% warm tint and single resolved 10% tone on hover (never stacks)',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 300,
                  height: 50,
                  child: ThreadStockHoverRow(
                    isSelected: true,
                    child: const Text('Selected Row'),
                  ),
                ),
              ),
            ),
          ),
        );

        // Check selected unhovered state (~8% opacity, never dark gray)
        var container = tester.widget<AnimatedContainer>(
          find.descendant(
            of: find.byType(ThreadStockHoverRow),
            matching: find.byType(AnimatedContainer),
          ),
        );
        var dec = container.decoration as BoxDecoration;
        expect((dec.color!.a * 100).round(), 8);

        // Hover over selected row -> should resolve to 10% (single resolved tone, not stacked 8+4=12)
        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: Offset.zero);
        await tester.pump();

        await gesture.moveTo(
          tester.getCenter(find.byType(ThreadStockHoverRow)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 160));

        container = tester.widget<AnimatedContainer>(
          find.descendant(
            of: find.byType(ThreadStockHoverRow),
            matching: find.byType(AnimatedContainer),
          ),
        );
        dec = container.decoration as BoxDecoration;
        expect((dec.color!.a * 100).round(), 10);
      },
    );

    testWidgets(
      'moving mouse from White / L to White / XL clears White / L immediately (only one row hovered at a time)',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  SizedBox(
                    height: 50,
                    width: 300,
                    child: ThreadStockHoverRow(
                      key: const ValueKey('row_L'),
                      rowId: 'row_L',
                      child: const Text('White / L'),
                    ),
                  ),
                  SizedBox(
                    height: 50,
                    width: 300,
                    child: ThreadStockHoverRow(
                      key: const ValueKey('row_XL'),
                      rowId: 'row_XL',
                      child: const Text('White / XL'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: Offset.zero);
        await tester.pump();

        // Hover over White / L
        await gesture.moveTo(tester.getCenter(find.text('White / L')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 160));

        final rowLBefore = tester.widget<AnimatedContainer>(
          find.descendant(
            of: find.byKey(const ValueKey('row_L')),
            matching: find.byType(AnimatedContainer),
          ),
        );
        final rowXLBefore = tester.widget<AnimatedContainer>(
          find.descendant(
            of: find.byKey(const ValueKey('row_XL')),
            matching: find.byType(AnimatedContainer),
          ),
        );

        // White / L is hovered (4%), White / XL is normal (0%)
        expect(
          ((rowLBefore.decoration as BoxDecoration).color!.a * 100).round(),
          4,
        );
        expect(
          (((rowXLBefore.decoration as BoxDecoration).color?.a ?? 0) * 100)
              .round(),
          0,
        );

        // Move directly to White / XL
        await gesture.moveTo(tester.getCenter(find.text('White / XL')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 160));

        final rowLAfter = tester.widget<AnimatedContainer>(
          find.descendant(
            of: find.byKey(const ValueKey('row_L')),
            matching: find.byType(AnimatedContainer),
          ),
        );
        final rowXLAfter = tester.widget<AnimatedContainer>(
          find.descendant(
            of: find.byKey(const ValueKey('row_XL')),
            matching: find.byType(AnimatedContainer),
          ),
        );

        // White / L is immediately cleared back to 0%! White / XL is now hovered (4%)!
        expect(
          (((rowLAfter.decoration as BoxDecoration).color?.a ?? 0) * 100)
              .round(),
          0,
        );
        expect(
          ((rowXLAfter.decoration as BoxDecoration).color!.a * 100).round(),
          4,
        );
      },
    );

    testWidgets('onTap triggers correctly on row tap', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ThreadStockHoverRow(
              onTap: () => tapped = true,
              child: const Text('Clickable Row'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Clickable Row'));
      expect(tapped, isTrue);
    });
  });
}
