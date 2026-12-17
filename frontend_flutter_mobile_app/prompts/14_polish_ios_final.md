# Stage 14: Polish, iOS, final check

Follow `00_README_RULES.md`. Goal: a releasable build on both platforms.

## Read first
- PROGRESS.md in full.

## Do
1. Check every screen on a small phone (360 dp wide) and a tablet for overflow; fix.
2. iOS: build, confirm Wi-Fi printing path and permission texts, confirm Bluetooth option is hidden or explained.
3. Android: release build config, app icon from `assets/icons/app_icon.png`, version and label.
4. Run the full `flutter test` and `flutter analyze`; list remaining warnings.
5. Write a short README for the mobile app: how to set the server address, how to add a printer, known limits, what was tested on real hardware (printer model, connection, result).

## Done when
- `flutter build apk --release` succeeds; iOS build result recorded.
- README written. PROGRESS.md final.
- A plain list of what is untested on hardware.

