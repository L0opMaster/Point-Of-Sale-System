# Khmer translation review

Strings added to the Flutter apps during the dashboard, drawer-regrouping and device-enrollment phases. Every one already has a Khmer text, written by a developer and **not yet reviewed by a native speaker**. Please correct the "Current Khmer" column; anything you leave unchanged is taken as approved.

How to read the table:

- **Key** is the message id in the app's translation file (shown under each section), so a correction can be applied exactly.
- Text in `{curly braces}` is a placeholder the app fills in (a name, a number, a code). Keep it unchanged, in a place that reads naturally in Khmer.
- The same key can appear for several apps (Mobile, Waiter, Kitchen share the enrollment screens). Each app has its own file, so each row is corrected separately; the texts can differ.
- If a key appears in more than one section, the latest section is the current text.
- The web admin panel is English-only for now and has no Khmer strings yet.

| Section | Strings |
|---|---|
| Terminal identity / device gate (Phase D) | 20 |
| Role dashboards & drawer regrouping (Phases F-H) | 28 |
| Cross-store filters & mobile dashboard (Phase I) | 25 |
| Device enrollment secrets (Phase J) | 17 |
| Satellite device enrollment | 18 |
| System administrator messages | 8 |
| Device enrollment messages | 13 |
| **Total** | **129** |

## Terminal identity / device gate (Phase D)

### Mobile app (`frontend_flutter_mobile_app/lib/l10n/app_km.arb`)

| Key / context | English | Current Khmer |
|---|---|---|
| `deviceRevokedTitle` | Device Revoked | ឧបករណ៍ត្រូវបានដកសិទ្ធិ |
| `deviceRevokedBody` | A manager removed this device, so it can no longer sign in. Ask a manager to reinstate it. | អ្នកគ្រប់គ្រងបានដកឧបករណ៍នេះចេញ ដូច្នេះវាមិនអាចចូលប្រើបានទៀតទេ។ សូមសុំអ្នកគ្រប់គ្រងឱ្យបើកវាឡើងវិញ។ |

### Waiter app (`frontend_flutter_waiter_order/lib/l10n/app_km.arb`)

| Key / context | English | Current Khmer |
|---|---|---|
| `deviceGateAwaitingTitle` | Waiting for assignment | កំពុងរង់ចាំការកំណត់ទៅសាខា |
| `deviceGateAwaitingBody` | Waiting for a manager to assign this device to a branch. | កំពុងរង់ចាំអ្នកគ្រប់គ្រងកំណត់ឧបករណ៍នេះទៅសាខាមួយ។ |
| `deviceGateDeviceId` | Device ID: {id} | លេខសម្គាល់ឧបករណ៍៖ {id} |
| `deviceGateLoadFailedTitle` | Could not check this device | មិនអាចពិនិត្យឧបករណ៍នេះបានទេ |
| `deviceGateLoadFailedBody` | Check the connection and try again. | សូមពិនិត្យការតភ្ជាប់ រួចព្យាយាមម្តងទៀត។ |
| `deviceGateRefresh` | Refresh | ផ្ទុកឡើងវិញ |
| `deviceGateLogout` | Sign out | ចាកចេញ |
| `deviceRevokedTitle` | Device Revoked | ឧបករណ៍ត្រូវបានដកសិទ្ធិ |
| `deviceRevokedBody` | A manager removed this device, so it can no longer sign in. Ask a manager to reinstate it. | អ្នកគ្រប់គ្រងបានដកឧបករណ៍នេះចេញ ដូច្នេះវាមិនអាចចូលប្រើបានទៀតទេ។ សូមសុំអ្នកគ្រប់គ្រងឱ្យបើកវាឡើងវិញ។ |

### Kitchen app (`frontend_flutter_displayscreen_kitchen/lib/l10n/app_km.arb`)

