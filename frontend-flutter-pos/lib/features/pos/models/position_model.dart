/// A job position (`GET /api/positions`), optionally tied to a department. An employee stores the position's TITLE as text.
class Position {
  const Position({
    required this.id,
    required this.title,
    this.code,
    this.departmentId,
    this.departmentName,
    this.description,
    this.active = true,
  });

  factory Position.fromJson(final Map<String, dynamic> json) => Position(
        id: (json['id'] as num?)?.toInt() ?? 0,
        title: json['title'] as String? ?? '',
        code: json['code'] as String?,
        departmentId: (json['departmentId'] as num?)?.toInt(),
        departmentName: json['departmentName'] as String?,
        description: json['description'] as String?,
        active: json['active'] as bool? ?? true,
      );

  final int id;
  final String title;
  final String? code;
  final int? departmentId;
  final String? departmentName;
  final String? description;
  final bool active;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'title': title,
        if (code != null) 'code': code,
        if (departmentId != null) 'departmentId': departmentId,
        if (departmentName != null) 'departmentName': departmentName,
        if (description != null) 'description': description,
        'active': active,
      };
}

/// The body of `POST /api/positions`.
class PositionRequest {
  const PositionRequest({required this.title, this.code, this.departmentId, this.description});

  final String title;
  final String? code;
  final int? departmentId;
  final String? description;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'title': title,
        if (code != null && code!.isNotEmpty) 'code': code,
        if (departmentId != null) 'departmentId': departmentId,
        if (description != null && description!.isNotEmpty) 'description': description,
      };
}
