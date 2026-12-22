import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../core/auth/session_provider.dart';
import '../../core/stores/store_scope.dart';
import '../../core/widgets/data_view.dart';
import '../../core/widgets/pagination_bar.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;

class AuditLogItem {
  const AuditLogItem({
    required this.id,
    required this.scope,
    this.sourceApp,
    this.actorEmail,
    this.actorName,
    this.actorRole,
    this.storeId,
    this.ipAddress,
    this.httpMethod,
    this.requestPath,
    this.statusCode,
    required this.action,
    required this.entity,
    this.entityId,
    this.summary,
    this.beforeJson,
    this.afterJson,
    this.createdAt,
  });

  factory AuditLogItem.fromJson(final Map<String, dynamic> j) => AuditLogItem(
        id: (j['id'] as num?)?.toInt() ?? 0,
        scope: (j['scope'] as String?) ?? 'CLIENT',
        sourceApp: j['sourceApp'] as String?,
        actorEmail: j['actorEmail'] as String?,
        actorName: j['actorName'] as String?,
        actorRole: j['actorRole'] as String?,
        storeId: (j['storeId'] as num?)?.toInt(),
        ipAddress: j['ipAddress'] as String?,
        httpMethod: j['httpMethod'] as String?,
        requestPath: j['requestPath'] as String?,
        statusCode: (j['statusCode'] as num?)?.toInt(),
        action: (j['action'] as String?) ?? '',
        entity: (j['entity'] as String?) ?? '',
        entityId: j['entityId']?.toString(),
        summary: j['summary'] as String?,
        beforeJson: j['beforeJson'] as String?,
        afterJson: j['afterJson'] as String?,
        createdAt: DateTime.tryParse('${j['createdAt'] ?? ''}')?.toLocal(),
      );

  final int id;
  final String scope;
  final String? sourceApp;
  final String? actorEmail;
  final String? actorName;
  final String? actorRole;
  final int? storeId;
  final String? ipAddress;
  final String? httpMethod;
  final String? requestPath;
  final int? statusCode;
  final String action;
  final String entity;
  final String? entityId;
  final String? summary;
  final String? beforeJson;
  final String? afterJson;
  final DateTime? createdAt;
}

class _AuditQuery {
  const _AuditQuery({
    required this.platformMode,
    required this.scope,
    required this.httpMethod,
    required this.sourceApp,
    required this.q,
    required this.page,
    required this.size,
    this.storeId,
  });

  final bool platformMode;
  final String scope;
  final String httpMethod;
  final String sourceApp;
  final String q;
  final int page;
  final int size;
  final int? storeId;

  @override
  bool operator ==(Object other) =>
      other is _AuditQuery &&
      other.platformMode == platformMode &&
      other.scope == scope &&
      other.httpMethod == httpMethod &&
      other.sourceApp == sourceApp &&
      other.q == q &&
      other.page == page &&
      other.size == size &&
      other.storeId == storeId;

  @override
  int get hashCode => Object.hash(platformMode, scope, httpMethod, sourceApp, q, page, size, storeId);
}

/// Auto-disposed provider: only fetches when the Audit Log screen is open; cancels in-flight HTTP call on close.
final _auditLogsProvider = FutureProvider.autoDispose.family<PagedResult<AuditLogItem>, _AuditQuery>((ref, query) async {
  final cancelToken = CancelToken();
  ref.onDispose(cancelToken.cancel);
  final dio = ref.watch(authServiceProvider).client;
  final path = query.platformMode ? '/api/platform/audit-logs' : '/api/audit-logs';
  final resp = await dio.get<Map<String, dynamic>>(
    path,
    cancelToken: cancelToken,
    queryParameters: {
      if (query.storeId != null) 'storeId': query.storeId,
      if (query.platformMode && query.scope != 'ALL') 'scope': query.scope,
      if (query.httpMethod != 'ALL') 'httpMethod': query.httpMethod,
      if (query.sourceApp != 'ALL') 'sourceApp': query.sourceApp,
      if (query.q.trim().isNotEmpty) 'q': query.q.trim(),
      'page': query.page,
      'size': query.size,
    },
  );
  return PagedResult.fromDynamic(resp.data ?? const {}, AuditLogItem.fromJson);
});

/// Two-tier Audit Log screen:
/// - [platformMode] = true -> SUPER_ADMIN Platform Audit Log (`/api/platform/audit-logs`, PLATFORM + CLIENT)
/// - [platformMode] = false -> Client Activity Audit Log (`/api/audit-logs`, CLIENT only, gated by `AUDIT_LOGS` module)
class AuditLogScreen extends ConsumerStatefulWidget {
  const AuditLogScreen({super.key, this.platformMode = false});

