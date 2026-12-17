# Khmer strings to review

Prepared 2026-10-17 for the owner's own review (decision 6). **Every Khmer text below was drafted by an AI assistant, not by a native speaker.** Nothing has been checked by a person. The English column is what the app shows today; the Khmer column is what a Khmer-language user would see.

The same text is in **both** apps (checked: identical): `MenaLeabTest/frontend-flutter-pos/lib/l10n/app_km.arb` and `MenaLeabTest/frontend_flutter_mobile_app/lib/l10n/app_km.arb`. To change a text, edit it in both `app_km.arb` files, then run `flutter gen-l10n` in each app (the generated files under `lib/l10n/generated/` are tracked and change with it). `quantity_l10n_test.dart` only checks that the Khmer text exists, is not empty and differs from the English one; it cannot judge the wording.

Words worth a native reader's attention: the word for *fraction* (ប្រភាគ), *whole numbers* (ចំនួនគត់), *decimal places* (ខ្ទង់ក្រោយក្បៀស), *cost* (តម្លៃដើម, the purchase cost of an item, not the selling price) and *reason* (មូលហេតុ).

## A. The 7 strings added in Stage 8 (fractional quantities)

| Key | English | Draft Khmer | Where it appears | When it is shown |
|---|---|---|---|---|
| `unitAllowsFractionTitle` | Allows fractions | អនុញ្ញាតប្រភាគ | Items → Units → unit form (new or edit), both apps | Title of the switch that says whether quantities of this unit may have a fraction (for example 1.5 kg). |
| `unitAllowsFractionSubtitle` | Off = whole numbers only (e.g. boxes). Quantities allow up to 3 decimals when on. | បិទ = អនុញ្ញាតតែចំនួនគត់ (ឧ. ប្រអប់)។ ពេលបើក អនុញ្ញាតរហូតដល់ ៣ ខ្ទង់ក្រោយក្បៀស។ | Items → Units → unit form, both apps | Explanation under that switch. Says off = whole numbers only (boxes), on = up to 3 decimals. |
| `quantityErrorInvalid` | Enter a valid number | សូមបញ្ចូលលេខត្រឹមត្រូវ | Any quantity field (see list below) | Shown when the typed text is not a number (letters, two points, a lone minus). |
| `quantityErrorTooManyDecimals` | At most 3 decimal places | អនុញ្ញាតយ៉ាងច្រើន ៣ ខ្ទង់ក្រោយក្បៀស | Any quantity field | Shown when more than 3 decimals are typed or pasted into a unit that allows fractions. |
| `quantityErrorWholeOnly` | This unit allows whole numbers only | ឯកតានេះអនុញ្ញាតតែចំនួនគត់ | Any quantity field | Shown when a fraction (2.5) is entered for a product whose unit is whole-only. |
| `quantityErrorNotPositive` | Must be greater than 0 | ត្រូវតែធំជាង ០ | Any quantity field that must be above zero | Shown when 0 (or a negative number) is entered where a positive quantity is required. |
| `quantityErrorTooLarge` | Number is too large | ចំនួនធំពេក | Any quantity field | Shown when the number has more than 19 whole digits. |

**"Any quantity field" means these forms (both apps):** New transfer (quantity per line); New purchase order (quantity per line); Receive goods (the "Receive now" box); New / edit recipe (output quantity and component quantities); Stock adjustment ("Quantity change"); Inventory count (counted quantity dialog); Daily purchase (quantity, 3 decimals only). The messages appear under the field while typing or in a red message when saving.

## B. The 8 strings added in Stage 9 (product cost is no longer edited on the item form)

These are not part of the 7 you asked about; they come from the cost decision (a normal save never writes the cost; a separate "Adjust cost" action does). They are listed here so the Khmer review is in one place.

