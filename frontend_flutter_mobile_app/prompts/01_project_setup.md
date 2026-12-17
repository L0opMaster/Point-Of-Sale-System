# Stage 01: Project setup

Follow `00_README_RULES.md`. Goal: a compiling, empty-but-configured phone app that has the shared core code, fonts, translations and Android/iOS permissions.

## Read first
- `../BUILD_PROMPT.md` sections "What can be copied as is", "Android setup", "iOS", "Dependencies".
- `frontend-flutter-pos/pubspec.yaml` (about 100 lines).

## Do
1. Replace `pubspec.yaml` dependencies with the list in BUILD_PROMPT.md (no `win32`, `ffi`, `sqflite`, USB printer plugin). Copy the `fonts:`, `assets:` and `generate: true` parts. Set `name` and package imports to `frontend_flutter_mobile_app`.
2. `cp -r` from `frontend-flutter-pos`: `assets/` (fonts, icons, sounds), `l10n.yaml`, `lib/l10n/*.arb` (not `generated/`), `lib/core/` (minus the Windows files), `lib/pos/` models and services. Rename the package in imports with `sed`.
3. Delete anything that imports `win32`, `ffi`, `windows_*`, or the USB plugin. Remove `PrinterTransportType.windowsRaw` and `usb` if the printing folder was copied (it is copied in stage 07, so skip it now).
4. Android: add the permissions in BUILD_PROMPT.md to `AndroidManifest.xml`, set cleartext traffic and a suitable `minSdk`, and set the app label to "KAKNNEA POS".
5. iOS: add `NSBluetoothAlwaysUsageDescription`, `NSLocalNetworkUsageDescription`, `NSCameraUsageDescription` to `Info.plist`.
6. Run `flutter pub get`, `flutter gen-l10n`, then `flutter analyze lib/core lib/pos | tail -20` and fix errors only (not lints).
7. Make `main.dart` a minimal app (theme from `pos_theme.dart`, localization delegates, a placeholder home).

## Done when
- `flutter pub get` and `flutter gen-l10n` succeed.
- `flutter analyze` reports no errors.
- `flutter build apk --debug` succeeds (or the failure reason is written in PROGRESS.md).
- PROGRESS.md updated.