| Key / context | English | Current Khmer |
|---|---|---|
| `deviceGateAwaitingTitle` | Waiting for assignment | កំពុងរង់ចាំការកំណត់ទៅសាខា |
| `deviceGateAwaitingBody` | Waiting for a manager to assign this device to a branch. | កំពុងរង់ចាំអ្នកគ្រប់គ្រងកំណត់ឧបករណ៍នេះទៅសាខាមួយ។ |
| `deviceGateDeviceId` | Device ID: {id} | លេខសម្គាល់ឧបករណ៍៖ {id} |
| `deviceGateLoadFailedTitle` | Could not check this device | មិនអាចពិនិត្យឧបករណ៍នេះបានទេ |
| `deviceGateLoadFailedBody` | Check the connection and try again. | សូមពិនិត្យការតភ្ជាប់ រួចព្យាយាមម្តងទៀត។ |
| `deviceGateRefresh` | Refresh | ផ្ទុកឡើងវិញ |
| `deviceGateLogout` | Sign out | ចាកចេញ |
| `deviceRevokedTitle` | Device Revoked | ឧបករណ៍ត្រូវបានដកសិទ្ធិ |
| `deviceRevokedBody` | A manager removed this device, so it can no longer sign in. Ask a manager to reinstate it. | អ្នកគ្រប់គ្រងបានដកឧបករណ៍នេះចេញ ដូច្នេះវាមិនអាចចូលប្រើបានទៀតទេ។ សូមសុំអ្នកគ្រប់គ្រងឱ្យបើកវាឡើងវិញ។ |

## Role dashboards & drawer regrouping (Phases F-H)

### POS app (`frontend-flutter-pos/lib/l10n/app_km.arb`)

| Key / context | English | Current Khmer |
|---|---|---|
| `navHome` | Dashboard | ផ្ទាំងគ្រប់គ្រង |
| `drawerSectionOperations` | Operations | ប្រតិបត្តិការ |
| `drawerSectionInventoryCatalog` | Inventory & Catalog | ស្តុក និងកាតាឡុក |
| `drawerSectionReportsFinance` | Reports & Finance | របាយការណ៍ និងហិរញ្ញវត្ថុ |
| `drawerSectionAdministration` | Administration | រដ្ឋបាល |
| `dashboardStoreTitle` | Store Dashboard | ផ្ទាំងគ្រប់គ្រងហាង |
| `dashboardGlobalTitle` | Global Dashboard | ផ្ទាំងគ្រប់គ្រងសរុប |
| `dashboardAllStoresSubtitle` | All stores combined | ហាងទាំងអស់រួមគ្នា |
| `dashboardOpenRegister` | Open Register | បើកកន្លែងគិតលុយ |
| `dashboardOpenRegisterHint` | You can also sell: open the register for this store. | អ្នកក៏អាចលក់បានដែរ៖ បើកកន្លែងគិតលុយសម្រាប់ហាងនេះ។ |
| `dashboardTodaySales` | Today's sales | ការលក់ថ្ងៃនេះ |
| `dashboardOrdersCount` | {count} orders | {count} ការបញ្ជាទិញ |
| `dashboardOpenShifts` | Open shifts | វេនកំពុងបើក |
| `dashboardPendingApprovals` | {count} awaiting approval | {count} កំពុងរង់ចាំការអនុម័ត |
| `dashboardNoPendingApprovals` | Nothing awaiting approval | គ្មានអ្វីរង់ចាំការអនុម័តទេ |
| `dashboardHeldTickets` | Held tickets | សំបុត្រដែលបានរក្សាទុក |
| `dashboardPurchasesMonth` | Purchases this month | ការទិញខែនេះ |
| `dashboardPurchaseOrdersCount` | {count} purchase orders | {count} ការបញ្ជាទិញពីអ្នកផ្គត់ផ្គង់ |
| `dashboardFinanceMonth` | Finance this month | ហិរញ្ញវត្ថុខែនេះ |
| `dashboardExpensesLine` | Expenses {amount} | ចំណាយ {amount} |
| `dashboardIncomeLine` | Other income {amount} | ចំណូលផ្សេងៗ {amount} |
| `dashboardPickStoreHint` | Shifts and held tickets belong to one store: pick a store in the bar above to see them. | វេន និងសំបុត្រដែលបានរក្សាទុកជាកម្មសិទ្ធិរបស់ហាងមួយ៖ សូមជ្រើសរើសហាងនៅរបារខាងលើដើម្បីមើលពួកវា។ |
| `dashboardNothingToShow` | Your permissions give this dashboard nothing to show. Use the menu to open the pages you can use. | សិទ្ធិរបស់អ្នកមិនផ្តល់អ្វីសម្រាប់បង្ហាញនៅលើផ្ទាំងនេះទេ។ សូមប្រើម៉ឺនុយដើម្បីបើកទំព័រដែលអ្នកអាចប្រើបាន។ |
| `dashboardTileFailed` | Could not load | មិនអាចផ្ទុកបានទេ |
| `noAccessTitle` | No access | គ្មានសិទ្ធិចូលប្រើ |
| `noAccessBody` | You do not have permission to open this page. Use the menu to go to a page you can use, or ask a manager to give your role the permissions you need. | អ្នកមិនមានសិទ្ធិបើកទំព័រនេះទេ។ សូមប្រើម៉ឺនុយដើម្បីទៅកាន់ទំព័រដែលអ្នកអាចប្រើបាន ឬសុំអ្នកគ្រប់គ្រងឱ្យផ្តល់សិទ្ធិដែលអ្នកត្រូវការដល់តួនាទីរបស់អ្នក។ |
| `noAccessNothingBody` | Your account has no page it can open yet. Ask a manager to give your role the permissions you need. | គណនីរបស់អ្នកមិនទាន់មានទំព័រណាដែលអាចបើកបាននៅឡើយទេ។ សូមសុំអ្នកគ្រប់គ្រងឱ្យផ្តល់សិទ្ធិដែលអ្នកត្រូវការដល់តួនាទីរបស់អ្នក។ |
| `noAccessGoToStart` | Go to my start page | ទៅកាន់ទំព័រចាប់ផ្តើមរបស់ខ្ញុំ |

