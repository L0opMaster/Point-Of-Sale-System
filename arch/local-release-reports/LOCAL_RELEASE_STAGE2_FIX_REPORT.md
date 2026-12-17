# KAKNNEA — Stage 2: Fix Verified Release Blockers

Date: 2026-10-14 · Follows `LOCAL_RELEASE_STAGE1_AUDIT_REPORT.md`.

## 1. Rules applied
- Only defects confirmed in Stage 1 were fixed. **No production code was changed**: every fix is in test code or test configuration, because in each case the production behavior was verified to be the documented/intended one and the test was out of date or unsafe.
- Before editing, each file was copied (bytes + mode) to `scratchpad/work/backups/<path>`; every edit below is a minimal hunk against that copy, so pre-existing uncommitted user changes in the same files (`PurchasingWorkflowIntegrationTest.java`, `CreditCollectionServiceTest.java`, `application-test.properties`) were preserved. Per-file diffs are in `scratchpad/work/stage2_diffs/`.
- No staging, committing, branch or release-directory creation. Angular untouched.

## 2. Defects fixed

### 2.1 Test suite opened a real SMTP connection (P1-1)
- **Evidence:** `PurchasingWorkflowIntegrationTest.purchaseOrder_sendMarksSentAt` drives `POST /api/purchase-orders/{id}/send` → `PurchasingWorkflowService` (line 355) → `EmailService.sendPurchaseOrder` → `mailSender.send` (`EmailService.java:68`), with the mail host defaulting to `smtp.gmail.com:587` (`application.yml:13`). The baseline run in this task logged `MailAuthenticationException … failed to connect` — an outbound connection attempt. No credentials were configured, so no message was delivered; with real SMTP credentials in the environment the test would have emailed.
- **Fix (two layers):**
  1. `PurchasingWorkflowIntegrationTest`: `@MockBean EmailService` and an explicit `verify(emailService).sendPurchaseOrder(...)` after the send — proving the supplier mail is requested but never delivered.
  2. `application-test.properties`: `spring.mail.host=127.0.0.1`, `spring.mail.port=1`, empty username/password, so any *other* test that forgets to mock fails locally instead of reaching a public mail server.
- **Regression guard (new):** `controller/TestMailIsolationIntegrationTest` asserts the test context's `JavaMailSender` has host `127.0.0.1`, port `1` and no credentials.
- **Why necessary:** a unit/integration suite must not be able to send email or contact a public service.

### 2.2 Stale test: kitchen send is a setting, default off (P2-1a)
- **Evidence:** `SaleService.accept` creates the kitchen ticket only when `BusinessSettings.kitchenSendEnabled` is true (default `false`, `BusinessSettings.java:108`; `SaleService.java:321-327`; introduced in e64cccb, 2026-09-26). Four `SaleServiceAcceptanceTest` tests assumed an unconditional ticket.
- **Fix:** helper `kitchenSendingIs(boolean)` stubs the settings row; the four tests enable it explicitly. **New tests:** accept with sending off (no ticket, still `ACCEPTED`, still broadcast) and accept with no settings row (treated as off).

### 2.3 Stale test: cart reads (P2-1b)
- **Evidence:** `CartService.getCart` uses the entity-graph query `cartRepository.findWithDetailsById` (`CartService.java:68`); `CartServiceTest` stubbed `findById`, causing "Cart not found: 1" in 10 tests and a wrong-exception failure in the 11th.
- **Fix:** all 11 stubs now target `findWithDetailsById`. No behavior change.

### 2.4 Stale test: payment reference format (P2-1c)
- **Evidence:** `DocumentNumberUtil.format` is documented and implemented as `PREFIX-YYYY-NNNNN` (`DocumentNumberUtil.java:158-166`); the test expected `PAY-00099`.
- **Fix:** asserts `PAY-\d{4}-00099` (year-independent).

