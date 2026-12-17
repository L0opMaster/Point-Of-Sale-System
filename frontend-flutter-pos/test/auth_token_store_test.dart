import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/core/config/app_config.dart';
import 'package:frontend_flutter_pos/core/services/auth_token_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeSecureStorage extends FlutterSecureStorage {
  final Map<String, String> data = <String, String>{};

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      data[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      data.remove(key);
    } else {
      data[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    data.remove(key);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AuthTokenStore', () {
    test('writes token to secure storage and removes any legacy plaintext SharedPreferences copy', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        AppConfig.authTokenKey: 'old-plaintext-token',
      });
      final storage = _FakeSecureStorage();
      final store = AuthTokenStore(storage: storage);

      await store.write('fresh-jwt-token');

      expect(storage.data[AppConfig.authTokenKey], 'fresh-jwt-token');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(AppConfig.authTokenKey), isNull);
      expect(await store.read(), 'fresh-jwt-token');
    });

    test('migrates legacy plaintext SharedPreferences token into secure storage on first read', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        AppConfig.authTokenKey: 'legacy-jwt',
      });
      final storage = _FakeSecureStorage();
      final store = AuthTokenStore(storage: storage);

      final token = await store.read();
      expect(token, 'legacy-jwt');
      expect(storage.data[AppConfig.authTokenKey], 'legacy-jwt');

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(AppConfig.authTokenKey), isNull);
    });

    test('clear wipes memory cache, secure storage, and SharedPreferences', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        AppConfig.authTokenKey: 'legacy-jwt',
      });
      final storage = _FakeSecureStorage()..data[AppConfig.authTokenKey] = 'secure-jwt';
      final store = AuthTokenStore(storage: storage);

      expect(await store.read(), 'secure-jwt');
      await store.clear();

      expect(await store.read(), isNull);
      expect(storage.data[AppConfig.authTokenKey], isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(AppConfig.authTokenKey), isNull);
    });
  });
}
