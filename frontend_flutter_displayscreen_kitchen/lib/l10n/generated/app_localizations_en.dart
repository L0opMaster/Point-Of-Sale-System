// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Kitchen Display';

  @override
  String get commonRequired => 'Required';

  @override
  String get loginTitle => 'Kitchen Display';

  @override
  String get loginSubtitle => 'Sign in with your staff account to continue.';

  @override
  String get loginEmailLabel => 'Email';

  @override
  String get loginPasswordLabel => 'Password';

  @override
  String get loginButton => 'Log In';

  @override
  String get loginFailedPrefix => 'Login failed';

  @override
  String get kitchenLogout => 'Log out';

  @override
  String get kitchenPrinterSettings => 'Kitchen printer settings';

  @override
  String get kitchenPrintTicket => 'Print Ticket';

  @override
  String get kitchenAccountSettings => 'Account settings';

  @override
  String get commonCancel => 'Cancel';

  @override
  String get accountSettingsTitle => 'Account';

  @override
  String get myAccountNameLabel => 'Name';

  @override
  String get myAccountEmailLabel => 'Email';

  @override
  String get myAccountRoleLabel => 'Role';

  @override
  String get changePasswordSectionTitle => 'Change Password';

  @override
  String get changePasswordCurrentLabel => 'Current Password';

  @override
  String get changePasswordNewLabel => 'New Password';

  @override
  String get changePasswordConfirmLabel => 'Confirm New Password';

  @override
  String get changePasswordMismatch => 'New passwords do not match';

  @override
  String get changePasswordSuccess => 'Password changed successfully';

  @override
  String get changePasswordSubmitButton => 'Update Password';

  @override
  String get statusWaiting => 'Waiting';

  @override
  String get statusCooking => 'Cooking';

  @override
  String get statusFinished => 'Finished';

  @override
  String get actionStartCooking => 'Start Cooking';

  @override
  String get actionFinish => 'Finish';

  @override
  String get ticketNoTickets => 'No tickets';

  @override
  String ticketTable(String table) {
    return 'Table $table';
  }

  @override
  String get ticketTakeaway => 'Takeaway';

  @override
  String get ticketNote => 'Note';

  @override
  String ticketQuantityShort(String qty) {
    return '${qty}x';
  }

  @override
  String get languageEnglish => 'English';

  @override
  String get languageKhmer => 'Khmer';

  @override
  String get deviceGateAwaitingTitle => 'Waiting for assignment';

  @override
  String get deviceGateAwaitingBody =>
      'Waiting for a system administrator to assign this device to a branch.';

  @override
  String deviceGateDeviceId(String id) {
    return 'Device ID: $id';
  }

  @override
  String get deviceGateLoadFailedTitle => 'Could not check this device';

  @override
  String get deviceGateLoadFailedBody => 'Check the connection and try again.';

  @override
  String get deviceGateRefresh => 'Refresh';

  @override
  String get deviceGateLogout => 'Sign out';

  @override
  String get deviceRevokedTitle => 'Device Revoked';

  @override
  String get deviceRevokedBody =>
      'This device was removed, so it can no longer sign in. Ask a system administrator to reinstate it.';

  @override
  String get enrollPromptTitle => 'Enroll this device';

  @override
  String get enrollPromptNotEnrolled =>
      'This device must be enrolled before anyone can sign in on it. Ask a system administrator for an enrollment code (on the POS: Register & POS Device, Code for another device) and type it here.';

  @override
  String get enrollPromptSecretInvalid =>
      'This device could not prove its identity: its device secret is missing or no longer valid. Ask a system administrator for a new enrollment code and type it here.';

  @override
  String get enrollCodeLabel => 'Enrollment code';

  @override
  String get enrollSubmit => 'Enroll and sign in';

  @override
  String get enrollCodeInvalid =>
      'That code is not valid (unknown, already used or expired).';

  @override
  String get deviceGateCopyId => 'Copy Device ID';

  @override
  String get deviceGateIdCopied => 'Device ID copied';

  @override
  String get loginEmailOrUsernameLabel => 'Username or Email';

  @override
  String get kitchenModuleDisabledTitle => 'Kitchen Display Module Disabled';

  @override
  String get kitchenModuleDisabledBody =>
      'Contact your system vendor to enable the Kitchen Display (KDS) module.';

  @override
  String get kitchenRefreshStatus => 'Refresh Status';

  @override
  String kitchenOrderCancelled(String saleNumber) {
    return 'Order #$saleNumber was cancelled';
  }

  @override
  String kitchenPrintFailed(String error) {
    return 'Print failed: $error';
  }

  @override
  String get kitchenLiveConnected => 'Live updates connected';

  @override
  String get kitchenOfflineReconnecting => 'Offline — reconnecting';

  @override
  String get kitchenConnectedSemantic => 'Connected';

  @override
  String get kitchenDisconnectedSemantic => 'Disconnected';

  @override
  String get kitchenRefreshTooltip => 'Refresh';

  @override
  String get kitchenOfflineBanner =>
      'Live updates disconnected — reconnecting automatically…';

  @override
  String get kitchenSyncErrorBanner =>
      'Could not refresh kitchen tickets — tap Refresh to retry.';

  @override
  String kitchenQueueNumber(String number) {
    return 'Queue #$number';
  }

  @override
  String kitchenActionFailed(String action, String error) {
    return 'Failed to $action: $error';
  }

  @override
  String get kitchenMuteSound => 'Mute chime';

  @override
  String get kitchenUnmuteSound => 'Unmute chime';

  @override
  String get kitchenDismiss => 'Dismiss';

  @override
  String get accountUsernameLabel => 'Username';

  @override
  String get accountChangeUsernameTitle => 'Change Username';

  @override
  String get accountNewUsernameLabel => 'New Username';

  @override
  String get accountUsernameHelper =>
      '3-50 chars: lowercase letters, numbers, . _ -';

  @override
  String get accountUpdateUsernameButton => 'Update Username';

  @override
  String get accountUsernameRequired =>
      'Enter your new username and current password.';

  @override
  String accountUsernameUpdated(String username) {
    return 'Username updated to @$username';
  }

  @override
  String get accountReloginPrompt => 'Please sign in again.';
}