## Cross-store filters & mobile dashboard (Phase I)

### Mobile app (`frontend_flutter_mobile_app/lib/l10n/app_km.arb`)

| Key / context | English | Current Khmer |
|---|---|---|
| `navHome` | Dashboard | ផ្ទាំងគ្រប់គ្រង |
| `drawerSectionOperations` | Operations | ប្រតិបត្តិការ |
| `drawerSectionInventoryCatalog` | Inventory & Catalog | ស្តុក និងកាតាឡុក |
| `drawerSectionReportsFinance` | Reports & Finance | របាយការណ៍ និងហិរញ្ញវត្ថុ |
| `drawerSectionAdministration` | Administration | រដ្ឋបាល |
| `dashboardStoreTitle` | Store Dashboard | ផ្ទាំងគ្រប់គ្រងហាង |
| `dashboardGlobalTitle` | Global Dashboard | ផ្ទាំងគ្រប់គ្រងសរុប |
| `dashboardAllStoresSubtitle` | All stores combined | ហាងទាំងអស់រួមគ្នា |
| `dashboardOpenRegister` | Open Register | បើកកន្លែងគិតលុយ |
| `dashboardOpenRegisterHint` | You can also sell: open the register for this store. | អ្នកក៏អាចលក់បានដែរ៖ បើកកន្លែងគិតលុយសម្រាប់ហាងនេះ។ |
| `dashboardTodaySales` | Today's sales | ការលក់ថ្ងៃនេះ |
| `dashboardOrdersCount` | {count} orders | {count} ការបញ្ជាទិញ |
| `dashboardOpenShifts` | Open shifts | វេនកំពុងបើក |
| `dashboardPendingApprovals` | {count} awaiting approval | {count} កំពុងរង់ចាំការអនុម័ត |
| `dashboardNoPendingApprovals` | Nothing awaiting approval | គ្មានអ្វីរង់ចាំការអនុម័តទេ |
| `dashboardHeldTickets` | Held tickets | សំបុត្រដែលបានរក្សាទុក |
| `dashboardPurchasesMonth` | Purchases this month | ការទិញខែនេះ |
| `dashboardPurchaseOrdersCount` | {count} purchase orders | {count} ការបញ្ជាទិញពីអ្នកផ្គត់ផ្គង់ |
| `dashboardFinanceMonth` | Finance this month | ហិរញ្ញវត្ថុខែនេះ |
| `dashboardExpensesLine` | Expenses {amount} | ចំណាយ {amount} |
| `dashboardIncomeLine` | Other income {amount} | ចំណូលផ្សេងៗ {amount} |
| `dashboardPickStoreHint` | Shifts and held tickets belong to one store: pick a store in the bar above to see them. | វេន និងសំបុត្រដែលបានរក្សាទុកជាកម្មសិទ្ធិរបស់ហាងមួយ៖ សូមជ្រើសរើសហាងនៅរបារខាងលើដើម្បីមើលពួកវា។ |
| `dashboardNothingToShow` | Your permissions give this dashboard nothing to show. Use the menu to open the pages you can use. | សិទ្ធិរបស់អ្នកមិនផ្តល់អ្វីសម្រាប់បង្ហាញនៅលើផ្ទាំងនេះទេ។ សូមប្រើម៉ឺនុយដើម្បីបើកទំព័រដែលអ្នកអាចប្រើបាន។ |
| `dashboardTileFailed` | Could not load | មិនអាចផ្ទុកបានទេ |
| `navFinance` | Finance | ហិរញ្ញវត្ថុ |