  final bool platformMode;

  @override
  ConsumerState<AuditLogScreen> createState() => _AuditLogScreenState();
}

class _AuditLogScreenState extends ConsumerState<AuditLogScreen> {
  final TextEditingController _search = TextEditingController();
  String _scope = 'ALL';
  String _method = 'ALL';
  String _app = 'ALL';
  int _page = 0;
  int _size = 25;

  static const List<String> _methods = ['ALL', 'GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'EVENT'];
  static const List<String> _apps = ['ALL', ...ClientAppIdentity.allApps];

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  _AuditQuery get _query {
    final storeParam = ref.read(storeQueryProvider)['storeId'];
    final int? storeId = !widget.platformMode && storeParam is int ? storeParam : null;
    return _AuditQuery(
      platformMode: widget.platformMode,
      scope: _scope,
      httpMethod: _method,
      sourceApp: _app,
      q: _search.text,
      page: _page,
      size: _size,
      storeId: storeId,
    );
  }

  Color _methodColor(String? m, ColorScheme scheme) => switch ((m ?? '').toUpperCase()) {
        'GET' => Colors.blue.shade700,
        'POST' => Colors.green.shade700,
        'PUT' || 'PATCH' => Colors.orange.shade800,
        'DELETE' => scheme.error,
        _ => scheme.primary,
      };

  void _showDetail(AuditLogItem item) {
    showDialog<void>(
      context: context,
      builder: (c) => HeaderedAlertDialog(
        title: Text('${item.httpMethod ?? 'DOMAIN'} · ${item.action} (${item.entity})'),
        content: SizedBox(
          width: 620,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Time: ${item.createdAt ?? '—'}'),
                Text('Scope: ${item.scope}  |  App: ${item.sourceApp ?? '—'}  |  Status: ${item.statusCode ?? '—'}'),
                Text('Actor: ${item.actorEmail ?? 'anonymous'} (${item.actorRole ?? '—'})  |  IP: ${item.ipAddress ?? '—'}'),
                if (item.requestPath != null) Text('Path: ${item.requestPath}'),
                if (item.summary != null) ...[const SizedBox(height: 8), Text('Summary: ${item.summary}')],
                if (item.beforeJson != null) ...[
                  const SizedBox(height: 12),
                  const Text('Before JSON:', style: TextStyle(fontWeight: FontWeight.w600)),
                  SelectableText(item.beforeJson!, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
                ],
                if (item.afterJson != null) ...[
                  const SizedBox(height: 12),
                  const Text('After JSON:', style: TextStyle(fontWeight: FontWeight.w600)),
                  SelectableText(item.afterJson!, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Close')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (!widget.platformMode) {
      ref.listen<StoreSelection>(storeSelectionProvider, (prev, next) {
        if (prev != next && _page != 0) {
          setState(() => _page = 0);
        }
      });
      ref.watch(storeQueryProvider);
    }
    final asyncPage = ref.watch(_auditLogsProvider(_query));

    final filters = <Widget>[
      SizedBox(
        width: 260,
        child: TextField(
          key: const ValueKey('audit-search'),
          controller: _search,
          onSubmitted: (_) => setState(() => _page = 0),
          decoration: InputDecoration(
            isDense: true,
            border: const OutlineInputBorder(),
            prefixIcon: const Icon(Icons.search),
            hintText: 'Search actor, path, action...',
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.clear, size: 18),
                    onPressed: () {
                      _search.clear();
                      setState(() => _page = 0);
                    },
                  ),
          ),
        ),
      ),
      if (widget.platformMode)
        SizedBox(
          width: 150,
          child: DropdownButtonFormField<String>(
            initialValue: _scope,
            isDense: true,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Scope', border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(value: 'ALL', child: Text('All Scopes', overflow: TextOverflow.ellipsis)),
              DropdownMenuItem(value: 'PLATFORM', child: Text('PLATFORM', overflow: TextOverflow.ellipsis)),
              DropdownMenuItem(value: 'CLIENT', child: Text('CLIENT', overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) => setState(() {
              _scope = v ?? 'ALL';
              _page = 0;
            }),
          ),
        ),
      SizedBox(
        width: 150,
        child: DropdownButtonFormField<String>(
          initialValue: _method,
          isDense: true,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Trigger', border: OutlineInputBorder()),
          items: [
            for (final m in _methods)
              DropdownMenuItem(value: m, child: Text(m == 'ALL' ? 'All Triggers' : m, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => setState(() {
            _method = v ?? 'ALL';
            _page = 0;
          }),
        ),
      ),
      SizedBox(
        width: 210,
        child: DropdownButtonFormField<String>(
          initialValue: _app,
          isDense: true,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Source App', border: OutlineInputBorder()),
          items: [
            for (final a in _apps)
              DropdownMenuItem(value: a, child: Text(a == 'ALL' ? 'All Apps' : a, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => setState(() {
            _app = v ?? 'ALL';
            _page = 0;
          }),
        ),
      ),
    ];

    final actions = <Widget>[
      IconButton(
        tooltip: 'Refresh',
        icon: const Icon(Icons.refresh),
        onPressed: () => ref.invalidate(_auditLogsProvider(_query)),
      ),
    ];

    return asyncPage.when(
      skipLoadingOnReload: true,
      loading: () => DataView(filters: filters, actions: actions, child: const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))),
      error: (e, _) => DataView(
        filters: filters,
        actions: actions,
        child: DataViewMessage(
          icon: Icons.policy_outlined,
          title: 'Could not load audit logs',
          body: apiErrorText(e),
          onRetry: () => ref.invalidate(_auditLogsProvider(_query)),
        ),
      ),
      data: (result) {
        if (result.items.isEmpty) {
          return DataView(
            filters: filters,
            actions: actions,
            child: const DataViewMessage(icon: Icons.history_toggle_off, title: 'No audit events match your filters'),
          );
        }
        return DataView(
          filters: filters,
          actions: actions,
          refreshing: asyncPage.isRefreshing,
          child: Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    columns: [
                      const DataColumn(label: Text('#'), numeric: true),
                      const DataColumn(label: Text('Time')),
                      if (widget.platformMode) const DataColumn(label: Text('Scope')),
                      const DataColumn(label: Text('Trigger')),
                      const DataColumn(label: Text('App')),
                      const DataColumn(label: Text('Actor')),
                      const DataColumn(label: Text('Action / Entity')),
                      const DataColumn(label: Text('Status')),
                      const DataColumn(label: Text('')),
                    ],
                    rows: [
                      for (int i = 0; i < result.items.length; i++)
                        () {
                          final item = result.items[i];
                          final rowNum = result.rowNumber(i);
                          final mColor = _methodColor(item.httpMethod, scheme);
                          final ts = item.createdAt != null
                              ? '${item.createdAt!.year}-${item.createdAt!.month.toString().padLeft(2, '0')}-${item.createdAt!.day.toString().padLeft(2, '0')} '
                                '${item.createdAt!.hour.toString().padLeft(2, '0')}:${item.createdAt!.minute.toString().padLeft(2, '0')}:${item.createdAt!.second.toString().padLeft(2, '0')}'
                              : '—';
                          return DataRow(cells: [
                            DataCell(Text('#$rowNum', style: TextStyle(color: scheme.onSurfaceVariant))),
                            DataCell(Text(ts, style: const TextStyle(fontSize: 12))),
                            if (widget.platformMode)
                              DataCell(Chip(
                                visualDensity: VisualDensity.compact,
                                label: Text(item.scope, style: const TextStyle(fontSize: 11)),
                                backgroundColor: item.scope == 'PLATFORM'
                                    ? scheme.primaryContainer
                                    : scheme.surfaceContainerHighest,
                              )),
                            DataCell(Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: mColor.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                item.httpMethod ?? 'DOMAIN',
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: mColor),
                              ),
                            )),
                            DataCell(Text(item.sourceApp ?? '—', style: const TextStyle(fontSize: 12))),
                            DataCell(Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(item.actorEmail ?? 'anonymous', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                                if (item.actorRole != null)
                                  Text(item.actorRole!, style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
                              ],
                            )),
                            DataCell(Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${item.action} · ${item.entity}${item.entityId != null ? ' #${item.entityId}' : ''}',
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                                if (item.requestPath != null)
                                  Text(item.requestPath!, style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
                              ],
                            )),
                            DataCell(Text('${item.statusCode ?? '—'}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: (item.statusCode ?? 200) >= 400 ? scheme.error : Colors.green.shade700,
                                ))),
                            DataCell(IconButton(
                              tooltip: 'Inspect details',
                              icon: const Icon(Icons.visibility_outlined, size: 18),
                              onPressed: () => _showDetail(item),
                            )),
                          ]);
                        }(),
                    ],
                  ),
                ),
                PaginationBar(
                  page: result.page,
                  pageSize: result.size,
                  totalElements: result.totalElements,
                  onPageChanged: (p) => setState(() => _page = p),
                  onPageSizeChanged: (s) => setState(() {
                    _size = s;
                    _page = 0;
                  }),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