| Key | English | Draft Khmer | Where it appears | When it is shown |
|---|---|---|---|---|
| `itemManagementAdjustCost` | Adjust cost | កែតម្លៃដើម | Items → Edit item → under the Cost field (button) | Button that opens the cost adjustment dialog. Only shown when editing an existing item. |
| `itemManagementAdjustCostTitle` | Adjust cost | កែតម្លៃដើម | Items → Edit item → Adjust cost dialog | Title of that dialog. |
| `itemManagementAdjustCostCurrent` | Current cost: {cost} | តម្លៃដើមបច្ចុប្បន្ន៖ {cost} | Adjust cost dialog | Line showing the cost on record. {cost} is a number such as 2.86. |
| `itemManagementAdjustCostNewLabel` | New cost * | តម្លៃដើមថ្មី * | Adjust cost dialog | Label of the field for the new cost. |
| `itemManagementAdjustCostReasonLabel` | Reason * | មូលហេតុ * | Adjust cost dialog | Label of the field for the reason (required, kept in the audit log). |
| `itemManagementAdjustCostReasonHint` | Why is the cost changing? | ហេតុអ្វីបានជាកែតម្លៃដើម? | Adjust cost dialog | Grey hint inside the reason field. |
| `itemManagementCostReadOnlyHint` | Set by purchases. Use "Adjust cost" to correct it. | កំណត់ដោយការទិញ។ ប្រើ "កែតម្លៃដើម" ដើម្បីកែតម្រូវ។ | Items → Edit item → under the Cost field | Helper text explaining why the Cost field cannot be typed in while editing. Contains the quoted button name; keep it equal to the button text. |
| `itemManagementAdjustCostDone` | Cost adjusted to {cost} | បានកែតម្លៃដើមទៅ {cost} | Items → Edit item (message after saving the adjustment) | Green message after the cost was changed. {cost} is the new cost. |

The two strings with `{cost}` take a number; keep `{cost}` exactly as written (including the braces) in the Khmer text.

## C. The 1 string added in Stage 10 (Adjust cost refused with HTTP 403)

| Key | English | Draft Khmer | Where it appears | When it is shown |
|---|---|---|---|---|
| `itemManagementAdjustCostForbidden` | You do not have permission to adjust product cost. Ask an owner or a manager who can manage products. | អ្នកមិនមានសិទ្ធិកែតម្លៃដើមទំនិញទេ។ សូមសួរម្ចាស់ ឬអ្នកគ្រប់គ្រងដែលមានសិទ្ធិគ្រប់គ្រងទំនិញ។ | Items → Edit item → Adjust cost dialog, both apps (red message) | The server answered 403 to the cost adjustment (the user lacks the product-manage permission). The cost is unchanged. Any other failure still shows the generic save error. |

Drafted by an AI assistant, not by a native speaker; same text in both apps.

## D. The 21 strings added in Stage 15 (Settings -> Stores & Registers, POS app only)

All keys start with `storesRegisters` in `MenaLeabTest/frontend-flutter-pos/lib/l10n/app_km.arb` (title, settings subtitle, not-allowed text, add/edit store, add/edit register, field labels Name/Address/Phone/Code, code hint, Required, no stores, no registers, Active, shift in progress, Saved, load failed, forbidden, and `storesRegistersSaveFailed` with a `{detail}` placeholder that must stay exactly as written). **AI drafts, not reviewed by a native speaker.** Review them in the file; the English texts are in `app_en.arb`. The mobile app does not have this screen yet.

## Checklist for the reviewer

- [ ] Section A: 7 rows read and approved or corrected
- [ ] Section B: 8 rows read and approved or corrected
- [ ] Section C: 1 row read and approved or corrected
- [ ] Section D: the 21 `storesRegisters*` strings read in `app_km.arb`
- [ ] `{cost}` placeholders kept in both rows that have them
- [ ] The quoted button name in `itemManagementCostReadOnlyHint` is the same as `itemManagementAdjustCost`
- [ ] Edited in **both** `app_km.arb` files, then `flutter gen-l10n` run in both apps, then both apps' tests run

## C. The 50 strings added in Phase 2B (roles and permissions, both apps)

Drafted by an AI assistant, **not reviewed by a native speaker**, like everything above. They are in `app_en.arb` and `app_km.arb` of BOTH apps (`frontend-flutter-pos` and `frontend_flutter_mobile_app`); to change a text, edit it in both `app_km.arb` files and run `flutter gen-l10n` in each app. Words worth a native reader's attention: *manager approval* (ការអនុម័តពីអ្នកគ្រប់គ្រង), *cash-out* (ការដកប្រាក់ចេញ), *permission* (សិទ្ធិ), *role* (តួនាទី), *session* (សម័យការងារ). Placeholders such as `{action}` and `{role}` are filled in by the app and must stay in the text.

