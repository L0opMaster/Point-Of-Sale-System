import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/services/api_service.dart';

class _PosAuditRow {
  const _PosAuditRow({
    required this.id,
    this.sourceApp,
    this.actorEmail,
    this.actorRole,
    this.httpMethod,
    this.requestPath,
    this.statusCode,
    required this.action,
    required this.entity,
    this.entityId,
    this.createdAt,
  });

  factory _PosAuditRow.fromJson(Map<String, dynamic> j) => _PosAuditRow(
        id: (j['id'] as num?)?.toInt() ?? 0,
        sourceApp: j['sourceApp'] as String?,
        actorEmail: j['actorEmail'] as String?,
        actorRole: j['actorRole'] as String?,
        httpMethod: j['httpMethod'] as String?,
        requestPath: j['requestPath'] as String?,
        statusCode: (j['statusCode'] as num?)?.toInt(),
        action: (j['action'] as String?) ?? '',
        entity: (j['entity'] as String?) ?? '',
        entityId: j['entityId']?.toString(),
        createdAt: DateTime.tryParse('${j['createdAt'] ?? ''}')?.toLocal(),
      );

  final int id;
  final String? sourceApp;
  final String? actorEmail;
  final String? actorRole;
  final String? httpMethod;
  final String? requestPath;
  final int? statusCode;
  final String action;
  final String entity;
  final String? entityId;
  final DateTime? createdAt;
}

class _PosAuditQuery {
  const _PosAuditQuery(this.method, this.app, this.q, this.page, this.size);
  final String method;
  final String app;
  final String q;
  final int page;
  final int size;

  @override
  bool operator ==(Object o) =>
      o is _PosAuditQuery && o.method == method && o.app == app && o.q == q && o.page == page && o.size == size;

  @override
  int get hashCode => Object.hash(method, app, q, page, size);
}

/// Auto-disposed client audit log provider (runs only while this screen is open; disposed on close).
final _posAuditLogsProvider =
    FutureProvider.autoDispose.family<PagedResult<_PosAuditRow>, _PosAuditQuery>((ref, query) async {
  final api = ref.watch(apiServiceProvider);
  final raw = await api.get<Map<String, dynamic>>(
    '/api/audit-logs',
    queryParameters: {
      if (query.method != 'ALL') 'httpMethod': query.method,
      if (query.app != 'ALL') 'sourceApp': query.app,
      if (query.q.trim().isNotEmpty) 'q': query.q.trim(),
      'page': query.page,
      'size': query.size,
    },
  );
  return PagedResult.fromDynamic(raw, _PosAuditRow.fromJson);
});

class AuditLogScreen extends ConsumerStatefulWidget {
  const AuditLogScreen({super.key});

  @override
  ConsumerState<AuditLogScreen> createState() => _AuditLogScreenState();
}

class _AuditLogScreenState extends ConsumerState<AuditLogScreen> {
  final _search = TextEditingController();
  String _method = 'ALL';
  String _app = 'ALL';
  int _page = 0;
  static const int _size = 25;

  static const _methods = ['ALL', 'GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'EVENT'];
  static const _apps = ['ALL', ...ClientAppIdentity.allApps];

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  _PosAuditQuery get _query => _PosAuditQuery(_method, _app, _search.text, _page, _size);

  Color _methodColor(String? m) => switch ((m ?? '').toUpperCase()) {
        'GET' => Colors.blue.shade700,
        'POST' => Colors.green.shade700,
        'PUT' || 'PATCH' => Colors.orange.shade800,
        'DELETE' => PosTheme.errorRed,
        _ => PosTheme.primaryGreen,
      };

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    // Zero-execution gate: do not fetch when AUDIT_LOGS module is OFF.
    if (!(user?.hasModule(ModuleKeys.auditLogs) ?? false)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Activity Audit Log')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.extension_off_outlined, size: 52),
                SizedBox(height: 12),
                Text('Audit Logs Module Disabled', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                SizedBox(height: 6),
                Text('Contact your system vendor to enable the Activity & Security Audit Logs module.', textAlign: TextAlign.center),
              ],
            ),
          ),
        ),
      );
    }

    final asyncLogs = ref.watch(_posAuditLogsProvider(_query));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Activity Audit Log'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(_posAuditLogsProvider(_query)),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 240,
                  child: TextField(
                    controller: _search,
                    onSubmitted: (_) => setState(() => _page = 0),
                    decoration: const InputDecoration(
                      isDense: true,
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Search actor, path, action...',
                    ),
                  ),
                ),
                DropdownButton<String>(
                  value: _method,
                  items: [for (final m in _methods) DropdownMenuItem(value: m, child: Text(m == 'ALL' ? 'All Triggers' : m))],
                  onChanged: (v) => setState(() {
                    _method = v ?? 'ALL';
                    _page = 0;
                  }),
                ),
                DropdownButton<String>(
                  value: _app,
                  items: [for (final a in _apps) DropdownMenuItem(value: a, child: Text(a == 'ALL' ? 'All Apps' : a))],
                  onChanged: (v) => setState(() {
                    _app = v ?? 'ALL';
                    _page = 0;
                  }),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: asyncLogs.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('Failed to load audit logs: $e')),
              data: (res) {
                if (res.items.isEmpty) {
                  return const Center(child: Text('No audit events found.'));
                }
                return Column(
                  children: [
                    Expanded(
                      child: ListView.separated(
                        itemCount: res.items.length,
                        separatorBuilder: (context, index) => const Divider(height: 1),
                        itemBuilder: (_, i) {
                          final item = res.items[i];
                          final rowNum = res.rowNumber(i);
                          final mColor = _methodColor(item.httpMethod);
                          return ListTile(
                            leading: SizedBox(
                              width: 44,
                              child: Text('#$rowNum', style: const TextStyle(fontWeight: FontWeight.w600, color: Colors.black54)),
                            ),
                            title: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: mColor.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(item.httpMethod ?? 'DOMAIN',
                                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: mColor)),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text('${item.action} · ${item.entity}${item.entityId != null ? ' #${item.entityId}' : ''}',
                                      overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                                ),
                              ],
                            ),
                            subtitle: Text(
                              '${item.sourceApp ?? '—'} · ${item.actorEmail ?? 'anonymous'} · ${item.requestPath ?? ''}',
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: Text(
                              '${item.statusCode ?? '—'}',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: (item.statusCode ?? 200) >= 400 ? PosTheme.errorRed : Colors.green.shade700,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Page ${res.page + 1} of ${res.totalPages == 0 ? 1 : res.totalPages} (${res.totalElements} total)'),
                          Row(
                            children: [
                              IconButton(
                                icon: const Icon(Icons.chevron_left),
                                onPressed: res.hasPrevious ? () => setState(() => _page--) : null,
                              ),
                              IconButton(
                                icon: const Icon(Icons.chevron_right),
                                onPressed: res.hasNext ? () => setState(() => _page++) : null,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
