import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

import '../../../core/config/pos_theme.dart';
import '../../../core/models/auth_models.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/connectivity_provider.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/offline_pin_store.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../widgets/enrollment_dialog.dart';
import '../widgets/server_address_sheet.dart';

/// Phone login: one column, keyboard safe, with a Server address shortcut and
/// the language switch. On success the root `home` in `main.dart` swaps to the
/// app shell because it watches [authProvider].
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;
  bool _busy = false;
  List<CachedOfflineProfile> _offlineProfiles = const <CachedOfflineProfile>[];

  @override
  void initState() {
    super.initState();
    _loadOfflineProfiles();
  }

  Future<void> _loadOfflineProfiles() async {
    try {
      final all = await OfflinePinStore.instance.listCachedProfiles();
      final configured = all.where((p) => p.hasPin).toList();
      if (mounted && configured.isNotEmpty) {
        setState(() => _offlineProfiles = configured);
      }
    } catch (_) {}
  }

  Future<void> _showOfflinePinUnlockDialog() async {
    if (_offlineProfiles.isEmpty || ref.read(deviceRevokedProvider)) return;
    CachedOfflineProfile selected = _offlineProfiles.first;
    final pinCtl = TextEditingController();
    String? errorMsg;
    var verifying = false;

    final unlocked = await showDialog<User>(
      context: context,
      builder: (final BuildContext ctx) => _LoginDialogControllerOwner(
        controllers: [pinCtl],
        child: StatefulBuilder(
          builder: (final BuildContext ctx, final StateSetter setLocalState) {
          Future<void> submitPin() async {
            if (verifying) return;
            setLocalState(() => verifying = true);
            final res = await OfflinePinStore.instance.verifyPin(
              userId: selected.user.id,
              pin: pinCtl.text,
            );
            if (!ctx.mounted) return;
            if (res.status == OfflinePinVerifyStatus.valid) {
              Navigator.of(ctx).pop(selected.user);
            } else {
              final l10n = ctx.l10n;
              setLocalState(() {
                verifying = false;
                errorMsg = res.status == OfflinePinVerifyStatus.lockedOut
                    ? l10n.offlinePinLockedOutError
                    : res.status == OfflinePinVerifyStatus.expired
                        ? l10n.offlinePinExpiredError
                        : l10n.offlinePinInvalidError(res.remainingAttempts);
              });
            }
          }

          final l10n = ctx.l10n;
          return AlertDialog(
            title: Row(
              children: [
                const ExcludeSemantics(child: Icon(Icons.pin, size: 22)),
                const SizedBox(width: 8),
                Flexible(child: Text(l10n.offlinePinUnlockTitle)),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.offlinePinUnlockDescription,
                    style: const TextStyle(fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    initialValue: selected.user.id,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: l10n.offlinePinStaffAccount,
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: _offlineProfiles
                        .map(
                          (p) => DropdownMenuItem<int>(
                            value: p.user.id,
                            child: Text(
                              '${p.user.fullName} (${p.user.email})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (final int? id) {
                      final match =
                          _offlineProfiles.where((p) => p.user.id == id).firstOrNull;
                      if (match != null) {
                        setLocalState(() {
                          selected = match;
                          errorMsg = null;
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('offline-pin-input'),
                    controller: pinCtl,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    autofillHints: const [AutofillHints.password],
                    maxLength: 8,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(
                      labelText: l10n.offlinePinInputLabel,
                      helperText: l10n.offlinePinHelper,
                      border: const OutlineInputBorder(),
                      errorText: errorMsg,
                    ),
                    onSubmitted: (_) => submitPin(),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(l10n.commonCancel),
              ),
              FilledButton(
                key: const ValueKey('offline-pin-unlock-confirm'),
                onPressed: verifying ? null : submitPin,
                child: Text(l10n.offlinePinUnlockAction),
              ),
            ],
          );
        },
        ),
      ),
    );

    if (unlocked != null) {
      final conn = ref.read(connectivityStatusProvider.notifier);
      final auth = ref.read(authProvider.notifier);
      conn.markOffline();
      await auth.unlockOffline(unlocked);
      unawaited(conn.probeNow());
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  String _messageFor(Object error) {
    if (error is ApiException) return error.message;
    return error.toString();
  }

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(authProvider.notifier)
          .login(_email.text.trim(), _password.text);
      ref.read(sessionEndedNoticeProvider.notifier).state = false;
      ref.read(deviceRevokedProvider.notifier).state = false;
    } catch (error) {
      if (error is ApiException && error.code == ApiService.deviceTerminatedCode) {
        // refused at sign-in because a manager terminated this phone: the notice below says so
        ref.read(deviceRevokedProvider.notifier).state = true;
        return;
      }
      if (!mounted) return;
      // The server will not take this phone's terminal id alone (an enrolled phone without its secret, or enrollment is required):
      // enroll it with a manager's one-time code, then sign in again.
      if (needsEnrollment(error)) {
        setState(() => _busy = false);
        final enrolled = await showEnrollmentDialog(
          context,
          notEnrolled: (error as ApiException).code == DeviceSecretHeader.notEnrolled,
        );
        if (enrolled == true && mounted) await _login();
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${context.l10n.authLoginFailed}: ${_messageFor(error)}',
          ),
          backgroundColor: PosTheme.errorBannerFill,
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final lang = ref.watch(appLanguageProvider);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: Alignment.centerRight,
                      child: SegmentedButton<AppLanguage>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(
                            value: AppLanguage.en,
                            label: Text('EN'),
                          ),
                          ButtonSegment(
                            value: AppLanguage.km,
                            label: Text('ខ្មែរ'),
                          ),
                        ],
                        selected: {lang},
                        onSelectionChanged: (s) => ref
                            .read(appLanguageProvider.notifier)
                            .setLanguage(s.first),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Icon(
                      Icons.point_of_sale,
                      size: 64,
                      color: PosTheme.primaryGreen,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      l10n.appName,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineMedium
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    Text(
                      l10n.mobileLoginSubtitle,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    if (ref.watch(sessionEndedNoticeProvider)) ...[
                      const SizedBox(height: 16),
                      Container(
                        key: const ValueKey('session-ended-notice'),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: PosTheme.warningAmber.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: PosTheme.warningAmber),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.info_outline, color: PosTheme.warningTextOf(context)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                l10n.sessionEndedNotice,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.onSurface,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (ref.watch(deviceRevokedProvider)) ...[
                      const SizedBox(height: 16),
                      Container(
                        key: const ValueKey('device-revoked-notice'),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: PosTheme.errorRed.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: PosTheme.errorRed),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.block, color: PosTheme.errorRed),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(l10n.deviceRevokedTitle,
                                      style: const TextStyle(fontWeight: FontWeight.w800)),
                                  const SizedBox(height: 4),
                                  Text(l10n.deviceRevokedBody),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 32),
                    TextFormField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      autocorrect: false,
                      decoration: const InputDecoration(
                        labelText: 'Username or Email',
                        hintText: 'e.g. owner or owner@store.com',
                        prefixIcon: Icon(Icons.person_outline),
                        border: OutlineInputBorder(),
                      ),
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? l10n.formPleaseEnterValue
                          : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _password,
                      obscureText: _obscure,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _login(),
                      decoration: InputDecoration(
                        labelText: l10n.authPassword,
                        prefixIcon: const Icon(Icons.lock_outline),
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          tooltip: _obscure
                              ? l10n.authShowPassword
                              : l10n.authHidePassword,
                          icon: Icon(
                            _obscure
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                      ),
                      validator: (v) => (v == null || v.isEmpty)
                          ? l10n.formPleaseEnterValue
                          : null,
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      height: 52,
                      child: FilledButton(
                        onPressed: _busy ? null : _login,
                        child: _busy
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Text(l10n.authLogin),
                      ),
                    ),
                    if (_offlineProfiles.isNotEmpty &&
                        !ref.watch(deviceRevokedProvider)) ...[
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 48,
                        child: OutlinedButton.icon(
                          key: const ValueKey('offline-pin-unlock-btn'),
                          onPressed: _showOfflinePinUnlockDialog,
                          icon: const Icon(Icons.pin_outlined),
                          label: Text(l10n.offlinePinUnlockTitle),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextButton.icon(
                      onPressed: () => showServerAddressSheet(context),
                      icon: const Icon(Icons.dns_outlined, size: 18),
                      label: Text(l10n.mobileServerAddress),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}


class _LoginDialogControllerOwner extends StatefulWidget {
  const _LoginDialogControllerOwner({
    required this.controllers,
    required this.child,
  });

  final List<TextEditingController> controllers;
  final Widget child;

  @override
  State<_LoginDialogControllerOwner> createState() =>
      _LoginDialogControllerOwnerState();
}

class _LoginDialogControllerOwnerState
    extends State<_LoginDialogControllerOwner> {
  @override
  void dispose() {
    for (final c in widget.controllers) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
