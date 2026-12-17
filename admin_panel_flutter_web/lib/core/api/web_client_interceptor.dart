import 'package:dio/dio.dart';
import 'package:pos_core_commons/pos_core_commons.dart';

/// How the admin panel identifies itself to the backend (`ClientIdentityPolicy`).
///
/// Every staff app signs in AS A DEVICE (with its `terminalId`); a sign-in without one is refused with `400 TERMINAL_ID_REQUIRED`. The
/// admin panel has no device: it declares itself the web client instead, with the `X-Client: web` header (or `clientType: web` in the
/// login body). That is a declaration, not proof - the panel's users still need the permissions for what they do.
class WebClientIdentity {
  const WebClientIdentity._();

  static const String header = 'X-Client';
  static const String web = 'web';

  /// The backend's refusal code for a device-less sign-in that did not declare itself the web client.
  static const String terminalIdRequired = 'TERMINAL_ID_REQUIRED';
}

/// Stamps `X-Client: web` on every request of the panel. The backend only reads it at sign-in, but sending it everywhere means no login
/// route (`/api/auth/login`, the `/auth/login` alias) can forget it.
class WebClientInterceptor extends Interceptor {
  @override
  void onRequest(final RequestOptions options, final RequestInterceptorHandler handler) {
    options.headers[WebClientIdentity.header] = WebClientIdentity.web;
    options.headers[ClientAppIdentity.headerName] = ClientAppIdentity.adminWeb;
    handler.next(options);
  }
}

/// Adds `Authorization: Bearer <token>` while [token] returns one.
class BearerTokenInterceptor extends Interceptor {
  BearerTokenInterceptor(this.token);

  final String? Function() token;

  @override
  void onRequest(final RequestOptions options, final RequestInterceptorHandler handler) {
    final String? t = token();
    if (t != null && t.isNotEmpty) {
      options.headers['Authorization'] = 'Bearer $t';
    }
    handler.next(options);
  }
}
