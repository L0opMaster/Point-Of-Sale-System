import 'package:flutter/foundation.dart';

/// The release version this build reports to the backend (X-App-Version). It must equal `version:` in pubspec.yaml
/// (a test compares them), because the server cannot read it from the package at run time.
const String kAppVersionName = '1.1.0';
const String kAppBuildNumber = '2';
const String kAppName = 'kaknnea-mobile';

/// Identification headers sent on EVERY API call. The backend only logs them (it never rejects a request because of
/// them), so an old or unknown build keeps working; they let a person see which builds are still in use.
class AppVersionHeaders {
  static const String versionHeader = 'X-App-Version';
  static const String nameHeader = 'X-App-Name';
  static const String platformHeader = 'X-App-Platform';

  static Map<String, String> build() => <String, String>{
        versionHeader: '$kAppVersionName+$kAppBuildNumber',
        nameHeader: kAppName,
        platformHeader: defaultTargetPlatform.name,
      };
}