| Key | English | Draft Khmer | Where it appears | When it is shown |
|---|---|---|---|---|
| `approvalDialogTitle` | Manager approval | ការអនុម័តពីអ្នកគ្រប់គ្រង | POS and mobile: the manager approval dialog | When a cashier does a void, refund, restore, discount above the store limit, price change or a cash-out above the limit |
| `approvalDialogExplain` | {action} needs a manager's approval. Ask a manager to enter their e-mail and password. | {action} ត្រូវការការអនុម័តពីអ្នកគ្រប់គ្រង។ សូមឱ្យអ្នកគ្រប់គ្រងបញ្ចូលអ៊ីមែល និងពាក្យសម្ងាត់របស់គាត់។ | POS and mobile: the manager approval dialog | When a cashier does a void, refund, restore, discount above the store limit, price change or a cash-out above the limit |
| `approvalDialogAmount` | Amount: {amount} | ចំនួនទឹកប្រាក់៖ {amount} | POS and mobile: the manager approval dialog | When a cashier does a void, refund, restore, discount above the store limit, price change or a cash-out above the limit |
| `approvalApproverEmail` | Manager e-mail | អ៊ីមែលអ្នកគ្រប់គ្រង | POS and mobile: the manager approval dialog | When a cashier does a void, refund, restore, discount above the store limit, price change or a cash-out above the limit |
| `approvalApproverPassword` | Manager password | ពាក្យសម្ងាត់អ្នកគ្រប់គ្រង | POS and mobile: the manager approval dialog | When a cashier does a void, refund, restore, discount above the store limit, price change or a cash-out above the limit |
| `approvalReasonOptional` | Reason (optional) | មូលហេតុ (មិនបង្ខំ) | POS and mobile: the manager approval dialog | When a cashier does a void, refund, restore, discount above the store limit, price change or a cash-out above the limit |
| `approvalApprove` | Approve | អនុម័ត | POS and mobile: the manager approval dialog | When a cashier does a void, refund, restore, discount above the store limit, price change or a cash-out above the limit |
| `approvalCredentialsRequired` | Enter the manager's e-mail and password. | សូមបញ្ចូលអ៊ីមែល និងពាក្យសម្ងាត់របស់អ្នកគ្រប់គ្រង។ | POS and mobile: the manager approval dialog | When a cashier does a void, refund, restore, discount above the store limit, price change or a cash-out above the limit |
| `approvalCancelled` | Approval cancelled. Nothing was done. | បានបោះបង់ការអនុម័ត។ មិនមានអ្វីត្រូវបានធ្វើទេ។ | POS and mobile: the manager approval dialog | When a cashier does a void, refund, restore, discount above the store limit, price change or a cash-out above the limit |
| `approvalActionVoidSale` | Voiding this sale | ការលុបចោលការលក់នេះ | POS and mobile: the manager approval dialog | When a cashier does a void, refund, restore, discount above the store limit, price change or a cash-out above the limit |
| `approvalActionRestoreSale` | Restoring this sale | ការស្ដារការលក់នេះ | POS and mobile: the manager approval dialog | When a cashier does a void, refund, restore, discount above the store limit, price change or a cash-out above the limit |
| `approvalActionRefund` | This refund | ការសងប្រាក់វិញនេះ | POS and mobile: the manager approval dialog | When a cashier does a void, refund, restore, discount above the store limit, price change or a cash-out above the limit |
| `approvalActionDiscount` | A discount above the limit | ការបញ្ចុះតម្លៃលើសកម្រិត | POS and mobile: the manager approval dialog | When a cashier does a void, refund, restore, discount above the store limit, price change or a cash-out above the limit |
| `approvalActionPriceOverride` | A change of price | ការប្ដូរតម្លៃ | POS and mobile: the manager approval dialog | When a cashier does a void, refund, restore, discount above the store limit, price change or a cash-out above the limit |
| `approvalActionCashOut` | A cash-out above the limit | ការដកប្រាក់ចេញលើសកម្រិត | POS and mobile: the manager approval dialog | When a cashier does a void, refund, restore, discount above the store limit, price change or a cash-out above the limit |
| `approvalActionUnknown` | This action | សកម្មភាពនេះ | POS and mobile: the manager approval dialog | When a cashier does a void, refund, restore, discount above the store limit, price change or a cash-out above the limit |
| `permissionDeniedMessage` | You do not have permission to do this. | អ្នកមិនមានសិទ្ធិធ្វើសកម្មភាពនេះទេ។ | Any screen that shows a failed action | When the server answers 403 (you may not do this) |
| `sessionEndedNotice` | Your session ended, please log in again. | សម័យការងាររបស់អ្នកបានបញ្ចប់ សូមចូលម្ដងទៀត។ | Login screen, both apps | After the server ended the session (role or password changed, account switched off) |
| `shiftScreenReasonRequired` | A reason is required for cash in and cash out. | ត្រូវមានមូលហេតុសម្រាប់ការដាក់ប្រាក់ចូល និងដកប្រាក់ចេញ។ | Shift screen, Cash In / Cash Out dialog | When Save is tapped with no reason typed |
| `approvalLimitsTitle` | Approval limits | កម្រិតនៃការអនុម័ត | POS and mobile: the manager approval dialog | When a cashier does a void, refund, restore, discount above the store limit, price change or a cash-out above the limit |
| `approvalLimitsHint` | Above these limits, a cashier needs a manager's approval. Cash-out is in the store currency. | លើសពីកម្រិតទាំងនេះ អ្នកគិតលុយត្រូវការការអនុម័តពីអ្នកគ្រប់គ្រង។ ការដកប្រាក់គិតជារូបិយប័ណ្ណរបស់ហាង។ | POS and mobile: the manager approval dialog | When a cashier does a void, refund, restore, discount above the store limit, price change or a cash-out above the limit |
| `approvalLimitDiscountLabel` | Discount limit (% of the bill) | កម្រិតបញ្ចុះតម្លៃ (% នៃវិក្កយបត្រ) | POS and mobile: the manager approval dialog | When a cashier does a void, refund, restore, discount above the store limit, price change or a cash-out above the limit |
| `approvalLimitCashOutLabel` | Cash-out limit ({currency}) | កម្រិតដកប្រាក់ចេញ ({currency}) | POS and mobile: the manager approval dialog | When a cashier does a void, refund, restore, discount above the store limit, price change or a cash-out above the limit |
| `approvalLimitDiscountInvalid` | The discount limit must be a number from 0 to 100. | កម្រិតបញ្ចុះតម្លៃត្រូវតែជាលេខពី ០ ដល់ ១០០។ | POS and mobile: the manager approval dialog | When a cashier does a void, refund, restore, discount above the store limit, price change or a cash-out above the limit |
| `approvalLimitCashOutInvalid` | The cash-out limit must be a number of 0 or more. | កម្រិតដកប្រាក់ចេញត្រូវតែជាលេខ ០ ឬច្រើនជាងនេះ។ | POS and mobile: the manager approval dialog | When a cashier does a void, refund, restore, discount above the store limit, price change or a cash-out above the limit |
| `approvalLimitsReadOnly` | You can see these limits but only someone who manages settings can change them. | អ្នកអាចមើលកម្រិតទាំងនេះបាន ប៉ុន្តែមានតែអ្នកគ្រប់គ្រងការកំណត់ទេដែលអាចកែបាន។ | POS and mobile: the manager approval dialog | When a cashier does a void, refund, restore, discount above the store limit, price change or a cash-out above the limit |
| `roleGroupSale` | Sale (till) | លក់ (បញ្ជីគិតលុយ) | Roles screen, permission editor (both apps) | Group headings above the permission switches |
| `roleGroupManagement` | Management | គ្រប់គ្រង | Roles screen, permission editor (both apps) | Group headings above the permission switches |
| `roleGroupBoth` | Both | ទាំងពីរ | Roles screen, permission editor (both apps) | Group headings above the permission switches |
| `roleLockedOwner` | The OWNER role always holds every permission and cannot be edited. | តួនាទី OWNER មានគ្រប់សិទ្ធិជានិច្ច ហើយមិនអាចកែបានទេ។ | Roles screen, editor of the OWNER role | Banner: OWNER cannot be edited |
| `roleOwnerOnlyEdit` | Only an owner can edit this role. | មានតែម្ចាស់ប៉ុណ្ណោះដែលអាចកែតួនាទីនេះបាន។ | Roles screen, editor of a role only an owner may edit | Banner for a system administrator opening SYSTEM_ADMIN or OWNER |
| `roleReadOnlyBadge` | Read only | មើលតែប៉ុណ្ណោះ | Roles screen, role list | Badge on roles the signed-in user cannot edit |
| `roleEditorReasonLabel` | Why are you changing this? (optional, kept in the history) | ហេតុអ្វីបានជាកែ? (មិនបង្ខំ រក្សាទុកក្នុងប្រវត្តិ) | Roles screen, permission editor | Field for the reason of a change (kept in the history) |
| `roleSaved` | Role saved. | បានរក្សាទុកតួនាទី។ | Roles screen | After a role was saved |
| `roleAuditButton` | History | ប្រវត្តិ | Roles screen -> History | Role change history list and its empty state |
| `roleAuditTitle` | Role change history | ប្រវត្តិនៃការកែតួនាទី | Roles screen -> History | Role change history list and its empty state |
| `roleAuditEmpty` | No role changes recorded yet. | មិនទាន់មានការកែតួនាទីត្រូវបានកត់ត្រាទេ។ | Roles screen -> History | Role change history list and its empty state |
| `roleAuditGrant` | {permission} was granted to {role} | បានផ្ដល់ {permission} ដល់ {role} | Roles screen -> History | Role change history list and its empty state |
| `roleAuditRevoke` | {permission} was removed from {role} | បានដក {permission} ចេញពី {role} | Roles screen -> History | Role change history list and its empty state |
| `roleAuditAssign` | {user} was given the role {role} | {user} ត្រូវបានផ្ដល់តួនាទី {role} | Roles screen -> History | Role change history list and its empty state |
| `roleAuditRemoveRole` | {user} no longer has the role {role} | {user} លែងមានតួនាទី {role} | Roles screen -> History | Role change history list and its empty state |
| `roleAuditOther` | {action} on {role} | {action} លើ {role} | Roles screen -> History | Role change history list and its empty state |
| `roleAuditBy` | by {actor} | ដោយ {actor} | Roles screen -> History | Role change history list and its empty state |
| `roleAuditReason` | Reason: {reason} | មូលហេតុ៖ {reason} | Roles screen -> History | Role change history list and its empty state |
| `roleChangeAction` | Change role | ប្ដូរតួនាទី | User accounts screen, Change role dialog | Changing the role of a user, with its confirmation |
| `roleChangeTitle` | Change the role of {user} | ប្ដូរតួនាទីរបស់ {user} | User accounts screen, Change role dialog | Changing the role of a user, with its confirmation |
| `roleChangeConfirm` | Change {user} from {from} to {to}? Their permissions change at once. | ប្ដូរ {user} ពី {from} ទៅ {to}? សិទ្ធិរបស់គាត់ផ្លាស់ប្ដូរភ្លាមៗ។ | User accounts screen, Change role dialog | Changing the role of a user, with its confirmation |
| `roleChangeDone` | The role was changed. | បានប្ដូរតួនាទី។ | User accounts screen, Change role dialog | Changing the role of a user, with its confirmation |
| `roleChangeNotAllowed` | Only an owner can change this account. | មានតែម្ចាស់ប៉ុណ្ណោះដែលអាចប្ដូរគណនីនេះបាន។ | User accounts screen, Change role dialog | Changing the role of a user, with its confirmation |
| `roleChangeConfirmButton` | Change role | ប្ដូរតួនាទី | User accounts screen, Change role dialog | Changing the role of a user, with its confirmation |


