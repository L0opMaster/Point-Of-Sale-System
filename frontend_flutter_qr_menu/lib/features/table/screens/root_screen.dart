import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers/table_session_provider.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../widgets/status_message_view.dart';

/// Landing route (`/`) — reached only if someone opens the app without a
/// `/table/:token` URL (e.g. a bookmark to the bare domain). If a table was
/// resolved earlier this session/device, send them straight back in;
/// otherwise explain that a QR scan is how this app is meant to be opened.
class RootScreen extends ConsumerStatefulWidget {
  const RootScreen({super.key});

  @override
  ConsumerState<RootScreen> createState() => _RootScreenState();
}

class _RootScreenState extends ConsumerState<RootScreen> {
  bool _checked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkLastToken());
  }

  Future<void> _checkLastToken() async {
    final token = await ref
        .read(tableSessionProvider.notifier)
        .lastKnownToken();
    if (!mounted) return;
    if (token != null && token.isNotEmpty) {
      context.go('/table/$token');
      return;
    }
    setState(() => _checked = true);
  }

  @override
  Widget build(BuildContext context) {
    if (!_checked) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      body: StatusMessageView(
        icon: Icons.qr_code_scanner,
        iconColor: Theme.of(context).colorScheme.primary,
        title: l10n.noTableTitle,
        subtitle: l10n.noTableSubtitle,
      ),
    );
  }
}
