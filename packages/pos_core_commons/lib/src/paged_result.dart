/// Standardized paginated response envelope matching backend `PageResponse<T>`
/// (and Spring Data `Page<T>` where `content` is used instead of `items`).
class PagedResult<T> {
  const PagedResult({
    required this.items,
    required this.page,
    required this.size,
    required this.totalElements,
    required this.totalPages,
    required this.hasNext,
    required this.hasPrevious,
  });

  final List<T> items;
  final int page;
  final int size;
  final int totalElements;
  final int totalPages;
  final bool hasNext;
  final bool hasPrevious;

  /// 1-based display index of item at [indexInPage] (e.g. page 1, size 25 -> 26..50).
  int rowNumber(final int indexInPage) => (page * size) + indexInPage + 1;

  /// Parses either a `PageResponse` / Spring `Page` JSON map OR a legacy raw JSON list.
  static PagedResult<T> fromDynamic<T>(
    final dynamic raw,
    final T Function(Map<String, dynamic> json) fromItem, {
    final int fallbackPage = 0,
    final int fallbackSize = 25,
  }) {
    if (raw is List) {
      final parsed = [for (final e in raw) fromItem(Map<String, dynamic>.from(e as Map))];
      return PagedResult<T>(
        items: parsed,
        page: 0,
        size: parsed.isEmpty ? fallbackSize : parsed.length,
        totalElements: parsed.length,
        totalPages: parsed.isEmpty ? 0 : 1,
        hasNext: false,
        hasPrevious: false,
      );
    }
    final map = Map<String, dynamic>.from(raw as Map);
    final rawItems = (map['items'] ?? map['content'] ?? const <dynamic>[]) as List<dynamic>;
    final parsed = [for (final e in rawItems) fromItem(Map<String, dynamic>.from(e as Map))];
    final page = _toInt(map['page'] ?? map['number'], fallbackPage);
    final size = _toInt(map['size'], fallbackSize);
    final totalElements = _toInt(map['totalElements'], parsed.length);
    final computedTotalPages =
        totalElements == 0 ? 0 : (totalElements / (size <= 0 ? 1 : size)).ceil();
    final totalPages = _toInt(map['totalPages'], computedTotalPages);
    final hasNext = (map['hasNext'] as bool?) ?? (map['last'] is bool ? !(map['last'] as bool) : page + 1 < totalPages);
    final hasPrevious = (map['hasPrevious'] as bool?) ?? (map['first'] is bool ? !(map['first'] as bool) : page > 0);
    return PagedResult<T>(
      items: parsed,
      page: page,
      size: size,
      totalElements: totalElements,
      totalPages: totalPages,
      hasNext: hasNext,
      hasPrevious: hasPrevious,
    );
  }

  static int _toInt(final dynamic value, final int fallback) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim()) ?? fallback;
    return fallback;
  }
}