## Device enrollment secrets (Phase J)

### POS app (`frontend-flutter-pos/lib/l10n/app_km.arb`)

| Key / context | English | Current Khmer |
|---|---|---|
| `deviceSecurityTitle` | Device security | សុវត្ថិភាពឧបករណ៍ |
| `deviceSecurityEnrolled` | This POS is enrolled: only this device can sign in with its terminal id. | POS នេះបានចុះឈ្មោះហើយ៖ មានតែឧបករណ៍នេះទេដែលអាចចូលដោយប្រើលេខសម្គាល់ស្ថានីយរបស់វា។ |
| `deviceSecurityNotEnrolled` | This POS is not enrolled yet: anyone who learns its terminal id could sign in as it. | POS នេះមិនទាន់ចុះឈ្មោះនៅឡើយទេ៖ អ្នកណាដែលដឹងលេខសម្គាល់ស្ថានីយរបស់វា អាចចូលក្នុងនាមវាបាន។ |
| `deviceSecurityEnrollThis` | Enroll this device | ចុះឈ្មោះឧបករណ៍នេះ |
| `deviceSecurityCodeForOther` | Code for another device | លេខកូដសម្រាប់ឧបករណ៍ផ្សេង |
| `deviceSecurityEnrolledDone` | This device is now enrolled | ឧបករណ៍នេះបានចុះឈ្មោះហើយ |
| `deviceSecurityFailed` | Could not enroll this device: {error} | មិនអាចចុះឈ្មោះឧបករណ៍នេះបានទេ៖ {error} |
| `deviceSecurityCodeTitle` | Enrollment code | លេខកូដចុះឈ្មោះ |
| `deviceSecurityCodeBody` | Type this code on the new device when it asks for one. It works once, for {minutes} minutes. | វាយលេខកូដនេះនៅលើឧបករណ៍ថ្មី នៅពេលវាសុំ។ វាប្រើបានតែម្តង ក្នុងរយៈពេល {minutes} នាទី។ |
| `deviceSecurityAskManager` | Ask a manager to enroll this device. | សូមសុំអ្នកគ្រប់គ្រងឱ្យចុះឈ្មោះឧបករណ៍នេះ។ |
| `enrollPromptTitle` | Enroll this device | ចុះឈ្មោះឧបករណ៍នេះ |
| `enrollPromptNotEnrolled` | This device must be enrolled before anyone can sign in on it. Ask a manager for an enrollment code (Register & POS Device, Code for another device) and type it here. | ឧបករណ៍នេះត្រូវតែចុះឈ្មោះ មុនពេលនរណាម្នាក់អាចចូលប្រើវាបាន។ សូមសុំលេខកូដចុះឈ្មោះពីអ្នកគ្រប់គ្រង (កន្លែងគិតលុយ និងឧបករណ៍ POS, លេខកូដសម្រាប់ឧបករណ៍ផ្សេង) ហើយវាយវានៅទីនេះ។ |
| `enrollPromptSecretInvalid` | This device could not prove its identity: its device secret is missing or no longer valid. Ask a manager for a new enrollment code and type it here. | ឧបករណ៍នេះមិនអាចបញ្ជាក់អត្តសញ្ញាណរបស់វាបានទេ៖ សោសម្ងាត់ឧបករណ៍របស់វាបាត់ ឬលែងមានសុពលភាព។ សូមសុំលេខកូដចុះឈ្មោះថ្មីពីអ្នកគ្រប់គ្រង ហើយវាយវានៅទីនេះ។ |
| `enrollCodeLabel` | Enrollment code | លេខកូដចុះឈ្មោះ |
| `enrollSubmit` | Enroll and sign in | ចុះឈ្មោះ និងចូល |
| `enrollCodeInvalid` | That code is not valid (unknown, already used or expired). | លេខកូដនោះមិនត្រឹមត្រូវទេ (មិនស្គាល់ ប្រើរួចហើយ ឬផុតកំណត់)។ |
| `deviceMgmtEnrolled` | Enrolled | បានចុះឈ្មោះ |

