import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';

/// Binds a POS widget test to an in-memory authenticated actor and one business.
void authenticatePosTestActor({
  required String userId,
  required String businessId,
  bool isOwner = true,
  Set<String>? permissions,
  Set<String>? assignedLocationIds,
}) {
  final user = User(
    id: userId,
    aud: 'authenticated',
    appMetadata: const {},
    userMetadata: const {},
    createdAt: '2026-01-01T00:00:00Z',
  );
  final claims = base64Url
      .encode(utf8.encode(jsonEncode({'sub': userId, 'exp': 4102444800})))
      .replaceAll('=', '');
  AuthService.instance.setAuthenticatedForTesting(
    user: user,
    session: Session(
      accessToken: 'e30.$claims.mock',
      tokenType: 'bearer',
      user: user,
    ),
  );
  AuthorizationService.instance.setPermissionsForTesting(
    isOwner: isOwner,
    permissions: permissions,
    locationScope: isOwner ? 'all' : 'selected',
    assignedLocationIds: assignedLocationIds,
    userId: userId,
    businessId: businessId,
  );
}

void resetPosTestActor() {
  AuthService.instance.resetForTesting();
  AuthorizationService.instance.resetForTesting();
}
