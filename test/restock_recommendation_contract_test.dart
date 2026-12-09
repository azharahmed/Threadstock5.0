import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/features/ai_studio/data/demand_forecast_repository.dart';
import 'package:threadstock/features/ai_studio/presentation/widgets/demand_forecast_view.dart';
import 'package:threadstock/features/insights/presentation/widgets/restock_recommendation_view.dart';

const _tenant = '10000000-0000-4000-8000-000000000001';
const _cedar = '20000000-0000-4000-8000-000000000001';
const _birch = '20000000-0000-4000-8000-000000000002';
const _user = User(
  id: '30000000-0000-4000-8000-000000000001',
  appMetadata: {},
  userMetadata: {},
  aud: 'authenticated',
  createdAt: '2026-01-01T00:00:00Z',
);

class _ForecastCall {
  _ForecastCall(this.businessId, this.locationId);
  final String? businessId, locationId;
  final result = Completer<DemandForecastSummary>();
}

class _ControlledForecast extends DemandForecastRepository {
  final calls = <_ForecastCall>[];

  @override
  Future<DemandForecastSummary> loadDemandForecast({
    String? locationId,
    String? businessId,
    DateTime? referenceDate,
  }) {
    final call = _ForecastCall(businessId, locationId);
    calls.add(call);
    return call.result.future;
  }
}

DemandForecastProductRow _row(String name, String risk) =>
    DemandForecastProductRow(
      name: name,
      sku: 'SKU-$name',
      currentStock: '3 units',
      forecastDemand: '15 units / 30d',
      incoming: '—',
      coverage: '6 days',
      riskLevel: risk,
      riskBg: Colors.white,
      riskColor: Colors.black,
      suggestedAction: 'Review replenishment',
    );

DemandForecastSummary _ready(List<DemandForecastProductRow> rows) =>
    DemandForecastSummary(
      state: ForecastUiState.loaded,
      isReady: true,
      productsRequiringAttention: rows,
    );

void _grant({
  Set<String> scopes = const {_cedar, _birch},
  Set<String> permissions = const {'insights.view', 'inventory.view'},
  bool all = false,
}) {
  AuthorizationService.instance.setPermissionsForTesting(
    businessId: _tenant,
    userId: _user.id,
    assignedLocationIds: scopes,
    permissions: permissions,
    locationScope: all ? 'all' : 'selected',
  );
}

void main() {
  late _ControlledForecast forecast;
  setUp(() {
    AppPreferencesService.resetForTesting();
    CurrentBusinessService.instance.setCurrentBusinessId(_tenant);
    CurrentBusinessService.instance.setSelectedLocation(_cedar);
    AuthService.instance.setAuthenticatedForTesting(
      user: _user,
      session: Session(
        accessToken: 'eyJhbGciOiJub25lIn0.eyJleHAiOjQxMDI0NDQ4MDB9.',
        tokenType: 'bearer',
        user: _user,
      ),
    );
    _grant();
    forecast = _ControlledForecast();
  });
  tearDown(() {
    AuthService.instance.resetForTesting();
    AuthorizationService.instance.resetForTesting();
    CurrentBusinessService.instance.clear();
    AppPreferencesService.resetForTesting();
  });
  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: RestockRecommendationView(repository: forecast)),
      ),
    );
  }

  testWidgets(
    'refresh replaces missing-history guidance with qualifying products',
    (tester) async {
      await open(tester);
      expect(forecast.calls.single.businessId, _tenant);
      expect(forecast.calls.single.locationId, _cedar);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      forecast.calls.single.result.complete(
        const DemandForecastSummary(
          state: ForecastUiState.insufficientData,
          readinessConditions: [
            ForecastReadinessCondition(
              title: 'History',
              isMet: false,
              details: 'Two active days observed',
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Two active days observed'), findsOneWidget);
      await tester.tap(find.text('Refresh Insights'));
      await tester.pump();
      expect(forecast.calls, hasLength(2));
      forecast.calls.last.result.complete(
        _ready([
          _row('Jacket', 'Critical'),
          _row('Scarf', 'Moderate'),
          _row('Bag', 'Adequate'),
        ]),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('SKU-Jacket'), findsOneWidget);
      expect(find.textContaining('SKU-Scarf'), findsOneWidget);
      expect(find.textContaining('SKU-Bag'), findsNothing);
      expect(find.text('Two active days observed'), findsNothing);
    },
  );

  testWidgets(
    'a late forecast from the previous store cannot replace the selected store',
    (tester) async {
      await open(tester);
      final first = forecast.calls.single;
      CurrentBusinessService.instance.setSelectedLocation(_birch);
      await tester.pump();
      expect(forecast.calls.last.locationId, _birch);
      forecast.calls.last.result.complete(_ready([_row('Birch', 'Critical')]));
      await tester.pumpAndSettle();
      first.result.complete(_ready([_row('Cedar', 'Critical')]));
      await tester.pumpAndSettle();
      expect(find.textContaining('SKU-Birch'), findsOneWidget);
      expect(find.textContaining('SKU-Cedar'), findsNothing);
    },
  );

  testWidgets('permission and store assignment both gate forecast reads', (
    tester,
  ) async {
    _grant(permissions: {'insights.view'});
    await open(tester);
    expect(forecast.calls, isEmpty);
    expect(find.textContaining('access'), findsOneWidget);
    _grant(scopes: {_birch});
    await tester.pump();
    expect(forecast.calls, isEmpty);
    CurrentBusinessService.instance.setSelectedLocation(_birch);
    await tester.pump();
    expect(forecast.calls.single.locationId, _birch);
    AuthService.instance.setUnauthenticatedForTesting();
    forecast.calls.single.result.complete(
      _ready([_row('Private', 'Critical')]),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('SKU-Private'), findsNothing);
    expect(forecast.calls, hasLength(1));
  });

  testWidgets('unresolved location differs from explicit all locations', (
    tester,
  ) async {
    _grant(all: true);
    CurrentBusinessService.instance.clearOperationalLocation();
    await open(tester);
    expect(forecast.calls, isEmpty);
    CurrentBusinessService.instance.setSelectedLocation('all');
    await tester.pump();
    expect(forecast.calls.single.locationId, isNull);
  });

  testWidgets('refresh recovers from an error and explains healthy stock', (
    tester,
  ) async {
    await open(tester);
    forecast.calls.single.result.completeError(StateError('Offline'));
    await tester.pumpAndSettle();
    expect(find.textContaining('could not be loaded'), findsOneWidget);
    await tester.tap(find.text('Refresh Insights'));
    await tester.pump();
    forecast.calls.last.result.complete(_ready([_row('Bag', 'Adequate')]));
    await tester.pumpAndSettle();
    expect(find.textContaining('No products currently'), findsOneWidget);
  });
}
