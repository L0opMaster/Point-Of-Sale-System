// Khmer is the default language, and the POS language button is hidden unless
// Settings -> POS Settings turns it on. Both are device-local preferences.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/providers/language_provider.dart';
import 'package:frontend_flutter_pos/features/pos/providers/pos_ui_prefs_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<ProviderContainer> _container(Map<String, Object> prefs) async {
  SharedPreferences.setMockInitialValues(prefs);
  final container = ProviderContainer();
  addTearDown(container.dispose);
  return container;
}

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 50));

void main() {
  // The suite runs in English (see flutter_test_config.dart); these tests are
  // about the real app default.
  setUp(() => AppLanguageNotifier.defaultLanguage = AppLanguage.km);
  tearDown(() => AppLanguageNotifier.defaultLanguage = AppLanguage.en);

  group('app language', () {
    test('a fresh install starts in Khmer', () async {
      final container = await _container({});

      expect(container.read(appLanguageProvider), AppLanguage.km);
      await _settle();
      expect(container.read(appLanguageProvider), AppLanguage.km,
          reason: 'still Khmer once the (empty) saved value has loaded');
    });

    test('English stays when it was explicitly chosen', () async {
      final container = await _container({'app_language': 'en'});
      container.read(appLanguageProvider);
      await _settle();

      expect(container.read(appLanguageProvider), AppLanguage.en);
    });

    test('a saved Khmer choice is kept', () async {
      final container = await _container({'app_language': 'km'});
      container.read(appLanguageProvider);
      await _settle();

      expect(container.read(appLanguageProvider), AppLanguage.km);
    });

    test('choosing a language persists it', () async {
      final container = await _container({});
      await container.read(appLanguageProvider.notifier).setLanguage(AppLanguage.en);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('app_language'), 'en');
    });
  });

  group('language button visibility', () {
    test('is off by default', () async {
      final container = await _container({});

      expect(container.read(showLanguageSwitcherProvider), isFalse);
      await _settle();
      expect(container.read(showLanguageSwitcherProvider), isFalse);
    });

    test('a saved "on" is restored', () async {
      final container = await _container({'pos_show_language_switcher': true});
      container.read(showLanguageSwitcherProvider);
      await _settle();

      expect(container.read(showLanguageSwitcherProvider), isTrue);
    });

    test('turning it on persists', () async {
      final container = await _container({});
      await container.read(showLanguageSwitcherProvider.notifier).set(true);

      expect(container.read(showLanguageSwitcherProvider), isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('pos_show_language_switcher'), isTrue);
    });
  });
}
