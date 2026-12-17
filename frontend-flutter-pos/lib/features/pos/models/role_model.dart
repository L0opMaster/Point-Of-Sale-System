// ignore_for_file: public_member_api_docs, sort_constructors_first
class PermissionModel {
  final int id;
  final String name;
  final String? description;

  PermissionModel({required this.id, required this.name, this.description});

  factory PermissionModel.fromJson(Map<String, dynamic> json) {
    return PermissionModel(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: json['name'] as String? ?? '',
      description: json['description'] as String?,
    );
  }
}

/// What the signed-in user may do about roles (`GET /api/roles/access`): the server decides, so the app never looks at role names
/// of the CALLER. [editable] roles may have their permissions changed; [assignable] roles may be given to a user.
class RoleAccess {
  const RoleAccess({this.editable = const {}, this.assignable = const {}, this.lockedPermissions = const {}, this.known = false});

  final Set<String> editable;
  final Set<String> assignable;

  /// The permissions this caller may neither add to a role nor remove from one (only a system administrator hands them out): an editor shows
  /// them as they are and cannot move them, so a save never hits the server's refusal.
  final Set<String> lockedPermissions;

  /// False when the server did not answer (an older backend): the app then offers everything except OWNER and lets the server refuse.
  final bool known;

  bool canEdit(String role) => known ? editable.contains(role) : (role != 'OWNER' && role != 'SUPER_ADMIN');
  bool canAssign(String role) => known ? assignable.contains(role) : (role != 'OWNER' && role != 'SUPER_ADMIN');

  factory RoleAccess.fromJson(Map<String, dynamic> json) => RoleAccess(
        editable: ((json['editable'] as List?) ?? const []).map((e) => e.toString()).toSet(),
        assignable: ((json['assignable'] as List?) ?? const []).map((e) => e.toString()).toSet(),
        lockedPermissions: ((json['lockedPermissions'] as List?) ?? const []).map((e) => e.toString()).toSet(),
        known: true,
      );
}

/// One row of the role-change history (`GET /api/roles/audit`).
class RoleAuditEntry {
  const RoleAuditEntry({
    required this.id,
    required this.action,
    this.createdAt,
    this.roleName,
    this.permission,
    this.userEmail,
    this.changedBy,
    this.reason,
  });

  final int id;
  final String action; // GRANT, REVOKE, ASSIGN_ROLE, REMOVE_ROLE
  final DateTime? createdAt;
  final String? roleName;
  final String? permission;
  final String? userEmail;
  final String? changedBy;
  final String? reason;

  factory RoleAuditEntry.fromJson(Map<String, dynamic> json) => RoleAuditEntry(
        id: (json['id'] as num?)?.toInt() ?? 0,
        action: json['action']?.toString() ?? '',
        createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '')?.toLocal(),
        roleName: json['roleName'] as String?,
        permission: json['permission'] as String?,
        userEmail: json['userEmail'] as String?,
        changedBy: json['changedBy'] as String?,
        reason: json['reason'] as String?,
      );
}

class RoleModel {
  final int id;
  final String name;
  final List<PermissionModel> permissions;

  RoleModel({required this.id, required this.name, required this.permissions});

  factory RoleModel.fromJson(Map<String, dynamic> json) {
    return RoleModel(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: json['name'] as String? ?? '',
      permissions: (json['permissions'] as List<dynamic>?)
              ?.map((e) => PermissionModel.fromJson(e as Map<String, dynamic>))
              .toList() ??
          const [],
    );
  }
}
