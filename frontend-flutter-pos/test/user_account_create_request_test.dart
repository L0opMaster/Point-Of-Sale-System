import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_flutter_pos/features/pos/models/user_account_model.dart';

void main() {
  UserAccountCreateRequest request({int? storeId}) => UserAccountCreateRequest(
        email: 'a@b.c',
        fullName: 'Sok',
        password: 'pw',
        roles: const ['CASHIER'],
        storeId: storeId,
      );

  test('the create payload carries storeId when a store was chosen', () {
    expect(request(storeId: 7).toJson(), {
      'email': 'a@b.c',
      'fullName': 'Sok',
      'password': 'pw',
      'roles': ['CASHIER'],
      'storeId': 7,
    });
  });

  test('without a store the payload has no storeId key at all', () {
    expect(request().toJson().containsKey('storeId'), isFalse);
  });
}
