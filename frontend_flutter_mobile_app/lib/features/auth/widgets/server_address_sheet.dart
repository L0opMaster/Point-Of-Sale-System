import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/connectivity_provider.dart';
import '../../../core/services/api_service.dart';
import '../../../core/utils/l10n_extensions.dart';
import '../../pos/providers/qr_order_events_provider.dart';

/// Bottom sheet where the user types the backend address (a phone cannot reach
/// `localhost`), tests it, and saves it. Used from the login screen and from
/// More → Server address.
Future<void> showServerAddressSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _ServerAddressSheet(),
  );
}

/// Whether [raw] looks like `http(s)://host[:port]`.
bool isValidServerUrl(String raw) {
  final uri = Uri.tryParse(raw.trim());
  return uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty;
}

/// Any HTTP answer (even 401/404) proves the server is reachable; only a
/// connection failure or timeout counts as unreachable.
Future<bool> canReachServer(String url) async {
  try {
    await Dio(
      BaseOptions(
        baseUrl: url.trim().replaceAll(RegExp(r'/+$'), ''),
        connectTimeout: const Duration(seconds: 5),
        receiveTimeout: const Duration(seconds: 5),
        validateStatus: (_) => true,
      ),
    ).get<dynamic>('/');
    return true;
  } catch (_) {
    return false;
  }
}

class _ServerAddressSheet extends ConsumerStatefulWidget {
  const _ServerAddressSheet();

  @override
  ConsumerState<_ServerAddressSheet> createState() => _ServerAddressSheetState();
}

class _ServerAddressSheetState extends ConsumerState<_ServerAddressSheet> {
  late final TextEditingController _ctl = TextEditingController(
    text: AppConfig.baseUrl,
  );
  bool _testing = false;
  String? _message;
  bool _ok = false;

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  Future<void> _test() async {
    final l10n = context.l10n;
    if (!isValidServerUrl(_ctl.text)) {
      setState(() {
        _ok = false;
        _message = l10n.mobileServerInvalid;
      });
      return;
    }
    setState(() {
      _testing = true;
      _message = null;
    });
    final ok = await canReachServer(_ctl.text);
    if (!mounted) return;
    setState(() {
      _testing = false;
      _ok = ok;
      _message = ok ? l10n.mobileConnectionOk : l10n.mobileConnectionFailed;
    });
  }

  Future<void> _save() async {
    final l10n = context.l10n;
    if (!isValidServerUrl(_ctl.text)) {
      setState(() {
        _ok = false;
        _message = l10n.mobileServerInvalid;
      });
      return;
    }
    final String previousUrl = AppConfig.baseUrl;
    await AppConfig.setServerUrl(_ctl.text);
    apiService.refreshBaseUrl();
    unawaited(ref.read(connectivityStatusProvider.notifier).probeNow());
    if (AppConfig.baseUrl != previousUrl && ref.read(isAuthenticatedProvider)) {
      await ref.read(qrOrderEventsProvider.notifier).disconnect();
      await ref.read(authProvider.notifier).logout();
    }
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(l10n.mobileServerSaved)));
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.mobileServerAddress,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _ctl,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: InputDecoration(
              hintText: l10n.mobileServerHint,
              border: const OutlineInputBorder(),
            ),
          ),
          if (_message != null) ...[
            const SizedBox(height: 8),
            Text(
              _message!,
              style: TextStyle(
                color: _ok ? Colors.green.shade700 : Colors.red.shade700,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _testing ? null : _test,
                  child: _testing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(l10n.mobileTestConnection),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: _save,
                  child: Text(l10n.commonSave),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
