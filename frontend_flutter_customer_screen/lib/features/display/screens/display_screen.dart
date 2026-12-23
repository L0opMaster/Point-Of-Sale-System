import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/providers/main_color_provider.dart';
import '../../../core/widgets/app_bar_actions.dart';
import '../providers/display_provider.dart';
import '../services/customer_display_relay.dart';
import '../widgets/cart_view.dart';
import '../widgets/idle_view.dart';
import '../widgets/payment_pending_view.dart';
import '../widgets/thank_you_view.dart';
import 'connect_screen.dart';

/// Root of the paired session: renders whichever view matches the POS's
/// last broadcast, with a banner if the connection drops.
class DisplayScreen extends ConsumerWidget {
  const DisplayScreen({super.key});

  Future<void> _confirmDisconnect(
    BuildContext context,
    WidgetRef ref,
    AppStrings strings,
  ) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings.disconnectConfirmTitle),
        content: Text(strings.disconnectConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(strings.disconnect),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(displayProvider.notifier).disconnect();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<DisplayState>(displayProvider, (previous, next) {
      if (next.connectionState == CustomerDisplayConnectionState.disconnected &&
          previous?.connectionState !=
              CustomerDisplayConnectionState.disconnected) {
        if (context.mounted) {
          Navigator.of(context).pushAndRemoveUntil(
            MaterialPageRoute<void>(builder: (_) => const ConnectScreen()),
            (_) => false,
          );
        }
      }
    });

    final DisplayState displayState = ref.watch(displayProvider);
    if (displayState.connectionState ==
        CustomerDisplayConnectionState.disconnected) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute<void>(builder: (_) => const ConnectScreen()),
          (_) => false,
        );
      });
    }
    final AppLanguage language = ref.watch(appLanguageProvider);
    final AppStrings strings = AppStrings(language);

    return Scaffold(
      appBar: AppBar(
        backgroundColor: ref.watch(mainColorProvider),
        foregroundColor: Colors.white,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipOval(
              child: Image.asset(
                'assets/icons/brand_logo.png',
                width: 28,
                height: 28,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
            const SizedBox(width: 8),
            Text(strings.displayTitle),
          ],
        ),
        actions: buildAppBarActions(
          context: context,
          ref: ref,
          onDisconnect: () => _confirmDisconnect(context, ref, strings),
        ),
      ),
      body: Column(
        children: [
          if (!displayState.posConnected)
            Container(
              width: double.infinity,
              color: Colors.orange.shade800,
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
              child: Text(
                strings.waitingForRegister,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 350),
              switchInCurve: Curves.easeOut,
              switchOutCurve: Curves.easeIn,
              transitionBuilder: (child, animation) {
                return FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 0.03),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                );
              },
              child: KeyedSubtree(
                key: ValueKey<DisplayView>(_effectiveView(displayState)),
                child: _buildView(displayState, language),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The view actually rendered by [_buildView], folding in its
  /// null-data fallback to [DisplayView.idle] — used as the
  /// [AnimatedSwitcher] key so it only transitions on a real view change,
  /// not on every cart/message update within the same view.
  DisplayView _effectiveView(DisplayState state) {
    switch (state.view) {
      case DisplayView.cart:
        return state.cart != null ? DisplayView.cart : DisplayView.idle;
      case DisplayView.paymentPending:
        return state.paymentPending != null
            ? DisplayView.paymentPending
            : DisplayView.idle;
      case DisplayView.paymentCompleted:
        return state.paymentCompleted != null
            ? DisplayView.paymentCompleted
            : DisplayView.idle;
      case DisplayView.idle:
        return DisplayView.idle;
    }
  }

  Widget _buildView(DisplayState state, AppLanguage language) {
    switch (state.view) {
      case DisplayView.cart:
        if (state.cart != null) {
          return CartView(cart: state.cart!, language: language);
        }
        return IdleView(language: language);
      case DisplayView.paymentPending:
        if (state.paymentPending != null) {
          return PaymentPendingView(
            pending: state.paymentPending!,
            splitUpdate: state.splitUpdate,
            language: language,
          );
        }
        return IdleView(language: language);
      case DisplayView.paymentCompleted:
        if (state.paymentCompleted != null) {
          return ThankYouView(receipt: state.paymentCompleted!, language: language);
        }
        return IdleView(language: language);
      case DisplayView.idle:
        return IdleView(language: language);
    }
  }
}
