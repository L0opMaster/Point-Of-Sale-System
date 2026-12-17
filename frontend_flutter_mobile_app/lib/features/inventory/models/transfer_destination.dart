/// A store a transfer can send stock to, as `GET /api/stores/destinations` returns it: the id and the name, nothing
/// else. It says nothing about whether the signed-in user may USE the store - that is [PermittedStore]'s job.
class TransferDestination {
  const TransferDestination({required this.id, required this.name});

  factory TransferDestination.fromJson(final Object? json) {
    final map = json as Map<String, dynamic>;
    return TransferDestination(
      id: (map['id'] as num).toInt(),
      name: map['name'] as String,
    );
  }

  final int id;
  final String name;
}
