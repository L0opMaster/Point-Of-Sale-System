import 'dart:async';
import 'dart:ffi';
import 'dart:io' show Platform;

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

/// Brings this app's own Windows "Print Setup" dialog in front of the app
/// window.
///
/// The `printing` plugin opens the driver's dialog without making it the
/// foreground window, so on a POS terminal it often appears *behind* the
/// full-screen app and looks like nothing happened. The dialog is a standard
/// `#32770` window owned by this process, so this polls for such windows for
/// [within] and raises each new one once (topmost + foreground).
///
/// Windows only; a no-op anywhere else and never throws — failing to raise the
/// dialog must not stop the print.
Future<void> raiseOwnPrintDialog(
    {Duration within = const Duration(seconds: 10)}) async {
  if (!Platform.isWindows) return;
  try {
    final myPid = GetCurrentProcessId();
    final dialogClass = '#32770'.toNativeUtf16();
    final pidOut = calloc<Uint32>();
    final raised = <int>{};
    try {
      final deadline = DateTime.now().add(within);
      while (DateTime.now().isBefore(deadline)) {
        var hwnd = 0;
        while ((hwnd = FindWindowEx(0, hwnd, dialogClass, nullptr)) != 0) {
          if (raised.contains(hwnd) || IsWindowVisible(hwnd) == 0) continue;
          GetWindowThreadProcessId(hwnd, pidOut);
          if (pidOut.value != myPid) continue;
          raised.add(hwnd);
          SetWindowPos(hwnd, HWND_TOPMOST, 0, 0, 0, 0,
              SWP_NOMOVE | SWP_NOSIZE | SWP_SHOWWINDOW);
          SetForegroundWindow(hwnd);
        }
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    } finally {
      calloc.free(dialogClass);
      calloc.free(pidOut);
    }
  } catch (_) {
    // Best effort only.
  }
}