## Satellite device enrollment

### Mobile app (`frontend_flutter_mobile_app/lib/l10n/app_km.arb`)

| Key / context | English | Current Khmer |
|---|---|---|
| `enrollPromptTitle` | Enroll this device | ចុះឈ្មោះឧបករណ៍នេះ |
| `enrollPromptNotEnrolled` | This device must be enrolled before anyone can sign in on it. Ask a manager for an enrollment code (on the POS: Register & POS Device, Code for another device) and type it here. | ឧបករណ៍នេះត្រូវតែចុះឈ្មោះ មុនពេលនរណាម្នាក់អាចចូលប្រើវាបាន។ សូមសុំលេខកូដចុះឈ្មោះពីអ្នកគ្រប់គ្រង (នៅលើ POS៖ កន្លែងគិតលុយ និងឧបករណ៍ POS, លេខកូដសម្រាប់ឧបករណ៍ផ្សេង) ហើយវាយវានៅទីនេះ។ |
| `enrollPromptSecretInvalid` | This device could not prove its identity: its device secret is missing or no longer valid. Ask a manager for a new enrollment code and type it here. | ឧបករណ៍នេះមិនអាចបញ្ជាក់អត្តសញ្ញាណរបស់វាបានទេ៖ សោសម្ងាត់ឧបករណ៍របស់វាបាត់ ឬលែងមានសុពលភាព។ សូមសុំលេខកូដចុះឈ្មោះថ្មីពីអ្នកគ្រប់គ្រង ហើយវាយវានៅទីនេះ។ |
| `enrollCodeLabel` | Enrollment code | លេខកូដចុះឈ្មោះ |
| `enrollSubmit` | Enroll and sign in | ចុះឈ្មោះ និងចូល |
| `enrollCodeInvalid` | That code is not valid (unknown, already used or expired). | លេខកូដនោះមិនត្រឹមត្រូវទេ (មិនស្គាល់ ប្រើរួចហើយ ឬផុតកំណត់)។ |

### Waiter app (`frontend_flutter_waiter_order/lib/l10n/app_km.arb`)

| Key / context | English | Current Khmer |
|---|---|---|
| `enrollPromptTitle` | Enroll this device | ចុះឈ្មោះឧបករណ៍នេះ |
| `enrollPromptNotEnrolled` | This device must be enrolled before anyone can sign in on it. Ask a manager for an enrollment code (on the POS: Register & POS Device, Code for another device) and type it here. | ឧបករណ៍នេះត្រូវតែចុះឈ្មោះ មុនពេលនរណាម្នាក់អាចចូលប្រើវាបាន។ សូមសុំលេខកូដចុះឈ្មោះពីអ្នកគ្រប់គ្រង (នៅលើ POS៖ កន្លែងគិតលុយ និងឧបករណ៍ POS, លេខកូដសម្រាប់ឧបករណ៍ផ្សេង) ហើយវាយវានៅទីនេះ។ |
| `enrollPromptSecretInvalid` | This device could not prove its identity: its device secret is missing or no longer valid. Ask a manager for a new enrollment code and type it here. | ឧបករណ៍នេះមិនអាចបញ្ជាក់អត្តសញ្ញាណរបស់វាបានទេ៖ សោសម្ងាត់ឧបករណ៍របស់វាបាត់ ឬលែងមានសុពលភាព។ សូមសុំលេខកូដចុះឈ្មោះថ្មីពីអ្នកគ្រប់គ្រង ហើយវាយវានៅទីនេះ។ |
| `enrollCodeLabel` | Enrollment code | លេខកូដចុះឈ្មោះ |
| `enrollSubmit` | Enroll and sign in | ចុះឈ្មោះ និងចូល |
| `enrollCodeInvalid` | That code is not valid (unknown, already used or expired). | លេខកូដនោះមិនត្រឹមត្រូវទេ (មិនស្គាល់ ប្រើរួចហើយ ឬផុតកំណត់)។ |

### Kitchen app (`frontend_flutter_displayscreen_kitchen/lib/l10n/app_km.arb`)

