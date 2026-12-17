import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _exchangeRateKhrPreferenceKey = 'exchange_rate_khr';

final khrUsdExchangeRateProvider =
    StateNotifierProvider<KhrUsdExchangeRateNotifier, double?>(
      (final Ref ref) => KhrUsdExchangeRateNotifier(),
    );

/// Device-local, display-only KHR-per-USD rate (Settings → "Display
/// Exchange Rate"), stored in SharedPreferences under `exchange_rate_khr` —
/// same offline-preference pattern as [MainColorNotifier]/
/// `PrintFontScaleNotifier`.
///
/// Deliberately separate from [ReceiptViewModel.exchangeRateKhr] (the
/// backend-driven rate frozen onto a *USD* sale at payment time, used both
/// for that sale's riel-equivalent line AND for actual multi-currency
/// tender math in payment_screen.dart). This notifier is never read from or
/// written to the backend, never attached to a Sale/Receipt, and never
/// factors into payment/change/tax/discount math — it only feeds
/// [KhrUsdExchangeDisplay], the informational "Exchange rate" block shown
/// on a *KHR* receipt/bill (see receipt_view_model.dart).
class KhrUsdExchangeRateNotifier extends StateNotifier<double?> {
  KhrUsdExchangeRateNotifier() : super(null) {
    _loadPreference();
  }

  Future<void> _loadPreference() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    state = prefs.getDouble(_exchangeRateKhrPreferenceKey);
  }

  /// Persists the new rate (KHR per 1 USD). Pass `null` (or call with an
  /// empty Settings field) to clear it — every renderer's exchange-rate
  /// block simply stops showing, per [KhrUsdExchangeDisplay.build].
  Future<void> setRate(double? rate) async {
    state = rate;
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    if (rate == null) {
      await prefs.remove(_exchangeRateKhrPreferenceKey);
    } else {
      await prefs.setDouble(_exchangeRateKhrPreferenceKey, rate);
    }
  }
}
