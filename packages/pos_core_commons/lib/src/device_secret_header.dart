/// An ENROLLED device proves it is itself at sign-in with its device secret (backend `DeviceSecretPolicy`): the secret it received when a
/// manager's one-time enrollment code was exchanged (`POST /api/auth/device-enrollment`). The secret goes in this header of the login
/// request, never in a URL or a log.
class DeviceSecretHeader {
  const DeviceSecretHeader._();

  static const String name = 'X-Device-Secret';

  /// The login error codes the backend answers (400) when the secret is missing or wrong, or the device must be enrolled first.
  static const String secretInvalid = 'DEVICE_SECRET_INVALID';
  static const String notEnrolled = 'DEVICE_NOT_ENROLLED';
}