| Key / context | English | Current Khmer |
|---|---|---|
| `enrollPromptTitle` | Enroll this device | ចុះឈ្មោះឧបករណ៍នេះ |
| `enrollPromptNotEnrolled` | This device must be enrolled before anyone can sign in on it. Ask a manager for an enrollment code (on the POS: Register & POS Device, Code for another device) and type it here. | ឧបករណ៍នេះត្រូវតែចុះឈ្មោះ មុនពេលនរណាម្នាក់អាចចូលប្រើវាបាន។ សូមសុំលេខកូដចុះឈ្មោះពីអ្នកគ្រប់គ្រង (នៅលើ POS៖ កន្លែងគិតលុយ និងឧបករណ៍ POS, លេខកូដសម្រាប់ឧបករណ៍ផ្សេង) ហើយវាយវានៅទីនេះ។ |
| `enrollPromptSecretInvalid` | This device could not prove its identity: its device secret is missing or no longer valid. Ask a manager for a new enrollment code and type it here. | ឧបករណ៍នេះមិនអាចបញ្ជាក់អត្តសញ្ញាណរបស់វាបានទេ៖ សោសម្ងាត់ឧបករណ៍របស់វាបាត់ ឬលែងមានសុពលភាព។ សូមសុំលេខកូដចុះឈ្មោះថ្មីពីអ្នកគ្រប់គ្រង ហើយវាយវានៅទីនេះ។ |
| `enrollCodeLabel` | Enrollment code | លេខកូដចុះឈ្មោះ |
| `enrollSubmit` | Enroll and sign in | ចុះឈ្មោះ និងចូល |
| `enrollCodeInvalid` | That code is not valid (unknown, already used or expired). | លេខកូដនោះមិនត្រឹមត្រូវទេ (មិនស្គាល់ ប្រើរួចហើយ ឬផុតកំណត់)។ |

## System administrator messages

Only a system administrator can now create stores and registers and enroll or assign devices, so these messages name that person instead of a manager or an owner.

The English of the first six POS rows has changed, but their Khmer has not: it is still the old text that says manager (or owner), so each one needs a new translation. Please use the same term for "system administrator" in all of them, so staff always know who to ask. The current term is the one in the last row, អ្នកគ្រប់គ្រងប្រព័ន្ធ.

`rolePermissionSystemAdminOnly` is new. It already says the right thing and only needs checking.

### POS app (`frontend-flutter-pos/lib/l10n/app_km.arb`)

| Key / context | English | Current Khmer |
|---|---|---|
| `registerDeviceContactManager` | Contact a system administrator to assign this POS to a register. | សូមទាក់ទងអ្នកគ្រប់គ្រងដើម្បីកំណត់ POS នេះទៅម៉ាស៊ីនគិតលុយ។ |
| `deviceGateNotRegisteredBody` | This device is not registered to a POS terminal. Please ask a system administrator. | ឧបករណ៍នេះមិនទាន់បានចុះឈ្មោះជាស្ថានីយ POS ទេ។ សូមសួរអ្នកគ្រប់គ្រង។ |
| `deviceSecurityAskManager` | Ask a system administrator to enroll this device. | សូមសុំអ្នកគ្រប់គ្រងឱ្យចុះឈ្មោះឧបករណ៍នេះ។ |
| `inventoryStoreUnboundMessage` | Inventory belongs to a store, and this POS gets its store from its register. Ask a system administrator to assign this device to an active register, then try again. | ស្តុកជាកម្មសិទ្ធិរបស់ហាងមួយ ហើយ POS នេះដឹងហាងរបស់វាតាមរយៈម៉ាស៊ីនគិតលុយ។ សូមឱ្យអ្នកគ្រប់គ្រងកំណត់ឧបករណ៍នេះទៅម៉ាស៊ីនគិតលុយដែលដំណើរការ រួចព្យាយាមម្តងទៀត។ |
| `storesRegistersNotAllowed` | Only a system administrator can manage stores and registers. | មានតែម្ចាស់ ឬអ្នកគ្រប់គ្រងប៉ុណ្ណោះដែលអាចគ្រប់គ្រងហាង និងម៉ាស៊ីនគិតលុយ។ |
| `deviceMgmtReinstateBody` | This device will be able to sign in again. It comes back bound to no register; a system administrator assigns one before it can sell. | ឧបករណ៍នេះនឹងអាចចូលម្តងទៀត។ វាត្រឡប់មកវិញដោយមិនទាន់ភ្ជាប់ម៉ាស៊ីនគិតលុយ ត្រូវឱ្យអ្នកគ្រប់គ្រងកំណត់ម៉ាស៊ីនគិតលុយមុនពេលវាអាចលក់។ |
| `rolePermissionSystemAdminOnly` | Only a system administrator can change this. | មានតែអ្នកគ្រប់គ្រងប្រព័ន្ធប៉ុណ្ណោះដែលអាចផ្លាស់ប្ដូរវាបាន។ |