## D. The 18 strings added in Stage 2B.1 (void, refund limit, My account & device)

Drafted by an AI assistant, **not reviewed by a native speaker**. Same rules as section C: they are in `app_en.arb` and `app_km.arb` of BOTH apps; edit both `app_km.arb` files and run `flutter gen-l10n` in each app. Words worth a native reader's attention: *void* (លុបចោល), *refund* (សងប្រាក់វិញ), *approval* (ការអនុម័ត), *deleted and kept as a voided record* (លុប ហើយរក្សាទុកជាកំណត់ត្រាដែលលុបចោល).

| Key | English | Draft Khmer | Where it appears | When it is shown |
|---|---|---|---|---|
| `myAccountDeviceTitle` | My account & device | គណនី និងឧបករណ៍របស់ខ្ញុំ | Drawer / More menu: My account & device (both apps) | Title and group headings of the screen every signed-in user can open |
| `myAccountDevicePreferences` | Language and appearance | ភាសា និងរូបរាង | Drawer / More menu: My account & device (both apps) | Title and group headings of the screen every signed-in user can open |
| `myAccountDevicePrinter` | This device's printer | ម៉ាស៊ីនបោះពុម្ពរបស់ឧបករណ៍នេះ | Drawer / More menu: My account & device (both apps) | Title and group headings of the screen every signed-in user can open |
| `voidTicketReasonTitle` | Why is this ticket being deleted? | ហេតុអ្វីបានជាលុបសំបុត្រនេះ? | Held Tickets: deleting a ticket that was sent to the kitchen or paid on (both apps) | The reason dialog and the message after it |
| `voidTicketReasonHint` | This ticket was already sent to the kitchen or paid on, so a reason is kept and a manager approves. | សំបុត្រនេះត្រូវបានផ្ញើទៅផ្ទះបាយ ឬបានបង់ប្រាក់រួចហើយ ដូច្នេះត្រូវមានមូលហេតុ និងការអនុម័តពីអ្នកគ្រប់គ្រង។ | Held Tickets: deleting a ticket that was sent to the kitchen or paid on (both apps) | The reason dialog and the message after it |
| `voidReasonLabel` | Reason (required) | មូលហេតុ (ចាំបាច់) | Reason dialog for a void (both apps) | Field label and the message when it is left empty |
| `voidReasonRequired` | A reason is required. | ត្រូវមានមូលហេតុ។ | Reason dialog for a void (both apps) | Field label and the message when it is left empty |
| `voidTicketDone` | The ticket was deleted and kept as a voided record. | បានលុបសំបុត្រ ហើយរក្សាទុកជាកំណត់ត្រាដែលលុបចោល។ | Held Tickets: deleting a ticket that was sent to the kitchen or paid on (both apps) | The reason dialog and the message after it |
| `receiptsScreenVoidAction` | Void | លុបចោល | Receipt screen: Void a completed sale (both apps) | Button, dialog title, explanation, confirm button and the message after it |
| `receiptsScreenVoidTitle` | Void this sale | លុបចោលការលក់នេះ | Receipt screen: Void a completed sale (both apps) | Button, dialog title, explanation, confirm button and the message after it |
| `receiptsScreenVoidConfirm` | Void {sale}? Everything paid is given back (a full refund), the items return to stock, and a manager's approval is recorded. | លុបចោល {sale}? ប្រាក់ដែលបានបង់ទាំងអស់ត្រូវសងវិញ (សងពេញលេញ) ទំនិញត្រឡប់ចូលស្តុក ហើយការអនុម័តពីអ្នកគ្រប់គ្រងត្រូវបានកត់ត្រា។ | Receipt screen: Void a completed sale (both apps) | Button, dialog title, explanation, confirm button and the message after it |
| `receiptsScreenVoidConfirmButton` | Void sale | លុបចោលការលក់ | Receipt screen: Void a completed sale (both apps) | Button, dialog title, explanation, confirm button and the message after it |
| `receiptsScreenVoidDone` | The sale was voided and the payment given back. | បានលុបចោលការលក់ ហើយសងប្រាក់វិញ។ | Receipt screen: Void a completed sale (both apps) | Button, dialog title, explanation, confirm button and the message after it |
| `approvalActionVoidTicket` | Deleting this ticket | ការលុបសំបុត្រនេះ | Manager approval dialog (both apps) | The action name when a held ticket is being deleted |
| `approvalLimitRefundLabel` | Refund limit without a second person ({currency}) | កម្រិតសងប្រាក់ដោយមិនចាំបាច់មានអ្នកទីពីរ ({currency}) | POS Settings -> Approval limits (both apps) | Label of the refund limit field and its error |
| `approvalLimitRefundInvalid` | The refund limit must be a number of 0 or more. | កម្រិតសងប្រាក់ត្រូវតែជាលេខ ០ ឬច្រើនជាងនេះ។ | POS Settings -> Approval limits (both apps) | Label of the refund limit field and its error |
| `refundConfirmNoApproval` | This refund is within your limit: no approval is needed. | ការសងប្រាក់នេះនៅក្នុងកម្រិតរបស់អ្នក មិនចាំបាច់មានការអនុម័តទេ។ | Refund dialog (both apps) | A line saying whether this refund is within the user's limit or needs another user's approval |
| `refundConfirmNeedsApproval` | This refund is above your limit: another user who may refund will be asked to approve it. | ការសងប្រាក់នេះលើសកម្រិតរបស់អ្នក៖ អ្នកប្រើផ្សេងទៀតដែលអាចសងប្រាក់នឹងត្រូវស្នើសុំឱ្យអនុម័ត។ | Refund dialog (both apps) | A line saying whether this refund is within the user's limit or needs another user's approval |
| `receiptVoidedLabel` | VOIDED | លុបចោល | Receipt screen, both apps (sale voided) | Red label under the paper receipt (2B.2, AI draft) |
| `receiptVoidedDetail` | Voided {when}. Reason: {reason} | លុបចោល {when}។ មូលហេតុ៖ {reason} | Receipt screen, both apps | Date and the reason typed at the void (2B.2, AI draft) |
| `receiptVoidedBy` | By {user}, approved by {approver} | ដោយ {user} អនុម័តដោយ {approver} | Receipt screen, both apps | Who voided and who approved (2B.2, AI draft) |
