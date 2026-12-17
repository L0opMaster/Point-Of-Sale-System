# POS ↔ HCMS Integration & Domain Boundary Contract (`C-10`, `H-14`, `V220`)

## 1. System of Record Boundaries
| Domain | System of Record | POS Representation | Notes |
|---|---|---|---|
| **Employee Master & Org Hierarchy** | External HCMS (when connected) | `employees` keyed by `external_employee_id` (`VARCHAR(80) UNIQUE`) | Disable POS `HR_EMPLOYEES` module via `SUPER_ADMIN` when external HCMS owns payroll to prevent split-brain payroll runs. |
| **User Account Link** | KAKNNEA POS | `employees.linked_user_id` (`UNIQUE` as of `V220`) | 1:1 link between an HCMS employee projection and a POS login account. |
| **Branch / Store** | Shared via immutable key | `stores.store_code` (`VARCHAR(40) UNIQUE`) | Maps POS stores to HCMS branches / cost centers without relying on auto-increment IDs. |
| **Register Cash Shift (`shifts`)** | **KAKNNEA POS ONLY** | `shifts` (`opening_cash`, `closing_cash`, `expected_cash`, `variance`, `register_id`) | **NEVER** treat `shifts.opened_at..closed_at` as HR attendance or payroll worked hours. Multiple cashiers may transact during a shift, and a manager may force-close another cashier's shift. |
| **Attendance / Timeclock / Payroll** | External HCMS | Not stored in POS `shifts` | HCMS must maintain its own biometric/app clock-in/clock-out and statutory tax/NSSF payroll engine. |

## 2. Sync Rules
- All inbound employee upserts from HCMS match on `employees.external_employee_id` (fallback: `employee_code`).
- All inbound branch mappings match on `stores.store_code`.
- POS exports financial EOD / shift summaries keyed by `stores.store_code` and `employees.external_employee_id` (when linked) for accounting reconciliation only.