### Mobile app (`frontend_flutter_mobile_app/lib/l10n/app_km.arb`)

| Key / context | English | Current Khmer |
|---|---|---|
| `rolePermissionSystemAdminOnly` | Only a system administrator can change this. | មានតែអ្នកគ្រប់គ្រងប្រព័ន្ធប៉ុណ្ណោះដែលអាចផ្លាស់ប្ដូរវាបាន។ |

## Device enrollment messages

The last messages that sent staff to a manager for something only a system administrator can do: enrollment codes, reinstating a device, and assigning a device to a branch.

The English has changed, but the Khmer has not: it is still the old text that says manager, so each row needs a new translation. Please use the same term as the System administrator messages section above.

`deviceRevokedBody` also changes in meaning: the first sentence no longer says who removed the device, only that it was removed.

### POS app (`frontend-flutter-pos/lib/l10n/app_km.arb`)

| Key / context | English | Current Khmer |
|---|---|---|
| `enrollPromptNotEnrolled` | This device must be enrolled before anyone can sign in on it. Ask a system administrator for an enrollment code (Register & POS Device, Code for another device) and type it here. | ឧបករណ៍នេះត្រូវតែចុះឈ្មោះ មុនពេលនរណាម្នាក់អាចចូលប្រើវាបាន។ សូមសុំលេខកូដចុះឈ្មោះពីអ្នកគ្រប់គ្រង (កន្លែងគិតលុយ និងឧបករណ៍ POS, លេខកូដសម្រាប់ឧបករណ៍ផ្សេង) ហើយវាយវានៅទីនេះ។ |
| `enrollPromptSecretInvalid` | This device could not prove its identity: its device secret is missing or no longer valid. Ask a system administrator for a new enrollment code and type it here. | ឧបករណ៍នេះមិនអាចបញ្ជាក់អត្តសញ្ញាណរបស់វាបានទេ៖ សោសម្ងាត់ឧបករណ៍របស់វាបាត់ ឬលែងមានសុពលភាព។ សូមសុំលេខកូដចុះឈ្មោះថ្មីពីអ្នកគ្រប់គ្រង ហើយវាយវានៅទីនេះ។ |

### Mobile app (`frontend_flutter_mobile_app/lib/l10n/app_km.arb`)

| Key / context | English | Current Khmer |
|---|---|---|
| `enrollPromptNotEnrolled` | This device must be enrolled before anyone can sign in on it. Ask a system administrator for an enrollment code (on the POS: Register & POS Device, Code for another device) and type it here. | ឧបករណ៍នេះត្រូវតែចុះឈ្មោះ មុនពេលនរណាម្នាក់អាចចូលប្រើវាបាន។ សូមសុំលេខកូដចុះឈ្មោះពីអ្នកគ្រប់គ្រង (នៅលើ POS៖ កន្លែងគិតលុយ និងឧបករណ៍ POS, លេខកូដសម្រាប់ឧបករណ៍ផ្សេង) ហើយវាយវានៅទីនេះ។ |
| `enrollPromptSecretInvalid` | This device could not prove its identity: its device secret is missing or no longer valid. Ask a system administrator for a new enrollment code and type it here. | ឧបករណ៍នេះមិនអាចបញ្ជាក់អត្តសញ្ញាណរបស់វាបានទេ៖ សោសម្ងាត់ឧបករណ៍របស់វាបាត់ ឬលែងមានសុពលភាព។ សូមសុំលេខកូដចុះឈ្មោះថ្មីពីអ្នកគ្រប់គ្រង ហើយវាយវានៅទីនេះ។ |
| `deviceRevokedBody` | This device was removed, so it can no longer sign in. Ask a system administrator to reinstate it. | អ្នកគ្រប់គ្រងបានដកឧបករណ៍នេះចេញ ដូច្នេះវាមិនអាចចូលប្រើបានទៀតទេ។ សូមសុំអ្នកគ្រប់គ្រងឱ្យបើកវាឡើងវិញ។ |

