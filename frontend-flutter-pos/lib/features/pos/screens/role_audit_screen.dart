import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/utils/api_error_text.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/utils/receipt_date_format.dart';
import '../models/role_model.dart';
import '../providers/role_provider.dart';

/// Who changed which role's permissions or which user's role, when and why (`GET /api/roles/audit`, newest first).
/// Read-only: it needs ROLES_AUDIT_VIEW, like the role screen it opens from.
class RoleAuditScreen extends ConsumerStatefulWidget {
  const RoleAuditScreen({super.key});

  @override
  ConsumerState<RoleAuditScreen> createState() => _RoleAuditScreenState();
}

class _RoleAuditScreenState extends ConsumerState<RoleAuditScreen> {
  List<RoleAuditEntry>? _entries;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final entries = await ref.read(roleProvider.notifier).audit();
      if (mounted) setState(() => _entries = entries);
    } catch (e) {
      if (mounted) setState(() => _error = apiErrorText(context, e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _describe(BuildContext context, RoleAuditEntry e) {
    final l10n = context.l10n;
    final role = e.roleName ?? '?';
    switch (e.action) {
      case 'GRANT':
        return l10n.roleAuditGrant(e.permission ?? '?', role);
      case 'REVOKE':
        return l10n.roleAuditRevoke(e.permission ?? '?', role);
      case 'ASSIGN_ROLE':
        return l10n.roleAuditAssign(e.userEmail ?? '?', role);
      case 'REMOVE_ROLE':
        return l10n.roleAuditRemoveRole(e.userEmail ?? '?', role);
      default:
        return l10n.roleAuditOther(e.action, role);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.roleAuditTitle),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), tooltip: l10n.commonRefresh, onPressed: _load),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, key: const ValueKey('role-audit-error'))))
              : (_entries ?? const []).isEmpty
                  ? Center(child: Text(l10n.roleAuditEmpty, key: const ValueKey('role-audit-empty')))
                  : ListView.separated(
                      key: const ValueKey('role-audit-list'),
                      padding: const EdgeInsets.all(16),
                      itemCount: _entries!.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (context, i) {
                        final e = _entries![i];
                        final when = e.createdAt == null
                            ? ''
                            : '${formatReceiptDate(e.createdAt!)} ${formatReceiptTime(e.createdAt!)}';
                        return ListTile(
                          leading: Icon(
                            e.action == 'GRANT' || e.action == 'ASSIGN_ROLE' ? Icons.add_circle_outline : Icons.remove_circle_outline,
                            color: e.action == 'GRANT' || e.action == 'ASSIGN_ROLE' ? PosTheme.primaryGreen : PosTheme.errorRed,
                          ),
                          title: Text(_describe(context, e)),
                          subtitle: Text([
                            if (when.isNotEmpty) when,
                            if (e.changedBy != null) l10n.roleAuditBy(e.changedBy!),
                            if (e.reason != null && e.reason!.isNotEmpty) l10n.roleAuditReason(e.reason!),
                          ].join('  ·  ')),
                        );
                      },
                    ),
    );
  }
}
