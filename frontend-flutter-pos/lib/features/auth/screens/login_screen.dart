import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/models/auth_models.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/connectivity_provider.dart';
import '../../../core/services/offline_pin_store.dart';
import '../../../core/config/pos_theme.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/device_enrollment_service.dart';
import '../../../core/services/terminal_id_service.dart';
import 'package:pos_core_commons/pos_core_commons.dart';
import '../../../core/widgets/dialog_header.dart';

const String _prefillEmail = String.fromEnvironment('PREFILL_LOGIN_EMAIL');
const String _prefillPassword = String.fromEnvironment('PREFILL_LOGIN_PASSWORD');

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _emailController = TextEditingController(text: _prefillEmail);
  final TextEditingController _passwordController = TextEditingController(text: _prefillPassword);
  // final TextEditingController _terminalID = TextEditingController(text: '1');
  bool _obscurePassword = true;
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
      builder: (final BuildContext ctx) => StatefulBuilder(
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
              setLocalState(() {
                verifying = false;
                errorMsg = res.status == OfflinePinVerifyStatus.lockedOut
                    ? 'Too many wrong attempts. Try again later or sign in online.'
                    : res.status == OfflinePinVerifyStatus.expired
                        ? 'Offline PIN expired after 7 days — sign in online to refresh.'
                        : 'Invalid PIN (${res.remainingAttempts} attempts left)';
              });
            }
          }

          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.pin, size: 22),
                SizedBox(width: 8),
                Text('Offline PIN Unlock'),
              ],
            ),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Unlock with your saved Quick PIN to keep selling offline. Queued sales will sync automatically when internet returns.',
                    style: TextStyle(fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    value: selected.user.id,
                    decoration: const InputDecoration(
                      labelText: 'Staff Account',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: _offlineProfiles
                        .map((p) => DropdownMenuItem<int>(
                              value: p.user.id,
                              child: Text('${p.user.fullName} (${p.user.email})'),
                            ))
                        .toList(),
                    onChanged: (final int? id) {
                      final match = _offlineProfiles.where((p) => p.user.id == id).firstOrNull;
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
                    maxLength: 8,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(
                      labelText: 'Quick PIN (4-8 digits)',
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
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                key: const ValueKey('offline-pin-unlock-confirm'),
                onPressed: verifying ? null : submitPin,
                child: const Text('Unlock'),
              ),
            ],
          );
        },
      ),
    );
    pinCtl.dispose();

    if (unlocked != null && mounted) {
      await ref.read(authProvider.notifier).unlockOffline(unlocked);
      ref.read(connectivityStatusProvider.notifier).markOffline();
      unawaited(ref.read(connectivityStatusProvider.notifier).probeNow());
      if (mounted) {
        Navigator.of(context).pushNamedAndRemoveUntil('/', (route) => false);
      }
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) return;
    try {
      await ref.read(authProvider.notifier).login(
            _emailController.text.trim(),
            _passwordController.text.trim(),
            // terminalId: _terminalID.text.trim(),
          );
      ref.read(sessionEndedNoticeProvider.notifier).state = false;
      ref.read(deviceRevokedProvider.notifier).state = false;
      // The first page decides where this user lands (LandingRoot, see app_routes.dart): the Register for staff, the Dashboard for
      // managers and owners, "No access" for someone with no page at all.
      if (mounted) Navigator.of(context).pushNamedAndRemoveUntil('/', (route) => false);
    } catch (error) {
      if (!mounted) return;
      // The server will not take this device's terminal id alone (an enrolled POS without its secret, or enrollment is required):
      // enroll it with a manager's one-time code, then sign in again.
      final code = error is ApiException ? error.code : null;
      if (code == ApiService.deviceTerminatedCode) {
        ref.read(deviceRevokedProvider.notifier).state = true;
        return;
      }
      if (code == DeviceSecretHeader.secretInvalid || code == DeviceSecretHeader.notEnrolled) {
        final enrolled = await _promptEnrollment(notEnrolled: code == DeviceSecretHeader.notEnrolled);
        if (enrolled == true && mounted) await _login();
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('${context.l10n.authLoginFailed}: $error'),
            backgroundColor: PosTheme.errorRed),
      );
    }
  }

  /// Asks for a manager's enrollment code and exchanges it for this device's secret. True once the device is enrolled.
  Future<bool?> _promptEnrollment({required bool notEnrolled}) => showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _EnrollmentDialog(notEnrolled: notEnrolled),
      );

  @override
  Widget build(final BuildContext context) {
    final authState = ref.watch(authProvider);
    final l10n = context.l10n;

    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final bool wide = constraints.maxWidth >= 800;
          return Row(
            children: [
              // ═══ LEFT SIDE — Branding (58%, wide screens only) ═══
              if (wide)
                Expanded(
                  flex: 58,
                  child: Stack(
              children: [
                // Background with gradient (offline/LAN-safe, no external image URL)
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          const Color(0xFF0f766e),
                          const Color(0xFF115e59),
                        ],
                      ),
                    ),
                  ),
                ),
                // Decorative circles
                Positioned(
                  top: -100,
                  left: -100,
                  child: Container(
                    width: 220,
                    height: 220,
                    decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.06),
                        shape: BoxShape.circle),
                  ),
                ),
                Positioned(
                  right: -80,
                  bottom: -80,
                  child: Container(
                    width: 200,
                    height: 200,
                    decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.06),
                        shape: BoxShape.circle),
                  ),
                ),
                Positioned(
                  top: 80,
                  left: 60,
                  child: Container(
                    width: 500,
                    height: 500,
                    decoration: BoxDecoration(
                        border:
                            Border.all(color: Colors.white.withOpacity(0.08)),
                        shape: BoxShape.circle),
                  ),
                ),
                Positioned(
                  top: 40,
                  left: 20,
                  child: Container(
                    width: 750,
                    height: 750,
                    decoration: BoxDecoration(
                        border:
                            Border.all(color: Colors.white.withOpacity(0.05)),
                        shape: BoxShape.circle),
                  ),
                ),
                // Content
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 60),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        // Badge
                        Container(
                          height: 46,
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.point_of_sale,
                                  size: 16,
                                  color: Colors.white.withOpacity(0.95)),
                              const SizedBox(width: 8),
                              Text(l10n.loginScreenBadge,
                                  style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white.withOpacity(0.95))),
                            ],
                          ),
                        ),
                        const SizedBox(height: 28),
                        Text(l10n.loginScreenHeadline,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                fontSize: 44,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                                letterSpacing: -0.5,
                                height: 1.15)),
                        const SizedBox(height: 16),
                        Text(l10n.loginScreenDescription,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                fontSize: 15,
                                color: Colors.white.withOpacity(0.88),
                                height: 1.7)),
                      ],
                    ),
                  ),
                ),
                // Footer
                // Positioned(
                //   bottom: 20,
                //   left: 0,
                //   right: 0,
                //   child: Center(
                //     child: Text(l10n.loginScreenCopyright,
                //         style: TextStyle(
                //             fontSize: 12,
                //             color: Colors.white.withOpacity(0.8))),
                //   ),
                // ),
              ],
            ),
          ),

          // ═══ RIGHT SIDE — Login Form (42%) ═══
          Expanded(
            flex: 42,
            child: Stack(
              children: [
                // Decorative circles
                Positioned(
                  left: -100,
                  top: 100,
                  child: Container(
                    width: 220,
                    height: 220,
                    decoration: BoxDecoration(
                        color: const Color(0xFFfb923c).withOpacity(0.15),
                        shape: BoxShape.circle),
                  ),
                ),
                Positioned(
                  right: 80,
                  top: -60,
                  child: Container(
                    width: 120,
                    height: 120,
                    decoration: BoxDecoration(
                        color: const Color(0xFF14b8a6).withOpacity(0.15),
                        shape: BoxShape.circle),
                  ),
                ),
                Positioned(
                  right: -90,
                  bottom: -90,
                  child: Container(
                    width: 180,
                    height: 180,
                    decoration: BoxDecoration(
                        color: const Color(0xFFfecaca).withOpacity(0.25),
                        shape: BoxShape.circle),
                  ),
                ),
                // Form
                Center(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.symmetric(
                      horizontal: wide ? 50 : 20,
                      vertical: wide ? 0 : 24,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: 1),
                        duration: const Duration(milliseconds: 600),
                        curve: Curves.easeOut,
                        builder: (context, opacity, child) => Opacity(
                          opacity: opacity,
                          child: child,
                        ),
                        child: Container(
                          padding: EdgeInsets.symmetric(
                              horizontal: wide ? 36 : 24, vertical: wide ? 48 : 32),
                        decoration: BoxDecoration(
                          color: PosTheme.backgroundCardOf(context),
                          borderRadius: BorderRadius.circular(24),
                          boxShadow: [
                            BoxShadow(
                                color: Colors.black.withOpacity(0.06),
                                blurRadius: 40,
                                offset: const Offset(0, 10)),
                            BoxShadow(
                                color: Colors.black.withOpacity(0.03),
                                blurRadius: 10,
                                offset: const Offset(0, 2)),
                          ],
                        ),
                        child: Form(
                          key: _formKey,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Logo
                              Container(
                                width: 60,
                                height: 60,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(16),
                                  boxShadow: [
                                    BoxShadow(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary
                                            .withOpacity(0.4),
                                        blurRadius: 16,
                                        offset: const Offset(0, 6)),
                                  ],
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(16),
                                  child: Image.asset(
                                    'assets/icons/app_icon.png',
                                    fit: BoxFit.cover,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 20),
                              Text(l10n.loginScreenWelcomeBack,
                                  style: TextStyle(
                                      fontSize: 36,
                                      fontWeight: FontWeight.w800,
                                      color: PosTheme.textPrimaryOf(context))),
                              const SizedBox(height: 8),
                              Text(l10n.loginScreenSubtitle,
                                  style: TextStyle(
                                      fontSize: 14,
                                      color: PosTheme.textSecondaryOf(context),
                                      height: 1.6)),
                              if (ref.watch(deviceRevokedProvider)) ...[
                                const SizedBox(height: 16),
                                Container(
                                  key: const ValueKey('device-revoked-notice'),
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFEF2F2),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: PosTheme.errorRed),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Row(
                                        children: [
                                          Icon(Icons.block, color: PosTheme.errorRed),
                                          SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              'This device has been terminated by an administrator. Ask top management to reinstate it.',
                                              style: TextStyle(fontWeight: FontWeight.w600),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      FutureBuilder<String>(
                                        future: TerminalIdService.getOrCreate(),
                                        builder: (ctx, snap) {
                                          final tid = snap.data;
                                          if (tid == null) return const SizedBox.shrink();
                                          return Row(
                                            children: [
                                              Expanded(
                                                child: SelectableText(
                                                  'Device ID: $tid',
                                                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                                                ),
                                              ),
                                              IconButton(
                                                tooltip: 'Copy Device ID',
                                                icon: const Icon(Icons.copy, size: 16),
                                                onPressed: () {
                                                  Clipboard.setData(ClipboardData(text: tid));
                                                  ScaffoldMessenger.of(ctx).showSnackBar(
                                                    const SnackBar(content: Text('Device ID copied')),
                                                  );
                                                },
                                              ),
                                            ],
                                          );
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                              if (ref.watch(sessionEndedNoticeProvider)) ...[
                                const SizedBox(height: 16),
                                Container(
                                  key: const ValueKey('session-ended-notice'),
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFFF4E5),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: PosTheme.warningAmber),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(Icons.info_outline, color: PosTheme.warningAmber),
                                      const SizedBox(width: 8),
                                      Expanded(child: Text(l10n.sessionEndedNotice)),
                                    ],
                                  ),
                                ),
                              ],
                              const SizedBox(height: 36),

                              // Username or Email
                              _label('Username or Email'),
                              const SizedBox(height: 8),
                              _inputField(
                                controller: _emailController,
                                hint: l10n.loginScreenEnterUsernameHint,
                                keyboardType: TextInputType.emailAddress,
                                textInputAction: TextInputAction.next,
                                validator: (v) => (v == null || v.isEmpty)
                                    ? l10n.loginScreenEmailRequired
                                    : null,
                                errorBorder: const OutlineInputBorder(
                                    borderRadius:
                                        BorderRadius.all(Radius.circular(14)),
                                    borderSide: BorderSide(
                                        color: Color(0xFFef4444), width: 1.5)),
                                focusedErrorBorder: const OutlineInputBorder(
                                    borderRadius:
                                        BorderRadius.all(Radius.circular(14)),
                                    borderSide: BorderSide(
                                        color: Color(0xFFef4444), width: 2)),
                              ),
                              const SizedBox(height: 20),

                              // Password
                              _label(l10n.authPassword),
                              const SizedBox(height: 8),
                              TextFormField(
                                controller: _passwordController,
                                obscureText: _obscurePassword,
                                textInputAction: TextInputAction.done,
                                onFieldSubmitted: (_) => _login(),
                                decoration: InputDecoration(
                                  hintText: l10n.loginScreenEnterPasswordHint,
                                  filled: true,
                                  fillColor: PosTheme.backgroundCardOf(context),
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 18, vertical: 18),
                                  border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(14),
                                      borderSide: BorderSide(
                                          color: PosTheme.borderColorOf(context))),
                                  enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(14),
                                      borderSide: BorderSide(
                                          color: PosTheme.borderColorOf(context))),
                                  focusedBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(14),
                                      borderSide: BorderSide(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .primary,
                                          width: 2)),
                                  errorBorder: const OutlineInputBorder(
                                      borderRadius:
                                          BorderRadius.all(Radius.circular(14)),
                                      borderSide: BorderSide(
                                          color: Color(0xFFef4444),
                                          width: 1.5)),
                                  focusedErrorBorder: const OutlineInputBorder(
                                      borderRadius:
                                          BorderRadius.all(Radius.circular(14)),
                                      borderSide: BorderSide(
                                          color: Color(0xFFef4444), width: 2)),
                                  suffixIcon: IconButton(
                                    tooltip: _obscurePassword
                                        ? 'Show password'
                                        : 'Hide password',
                                    icon: Icon(
                                        _obscurePassword
                                            ? Icons.visibility
                                            : Icons.visibility_off,
                                        color: PosTheme.textSecondaryOf(context)),
                                    onPressed: () => setState(() =>
                                        _obscurePassword = !_obscurePassword),
                                  ),
                                ),
                                validator: (v) => (v == null || v.isEmpty)
                                    ? l10n.loginScreenPasswordRequired
                                    : (v.length < 6
                                        ? l10n.loginScreenPasswordMinLength
                                        : null),
                              ),
                              const SizedBox(height: 12),

                              // Forgot password
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton(
                                  onPressed: () {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                            'Please contact your Store Manager or Administrator to reset your password.'),
                                      ),
                                    );
                                  },
                                  child: Text(
                                    l10n.loginScreenForgotPassword,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color:
                                          Theme.of(context).colorScheme.primary,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 28),

                              // LOGIN button
                              SizedBox(
                                width: double.infinity,
                                height: 56,
                                child: ElevatedButton(
                                  onPressed:
                                      authState.isLoading ? null : _login,
                                  style: ButtonStyle(
                                    backgroundColor: WidgetStateProperty.all(
                                        Theme.of(context).colorScheme.primary),
                                    foregroundColor:
                                        WidgetStateProperty.all(Colors.white),
                                    shape: WidgetStateProperty.all(
                                        RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(14))),
                                    elevation: WidgetStateProperty.resolveWith(
                                        (states) =>
                                            states.contains(WidgetState.hovered)
                                                ? 8
                                                : 0),
                                    shadowColor: WidgetStateProperty.all(
                                        Theme.of(context)
                                            .colorScheme
                                            .primary
                                            .withOpacity(0.3)),
                                  ),
                                  child: authState.isLoading
                                      ? const SizedBox(
                                          width: 22,
                                          height: 22,
                                          child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              valueColor:
                                                  AlwaysStoppedAnimation<Color>(
                                                      Colors.white)))
                                      : Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Flexible(
                                              child: Text(
                                                l10n.authLogin.toUpperCase(),
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                    fontSize: 15,
                                                    fontWeight: FontWeight.w700,
                                                    letterSpacing: 0.5),
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            const Icon(Icons.arrow_forward,
                                                size: 18),
                                          ],
                                        ),
                                ),
                              ),
                              if (_offlineProfiles.isNotEmpty && !ref.watch(deviceRevokedProvider)) ...[
                                const SizedBox(height: 12),
                                SizedBox(
                                  width: double.infinity,
                                  height: 48,
                                  child: OutlinedButton.icon(
                                    key: const ValueKey('offline-pin-unlock-btn'),
                                    onPressed: _showOfflinePinUnlockDialog,
                                    icon: const Icon(Icons.pin_outlined),
                                    label: const Text('Offline PIN Unlock'),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 24),

                              // Register link — Wrap (not Row), same fix as
                              // the Remember-me/Forgot-password row above:
                              // on a narrow form column (small tablets in
                              // landscape) "Don't have an account? Register"
                              // doesn't fit one line's width, so it wraps
                              // onto a second line instead of overflowing.
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                ),
              ],
            ),
          ),
        ],
      );
        },
      ),
    );
  }

  Widget _label(String text) => Text(text,
      style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: PosTheme.textPrimaryOf(context)));

  Widget _inputField({
    required TextEditingController controller,
    required String hint,
    required TextInputType keyboardType,
    required TextInputAction textInputAction,
    required String? Function(String?)? validator,
    OutlineInputBorder? errorBorder,
    OutlineInputBorder? focusedErrorBorder,
  }) =>
      TextFormField(
        controller: controller,
        keyboardType: keyboardType,
        textInputAction: textInputAction,
        validator: validator,
        decoration: InputDecoration(
          hintText: hint,
          filled: true,
          fillColor: PosTheme.backgroundCardOf(context),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: PosTheme.borderColorOf(context))),
          enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: PosTheme.borderColorOf(context))),
          focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(
                  color: Theme.of(context).colorScheme.primary, width: 2)),
          errorBorder: errorBorder,
          focusedErrorBorder: focusedErrorBorder,
        ),
      );

  Widget _featurePill(IconData icon, String label) => Container(
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.12),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: Colors.white.withOpacity(0.9)),
            const SizedBox(width: 8),
            Text(label,
                style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Colors.white)),
          ],
        ),
      );
}

