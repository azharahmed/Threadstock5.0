import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/business/domain/models/business.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';
import 'package:threadstock/features/sales/domain/models/customer.dart';
import 'package:threadstock/features/sales/presentation/active_sale_session.dart';
import 'package:threadstock/features/sales/presentation/widgets/new_sale_view.dart';

void main() {
  const testBizId = 'biz-smart-enter-1';

  setUp(() {
    SalesRepository.clearLocalSalesForTesting();
    SalesRepository.clearLocalCustomersForTesting();
    ActiveSaleSession.instance.clear();
    CurrentBusinessService.instance.clear();

    final business = Business(
      id: testBizId,
      ownerUserId: 'user-1',
      legalName: 'ThreadStock Apparel',
      businessType: 'Retail',
      countryCode: 'IN',
      currencyCode: 'INR',
      locationRange: '1',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    CurrentBusinessService.instance.setCurrentBusiness(business);

    // Existing customer for exact match tests
    SalesRepository.addLocalCustomerForTesting(
      Customer(
        id: 'cust-vip-1',
        businessId: testBizId,
        name: 'Existing Azhar',
        email: 'azhar.vip@threadstock.com',
        phone: '+919988776655',
        createdAt: DateTime.now(),
      ),
    );
  });

  group('THREADSTOCK — ATTACH CUSTOMER ENTER-KEY SMART CREATE FLOW', () {
    testWidgets(
      'Test 1: 9986645729 + Enter -> opens create panel, Phone=9986645729, Name focused, button disabled',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 900));
        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: NewSaleView())),
        );
        await tester.pumpAndSettle();

        // Open Attach Customer dialog
        await tester.tap(find.text('Attach Customer...'));
        await tester.pumpAndSettle();
        expect(find.text('Attach Customer'), findsOneWidget);

        final searchField = find.byKey(const Key('customer_search_field'));

        // Type 9986645729 and submit with Enter
        await tester.enterText(searchField, '9986645729');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();

        // Verify create panel is automatically opened
        final nameField = find.byKey(const Key('customer_name_field'));
        final phoneField = find.byKey(const Key('customer_phone_field'));
        final emailField = find.byKey(const Key('customer_email_field'));

        expect(nameField, findsOneWidget);
        expect(phoneField, findsOneWidget);
        expect(emailField, findsOneWidget);

        final nameCtrl = (tester.widget(nameField) as TextField).controller;
        final phoneCtrl = (tester.widget(phoneField) as TextField).controller;
        final emailCtrl = (tester.widget(emailField) as TextField).controller;

        expect(
          phoneCtrl?.text,
          '9986645729',
          reason: 'Phone must be prefilled with search query',
        );
        expect(
          nameCtrl?.text,
          isEmpty,
          reason: 'Full Name must be empty (NOT populated with phone)',
        );
        expect(emailCtrl?.text, isEmpty, reason: 'Email must be empty');

        // Verify Full Name has focus
        final nameFocus = (tester.widget(nameField) as TextField).focusNode;
        expect(
          nameFocus?.hasFocus,
          isTrue,
          reason: 'Full Name must be focused',
        );

        // Verify Create & Attach button is disabled because name is empty
        final createBtn = tester.widget<ElevatedButton>(
          find.byKey(const Key('create_and_attach_customer_button')),
        );
        expect(
          createBtn.onPressed,
          isNull,
          reason: 'Button must be disabled when Full Name is empty',
        );

        // Enter Full Name and press Enter to trigger Create & Attach
        await tester.enterText(nameField, 'Azhar New');
        await tester.pumpAndSettle();

        final enabledBtn = tester.widget<ElevatedButton>(
          find.byKey(const Key('create_and_attach_customer_button')),
        );
        expect(
          enabledBtn.onPressed,
          isNotNull,
          reason: 'Button must be enabled once Full Name is provided',
        );

        await tester.testTextInput.receiveAction(TextInputAction.next);
        await tester.pumpAndSettle();

        // Dialog is dismissed and Azhar New is attached
        expect(find.text('Azhar New'), findsOneWidget);
      },
    );

    testWidgets(
      'Test 2: azhar@example.com + Enter -> Email populated, Name empty, Full Name focused',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 900));
        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: NewSaleView())),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Attach Customer...'));
        await tester.pumpAndSettle();

        final searchField = find.byKey(const Key('customer_search_field'));
        await tester.enterText(searchField, 'azhar@example.com');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();

        final nameField = find.byKey(const Key('customer_name_field'));
        final phoneField = find.byKey(const Key('customer_phone_field'));
        final emailField = find.byKey(const Key('customer_email_field'));

        final nameCtrl = (tester.widget(nameField) as TextField).controller;
        final phoneCtrl = (tester.widget(phoneField) as TextField).controller;
        final emailCtrl = (tester.widget(emailField) as TextField).controller;

        expect(emailCtrl?.text, 'azhar@example.com');
        expect(nameCtrl?.text, isEmpty);
        expect(phoneCtrl?.text, isEmpty);

        final nameFocus = (tester.widget(nameField) as TextField).focusNode;
        expect(
          nameFocus?.hasFocus,
          isTrue,
          reason: 'Full Name must be focused on email input',
        );
      },
    );

    testWidgets(
      'Test 3: Azhar Ahmed + Enter -> Full Name populated, Phone empty, Phone focused',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 900));
        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: NewSaleView())),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Attach Customer...'));
        await tester.pumpAndSettle();

        final searchField = find.byKey(const Key('customer_search_field'));
        await tester.enterText(searchField, 'Azhar Ahmed');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();

        final nameField = find.byKey(const Key('customer_name_field'));
        final phoneField = find.byKey(const Key('customer_phone_field'));
        final emailField = find.byKey(const Key('customer_email_field'));

        final nameCtrl = (tester.widget(nameField) as TextField).controller;
        final phoneCtrl = (tester.widget(phoneField) as TextField).controller;
        final emailCtrl = (tester.widget(emailField) as TextField).controller;

        expect(nameCtrl?.text, 'Azhar Ahmed');
        expect(phoneCtrl?.text, isEmpty);
        expect(emailCtrl?.text, isEmpty);

        final phoneFocus = (tester.widget(phoneField) as TextField).focusNode;
        expect(
          phoneFocus?.hasFocus,
          isTrue,
          reason: 'Phone must be focused on name input',
        );

        // Create button is already enabled since name is valid
        final createBtn = tester.widget<ElevatedButton>(
          find.byKey(const Key('create_and_attach_customer_button')),
        );
        expect(createBtn.onPressed, isNotNull);
      },
    );

    testWidgets(
      'Test 4: +919986645729 input normalizes to ISD +91 and phone 9986645729',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 900));
        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: NewSaleView())),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Attach Customer...'));
        await tester.pumpAndSettle();

        final searchField = find.byKey(const Key('customer_search_field'));
        await tester.enterText(searchField, '+919986645729');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();

        final phoneField = find.byKey(const Key('customer_phone_field'));
        final phoneCtrl = (tester.widget(phoneField) as TextField).controller;

        expect(
          phoneCtrl?.text,
          '9986645729',
          reason: 'Phone must parse out local number',
        );
        expect(
          find.text('+91 IN'),
          findsOneWidget,
          reason: 'ISD +91 selector must be active',
        );
      },
    );

    testWidgets(
      'Test 5: existing phone + Enter -> existing customer attaches immediately',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 900));
        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: NewSaleView())),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Attach Customer...'));
        await tester.pumpAndSettle();

        final searchField = find.byKey(const Key('customer_search_field'));
        // Search the existing customer's phone
        await tester.enterText(searchField, '9988776655');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();

        // Existing customer attached directly, dialog popped
        expect(find.byKey(const Key('customer_name_field')), findsNothing);
        expect(find.text('Existing Azhar'), findsOneWidget);
      },
    );

    testWidgets(
      'Test 6: duplicate create -> blocked, shows Customer already exists and Attach Existing Customer',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 900));
        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: NewSaleView())),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Attach Customer...'));
        await tester.pumpAndSettle();

        // Enter search for new person
        final searchField = find.byKey(const Key('customer_search_field'));
        await tester.enterText(searchField, 'Brand New Customer');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();

        // Enter existing phone number
        final phoneField = find.byKey(const Key('customer_phone_field'));
        await tester.enterText(phoneField, '9988776655');
        await tester.pumpAndSettle();

        // Submit via Enter on phone field
        await tester.testTextInput.receiveAction(TextInputAction.next);
        await tester.pumpAndSettle();

        // Duplicate alert
        expect(
          find.byKey(const Key('customer_duplicate_alert')),
          findsOneWidget,
        );
        expect(find.text('Customer already exists'), findsOneWidget);
        expect(
          find.byKey(const Key('attach_duplicate_customer_button')),
          findsOneWidget,
        );
        expect(find.text('Attach Existing Customer'), findsOneWidget);

        // Attach existing customer
        await tester.tap(
          find.byKey(const Key('attach_duplicate_customer_button')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Existing Azhar'), findsOneWidget);
      },
    );

    testWidgets(
      'Test 7: Walk-in is not automatically attached on empty or unknown search',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 900));
        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: NewSaleView())),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Attach Customer...'));
        await tester.pumpAndSettle();

        final searchField = find.byKey(const Key('customer_search_field'));
        // Press enter on empty search
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();

        // Dialog stays open, no walk-in attached
        expect(find.text('Attach Customer'), findsOneWidget);

        // Enter random unknown phone
        await tester.enterText(searchField, '9123456780');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();

        // Create form opens instead of walk-in
        expect(find.byKey(const Key('customer_name_field')), findsOneWidget);
      },
    );

    testWidgets(
      'Test 8: Escape key closes create form first, then closes dialog on second Escape',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 900));
        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: NewSaleView())),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Attach Customer...'));
        await tester.pumpAndSettle();

        final searchField = find.byKey(const Key('customer_search_field'));
        await tester.enterText(searchField, '9986645729');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();

        // Create form is open
        expect(find.byKey(const Key('customer_name_field')), findsOneWidget);

        // Press Escape
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();

        // Create form is closed, dialog is still open
        expect(find.byKey(const Key('customer_name_field')), findsNothing);
        expect(find.text('Attach Customer'), findsOneWidget);

        // Press Escape again
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();

        // Dialog is closed
        expect(find.text('Attach Customer'), findsNothing);
      },
    );
  });
}
