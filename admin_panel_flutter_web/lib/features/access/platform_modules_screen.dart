import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/session_provider.dart';
import '../../core/widgets/data_view.dart';
import '../employees/employee_form_screen.dart' show apiErrorText;
import '../reports/report_widgets.dart';

class PlatformModule {
  const PlatformModule({
    required this.moduleKey,
    required this.displayName,
    required this.category,
    required this.enabled,
    this.requires,
    this.requiredBy = const [],
    this.updatedAt,
    this.updatedBy,
  });

  factory PlatformModule.fromJson(final Map<String, dynamic> j) => PlatformModule(
        moduleKey: '${j['moduleKey'] ?? ''}',
        displayName: '${j['displayName'] ?? j['moduleKey'] ?? ''}',
        category: '${j['category'] ?? 'BUSINESS'}',
        enabled: j['enabled'] == true,
        requires: j['requires'] as String?,
        requiredBy: [for (final c in (j['requiredBy'] as List<dynamic>?) ?? const []) '$c'],
        updatedAt: j['updatedAt'] as String?,
        updatedBy: j['updatedBy'] as String?,
      );

  final String moduleKey;
  final String displayName;
  final String category;
  final bool enabled;
  final String? requires;
  final List<String> requiredBy;
  final String? updatedAt;
  final String? updatedBy;
}

final platformModulesProvider = FutureProvider.autoDispose<List<PlatformModule>>((ref) async {
  final response = await ref.watch(authServiceProvider).client.get<List<dynamic>>('/api/platform/modules');
  return [for (final r in (response.data ?? const [])) PlatformModule.fromJson(r as Map<String, dynamic>)];
});

class PlatformSecurityPolicy {
  const PlatformSecurityPolicy({
    required this.requireDevicePlacement,
    required this.requireDeviceRegisterBinding,
    required this.showPosDeviceControls,
    required this.requireDeviceSecret,
  });

  factory PlatformSecurityPolicy.fromJson(final Map<String, dynamic>? j) => PlatformSecurityPolicy(
        requireDevicePlacement: j?['requireDevicePlacement'] == true,
        requireDeviceRegisterBinding: j?['requireDeviceRegisterBinding'] != false,
        showPosDeviceControls: j?['showPosDeviceControls'] != false,
        requireDeviceSecret: j?['requireDeviceSecret'] == true,
      );

  final bool requireDevicePlacement;
  final bool requireDeviceRegisterBinding;
  final bool showPosDeviceControls;
  final bool requireDeviceSecret;
}

final platformSecurityPolicyProvider = FutureProvider.autoDispose<PlatformSecurityPolicy>((ref) async {
  final response = await ref.watch(authServiceProvider).client.get<Map<String, dynamic>>('/api/platform/security-policy');
  return PlatformSecurityPolicy.fromJson(response.data);
});

/// Vendor-only (SUPER_ADMIN) screen to switch paid client modules and self-service entitlements ON/OFF.
/// Enforces parent/child dependencies on the backend and refreshes permissions immediately.
class PlatformModulesScreen extends ConsumerStatefulWidget {
  const PlatformModulesScreen({super.key});

  @override
  ConsumerState<PlatformModulesScreen> createState() => _PlatformModulesScreenState();
}

class _PlatformModulesScreenState extends ConsumerState<PlatformModulesScreen> {
  final Set<String> _busyKeys = <String>{};
  bool _clearingCache = false;
  bool _resettingRateLimits = false;
  bool _applyingPreset = false;
  bool _updatingDevicePolicy = false;

  static const Map<String, Map<String, bool>> _devicePresets = {
    'Simple / Easy Mode': {
      'requireDeviceRegisterBinding': false,
      'showPosDeviceControls': false,
      'requireDevicePlacement': false,
      'requireDeviceSecret': false,
    },
    'Standard Multi-Register': {
      'requireDeviceRegisterBinding': true,
      'showPosDeviceControls': true,
      'requireDevicePlacement': false,
      'requireDeviceSecret': false,
    },
    'Strict Enterprise Security': {
      'requireDeviceRegisterBinding': true,
      'showPosDeviceControls': true,
      'requireDevicePlacement': true,
      'requireDeviceSecret': true,
    },
  };

