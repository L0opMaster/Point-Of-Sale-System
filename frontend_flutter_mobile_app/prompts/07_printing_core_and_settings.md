# Stage 07: Printing core and printer settings

Follow `00_README_RULES.md`. Goal: the printing folder works on a phone and the user can set up a Bluetooth or Wi-Fi printer.

## Read first
- `../BUILD_PROMPT.md` sections "Printer settings UI" and "Printing: rules that must not be broken". Read these twice.
- `frontend-flutter-pos/lib/features/pos/services/printing/` file list (do not read the big files in full).

## Do
1. `cp` the whole `printing/` folder (and `thermal_printer_service` provider usage) except `windows_*` and the USB transport. Remove `windowsRaw` and `usb` from `PrinterTransportType`, `printer_profile.dart`, `thermal_printer_service.dart` with small edits. Fix package names.
2. Do NOT change the rules in BUILD_PROMPT.md (single Bluetooth write, paced Wi-Fi write, serialized jobs, permission request first, dot widths).
3. Add a `kReverseFeedDots` user setting, default 0, in Printer settings under "Advanced".
4. Build Settings → Printers screen: type (Bluetooth / Wi-Fi / System PDF), Bluetooth device list from paired devices with a permission prompt, Wi-Fi IP + port 9100 with Test connection, paper width 58/80, font size scale, Print Test button. Hide Bluetooth on iOS with a short explanation.
5. Persist `PrinterConfig` in `shared_preferences`.

## Done when
- Bluetooth and Wi-Fi settings can be saved and reloaded.
- Print Test builds the bytes without errors (a unit test that builds a sample receipt is enough here).
- analyze has no errors.
- PROGRESS.md says plainly: "printing not yet tested on hardware" unless it was.