/// The one-time enrollment code a manager issued (Register & POS Device, "Code for another device"): exchanged for this device's secret
/// (see DeviceEnrollmentService). Pops true once the device is enrolled.
class _EnrollmentDialog extends ConsumerStatefulWidget {
  const _EnrollmentDialog({required this.notEnrolled});

  final bool notEnrolled;

  @override
  ConsumerState<_EnrollmentDialog> createState() => _EnrollmentDialogState();
}

class _EnrollmentDialogState extends ConsumerState<_EnrollmentDialog> {
  final TextEditingController _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final l10n = context.l10n;
    if (_code.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(deviceEnrollmentServiceProvider).enrollThisDevice(_code.text);
      ref.invalidate(deviceEnrolledProvider);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is ApiException && e.code == 'ENROLLMENT_CODE_INVALID'
            ? l10n.enrollCodeInvalid
            : (e is ApiException ? e.message : '$e');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return HeaderedAlertDialog(
      closeEnabled: !_busy,
      key: const ValueKey('enrollment-dialog'),
      title: Text(l10n.enrollPromptTitle),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.notEnrolled ? l10n.enrollPromptNotEnrolled : l10n.enrollPromptSecretInvalid),
            const SizedBox(height: 16),
            TextField(
              key: const ValueKey('enrollment-code-field'),
              controller: _code,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                labelText: l10n.enrollCodeLabel,
                hintText: 'ABCDE-FGHJK',
                errorText: _error,
                border: const OutlineInputBorder(),
              ),
              onSubmitted: (_) => _busy ? null : _submit(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          key: const ValueKey('enrollment-submit'),
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(l10n.enrollSubmit),
        ),
      ],
    );
  }
}
