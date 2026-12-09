// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/auth/auth_service.dart';
import '../../../../core/auth/authorization_service.dart';
import '../../../../core/business/current_business_service.dart';
import '../../../ai_studio/data/demand_forecast_repository.dart';

class RestockRecommendationView extends StatefulWidget {
  const RestockRecommendationView({
    super.key,
    this.onCreatePo,
    this.onDismiss,
    this.onRefresh,
    this.repository,
    this.onViewAllWarnings,
  });

  final VoidCallback? onCreatePo;
  final VoidCallback? onDismiss;
  final VoidCallback? onRefresh;
  final DemandForecastRepository? repository;
  final VoidCallback? onViewAllWarnings;

  @override
  State<RestockRecommendationView> createState() =>
      _RestockRecommendationViewState();
}

class _RestockRecommendationViewState extends State<RestockRecommendationView> {
  DemandForecastSummary? _summary;
  String? _message;
  bool _loading = false;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    CurrentBusinessService.instance.addListener(_load);
    AuthService.instance.addListener(_load);
    AuthorizationService.instance.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    CurrentBusinessService.instance.removeListener(_load);
    AuthService.instance.removeListener(_load);
    AuthorizationService.instance.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final request = ++_request;
    final business = CurrentBusinessService.instance;
    final access = AuthorizationService.instance;
    final session = AuthService.instance;
    final tenant = business.currentBusinessId;
    final selected = business.currentLocationId;
    final location = selected == 'all' ? null : selected;
    String? message;
    if (tenant == null ||
        !session.hasValidSessionAccess ||
        access.lastRefreshedUserId != session.currentUser?.id ||
        access.lastRefreshedBusinessId != tenant ||
        !access.can('insights.view') ||
        !access.can('inventory.view')) {
      message = 'Insights and inventory access are required to review stock.';
    } else if (business.currentInventoryLocationId == 'none' ||
        selected == 'none' ||
        (location == null
            ? !(access.isOwner || access.locationScope == 'all')
            : !access.hasLocationAccess(location, businessId: tenant))) {
      message = 'Select an assigned store to review its stock.';
    }
    setState(() {
      _message = message;
      _summary = null;
      _loading = message == null;
    });
    if (message != null) return;
    try {
      final result = await (widget.repository ?? DemandForecastRepository())
          .loadDemandForecast(businessId: tenant, locationId: location);
      if (!mounted || request != _request) return;
      setState(() {
        _loading = false;
        _summary = result;
        if (result.state == ForecastUiState.error)
          _message = 'Stock data could not be loaded. Try refreshing.';
      });
    } catch (_) {
      if (mounted && request == _request)
        setState(() {
          _loading = false;
          _message = 'Stock data could not be loaded. Try refreshing.';
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = _summary;
    final rows =
        result?.productsRequiringAttention
            .where(
              (row) =>
                  row.riskLevel == 'Critical' || row.riskLevel == 'Moderate',
            )
            .toList() ??
        [];
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      children: [
        _buildHeader(),
        const SizedBox(height: 24),
        if (_loading)
          const Center(child: CircularProgressIndicator())
        else if (_message != null)
          Text(_message!)
        else if (result != null) ...[
          if (result.cachedAt != null)
            Text('Saved forecast from ${result.cachedAt!.toLocal()}'),
          if (!result.isReady) ...[
            const Text('More history is needed to recommend stock.'),
            for (final condition in result.readinessConditions.where(
              (c) => !c.isMet,
            ))
              Text(condition.details),
          ] else if (rows.isEmpty)
            const Text('No products currently need replenishment review.')
          else
            for (final row in rows)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${row.name} · ${row.sku}'),
                subtitle: Text(
                  '${row.currentStock} available · ${row.coverage} of cover\n${row.suggestedAction}',
                ),
              ),
        ],
      ],
    );
  }

  Widget _buildHeader() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Restock Recommendation',
          style: GoogleFonts.inter(fontSize: 26, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        const Text(
          'Stock coverage based on recent demand and available units.',
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: _loading
              ? null
              : () {
                  widget.onRefresh?.call();
                  _load();
                },
          child: const Text('Refresh Insights'),
        ),
      ],
    );
  }
}
