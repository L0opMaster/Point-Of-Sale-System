/// A department an employee can belong to (`GET /api/departments`). An employee stores the department's NAME as text.
class Department {
  const Department({
    required this.id,
    required this.name,
    this.code,
    this.description,
    this.active = true,
  });

  factory Department.fromJson(final Map<String, dynamic> json) => Department(
        id: (json['id'] as num?)?.toInt() ?? 0,
        name: json['name'] as String? ?? '',
        code: json['code'] as String?,
        description: json['description'] as String?,
        active: json['active'] as bool? ?? true,
      );

  final int id;
  final String name;
  final String? code;
  final String? description;
  final bool active;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        if (code != null) 'code': code,
        if (description != null) 'description': description,
        'active': active,
      };
}

/// The body of `POST /api/departments`.
class DepartmentRequest {
  const DepartmentRequest({required this.name, this.code, this.description});

  final String name;
  final String? code;
  final String? description;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'name': name,
        if (code != null && code!.isNotEmpty) 'code': code,
        if (description != null && description!.isNotEmpty) 'description': description,
      };
}