### Waiter app (`frontend_flutter_waiter_order/lib/l10n/app_km.arb`)

| Key / context | English | Current Khmer |
|---|---|---|
| `enrollPromptNotEnrolled` | This device must be enrolled before anyone can sign in on it. Ask a system administrator for an enrollment code (on the POS: Register & POS Device, Code for another device) and type it here. | ឧបករណ៍នេះត្រូវតែចុះឈ្មោះ មុនពេលនរណាម្នាក់អាចចូលប្រើវាបាន។ សូមសុំលេខកូដចុះឈ្មោះពីអ្នកគ្រប់គ្រង (នៅលើ POS៖ កន្លែងគិតលុយ និងឧបករណ៍ POS, លេខកូដសម្រាប់ឧបករណ៍ផ្សេង) ហើយវាយវានៅទីនេះ។ |
| `enrollPromptSecretInvalid` | This device could not prove its identity: its device secret is missing or no longer valid. Ask a system administrator for a new enrollment code and type it here. | ឧបករណ៍នេះមិនអាចបញ្ជាក់អត្តសញ្ញាណរបស់វាបានទេ៖ សោសម្ងាត់ឧបករណ៍របស់វាបាត់ ឬលែងមានសុពលភាព។ សូមសុំលេខកូដចុះឈ្មោះថ្មីពីអ្នកគ្រប់គ្រង ហើយវាយវានៅទីនេះ។ |
| `deviceRevokedBody` | This device was removed, so it can no longer sign in. Ask a system administrator to reinstate it. | អ្នកគ្រប់គ្រងបានដកឧបករណ៍នេះចេញ ដូច្នេះវាមិនអាចចូលប្រើបានទៀតទេ។ សូមសុំអ្នកគ្រប់គ្រងឱ្យបើកវាឡើងវិញ។ |
| `deviceGateAwaitingBody` | Waiting for a system administrator to assign this device to a branch. | កំពុងរង់ចាំអ្នកគ្រប់គ្រងកំណត់ឧបករណ៍នេះទៅសាខាមួយ។ |

### Kitchen app (`frontend_flutter_displayscreen_kitchen/lib/l10n/app_km.arb`)

| Key / context | English | Current Khmer |
|---|---|---|
| `enrollPromptNotEnrolled` | This device must be enrolled before anyone can sign in on it. Ask a system administrator for an enrollment code (on the POS: Register & POS Device, Code for another device) and type it here. | ឧបករណ៍នេះត្រូវតែចុះឈ្មោះ មុនពេលនរណាម្នាក់អាចចូលប្រើវាបាន។ សូមសុំលេខកូដចុះឈ្មោះពីអ្នកគ្រប់គ្រង (នៅលើ POS៖ កន្លែងគិតលុយ និងឧបករណ៍ POS, លេខកូដសម្រាប់ឧបករណ៍ផ្សេង) ហើយវាយវានៅទីនេះ។ |
| `enrollPromptSecretInvalid` | This device could not prove its identity: its device secret is missing or no longer valid. Ask a system administrator for a new enrollment code and type it here. | ឧបករណ៍នេះមិនអាចបញ្ជាក់អត្តសញ្ញាណរបស់វាបានទេ៖ សោសម្ងាត់ឧបករណ៍របស់វាបាត់ ឬលែងមានសុពលភាព។ សូមសុំលេខកូដចុះឈ្មោះថ្មីពីអ្នកគ្រប់គ្រង ហើយវាយវានៅទីនេះ។ |
| `deviceRevokedBody` | This device was removed, so it can no longer sign in. Ask a system administrator to reinstate it. | អ្នកគ្រប់គ្រងបានដកឧបករណ៍នេះចេញ ដូច្នេះវាមិនអាចចូលប្រើបានទៀតទេ។ សូមសុំអ្នកគ្រប់គ្រងឱ្យបើកវាឡើងវិញ។ |
| `deviceGateAwaitingBody` | Waiting for a system administrator to assign this device to a branch. | កំពុងរង់ចាំអ្នកគ្រប់គ្រងកំណត់ឧបករណ៍នេះទៅសាខាមួយ។ |
