-- ============================================================================================================================
-- KAKNNEA POS - read-only APPROVALS REPORT for the roles & permissions release. SELECT statements only (a test refuses
-- anything else). Lists, for the last 30 days, WHO approved WHAT for WHICH cashier, and the rules that were broken without approval.
--
--     mysql --table -u <read-only user> -p <database> < roles_approvals_report_readonly.sql
--
-- Change the interval in the WHERE clauses (30 DAY) to widen the window. approval_tokens and permission_violations are never
-- deleted by the application (see ROLES_RELEASE_PLAN.md, "Retention").
-- ============================================================================================================================

-- A01  Every approval that was USED: voids, restores, refunds, over-limit discounts, price overrides, large cash-outs.
SELECT 'A01' AS report, t.used_at, t.action_type, t.amount, t.target_id, t.used_ref,
       cashier.email AS cashier, approver.email AS approver, t.reason
FROM approval_tokens t
JOIN users approver ON approver.id = t.approver_id
LEFT JOIN users cashier ON cashier.id = t.requester_id
WHERE t.used_at IS NOT NULL AND t.used_at >= (NOW() - INTERVAL 30 DAY)
ORDER BY t.used_at DESC;

-- A02  Approvals counted per approver and action (who approves a lot).
SELECT 'A02' AS report, approver.email AS approver, t.action_type, COUNT(*) AS approvals, SUM(t.amount) AS total_amount
FROM approval_tokens t JOIN users approver ON approver.id = t.approver_id
WHERE t.used_at IS NOT NULL AND t.used_at >= (NOW() - INTERVAL 30 DAY)
GROUP BY approver.email, t.action_type
ORDER BY approvals DESC;

-- A03  Approval tokens that were issued but never used (a manager typed a password and nothing was done with it).
SELECT 'A03' AS report, t.created_at, t.action_type, t.amount, cashier.email AS cashier, approver.email AS approver
FROM approval_tokens t
JOIN users approver ON approver.id = t.approver_id
LEFT JOIN users cashier ON cashier.id = t.requester_id
WHERE t.used_at IS NULL AND t.created_at >= (NOW() - INTERVAL 30 DAY)
ORDER BY t.created_at DESC;

-- A04  Rules broken WITHOUT approval (AUDIT mode lets them through; ENFORCE refuses them): voids, refunds, over-limit discounts,
--      price overrides, large or reason-less cash events, receipt reprints and lists. One row per event.
SELECT 'A04' AS report, v.created_at, v.`rule`, v.mode, v.user_email AS cashier, v.store_id, v.sale_id, v.amount, v.detail
FROM permission_violations v
WHERE v.created_at >= (NOW() - INTERVAL 30 DAY)
ORDER BY v.created_at DESC;

-- A05  The same, counted per rule, mode and user (read this for a week before switching to ENFORCE).
SELECT 'A05' AS report, v.`rule`, v.mode, v.user_email AS cashier, COUNT(*) AS events, SUM(v.amount) AS total_amount
FROM permission_violations v
WHERE v.created_at >= (NOW() - INTERVAL 30 DAY)
GROUP BY v.`rule`, v.mode, v.user_email
ORDER BY events DESC;

-- A06  Large cash events (cash out / paid out above the store's limit) with the approver, when there is one.
SELECT 'A06' AS report, e.created_at, e.type, e.amount, e.shift_id, e.reason, cashier.email AS cashier, approver.email AS approver
FROM cash_events e
LEFT JOIN users cashier ON cashier.id = e.user_id
LEFT JOIN approval_tokens t ON t.cash_event_id = e.id AND t.action_type = 'CASH_EVENT_OVERLIMIT' AND t.used_at IS NOT NULL
LEFT JOIN users approver ON approver.id = t.approver_id
WHERE e.type IN ('CASH_OUT', 'PAID_OUT')
  AND ABS(e.amount) > COALESCE((SELECT cash_out_limit FROM business_settings ORDER BY id LIMIT 1), 100)
  AND e.created_at >= (NOW() - INTERVAL 30 DAY)
ORDER BY e.created_at DESC;

-- A07  Role and role-assignment changes (who changed what, why).
SELECT 'A07' AS report, a.created_at, a.action, a.role_name, a.permission_name, a.user_id, actor.email AS changed_by, a.reason
FROM role_permission_audit a LEFT JOIN users actor ON actor.id = a.actor_id
WHERE a.created_at >= (NOW() - INTERVAL 30 DAY)
ORDER BY a.created_at DESC;

-- A08  Voided sales and deleted held tickets (kept as voided records): who voided, why, who approved, and whether the ticket was
--      sent to the kitchen or paid on. A completed sale voided by full refund shows status REFUNDED here.
SELECT 'A08' AS report, s.voided_at, s.id AS sale_id, s.sale_number, s.status, s.grand_total, s.paid_amount,
       voider.email AS voided_by, s.void_reason, approver.email AS approver,
       (SELECT COUNT(*) FROM kitchen_tickets k WHERE k.sale_id = s.id) AS kitchen_tickets
FROM sales s
LEFT JOIN users voider ON voider.id = s.voided_by_id
LEFT JOIN users approver ON approver.id = s.void_approver_id
WHERE s.voided_at IS NOT NULL AND s.voided_at >= (NOW() - INTERVAL 30 DAY)
ORDER BY s.voided_at DESC;
