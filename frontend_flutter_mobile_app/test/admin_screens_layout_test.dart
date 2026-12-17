import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_mobile_app/core/providers/currency_provider.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/create_employee.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/create_reservation_screen.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/create_table.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/employee_management_screen.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/order_audit_log_screen.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/permission_screen.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/pos_settings_screen.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/reservation_list_screen.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/reservation_table_picker_screen.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/role_management_screen.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/settings_modules_screen.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/table_management_screen.dart';
import 'package:frontend_flutter_mobile_app/features/pos/screens/user_account_screen.dart';
import 'package:frontend_flutter_mobile_app/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_backend.dart';

Map<String, Object> _page(List<Map<String, Object?>> rows) => {
  'content': rows,
  'number': 0,
  'size': 20,
  'totalElements': rows.length,
  'totalPages': 1,
};

FakeBackend _backend() => FakeBackend({
  '/api/settings': <String, Object>{},
  '/api/settings/payment-methods': _page([]),
  '/api/settings/currencies': _page([]),
  '/api/tables/stats': <String, Object>{},
  '/api/tables': _page([
    {
      'id': 1,
      'tableNumber': 'B1',
      'displayName': 'Table B1 With A Long Name',
      'status': 'AVAILABLE',
      'capacity': 4,
      'isActive': true,
      'section': 'Garden',
      'createdAt': '2026-10-01T00:00:00',
      'updatedAt': '2026-10-01T00:00:00',
    },
  ]),
  '/api/employees': [
    {
      'id': 1,
      'employeeCode': 'EMP-001',
      'fullName': 'Sok Dara With A Very Long Full Name',
      'email': 'sok.dara.long.address@example-company.com',
      'phone': '012 345 678',
      'position': 'Senior Cashier',
      'department': 'Front of house',
      'status': 'ACTIVE',
      'payType': 'MONTHLY',
      'baseSalary': 300,
      'openAdvanceBalance': 20,
      'unpaidExpenseTotal': 5,
    },
  ],
  '/api/users': [
    {
      'id': 1,
      'fullName': 'Sok Dara With A Very Long Full Name',
      'email': 'sok.dara.long.address@example-company.com',
      'active': true,
      'roles': ['ADMIN', 'CASHIER', 'MANAGER'],
    },
  ],
  '/api/roles': [
    {
      'id': 1,
      'name': 'CASHIER_WITH_A_LONG_ROLE_NAME',
      'permissions': [
        {'id': 1, 'name': 'PERM_SALES_CREATE', 'description': 'Create sales'},
        {
          'id': 2,
          'name': 'PERM_SETTINGS_MANAGE',
          'description': 'Manage settings',
        },
      ],
    },
  ],
  '/api/permissions': [
    {
      'id': 1,
      'name': 'PERM_SALES_CREATE',
      'description': 'Create sales and take payments for customers',
    },
  ],
  '/api/pos/reservations': [
    {
      'id': 1,
      'status': 'CONFIRMED',
      'customerName': 'Sok Dara With A Long Name',
      'customerPhone': '012 345 678',
      'guestCount': 4,
      'reservationDate': '2026-10-05',
      'reservationTime': '18:30:00',
      'tableNumber': 'B1',
      'tableDisplayName': 'Table B1 With A Long Name',
      'tableId': 1,
      'notes': 'Birthday, please prepare a cake',
      'late': false,
      'createdAt': '2026-10-04T10:00:00',
    },
  ],
  '/api/pos/order-audit-log': _page([]),
}, fallback: <String, Object>{});

Widget _app(Widget home) {
  SharedPreferences.setMockInitialValues({});
  return ProviderScope(
    overrides: [currencyCodeProvider.overrideWith((ref) async => 'USD')],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    ),
  );
}

void main() {
  final screens = <String, Widget Function()>{
    'employees': () => const EmployeeManagementScreen(),
    'create employee': () => const CreateEmployee(),
    'user accounts': () => const UserAccountScreen(),
    'roles': () => const RoleManagementScreen(),
    'permissions': () => const PermissionScreen(),
    'tables': () => const TableManagementScreen(),
    'create table': () => const CreateTable(),
    'reservations': () => const ReservationListScreen(),
    'create reservation': () => const CreateReservationScreen(),
    'reservation table picker': () => const ReservationTablePickerScreen(),
    'order audit log': () => const OrderAuditLogScreen(),
    'pos settings': () => const PosSettingsScreen(),
    'settings': () => const SettingsModulesScreen(),
  };

  for (final e in screens.entries) {
    testWidgets('${e.key} at 360 dp', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      _backend().install();
      await tester.pumpWidget(_app(e.value()));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      expect(tester.takeException(), isNull);
    });
  }
}