  Future<void> _updateDevicePolicy(
    final Map<String, bool> payload, {
    final String? message,
    final bool? syncTerminalsModule,
  }) async {
    setState(() => _updatingDevicePolicy = true);
    bool policyUpdated = false;
    try {
      await ref.read(authServiceProvider).client.put<Map<String, dynamic>>(
            '/api/platform/security-policy',
            data: payload,
          );
      policyUpdated = true;
      if (mounted) {
        ref.invalidate(platformSecurityPolicyProvider);
      }
      if (syncTerminalsModule != null) {
        await ref.read(authServiceProvider).client.put<List<dynamic>>(
              '/api/platform/modules/SELF_SERVICE_TERMINALS',
              data: {'enabled': syncTerminalsModule},
            );
        if (mounted) {
          ref.invalidate(platformModulesProvider);
        }
      }
      if (!mounted) return;
      await ref.read(sessionProvider.notifier).refresh();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message ?? 'POS device & register policy updated.')),
      );
    } catch (e) {
      if (policyUpdated && mounted) {
        ref.invalidate(platformSecurityPolicyProvider);
        ref.invalidate(platformModulesProvider);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorText(e))));
      }
    } finally {
      if (mounted) setState(() => _updatingDevicePolicy = false);
    }
  }

  Future<void> _applyDevicePreset(final String presetName, final List<PlatformModule> modules) async {
    final payload = _devicePresets[presetName];
    if (payload == null) return;
    final bool wantTerminals = presetName != 'Simple / Easy Mode';
    final PlatformModule? currentTerminals = modules.where((m) => m.moduleKey == 'SELF_SERVICE_TERMINALS').firstOrNull;
    final bool? syncTerminals = (currentTerminals != null && currentTerminals.enabled != wantTerminals) ? wantTerminals : null;
    await _updateDevicePolicy(
      payload,
      syncTerminalsModule: syncTerminals,
      message: wantTerminals
          ? 'Applied "$presetName" device policy (Owner & System Admin device/register access enabled).'
          : 'Applied "$presetName" device policy (Easy Mode: POS works immediately without setup).',
    );
  }

  static const Map<String, Map<String, bool>> _presets = {
    'Basic Cafe Starter': {
      'INVENTORY': false,
      'PURCHASING': false,
      'FINANCE': true,
      'CUSTOMERS_LOYALTY': true,
      'HR_EMPLOYEES': true,
      'KITCHEN_DISPLAY': false,
      'DINING_WAITER': false,
      'QR_MENU': false,
      'SELF_SERVICE_TERMINALS': false,
      'SELF_SERVICE_BRANCHES': false,
    },
    'Cafe + Inventory': {
      'INVENTORY': true,
      'PURCHASING': true,
      'FINANCE': true,
      'CUSTOMERS_LOYALTY': true,
      'HR_EMPLOYEES': true,
      'KITCHEN_DISPLAY': false,
      'DINING_WAITER': false,
      'QR_MENU': false,
      'SELF_SERVICE_TERMINALS': false,
      'SELF_SERVICE_BRANCHES': false,
    },
    'Full Restaurant': {
      'INVENTORY': true,
      'PURCHASING': true,
      'FINANCE': true,
      'CUSTOMERS_LOYALTY': true,
      'HR_EMPLOYEES': true,
      'KITCHEN_DISPLAY': true,
      'DINING_WAITER': true,
      'QR_MENU': true,
      'SELF_SERVICE_TERMINALS': false,
      'SELF_SERVICE_BRANCHES': false,
    },
  };

  Future<void> _resetRateLimits() async {
    setState(() => _resettingRateLimits = true);
    try {
      final response = await ref.read(authServiceProvider).client.post<Map<String, dynamic>>(
            '/api/platform/rate-limits/reset',
            data: const <String, String>{},
          );
      if (!mounted) return;
      final int count = (response.data?['resetBuckets'] as num?)?.toInt() ?? 0;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Reset $count rate-limit bucket${count == 1 ? '' : 's'} (data caches kept warm).')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorText(e))));
      }
    } finally {
      if (mounted) setState(() => _resettingRateLimits = false);
    }
  }

  Future<void> _clearAllCaches() async {
    setState(() => _clearingCache = true);
    try {
      final auth = ref.read(authServiceProvider);
      final response = await auth.client.post<Map<String, dynamic>>('/api/platform/cache/clear');
      await auth.clearLocalCache();
      if (!mounted) return;
      final List<dynamic> cleared = (response.data?['cleared'] as List<dynamic>?) ?? const [];
      await ref.read(sessionProvider.notifier).refresh();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Cleared ${cleared.length} server caches & rate-limit buckets.')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorText(e))));
      }
    } finally {
      if (mounted) setState(() => _clearingCache = false);
    }
  }

  Future<void> _applyPreset(final String presetName, final List<PlatformModule> current) async {
    final target = _presets[presetName];
    if (target == null) return;
    setState(() => _applyingPreset = true);
    try {
      final byKey = {for (final m in current) m.moduleKey: m.enabled};
      int changed = 0;
      for (final entry in target.entries) {
        if (byKey[entry.key] != entry.value) {
          final resp = await ref.read(authServiceProvider).client.put<List<dynamic>>(
                '/api/platform/modules/${entry.key}',
                data: {'enabled': entry.value},
              );
          changed++;
          final updated = resp.data;
          if (updated != null) {
            for (final raw in updated) {
              if (raw is Map<String, dynamic>) {
                final key = raw['moduleKey'] as String?;
                if (key != null) {
                  byKey[key] = raw['enabled'] == true;
                }
              }
            }
          } else {
            byKey[entry.key] = entry.value;
          }
        }
      }
      if (!mounted) return;
      ref.invalidate(platformModulesProvider);
      await ref.read(sessionProvider.notifier).refresh();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Applied "$presetName" preset ($changed module${changed == 1 ? '' : 's'} updated).')),
      );
    } catch (e) {
      if (mounted) {
        ref.invalidate(platformModulesProvider);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorText(e))));
      }
    } finally {
      if (mounted) setState(() => _applyingPreset = false);
    }
  }

  Future<void> _toggle(final PlatformModule m, final bool next) async {
    setState(() => _busyKeys.add(m.moduleKey));
    try {
      await ref.read(authServiceProvider).client.put<List<dynamic>>(
            '/api/platform/modules/${m.moduleKey}',
            data: {'enabled': next},
          );
      if (!mounted) return;
      ref.invalidate(platformModulesProvider);
      await ref.read(sessionProvider.notifier).refresh();
      if (!mounted) return;
      String msg = '${m.displayName} ${next ? 'enabled' : 'disabled'}.';
      if (next && m.requires != null) {
        msg = '${m.displayName} enabled (required parent ${m.requires} also enabled).';
      } else if (!next && m.requiredBy.isNotEmpty) {
        msg = '${m.displayName} disabled (dependent ${m.requiredBy.join(', ')} also disabled).';
      }
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(apiErrorText(e))));
      }
    } finally {
      if (mounted) setState(() => _busyKeys.remove(m.moduleKey));
    }
  }

  Widget _groupCard(final String title, final List<PlatformModule> items) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: ReportCard(
        title: title,
        scrollable: false,
        child: Column(
          children: [
            for (int i = 0; i < items.length; i++) ...[
              if (i > 0) const Divider(height: 1),
              SwitchListTile(
                key: ValueKey('module-switch-${items[i].moduleKey}'),
                title: Row(
                  children: [
                    Flexible(child: Text(items[i].displayName, style: const TextStyle(fontWeight: FontWeight.w600))),
                    if (items[i].requires != null) ...[
                      const SizedBox(width: 8),
                      Chip(
                        label: Text('Requires: ${items[i].requires}', style: const TextStyle(fontSize: 11)),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ],
                ),
                subtitle: Text(
                  items[i].updatedBy != null
                      ? '${items[i].moduleKey} · Last updated by ${items[i].updatedBy}'
                      : items[i].moduleKey,
                ),
                value: items[i].enabled,
                onChanged: (_applyingPreset || _busyKeys.contains(items[i].moduleKey)) ? null : (v) => _toggle(items[i], v),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(final BuildContext context) {
    final AsyncValue<List<PlatformModule>> async = ref.watch(platformModulesProvider);
    return DataView(
      filters: const [
        Chip(avatar: Icon(Icons.verified_user_outlined, size: 18), label: Text('Vendor SUPER_ADMIN Controls')),
      ],
      actions: [
        OutlinedButton.icon(
          key: const ValueKey('platform-reset-rate-limits'),
          onPressed: _resettingRateLimits ? null : _resetRateLimits,
          icon: _resettingRateLimits
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.speed_outlined, size: 18),
          label: const Text('Reset Rate Limits'),
        ),
        OutlinedButton.icon(
          key: const ValueKey('platform-clear-cache'),
          onPressed: _clearingCache ? null : _clearAllCaches,
          icon: _clearingCache
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.cleaning_services_outlined, size: 18),
          label: const Text('Clear All Caches'),
        ),
        IconButton(
          key: const ValueKey('platform-modules-refresh'),
          tooltip: 'Refresh modules',
          onPressed: () {
            ref.invalidate(platformModulesProvider);
            ref.invalidate(platformSecurityPolicyProvider);
          },
          icon: const Icon(Icons.refresh),
        ),
      ],
      refreshing: async.isRefreshing,
      child: async.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator())),
        error: (e, _) => DataViewMessage(
          icon: Icons.cloud_off_outlined,
          title: 'Could not load platform modules',
          body: apiErrorText(e),
          onRetry: () => ref.invalidate(platformModulesProvider),
        ),
        data: (modules) {
          final business = modules.where((m) => m.category == 'BUSINESS').toList();
          final companion = modules.where((m) => m.category == 'COMPANION').toList();
          final scaling = modules.where((m) => m.category == 'SCALING').toList();
          final PlatformModule? terminalsModule =
              modules.where((m) => m.moduleKey == 'SELF_SERVICE_TERMINALS').firstOrNull;
          final bool terminalsEnabled = terminalsModule?.enabled ?? false;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: ReportCard(
                  title: 'Quick Client Package Presets',
                  scrollable: false,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        FilledButton.tonalIcon(
                          key: const ValueKey('preset-cafe-starter'),
                          onPressed: _applyingPreset ? null : () => _applyPreset('Basic Cafe Starter', modules),
                          icon: const Icon(Icons.local_cafe_outlined, size: 18),
                          label: const Text('Basic Cafe Starter'),
                        ),
                        FilledButton.tonalIcon(
                          key: const ValueKey('preset-cafe-inventory'),
                          onPressed: _applyingPreset ? null : () => _applyPreset('Cafe + Inventory', modules),
                          icon: const Icon(Icons.inventory_2_outlined, size: 18),
                          label: const Text('Cafe + Inventory'),
                        ),
                        FilledButton.tonalIcon(
                          key: const ValueKey('preset-full-restaurant'),
                          onPressed: _applyingPreset ? null : () => _applyPreset('Full Restaurant', modules),
                          icon: const Icon(Icons.restaurant_outlined, size: 18),
                          label: const Text('Full Restaurant'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              _groupCard('Business & Back-Office Modules', business),
              _groupCard('Companion Apps & Dining Add-Ons', companion),
              _groupCard('Client Self-Service Scaling Add-Ons (Default OFF)', scaling),
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: ReportCard(
                  title: 'POS Device & Register Control Policy',
                  scrollable: false,
                  child: ref.watch(platformSecurityPolicyProvider).when(
                        skipLoadingOnReload: true,
                        loading: () => const ListTile(
                          leading: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                          title: Text('Loading POS device & register policy...'),
                        ),
                        error: (err, _) => ListTile(
                          key: const ValueKey('policy-error-require-device-placement'),
                          leading: Icon(Icons.error_outline, color: Theme.of(context).colorScheme.error),
                          title: const Text(
                            'Could not load POS device & register policy',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(apiErrorText(err)),
                          trailing: OutlinedButton.icon(
                            key: const ValueKey('policy-retry-require-device-placement'),
                            onPressed: () => ref.invalidate(platformSecurityPolicyProvider),
                            icon: const Icon(Icons.refresh, size: 16),
                            label: const Text('Retry'),
                          ),
                        ),
                        data: (policy) => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                              child: Wrap(
                                spacing: 10,
                                runSpacing: 8,
                                children: [
                                  FilledButton.tonalIcon(
                                    key: const ValueKey('policy-preset-easy-mode'),
                                    onPressed: _updatingDevicePolicy ? null : () => _applyDevicePreset('Simple / Easy Mode', modules),
                                    icon: const Icon(Icons.bolt_outlined, size: 18),
                                    label: const Text('Simple / Easy Mode (No Setup)'),
                                  ),
                                  FilledButton.tonalIcon(
                                    key: const ValueKey('policy-preset-standard'),
                                    onPressed: _updatingDevicePolicy ? null : () => _applyDevicePreset('Standard Multi-Register', modules),
                                    icon: const Icon(Icons.point_of_sale_outlined, size: 18),
                                    label: const Text('Standard Multi-Register'),
                                  ),
                                  FilledButton.tonalIcon(
                                    key: const ValueKey('policy-preset-strict'),
                                    onPressed: _updatingDevicePolicy ? null : () => _applyDevicePreset('Strict Enterprise Security', modules),
                                    icon: const Icon(Icons.verified_user_outlined, size: 18),
                                    label: const Text('Strict Enterprise Security'),
                                  ),
                                ],
                              ),
                            ),
                            if (policy.showPosDeviceControls && terminalsModule != null && !terminalsEnabled)
                              Container(
                                key: const ValueKey('policy-terminals-disabled-warning'),
                                margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Theme.of(context).colorScheme.errorContainer,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Row(
                                  children: [
                                    Icon(Icons.info_outline,
                                        color: Theme.of(context).colorScheme.onErrorContainer),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        'Allow Client Terminal Management (SELF_SERVICE_TERMINALS) is OFF, so Owner & System Admin '
                                        'cannot see Device/Register menus or create registers.',
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: Theme.of(context).colorScheme.onErrorContainer,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    FilledButton.tonal(
                                      key: const ValueKey('policy-enable-client-terminals'),
                                      onPressed: (_updatingDevicePolicy || _busyKeys.contains('SELF_SERVICE_TERMINALS'))
                                          ? null
                                          : () => _toggle(terminalsModule, true),
                                      child: const Text('Enable for Owner/Admin'),
                                    ),
                                  ],
                                ),
                              ),
                            if (policy.requireDeviceRegisterBinding && !policy.showPosDeviceControls)
                              Container(
                                key: const ValueKey('policy-binding-hidden-controls-warning'),
                                margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Theme.of(context).colorScheme.tertiaryContainer,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Row(
                                  children: [
                                    Icon(Icons.warning_amber_rounded,
                                        color: Theme.of(context).colorScheme.onTertiaryContainer),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        'Register binding is required while POS device menus are hidden. '
                                        'Bind each terminal from Admin Web (Operations → Devices) or turn off Register Binding for Easy Mode.',
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: Theme.of(context).colorScheme.onTertiaryContainer,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            const Divider(height: 1),
                            SwitchListTile(
                              key: const ValueKey('policy-switch-require-device-register-binding'),
                              title: const Text(
                                'Require POS Device to Bind to a Register',
                                style: TextStyle(fontWeight: FontWeight.w600),
                              ),
                              subtitle: const Text(
                                'ON: POS blocks selling & shifts until bound to a cash register. '
                                'OFF (Easy Mode): POS & Shifts open immediately and auto-assign a store register.',
                              ),
                              value: policy.requireDeviceRegisterBinding,
                              onChanged: _updatingDevicePolicy
                                  ? null
                                  : (v) => _updateDevicePolicy(
                                        {'requireDeviceRegisterBinding': v},
                                        message: v
                                            ? 'Register binding required: POS terminals must bind to a register.'
                                            : 'Easy Mode ON: POS & Shifts work immediately without register binding.',
                                      ),
                            ),
                            const Divider(height: 1),
                            SwitchListTile(
                              key: const ValueKey('policy-switch-show-pos-device-controls'),
                              title: const Text(
                                'Show Device & Register Menus on POS App',
                                style: TextStyle(fontWeight: FontWeight.w600),
                              ),
                              subtitle: const Text(
                                'ON: POS shows Register & POS Device and Devices screens. '
                                'OFF: Hides confusing device/register setup menus on POS (Admin Web keeps them).',
                              ),
                              value: policy.showPosDeviceControls,
                              onChanged: _updatingDevicePolicy
                                  ? null
                                  : (v) => _updateDevicePolicy(
                                        {'showPosDeviceControls': v},
                                        syncTerminalsModule: (v && terminalsModule != null && !terminalsEnabled) ? true : null,
                                        message: v
                                            ? 'POS device & register menus are now visible.'
                                            : 'POS device & register menus hidden for simpler POS UX.',
                                      ),
                            ),
                            const Divider(height: 1),
                            SwitchListTile(
                              key: const ValueKey('policy-switch-require-device-placement'),
                              title: const Text(
                                'Require Branch Assignment for New Tablets ("Waiting for Assignment")',
                                style: TextStyle(fontWeight: FontWeight.w600),
                              ),
                              subtitle: const Text(
                                'ON: New Waiter/Kitchen/POS tablets wait on "Waiting for assignment" until an Admin assigns their branch. '
                                'OFF: New tablets auto-assign on login and work immediately.',
                              ),
                              value: policy.requireDevicePlacement,
                              onChanged: _updatingDevicePolicy
                                  ? null
                                  : (v) => _updateDevicePolicy(
                                        {'requireDevicePlacement': v},
                                        message: v
                                            ? 'Strict device assignment ON: new tablets in multi-store setups will wait for branch assignment.'
                                            : 'Strict device assignment OFF: new tablets auto-assign on login and work immediately.',
                                      ),
                            ),
                            const Divider(height: 1),
                            SwitchListTile(
                              key: const ValueKey('policy-switch-require-device-secret'),
                              title: const Text(
                                'Require Device Enrollment Code on New Tablets',
                                style: TextStyle(fontWeight: FontWeight.w600),
                              ),
                              subtitle: const Text(
                                'ON: New devices must enter a one-time 10-character enrollment code from an Admin before signing in. '
                                'OFF: Devices sign in seamlessly without enrollment codes.',
                              ),
                              value: policy.requireDeviceSecret,
                              onChanged: _updatingDevicePolicy
                                  ? null
                                  : (v) => _updateDevicePolicy(
                                        {'requireDeviceSecret': v},
                                        message: v
                                            ? 'Device enrollment required for new terminals.'
                                            : 'Device enrollment optional: terminals sign in seamlessly.',
                                      ),
                            ),
                          ],
                        ),
                      ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
