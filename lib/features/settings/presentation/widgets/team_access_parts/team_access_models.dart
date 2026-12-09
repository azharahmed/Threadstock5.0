// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../team_access_view.dart';

class MemberItem {
  MemberItem({
    required this.name,
    required this.email,
    required this.role,
    required this.location,
    required this.status,
    required this.avatarAsset,
    this.isCurrentUser = false,
    this.isSelected = false,
    required this.systemRole,
    required this.primaryNode,
    required this.phone,
    required this.joinedOn,
    required this.permissions,
    this.id,
    this.userId,
    this.roleId,
    this.grantsVerified = false,
    this.operationalAccess,
  });

  String? id;
  String? userId;
  String? roleId;
  String name;
  final String email;
  String role;
  String location;
  String status;
  final String avatarAsset;
  final bool isCurrentUser;
  bool isSelected;
  String systemRole;
  String primaryNode;
  String phone;
  final String joinedOn;
  List<PermissionItem> permissions;
  bool grantsVerified;
  final String? operationalAccess;

  bool get isInvitation =>
      status.toLowerCase() == 'invited' || status.toLowerCase() == 'pending';
}

class PermissionItem {
  const PermissionItem({
    required this.title,
    required this.subtitle,
    required this.icon,
  });

  final String title;
  final String subtitle;
  final IconData icon;
}
