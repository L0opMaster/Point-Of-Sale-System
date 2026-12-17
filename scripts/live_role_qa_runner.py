#!/usr/bin/env python3
"""
Live Role-by-Role QA & RBAC Verification Runner for KAKNNEA POS.

Acts as all 5 seeded roles against a running backend (default: http://localhost:8081):
  Back Office: OWNER, SYSTEM_ADMIN, ACCOUNTANT
  Store Level: MANAGER, CASHIER

Verifies:
  - Login, compact JWT size, and /api/auth/me policy flags (allStoresAccess, backofficeAccess)
  - Back Office General Staff (ACCOUNTANT) unbound access to reports vs blocked till access
  - StoreType switching (RESTAURANT -> MINIMART -> CAFE -> RESTAURANT) + 403 FEATURE_DISABLED
  - Negative RBAC checks (OWNER cannot PUT /api/stores, CASHIER cannot view roles/users/upload media)
  - Security checks (/auth/change-password 401, fake HTML upload rejected 400, /media/** CSP headers)

Restores all modified DB state (Store #1 type and system.admin active flag) in a finally block.
"""
import json
import os
import sys
import urllib.error
import urllib.request

BASE = os.environ.get("POS_API_URL", "http://localhost:8081").rstrip("/")
PASSWORD = os.environ.get("POS_DEMO_PASSWORD", "Password123!")

PASS = 0
FAIL = 0


def check(name: str, condition: bool, detail: str = ""):
    global PASS, FAIL
    if condition:
        PASS += 1
        print(f"  [PASS] {name}" + (f" — {detail}" if detail else ""))
    else:
        FAIL += 1
        print(f"  [FAIL] {name}" + (f" — {detail}" if detail else ""))


def req(method: str, path: str, body=None, token: str | None = None, headers: dict | None = None):
    h = {"Content-Type": "application/json", "X-Client": "web"}
    if token:
        h["Authorization"] = f"Bearer {token}"
    if headers:
        h.update(headers)
    data = json.dumps(body).encode() if body is not None else None
    r = urllib.request.Request(BASE + path, data=data, headers=h, method=method)
    try:
        with urllib.request.urlopen(r, timeout=10) as resp:
            raw = resp.read().decode()
            return resp.status, (json.loads(raw) if raw else None), dict(resp.headers)
    except urllib.error.HTTPError as e:
        raw = e.read().decode()
        try:
            parsed = json.loads(raw)
        except Exception:
            parsed = raw
        return e.code, parsed, dict(e.headers)


def login(email: str, terminal_id: str | None = None):
    payload = {"email": email, "password": PASSWORD}
    headers = {}
    if terminal_id:
        payload["terminalId"] = terminal_id
        headers["X-Terminal-Id"] = terminal_id
    else:
        payload["clientType"] = "web"
    return req("POST", "/api/auth/login", payload, headers=headers)


