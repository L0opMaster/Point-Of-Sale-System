import 'package:flutter/material.dart';

/// App-wide [Navigator]/[ScaffoldMessenger] keys, so code with no
/// [BuildContext] of its own — most notably `qr_order_events_provider.dart`,
/// which reacts to a WebSocket event and needs to show a banner/navigate
/// from outside any particular screen's widget tree — can still show a
/// snackbar or push a route. Wired into `MaterialApp` in main.dart.
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

final GlobalKey<ScaffoldMessengerState> appScaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();
