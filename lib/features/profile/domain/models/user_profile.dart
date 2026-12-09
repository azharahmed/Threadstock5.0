import 'package:flutter/foundation.dart';

/// Domain model representing an authenticated user's profile in ThreadStock.
///
/// In Supabase PostgreSQL, profiles are tracked in public.profiles with fields:
/// - id (uuid, references auth.users.id)
/// - first_name (text)
/// - last_name (text)
/// - full_name (text)
/// - email (text)
/// - username (text)
/// - phone (text)
/// - avatar_url (text)
/// - created_at (timestamptz)
/// - updated_at (timestamptz)
@immutable
class UserProfile {
  const UserProfile({
    required this.id,
    this.firstName,
    this.lastName,
    this.fullName,
    this.email,
    this.username,
    this.phone,
    this.avatarUrl,
    this.createdAt,
    this.updatedAt,
    this.syncWarning,
  });

  final String id;
  final String? firstName;
  final String? lastName;
  final String? fullName;
  final String? email;
  final String? username;
  final String? phone;
  final String? avatarUrl;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String? syncWarning;

  /// User display name prioritizing fullName, then first+last, username, email prefix, or 'User'.
  String get displayName {
    if (fullName != null && fullName!.trim().isNotEmpty) {
      return fullName!.trim();
    }
    final combined = [firstName ?? '', lastName ?? '']
        .where((s) => s.trim().isNotEmpty)
        .join(' ');
    if (combined.isNotEmpty) {
      return combined;
    }
    if (username != null && username!.trim().isNotEmpty) {
      return username!.trim();
    }
    if (email != null && email!.trim().isNotEmpty) {
      return email!.split('@').first;
    }
    return 'User';
  }

  /// Two-letter uppercase initials for avatar display.
  String get initials {
    final fn = firstName?.trim() ?? '';
    final ln = lastName?.trim() ?? '';
    if (fn.isNotEmpty && ln.isNotEmpty) {
      return '${fn[0]}${ln[0]}'.toUpperCase();
    }

    final dn = displayName.trim();
    final parts = dn.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.length >= 2) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    } else if (parts.isNotEmpty && parts[0].isNotEmpty) {
      return parts[0].substring(0, parts[0].length >= 2 ? 2 : 1).toUpperCase();
    }

    return 'TS';
  }

  UserProfile copyWith({
    String? id,
    String? firstName,
    String? lastName,
    String? fullName,
    String? email,
    String? username,
    String? phone,
    String? avatarUrl,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? syncWarning,
  }) {
    return UserProfile(
      id: id ?? this.id,
      firstName: firstName ?? this.firstName,
      lastName: lastName ?? this.lastName,
      fullName: fullName ?? this.fullName,
      email: email ?? this.email,
      username: username ?? this.username,
      phone: phone ?? this.phone,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      syncWarning: syncWarning ?? this.syncWarning,
    );
  }

  factory UserProfile.fromMap(
    Map<String, dynamic> map, {
    String? authEmail,
    String? authPhone,
    String? syncWarning,
  }) {
    final rawCreatedAt = map['created_at'];
    final rawUpdatedAt = map['updated_at'];

    return UserProfile(
      id: (map['id'] ?? '').toString(),
      firstName: map['first_name'] as String?,
      lastName: map['last_name'] as String?,
      fullName: map['full_name'] as String?,
      email: (map['email'] as String?) ?? authEmail,
      username: map['username'] as String?,
      phone: map.containsKey('phone')
          ? (map['phone'] as String?)
          : authPhone,
      avatarUrl: map['avatar_url'] as String?,
      createdAt: rawCreatedAt != null
          ? DateTime.tryParse(rawCreatedAt.toString())
          : null,
      updatedAt: rawUpdatedAt != null
          ? DateTime.tryParse(rawUpdatedAt.toString())
          : null,
      syncWarning: syncWarning,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'first_name': firstName,
      'last_name': lastName,
      'full_name': fullName,
      'email': email,
      'username': username,
      'phone': phone,
      'avatar_url': avatarUrl,
      'created_at': createdAt?.toIso8601String(),
      'updated_at': updatedAt?.toIso8601String(),
    };
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UserProfile &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          firstName == other.firstName &&
          lastName == other.lastName &&
          fullName == other.fullName &&
          email == other.email &&
          username == other.username &&
          phone == other.phone &&
          avatarUrl == other.avatarUrl;

  @override
  int get hashCode =>
      id.hashCode ^
      firstName.hashCode ^
      lastName.hashCode ^
      fullName.hashCode ^
      email.hashCode ^
      username.hashCode ^
      phone.hashCode ^
      avatarUrl.hashCode;
}
