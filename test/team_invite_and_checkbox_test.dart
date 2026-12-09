import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/settings/data/team_roles_repository.dart';
import 'package:threadstock/features/settings/presentation/widgets/team_access_view.dart';

void main() {
  const testBusinessId = '00000000-0000-4000-8000-000000000001';

  setUp(() {
    TeamRolesRepository.clearLocalOverridesForTesting();
    LocationRepository.clearTestingLocations();
    CurrentBusinessService.instance.setCurrentBusinessId(testBusinessId);
    AuthorizationService.instance.setPermissionsForTesting(
      permissions: {
        'team.view',
        'team.manage',
        'settings.view',
        'settings.manage',
      },
    );
  });

  tearDown(() {
    TeamRolesRepository.clearLocalOverridesForTesting();
    LocationRepository.clearTestingLocations();
    CurrentBusinessService.instance.setCurrentBusinessId(null);
    AuthorizationService.instance.resetForTesting();
  });

  group('Requirement 2 & 3: Phone Normalization & Validation', () {
    test(
      'Normalizes various raw Indian numbers into canonical E.164 format',
      () {
        expect(
          TeamAccessView.normalizePhoneNumber('+91', '9876543210'),
          equals('+919876543210'),
        );
        expect(
          TeamAccessView.normalizePhoneNumber('+91', '+91 98765 43210'),
          equals('+919876543210'),
        );
        expect(
          TeamAccessView.normalizePhoneNumber('+91', '09876543210'),
          equals('+919876543210'),
        );
        expect(
          TeamAccessView.normalizePhoneNumber('+91', '+919876543210'),
          equals('+919876543210'),
        );
        expect(
          TeamAccessView.normalizePhoneNumber('+91', '919876543210'),
          equals('+919876543210'),
        );
      },
    );

    test('Normalizes international phone numbers into E.164', () {
      expect(
        TeamAccessView.normalizePhoneNumber('+1', '(555) 234-5678'),
        equals('+15552345678'),
      );
      expect(
        TeamAccessView.normalizePhoneNumber('+44', '07911 123456'),
        equals('+447911123456'),
      );
      expect(
        TeamAccessView.normalizePhoneNumber('+971', '050 123 4567'),
        equals('+971501234567'),
      );
    });

    test(
      'Validates phone input correctly: optional when empty, strictly formatted when filled',
      () {
        expect(TeamAccessView.validatePhone('+91', ''), isNull);
        expect(TeamAccessView.validatePhone('+91', '   '), isNull);

        expect(TeamAccessView.validatePhone('+91', '9876543210'), isNull);
        expect(TeamAccessView.validatePhone('+91', '+91 98765 43210'), isNull);

        expect(TeamAccessView.validatePhone('+91', '12345'), isNotNull);
        expect(TeamAccessView.validatePhone('+91', 'abcdefghij'), isNotNull);
        expect(TeamAccessView.validatePhone('+1', '12'), isNotNull);
      },
    );
  });

  group(
    'Requirement 4 & 5: Team Member Record & Pending Invite Distinction',
    () {
      test('TeamMemberRecord persists phone number', () {
        const record = TeamMemberRecord(
          id: 'tm_1',
          fullName: 'Jane Doe',
          email: 'jane@example.com',
          roleName: 'Store Manager',
          locationName: 'All Locations',
          status: 'Invited',
          phone: '+919876543210',
        );

        expect(record.phone, equals('+919876543210'));
        expect(record.status, equals('Invited'));
      });

      test(
        'Migration file 050_team_invitations_mobile.sql exists for review',
        () {
          final migrationFile = File(
            'supabase/migrations/20261009010000_050_team_invitations_mobile.sql',
          );
          expect(migrationFile.existsSync(), isTrue);

          final content = migrationFile.readAsStringSync();
          expect(
            content.contains('ALTER TABLE public.business_invitations'),
            isTrue,
          );
          expect(content.contains('phone text'), isTrue);
          expect(content.contains('create_team_invitation'), isTrue);
          expect(content.contains('list_team_invitations'), isTrue);
        },
      );
    },
  );

  group('Requirement 10-15: Team Directory UI, Selection, Checkbox & Badges', () {
    testWidgets(
      'Header badge displays "1 active • 1 invited" instead of generic "2 members"',
      (tester) async {
        TeamRolesRepository.setTestingFixtures(
          members: [
            const TeamMemberRecord(
              id: 'tm_owner',
              fullName: 'Azhar Ahmed',
              email: 'azhar@threadstock.ai',
              roleName: 'Owner',
              locationName: 'All Locations',
              status: 'Active',
              phone: '+919876543210',
            ),
            const TeamMemberRecord(
              id: 'tm_invited',
              fullName: 'Jane Specialist',
              email: 'jane@threadstock.ai',
              roleName: 'Store Manager',
              locationName: 'All Locations',
              status: 'Invited',
              phone: '+919876543211',
            ),
          ],
        );

        await tester.binding.setSurfaceSize(const Size(1400, 900));
        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: TeamAccessView())),
        );
        await tester.pumpAndSettle();

        // Badge must explicitly distinguish active vs invited
        expect(find.text('1 active • 1 invited'), findsOneWidget);
        expect(find.text('2 members'), findsNothing);
      },
    );

    testWidgets(
      'Row checkbox toggles selection without opening member details, row click opens details without toggling checkbox',
      (tester) async {
        TeamRolesRepository.setTestingFixtures(
          members: [
            const TeamMemberRecord(
              id: 'tm_1',
              fullName: 'Active Owner',
              email: 'owner@example.com',
              roleName: 'Owner',
              locationName: 'All Locations',
              status: 'Active',
              phone: '+919876543210',
            ),
            const TeamMemberRecord(
              id: 'tm_2',
              fullName: 'Invited Manager',
              email: 'invited@example.com',
              roleName: 'Store Manager',
              locationName: 'All Locations',
              status: 'Invited',
              phone: '+919876543211',
            ),
          ],
        );

        await tester.binding.setSurfaceSize(const Size(1400, 900));
        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: TeamAccessView())),
        );
        await tester.pumpAndSettle();

        // Initially no rows selected, blank checkboxes
        expect(find.byIcon(Icons.check_box_outline_blank), findsWidgets);
        expect(find.textContaining('selected'), findsNothing);

        // 1. Click checkbox on 2nd row (Invited Manager)
        // Checkbox is inside the table row's InkWell
        final rowCheckboxes = find.byIcon(Icons.check_box_outline_blank);
        // Index 0 is table header, index 1 is row 1, index 2 is row 2
        await tester.tap(rowCheckboxes.at(2));
        await tester.pumpAndSettle();

        // 2nd row checkbox is now checked, bulk action bar appears
        expect(find.text('1 member selected'), findsOneWidget);
        expect(find.byIcon(Icons.check_box_rounded), findsOneWidget);

        // Member Details panel on the right should still show the 1st member (Active Owner),
        // because clicking the checkbox does NOT change row focus!
        expect(find.text('owner@example.com'), findsWidgets);

        // 2. Click 2nd row body (Invited Manager text)
        await tester.tap(find.text('Invited Manager'));
        await tester.pumpAndSettle();

        // Inspector now focuses Invited Manager
        expect(find.text('invited@example.com'), findsWidgets);
        // And selection remains 1 member selected
        expect(find.text('1 member selected'), findsOneWidget);

        // 3. Click the checkbox again on 2nd row to deselect
        final checkedBoxes = find.byIcon(Icons.check_box_rounded);
        await tester.tap(checkedBoxes.first);
        await tester.pumpAndSettle();

        // Deselected, bulk action bar disappears
        expect(find.textContaining('selected'), findsNothing);
      },
    );

    testWidgets(
      'Header checkbox supports unchecked, indeterminate, and checked states',
      (tester) async {
        TeamRolesRepository.setTestingFixtures(
          members: [
            const TeamMemberRecord(
              id: 'tm_1',
              fullName: 'Active Owner',
              email: 'owner@example.com',
              roleName: 'Owner',
              locationName: 'All Locations',
              status: 'Active',
            ),
            const TeamMemberRecord(
              id: 'tm_2',
              fullName: 'Invited Manager',
              email: 'invited@example.com',
              roleName: 'Store Manager',
              locationName: 'All Locations',
              status: 'Invited',
            ),
          ],
        );

        await tester.binding.setSurfaceSize(const Size(1400, 900));
        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: TeamAccessView())),
        );
        await tester.pumpAndSettle();

        // Initial state: Unchecked
        expect(
          find.byIcon(Icons.indeterminate_check_box_rounded),
          findsNothing,
        );

        // Select 1 of 2 rows
        final rowCheckboxes = find.byIcon(Icons.check_box_outline_blank);
        await tester.tap(rowCheckboxes.at(1)); // Row 1
        await tester.pumpAndSettle();

        // Header checkbox becomes INDETERMINATE
        expect(
          find.byIcon(Icons.indeterminate_check_box_rounded),
          findsOneWidget,
        );
        expect(find.text('1 member selected'), findsOneWidget);

        // Click the indeterminate header checkbox: selects all visible rows!
        await tester.tap(find.byIcon(Icons.indeterminate_check_box_rounded));
        await tester.pumpAndSettle();

        // Header is now fully checked
        expect(find.text('2 members selected'), findsOneWidget);

        // Click header checkbox again: deselects all rows!
        final headerChecked = find.byIcon(Icons.check_box_rounded).first;
        await tester.tap(headerChecked);
        await tester.pumpAndSettle();

        expect(find.textContaining('selected'), findsNothing);
      },
    );

    testWidgets(
      'Bulk action bar adapts actions between Invited vs Active members',
      (tester) async {
        TeamRolesRepository.setTestingFixtures(
          members: [
            const TeamMemberRecord(
              id: 'tm_1',
              fullName: 'Active Owner',
              email: 'owner@example.com',
              roleName: 'Owner',
              locationName: 'All Locations',
              status: 'Active',
            ),
            const TeamMemberRecord(
              id: 'tm_2',
              fullName: 'Invited Manager',
              email: 'invited@example.com',
              roleName: 'Store Manager',
              locationName: 'All Locations',
              status: 'Invited',
            ),
          ],
        );

        await tester.binding.setSurfaceSize(const Size(1400, 900));
        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: TeamAccessView())),
        );
        await tester.pumpAndSettle();

        // Select Invited row (index 2 in blank checkboxes list)
        final blankBoxes = find.byIcon(Icons.check_box_outline_blank);
        await tester.tap(blankBoxes.at(2));
        await tester.pumpAndSettle();

        expect(find.text('Resend unavailable'), findsOneWidget);
        expect(
          tester
              .widget<OutlinedButton>(
                find.widgetWithText(OutlinedButton, 'Copy Invite Link'),
              )
              .onPressed,
          isNull,
        );
        expect(find.text('Cancel Invitation'), findsOneWidget);

        // Clear selection
        await tester.tap(find.text('Clear selection'));
        await tester.pumpAndSettle();

        // Select Active row (index 1)
        final blankBoxes2 = find.byIcon(Icons.check_box_outline_blank);
        await tester.tap(blankBoxes2.at(1));
        await tester.pumpAndSettle();

        // This row has no actionable identity, and the other writes are unavailable.
        expect(find.text('Change Role'), findsOneWidget);
        for (final label in [
          'Change Role',
          'Location change unavailable',
          'Deactivation unavailable',
        ]) {
          expect(
            tester
                .widget<OutlinedButton>(
                  find.widgetWithText(OutlinedButton, label),
                )
                .onPressed,
            isNull,
          );
        }
        expect(find.text('Copy Invite Link'), findsNothing);
      },
    );

    testWidgets(
      'Empty role filter for Cashier shows "No Cashiers yet" and [Invite Member]',
      (tester) async {
        TeamRolesRepository.setTestingFixtures(
          members: [
            const TeamMemberRecord(
              id: 'tm_1',
              fullName: 'Active Owner',
              email: 'owner@example.com',
              roleName: 'Owner',
              locationName: 'All Locations',
              status: 'Active',
            ),
          ],
        );

        await tester.binding.setSurfaceSize(const Size(1400, 900));
        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: TeamAccessView())),
        );
        await tester.pumpAndSettle();

        // Click "Cashier" filter pill
        await tester.tap(find.text('Cashier'));
        await tester.pumpAndSettle();

        expect(find.text('No Cashiers yet'), findsOneWidget);
        expect(
          find.text('Invite someone to handle point-of-sale checkout.'),
          findsOneWidget,
        );
        expect(
          find.widgetWithText(ElevatedButton, 'Invite Member'),
          findsNWidgets(2),
        );
      },
    );

    testWidgets('Invited row popup disables copy without a confirmed link', (
      tester,
    ) async {
      TeamRolesRepository.setTestingFixtures(
        members: [
          const TeamMemberRecord(
            id: 'tm_active',
            fullName: 'Active Owner',
            email: 'owner@example.com',
            roleName: 'Owner',
            locationName: 'All Locations',
            status: 'Active',
          ),
          const TeamMemberRecord(
            id: 'tm_invited',
            fullName: 'Invited Manager',
            email: 'invited@example.com',
            roleName: 'Store Manager',
            locationName: 'All Locations',
            status: 'Invited',
          ),
        ],
      );

      await tester.binding.setSurfaceSize(const Size(1400, 900));
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: TeamAccessView())),
      );
      await tester.pumpAndSettle();

      // Find the two popup menus (3 dots)
      final popupMenus = find.byIcon(Icons.more_horiz_rounded);
      expect(popupMenus, findsNWidgets(2));

      // Open popup for 2nd row (Invited)
      await tester.tap(popupMenus.at(1));
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<PopupMenuItem<String>>(
              find.widgetWithText(PopupMenuItem<String>, 'Copy Invite Link'),
            )
            .enabled,
        isFalse,
      );
      expect(find.text('Resend unavailable'), findsOneWidget);
      expect(find.text('Cancel Invitation'), findsOneWidget);

      // Close menu by tapping outside
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      // Open popup for 1st row (Active)
      await tester.tap(popupMenus.at(0));
      await tester.pumpAndSettle();

      expect(find.text('Copy Invite Link'), findsNothing);
      for (final label in [
        'Edit Member unavailable',
        'Deactivate / Reactivate unavailable',
      ]) {
        expect(
          tester
              .widget<PopupMenuItem<String>>(
                find.widgetWithText(PopupMenuItem<String>, label).last,
              )
              .enabled,
          isFalse,
        );
      }
      expect(find.text('Change Role & Permissions'), findsWidgets);
    });

    testWidgets('Member Details inspector shows Phone when present', (
      tester,
    ) async {
      TeamRolesRepository.setTestingFixtures(
        members: [
          const TeamMemberRecord(
            id: 'tm_1',
            fullName: 'Owner With Phone',
            email: 'owner@phone.com',
            roleName: 'Owner',
            locationName: 'All Locations',
            status: 'Active',
            phone: '+919876543210',
          ),
        ],
      );

      await tester.binding.setSurfaceSize(const Size(1400, 900));
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: TeamAccessView())),
      );
      await tester.pumpAndSettle();

      // Member Details card on right must show the phone number
      expect(find.text('+919876543210'), findsOneWidget);
    });

    testWidgets(
      'Invited member details show unavailable resend and allow cancellation',
      (tester) async {
        TeamRolesRepository.setTestingFixtures(
          members: [
            const TeamMemberRecord(
              id: 'tm_1',
              fullName: 'Active Owner',
              email: 'owner@example.com',
              roleName: 'Owner',
              locationName: 'All Locations',
              status: 'Active',
              phone: '+919876543210',
            ),
            const TeamMemberRecord(
              id: 'tm_2',
              fullName: 'Invited Manager',
              email: 'invited@example.com',
              roleName: 'Store Manager',
              locationName: 'All Locations',
              status: 'Invited',
              phone: '+919876543211',
            ),
          ],
        );

        await tester.binding.setSurfaceSize(const Size(1400, 1200));
        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: TeamAccessView())),
        );
        await tester.pumpAndSettle();

        // Click row for Invited Manager to focus in Member Details panel
        await tester.tap(find.text('Invited Manager'));
        await tester.pumpAndSettle();

        // Must show invite actions
        expect(find.text('Copy Invite Link'), findsWidgets);
        expect(find.text('Resend unavailable'), findsWidgets);
        expect(find.text('Cancel Invite'), findsOneWidget);

        // Must NOT show Reactivate Member or Deactivate Member for invited person
        expect(find.text('Reactivate Member'), findsNothing);
        expect(find.text('Deactivate Member'), findsNothing);

        // Clicking Cancel Invite shows confirmation dialog
        await tester.ensureVisible(find.text('Cancel Invite'));
        await tester.tap(find.text('Cancel Invite'));
        await tester.pumpAndSettle();

        expect(find.text('Cancel invitation?'), findsOneWidget);
        expect(
          find.text(
            'invited@example.com will no longer be able to use this invitation link.',
          ),
          findsOneWidget,
        );
        expect(find.text('Keep Invitation'), findsOneWidget);
        expect(find.text('Cancel Invitation'), findsOneWidget);

        // Clicking Keep Invitation dismisses dialog
        await tester.tap(find.text('Keep Invitation'));
        await tester.pumpAndSettle();

        expect(find.text('Cancel invitation?'), findsNothing);
      },
    );
  });
}
