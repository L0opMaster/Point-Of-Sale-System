import 'package:flutter/widgets.dart';

import '../services/api_service.dart';
import '../services/approval_coordinator.dart';
import 'l10n_extensions.dart';

/// The sentence to show for a failed call: a refused permission gets the plain "you do not have permission" text in the
/// user's language, a cancelled approval says nothing was done, anything else keeps the server's own message.
String apiErrorText(final BuildContext context, final Object error) {
  if (error is ApprovalCancelled) return context.l10n.approvalCancelled;
  if (error is ApiException) {
    if (error.isForbidden) {
      // the server explains FORBIDDEN itself (for example "Only an owner can ..."); a bare 403 gets the standard sentence
      return error.code == 'FORBIDDEN' ? error.message : context.l10n.permissionDeniedMessage;
    }
    return error.message;
  }
  return error.toString();
}