### 2.5 Contradiction inside the uncommitted inventory work (P2-2)
- **Evidence:** `InventoryP1SafetyIntegrationTest` (untracked) required `POST /api/pos/sales` to return 400 when the store cannot be resolved; the implementation deliberately skips the optional draft stock check in that case (`SaleService.java:2422, 2465, 3853-3860`) so shiftless QR/waiter orders can be created, and refuses to take stock (`pay`) with "Cannot determine which store…" (`SaleServiceGuardTest.java:543, 598`). Stock and movements stay untouched.
- **Fix:** the test now asserts the real contract end-to-end: draft creation succeeds; `pay` returns 400 with the "Cannot determine which store" message; stock in both stores stays at 10 and no movement is written. **This is a behavior the owner should accept explicitly** (see §5).

### 2.6 Environment prerequisite (P2-4)
- `SupplierInvoiceNumberConstraintIntegrationTest` needs `SELECT` on `performance_schema` for its test user. This was granted inside the disposable container only; the test then passed (5/5). Recorded as a prerequisite — no code change.

## 3. Files changed in Stage 2

| File | Change |
|---|---|
| `backend-spring-boot/src/test/resources/application-test.properties` | +7 lines (loopback mail) — appended after existing JWT hunk |
| `backend-spring-boot/src/test/java/com/kaknnea/pos/controller/PurchasingWorkflowIntegrationTest.java` | +7 lines (mock + verify) |
| `backend-spring-boot/src/test/java/com/kaknnea/pos/service/SaleServiceAcceptanceTest.java` | +34 lines |
| `backend-spring-boot/src/test/java/com/kaknnea/pos/service/CartServiceTest.java` | 11 stubs retargeted |
| `backend-spring-boot/src/test/java/com/kaknnea/pos/service/CreditCollectionServiceTest.java` | 1 assertion |
| `backend-spring-boot/src/test/java/com/kaknnea/pos/controller/InventoryP1SafetyIntegrationTest.java` | test rewritten to the implemented contract (untracked file) |
| `backend-spring-boot/src/test/java/com/kaknnea/pos/controller/TestMailIsolationIntegrationTest.java` | **new** |
| `local-release-reports/*` | reports |

Working tree: 309 → 313 entries (new test, new report directory, and two previously clean test files now modified). All previously modified/untracked files remain.

## 4. Verification of the fixes
Command (disposable database variables from the session scratchpad; offline Maven):
`mvn -o -B test -Dtest='SaleServiceAcceptanceTest,CartServiceTest,CreditCollectionServiceTest,InventoryP1SafetyIntegrationTest,PurchasingWorkflowIntegrationTest,TestMailIsolationIntegrationTest,SupplierInvoiceNumberConstraintIntegrationTest'`
Result: **83 tests, 0 failures, 0 errors, 0 skipped**; zero mail exceptions in the log. (Full-suite verification follows in Stage 3.)

## 5. Remaining blockers and deliberately deferred items
| Item | Why deferred |
|---|---|
| `.claude/settings.json` holds a plaintext remote-login credential (13 lines) | Credential rotation/removal is explicitly out of scope and needs the owner's decision; the value was never printed. |
| Product-cost averaging uses per-store quantity (P1-5) | Changes costing semantics; needs a product decision — handled in Stage 4. |
| V160 never run against data (P1-4) | Verification work — handled in Stage 4/5 with a disposable database. |
| Draft sales without a resolvable store are accepted (2.5) | Intentional per the implementation comments; owner should confirm. |
| Production `JWT_SECRET` must already be valid | Production is off-limits; documented requirement. |
| Release layer separation (P1-3) | Boundary proposal in Stage 3; no staging/committing is done. |
| PO "send" returns 500 when SMTP is not configured | Product behavior; the purchase order is correctly *not* marked sent (the action is transactional). Documented for owner. |

## 6. Confirmation
Unrelated pre-existing changes were preserved at hunk level (verified by diffing against the pre-edit copies: only the hunks above differ). No production, VPS, existing database, or external service was touched; the SMTP attempt described in 2.1 happened during the Stage 1 baseline run, before any fix, and delivered nothing.
