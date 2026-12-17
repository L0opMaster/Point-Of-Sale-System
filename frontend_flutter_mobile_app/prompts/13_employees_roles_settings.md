# Stage 13: Employees, roles, remaining settings

Follow `00_README_RULES.md`. Goal: everything left in the desktop drawer.

## Read first
- `_pos_drawer.dart` menu list (grep for ListTile titles), `employee_management_screen.dart`, `create_employee.dart`, `user_account_screen.dart`, `role_management_screen.dart`, `permission_screen.dart`, `table_management_screen.dart`, `create_table.dart`, `table_qr_screen.dart`, reservations screens, `settings_modules_screen.dart`, `pos_settings_screen.dart`, `order_audit_log_screen.dart`.

## Do
1. Port each remaining screen to phone layouts.
2. Settings: Company Profile including logo upload, General (currency, language, shift rule), POS Settings (includes the Send order to kitchen switch, default off), taxes, payment methods, currencies. Keep the printer settings from stage 07.
3. Show the company logo in the "More" header (see `_CompanyLogoAvatar` in the desktop `_pos_drawer.dart`).
4. Respect permissions: hide screens the user's role cannot open.
5. Do about 4 screens per session; mark PARTIAL and list the rest if not finished.

## Done when
- Every menu entry from the desktop drawer exists and opens a working screen (or is listed as left in PROGRESS.md).
- analyze has no errors.

