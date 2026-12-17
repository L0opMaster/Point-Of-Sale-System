# Stage 02: Login and app shell

Follow `00_README_RULES.md`. Goal: login works against the backend, the user can change the server address, and the phone navigation shell exists.

## Read first
- `frontend-flutter-pos/lib/features/auth/screens/login_screen.dart` (read only what you need).
- `frontend_flutter_waiter_order/lib/features/auth` and `main.dart` for the phone pattern (grep first).
- `frontend-flutter-pos/lib/core/config/app_config.dart` (baseUrl).

## Do
1. Make the backend address a saved setting (`shared_preferences`), shown on the login screen under a "Server" option, with the `--dart-define=API_BASE_URL` override kept. Add a "Test connection" button.
2. Port the login screen to a phone layout (single column, keyboard safe). Reuse `AuthService` and the auth provider.
3. Build the app shell: a bottom navigation bar (Register, Tickets, Receipts, More). Each tab can be a placeholder page. "More" lists the management areas as placeholders for later stages.
4. Add language switch (English/Khmer) and logout in "More".
5. Port the route table in `main.dart` only for screens that exist so far.

## Done when
- You can log in with a real backend account and stay logged in after restart.
- Wrong password and unreachable server show clear messages.
- Navigation shell works in English and Khmer.
- `flutter analyze` has no errors.

