import 'api_service.dart';

/// The ways binding / unbinding a device can fail, told apart so the screen
/// can say the right thing. Classified from the backend's HTTP status and
/// message; the backend decides, the POS only explains.
enum RegisterBindingFailure {
  forbidden,
  activeShift,
  alreadyAssigned,
  inactive,
  mismatch,
  notFound,
  network,
  server,
  other,
}

RegisterBindingFailure classifyRegisterBindingError(final Object error) {
  if (error is! ApiException) return RegisterBindingFailure.other;
  final code = error.statusCode;
  final m = error.message.toLowerCase();
  if (code == 403) return RegisterBindingFailure.forbidden;
  if (m.contains('active shift')) return RegisterBindingFailure.activeShift;
  if (m.contains('already bound') || code == 409) {
    return RegisterBindingFailure.alreadyAssigned;
  }
  if (m.contains('inactive')) return RegisterBindingFailure.inactive;
  if (m.contains('assignment has changed') ||
      m.contains('bound to a different register')) {
    return RegisterBindingFailure.mismatch;
  }
  if (code == 404 || m.contains('not found')) return RegisterBindingFailure.notFound;
  if (code == null) return RegisterBindingFailure.network;
  if (code >= 500) return RegisterBindingFailure.server;
  return RegisterBindingFailure.other;
}