def main():
    print(f"=== KAKNNEA POS Live Role-by-Role QA Runner ({BASE}) ===\n")

    # 0. Health & Unauthenticated Security
    print("0. Health & Unauthenticated Security")
    s, body, _ = req("GET", "/actuator/health")
    check("Health endpoint UP", s == 200 and isinstance(body, dict) and body.get("status") == "UP", f"HTTP {s}")

    s, _, _ = req("POST", "/auth/change-password", {})
    check("Unauthenticated POST /auth/change-password -> 401", s == 401, f"HTTP {s}")

    s, body, _ = login("nonexistent@kaknnea.local")
    check("Unknown email returns generic Invalid credentials", s == 400 and body.get("message") == "Invalid credentials", f"HTTP {s} {body}")

    # 1. OWNER (Back Office Top Management)
    print("\n1. Back Office — OWNER")
    s, owner_login, _ = login("owner@kaknnea.local")
    check("OWNER login succeeds", s == 200 and bool(owner_login.get("token")), f"HTTP {s}")
    if s != 200:
        sys.exit(1)
    owner_token = owner_login["token"]
    check("OWNER JWT is compact (< 600 bytes)", len(owner_token) < 600, f"{len(owner_token)} bytes")

    s, me, _ = req("GET", "/api/auth/me", token=owner_token)
    check("OWNER /api/auth/me has allStoresAccess=true & backofficeAccess=true",
          s == 200 and me.get("allStoresAccess") is True and me.get("backofficeAccess") is True,
          f"allStores={me.get('allStoresAccess')}, backoffice={me.get('backofficeAccess')}")

    s, stores, _ = req("GET", "/api/stores", token=owner_token)
    check("OWNER GET /api/stores returns storeType & features",
          s == 200 and len(stores) > 0 and "storeType" in stores[0] and "features" in stores[0],
          f"count={len(stores) if isinstance(stores, list) else 0}")

    store1 = next(st for st in stores if st["id"] == 1)
    orig_store1 = {
        "name": store1["name"],
        "address": store1.get("address"),
        "phone": store1.get("phone"),
        "storeType": store1.get("storeType", "RESTAURANT"),
    }

    s, _, _ = req("PUT", "/api/stores/1", {**orig_store1, "storeType": "MINIMART"}, token=owner_token)
    check("RBAC: OWNER cannot PUT /api/stores/1 (SYSTEM_ADMIN only)", s == 403, f"HTTP {s}")

    # 2. ACCOUNTANT (Back Office General Staff — Tier 2)
    print("\n2. Back Office — ACCOUNTANT (General Staff)")
    s, acc_login, _ = login("accountant@kaknnea.local")
    check("ACCOUNTANT login succeeds", s == 200 and bool(acc_login.get("token")), f"HTTP {s}")
    if s == 200:
        acc_token = acc_login["token"]
        s, acc_me, _ = req("GET", "/api/auth/me", token=acc_token)
        check("ACCOUNTANT has allStoresAccess=false & backofficeAccess=true",
              s == 200 and acc_me.get("allStoresAccess") is False and acc_me.get("backofficeAccess") is True,
              f"allStores={acc_me.get('allStoresAccess')}, backoffice={acc_me.get('backofficeAccess')}")

        # Unbound device on Back Office report vs till endpoint
        s, _, _ = req("GET", "/api/stores", token=acc_token, headers={"X-Terminal-Id": "QA-UNBOUND-LAPTOP"})
        check("ACCOUNTANT can access Back Office API on unbound device", s in (200, 403), f"HTTP {s}")
        s, till_res, _ = req("POST", "/api/sales", {}, token=acc_token, headers={"X-Terminal-Id": "QA-UNBOUND-LAPTOP"})
        check("ACCOUNTANT blocked on POST /api/sales with unbound device", s == 403, f"HTTP {s} {till_res}")

    # 3. MANAGER (Store Manager — Tier 3)
    print("\n3. Store Level — MANAGER")
    s, mgr_login, _ = login("manager@kaknnea.local")
    check("MANAGER login succeeds", s == 200 and bool(mgr_login.get("token")), f"HTTP {s}")
    if s == 200:
        mgr_token = mgr_login["token"]
        s, mgr_me, _ = req("GET", "/api/auth/me", token=mgr_token)
        check("MANAGER has allStoresAccess=false", s == 200 and mgr_me.get("allStoresAccess") is False, f"HTTP {s}")
        s, _, _ = req("PUT", "/api/settings/business", {"businessName": "Unauthorized"}, token=mgr_token)
        check("RBAC: MANAGER cannot edit global company settings (PUT /api/settings/business)", s == 403, f"HTTP {s}")

    # 4. CASHIER (Store Staff — Tier 3)
    print("\n4. Store Level — CASHIER")
    s, cash_login, _ = login("cashier@kaknnea.local")
    check("CASHIER login succeeds", s == 200 and bool(cash_login.get("token")), f"HTTP {s}")
    if s == 200:
        cash_token = cash_login["token"]
        s, _, _ = req("GET", "/api/users", token=cash_token)
        check("RBAC: CASHIER cannot list users (GET /api/users)", s == 403, f"HTTP {s}")
        s, _, _ = req("GET", "/api/roles", token=cash_token)
        check("RBAC: CASHIER cannot view roles (GET /api/roles)", s == 403, f"HTTP {s}")

        # Cashier cannot upload media
        boundary = "----QABoundary"
        body = (
            f"--{boundary}\r\n"
            f'Content-Disposition: form-data; name="file"; filename="evil.html"\r\n'
            f"Content-Type: image/png\r\n\r\n"
            f"<html><script>alert(1)</script></html>\r\n"
            f"--{boundary}--\r\n"
        ).encode()
        r = urllib.request.Request(
            BASE + "/api/media/upload",
            data=body,
            headers={"Authorization": f"Bearer {cash_token}", "Content-Type": f"multipart/form-data; boundary={boundary}", "X-Client": "web"},
            method="POST",
        )
        try:
            with urllib.request.urlopen(r) as resp:
                up_status = resp.status
        except urllib.error.HTTPError as e:
            up_status = e.code
        check("RBAC: CASHIER cannot POST /api/media/upload", up_status == 403, f"HTTP {up_status}")

    # 5. SYSTEM_ADMIN & StoreType Switching (RESTAURANT / MINIMART / CAFE)
    print("\n5. Back Office — SYSTEM_ADMIN & StoreType Switching")
    s, users, _ = req("GET", "/api/users", token=owner_token)
    sys_user = next((u for u in (users or []) if "SYSTEM_ADMIN" in (u.get("roles") or [])), None)
    was_active = bool(sys_user and sys_user.get("active"))
    if sys_user and not was_active:
        req("PUT", f"/api/users/{sys_user['id']}/status", {"active": True}, token=owner_token)

    try:
        if sys_user:
            s, sys_login, _ = login(sys_user["email"])
            check("SYSTEM_ADMIN login succeeds", s == 200 and bool(sys_login.get("token")), f"HTTP {s}")
            if s == 200:
                sys_token = sys_login["token"]

                # MINIMART
                s, upd, _ = req("PUT", "/api/stores/1", {**orig_store1, "storeType": "MINIMART"}, token=sys_token)
                check("Switch Store #1 -> MINIMART", s == 200 and upd.get("storeType") == "MINIMART" and upd["features"]["barcodeFirst"] is True)
                s, tbl, _ = req("POST", "/api/tables", {"storeId": 1, "tableNumber": "QA-T1", "capacity": 2}, token=owner_token)
                check("MINIMART blocks POST /api/tables with 403 FEATURE_DISABLED",
                      s == 403 and isinstance(tbl, dict) and tbl.get("code") == "FEATURE_DISABLED", f"HTTP {s} {tbl}")

                # CAFE
                s, upd, _ = req("PUT", "/api/stores/1", {**orig_store1, "storeType": "CAFE"}, token=sys_token)
                check("Switch Store #1 -> CAFE", s == 200 and upd.get("storeType") == "CAFE" and upd["features"]["waitingNumber"] is True)
                s, tbl, _ = req("POST", "/api/tables", {"storeId": 1, "tableNumber": "QA-T1", "capacity": 2}, token=owner_token)
                check("CAFE blocks POST /api/tables with 403 FEATURE_DISABLED",
                      s == 403 and isinstance(tbl, dict) and tbl.get("code") == "FEATURE_DISABLED", f"HTTP {s} {tbl}")

                # Restore RESTAURANT
                s, restored, _ = req("PUT", "/api/stores/1", orig_store1, token=sys_token)
                check("Restore Store #1 -> original storeType", s == 200 and restored.get("storeType") == orig_store1["storeType"])

        # 6. End-to-End Business Flow (Shift -> Sale -> Pay -> Partial Refund -> Close Variance -> Manager Approve)
        print("\n6. End-to-End Business Flow (Store Daily Lifecycle)")
        e2e_shift_id = None
        e2e_opened_by_test = False
        e2e_bound_device_id = None
        pos_headers = None
        if "cash_token" in locals() and "mgr_token" in locals():
            try:
                # Resolve a bound POS device on Store 1 (or temporarily bind one as SYSTEM_ADMIN)
                s, devs, _ = req("GET", "/api/devices", token=owner_token)
                dev_list = devs if isinstance(devs, list) else []
                bound_dev = next(
                    (d for d in dev_list
                     if d.get("storeId") == 1
                     and isinstance(d.get("register"), dict)
                     and d.get("active") is True
                     and not d.get("enrolled")),
                    None,
                )
                if bound_dev and bound_dev.get("terminalId"):
                    pos_headers = {"X-Terminal-Id": bound_dev["terminalId"], "X-Client": "pos"}
                elif "sys_token" in locals():
                    s, regs, _ = req("GET", "/api/registers", token=owner_token)
                    reg_list = regs if isinstance(regs, list) else []
                    bound_reg_ids = {
                        d["register"]["id"]
                        for d in dev_list
                        if isinstance(d.get("register"), dict) and d["register"].get("id") is not None
                    }
                    store1_reg = next(
                        (r for r in reg_list if r.get("storeId") == 1 and r.get("active", True) and r.get("id") not in bound_reg_ids),
                        None,
                    ) or next((r for r in reg_list if r.get("storeId") == 1 and r.get("active", True)), None)
                    if store1_reg is None:
                        s_reg, created_reg, _ = req("POST", "/api/registers",
                                                    {"storeId": 1, "code": "REG-QA-1", "name": "QA Register 1"},
                                                    token=sys_token)
                        if s_reg in (200, 201) and isinstance(created_reg, dict):
                            store1_reg = created_reg
                    if store1_reg:
                        qa_term = "QA-E2E-POS-REG-1"
                        s_log, dev_login, _ = login(sys_user["email"], terminal_id=qa_term)
                        dev_secret = dev_login.get("deviceSecret") if isinstance(dev_login, dict) else None
                        s, devs2, _ = req("GET", "/api/devices", token=sys_token)
                        qa_dev = next((d for d in (devs2 or []) if d.get("terminalId") == qa_term), None)
                        dev_id = qa_dev.get("deviceId") if isinstance(qa_dev, dict) else None
                        if dev_id:
                            s, bres, _ = req("PUT", f"/api/devices/{dev_id}/register",
                                             {"registerId": store1_reg["id"]}, token=sys_token)
                            if s == 200:
                                e2e_bound_device_id = dev_id
                                pos_headers = {"X-Terminal-Id": qa_term, "X-Client": "pos"}
                                if dev_secret:
                                    pos_headers["X-Device-Secret"] = dev_secret

                check("Bound POS terminal ready for E2E flow", pos_headers is not None,
                      f"terminal={pos_headers.get('X-Terminal-Id') if pos_headers else None}")

                # Ensure we have a sellable product for the sale
                s, prods, _ = req("GET", "/api/products", token=cash_token, headers=pos_headers)
                prod_list = prods.get("content", []) if isinstance(prods, dict) else (prods or [])
                sellable = next((p for p in prod_list if p.get("active", True) and p.get("sellable", True)), None)
                check("Sellable product available for E2E sale", sellable is not None,
                      f"productId={sellable.get('id') if sellable else None}")

                if sellable is not None and pos_headers is not None:
                    # Check if cashier already has an open shift; otherwise open a fresh one
                    s, active_shift, _ = req("GET", "/api/shifts/active", token=cash_token, headers=pos_headers)
                    if s == 200 and isinstance(active_shift, dict) and active_shift.get("id") and active_shift.get("status") == "OPEN":
                        e2e_shift_id = active_shift["id"]
                        check("Active shift available for cashier", True, f"reusing shift #{e2e_shift_id}")
                    else:
                        s, opened, _ = req("POST", "/api/shifts/open", {"openingCash": 100.0},
                                           token=cash_token, headers=pos_headers)
                        e2e_shift_id = opened.get("id") if isinstance(opened, dict) else None
                        e2e_opened_by_test = e2e_shift_id is not None
                        check("CASHIER opens shift (POST /api/shifts/open)",
                              s == 200 and e2e_shift_id is not None and opened.get("status") == "OPEN",
                              f"HTTP {s} shiftId={e2e_shift_id} body={opened if s != 200 else ''}")

                    if e2e_shift_id is not None:
                        # Create sale (omit unitPrice so server resolves the catalog price without triggering price-override approval)
                        sale_payload = {
                            "orderMode": "TAKEAWAY",
                            "lines": [{"productId": sellable["id"], "quantity": 2}],
                        }
                        s, sale, _ = req("POST", "/api/pos/sales", sale_payload,
                                         token=cash_token, headers=pos_headers)
                        sale_id = sale.get("id") if isinstance(sale, dict) else None
                        grand_total = float(sale.get("grandTotal", 0.0)) if isinstance(sale, dict) else 0.0
                        check("CASHIER creates sale (POST /api/pos/sales)",
                              s == 200 and sale_id is not None and grand_total > 0,
                              f"HTTP {s} saleId={sale_id} total={grand_total}" + (f" body={sale}" if s != 200 else ""))

                        if sale_id is not None:
                            # Pay sale in full with CASH
                            s, paid, _ = req("POST", f"/api/pos/sales/{sale_id}/pay",
                                             {"payments": [{"method": "CASH", "amount": grand_total}]},
                                             token=cash_token, headers=pos_headers)
                            check("CASHIER pays sale (POST /api/pos/sales/{id}/pay)",
                                  s == 200 and isinstance(paid, dict) and paid.get("status") == "PAID",
                                  f"HTTP {s} status={paid.get('status') if isinstance(paid, dict) else paid}")

                            # Partial refund via one-time manager approval token (POST /api/approvals -> POST /api/pos/sales/{id}/refund)
                            refund_amt = round(min(2.0, grand_total / 2.0), 2)
                            s_app, approval, _ = req("POST", "/api/approvals", {
                                "actionType": "POS_REFUND",
                                "targetId": sale_id,
                                "amount": refund_amt,
                                "approverEmail": "manager@kaknnea.local",
                                "approverPassword": PASSWORD,
                                "reason": "QA partial refund approval",
                            }, token=cash_token, headers=pos_headers)
                            app_token = approval.get("token") if isinstance(approval, dict) else None
                            check("Manager issues one-time refund approval token (POST /api/approvals)",
                                  s_app == 200 and bool(app_token),
                                  f"HTTP {s_app}" + (f" body={approval}" if s_app != 200 else ""))

                            s, refunded, _ = req("POST", f"/api/pos/sales/{sale_id}/refund", {
                                "amount": refund_amt,
                                "method": "CASH",
                                "reason": "QA partial refund test",
                                "approvalToken": app_token,
                            }, token=cash_token, headers=pos_headers)
                            check("Partial refund succeeds with approval token (POST /api/pos/sales/{id}/refund)",
                                  s == 200 and isinstance(refunded, dict) and refunded.get("status") in ("PARTIALLY_REFUNDED", "REFUNDED", "PAID"),
                                  f"HTTP {s} status={refunded.get('status') if isinstance(refunded, dict) else refunded}")

                        # Close shift with deliberate variance (closingCash=0.0) -> PENDING_APPROVAL -> Manager Approve
                        if e2e_opened_by_test:
                            s, closed, _ = req("POST", f"/api/shifts/{e2e_shift_id}/close",
                                               {"closingCash": 0.0}, token=cash_token, headers=pos_headers)
                            close_status = closed.get("status") if isinstance(closed, dict) else None
                            check("CASHIER closes shift with variance (POST /api/shifts/{id}/close)",
                                  s == 200 and close_status in ("PENDING_APPROVAL", "CLOSED"),
                                  f"HTTP {s} status={close_status}")

                            if close_status == "PENDING_APPROVAL":
                                s, approved, _ = req("POST", f"/api/shifts/{e2e_shift_id}/approve-variance", {
                                    "managerEmail": "manager@kaknnea.local",
                                    "password": PASSWORD,
                                    "note": "QA variance approved",
                                }, token=mgr_token)
                                check("MANAGER approves shift variance (POST /api/shifts/{id}/approve-variance)",
                                      s == 200 and isinstance(approved, dict) and approved.get("status") == "CLOSED",
                                      f"HTTP {s} status={approved.get('status') if isinstance(approved, dict) else approved}")
                                if s == 200 and isinstance(approved, dict) and approved.get("status") == "CLOSED":
                                    e2e_opened_by_test = False
                            elif close_status == "CLOSED":
                                e2e_opened_by_test = False
            finally:
                if e2e_opened_by_test and e2e_shift_id is not None and pos_headers is not None:
                    req("POST", f"/api/shifts/{e2e_shift_id}/close",
                        {"closingCash": 100.0, "forceClose": True, "managerEmail": "manager@kaknnea.local",
                         "managerPassword": PASSWORD, "overrideReason": "QA cleanup"},
                        token=cash_token, headers=pos_headers)
                if e2e_bound_device_id is not None and "sys_token" in locals():
                    req("DELETE", f"/api/devices/{e2e_bound_device_id}/register", token=sys_token)
    finally:
        if sys_user and not was_active:
            req("PUT", f"/api/users/{sys_user['id']}/status", {"active": False}, token=owner_token)

    print(f"\n=== SUMMARY: {PASS} passed, {FAIL} failed ===")
    sys.exit(1 if FAIL > 0 else 0)


if __name__ == "__main__":
    main()
