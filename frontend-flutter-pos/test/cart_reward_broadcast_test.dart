// The customer display app has no backend of its own, so it can't resolve
// a redeemed reward's id into a name (see frontend_flutter_customer_screen/
// lib/features/display/models/display_message.dart's own doc comment).
// CartState carries the reward's name alongside its id/points cost
// specifically so `CustomerDisplayNotifier.broadcastCartState` can hand it
// over ready-made — these tests cover that name surviving apply/clear/
// persist/customer-detach, which the broadcast itself then just reads.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend_flutter_pos/features/pos/models/cart_models.dart';
import 'package:frontend_flutter_pos/features/pos/models/loyalty_models.dart';
import 'package:frontend_flutter_pos/features/pos/providers/cart_provider.dart';
import 'package:frontend_flutter_pos/features/pos/services/cart_service.dart';
import 'package:frontend_flutter_pos/features/pos/services/waiting_number_service.dart';

class _FakeCartService extends CartService {
  @override
  Future<void> clearCart() async {}
  @override
  Future<List<CartItem>> getCartItems() async => [];
  @override
  Future<void> removeCartItem(String id) async {}
  @override
  Future<void> saveCartItems(List<CartItem> items) async {}
}

const _reward = Reward(
  id: 7,
  nameEn: 'Free Iced Latte',
  nameKm: 'កាហ្វេទឹកកកឥតគិតថ្លៃ',
  pointsCost: 500,
  discountType: 'FIXED',
  discountValue: 3.5,
);

final _refProvider = Provider<Ref>((ref) => ref);

CartNotifier _notifier() {
  final container = ProviderContainer();
  addTearDown(container.dispose);
  return CartNotifier(
    _FakeCartService(),
    WaitingNumberService(),
    container.read(_refProvider),
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('applyReward / clearReward carry the reward\'s own name', () {
    test(
        'applyReward stamps both the discount and the reward\'s bilingual '
        'name onto the cart', () async {
      final cart = _notifier();
      await Future<void>.delayed(Duration.zero); // let restoreCart() settle

      cart.applyReward(_reward, 3.5);

      expect(cart.state.redeemedRewardId, 7);
      expect(cart.state.redeemedRewardPointsCost, 500);
      expect(cart.state.redeemedRewardNameEn, 'Free Iced Latte');
      expect(cart.state.redeemedRewardNameKm, 'កាហ្វេទឹកកកឥតគិតថ្លៃ');
      expect(cart.state.loyalty, 3.5);
    });

    test('clearReward drops the name along with the id/points/amount',
        () async {
      final cart = _notifier();
      await Future<void>.delayed(Duration.zero);
      cart.applyReward(_reward, 3.5);

      cart.clearReward();

      expect(cart.state.redeemedRewardId, isNull);
      expect(cart.state.redeemedRewardPointsCost, 0);
      expect(cart.state.redeemedRewardNameEn, isNull);
      expect(cart.state.redeemedRewardNameKm, isNull);
      expect(cart.state.loyalty, 0);
    });

    test(
        'detaching the customer (setCustomer\'s clearCustomer path) also '
        'drops the reward name — a reward can never outlive its customer',
        () async {
      final cart = _notifier();
      await Future<void>.delayed(Duration.zero);
      cart.setCustomer(1);
      cart.applyReward(_reward, 3.5);

      cart.state = cart.state.copyWith(clearCustomer: true);

      expect(cart.state.customerId, isNull);
      expect(cart.state.redeemedRewardNameEn, isNull);
      expect(cart.state.redeemedRewardNameKm, isNull);
    });

    test(
        'a second applyReward (switching rewards) replaces the name, not '
        'just the id', () async {
      final cart = _notifier();
      await Future<void>.delayed(Duration.zero);
      cart.applyReward(_reward, 3.5);

      const otherReward = Reward(
        id: 8,
        nameEn: '10% Off',
        nameKm: null,
        pointsCost: 200,
        discountType: 'PERCENT',
        discountValue: 10,
      );
      cart.applyReward(otherReward, 2.0);

      expect(cart.state.redeemedRewardId, 8);
      expect(cart.state.redeemedRewardNameEn, '10% Off');
      expect(cart.state.redeemedRewardNameKm, isNull,
          reason: 'the new reward genuinely has no Khmer name');
    });
  });

  group('CartState.toJson/.fromJson round-trip the reward name', () {
    test(
        'a redeemed reward survives a save/restore cycle (persistCart '
        'writes toJson; app restart reads it back via fromJson)', () {
      final state = CartState.initial().copyWith(
        customerId: 1,
        redeemedRewardId: 7,
        redeemedRewardPointsCost: 500,
        redeemedRewardNameEn: 'Free Iced Latte',
        redeemedRewardNameKm: 'កាហ្វេទឹកកកឥតគិតថ្លៃ',
        loyalty: 3.5,
      );

      final restored = CartState.fromJson(state.toJson());

      expect(restored.redeemedRewardId, 7);
      expect(restored.redeemedRewardNameEn, 'Free Iced Latte');
      expect(restored.redeemedRewardNameKm, 'កាហ្វេទឹកកកឥតគិតថ្លៃ');
      expect(restored.loyalty, 3.5);
    });

    test(
        'an older persisted cart with no reward-name fields at all '
        'restores as null, not a crash', () {
      final legacyJson = CartState.initial()
          .copyWith(redeemedRewardId: 7, redeemedRewardPointsCost: 500)
          .toJson()
        ..remove('redeemedRewardNameEn')
        ..remove('redeemedRewardNameKm');

      final restored = CartState.fromJson(legacyJson);

      expect(restored.redeemedRewardId, 7);
      expect(restored.redeemedRewardNameEn, isNull);
      expect(restored.redeemedRewardNameKm, isNull);
    });
  });
}
