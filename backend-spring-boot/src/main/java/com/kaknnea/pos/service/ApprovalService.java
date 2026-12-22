package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.security.AuthorityService;
import com.kaknnea.pos.util.SecurityUtil;
import java.math.BigDecimal;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.security.SecureRandom;
import java.time.Instant;
import java.util.Base64;
import java.util.HexFormat;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/**
 * Server-side manager approval. A manager's credentials are checked HERE, never by an app: {@link #issue} verifies the
 * approver and returns a short-lived, ONE-TIME token bound to the action type, the target (sale or shift) and the amount; the
 * protected request carries the token and {@link #consume} accepts it only for exactly that action. The approver id is kept
 * in {@code approval_tokens}, together with the reason and what the token was used for. Only the SHA-256 of a token is stored.
 *
 * <p>All timing is the database clock ({@code CURRENT_TIMESTAMP}), so the JVM time zone cannot shift an expiry.
 */
@Service
public class ApprovalService {

    /**
     * action type -> the permissions the APPROVER may hold: ANY one of them qualifies (the new granular permission and the legacy one,
     * see {@link PosPermissions}). The action type names are the wire contract with the apps and do not change.
     */
    public static final Map<String, List<String>> REQUIRED_PERMISSION = Map.of(
            "VOID_SALE", PosPermissions.VOID,
            "RESTORE_SALE", PosPermissions.RESTORE,
            "POS_REFUND", PosPermissions.REFUND_APPROVE,
            "DISCOUNT_OVER_LIMIT", PosPermissions.DISCOUNT_OVER_LIMIT,
            "PRICE_OVERRIDE", PosPermissions.PRICE_OVERRIDE,
            "CASH_EVENT_OVERLIMIT", ShiftPermissions.CASH_OUT_OVER_LIMIT);

    private static final SecureRandom RANDOM = new SecureRandom();
    private static final String REFUSED = "Approval refused: check the approver's e-mail and password and that the approver may approve this action";

    public record Request(String actionType, Long targetId, BigDecimal amount, String approverEmail, String approverPassword, String reason) {}

    public record Issued(String token, String actionType, Long approverId, int expiresInSeconds) {}

    private final JdbcTemplate jdbc;
    private final UserRepository userRepository;
    private final PasswordEncoder passwordEncoder;
    private final AuthorityService authorityService;
    private final SecurityPolicyService policy;

    /** Optional (plain unit tests build the service with 5 args): enforces that a branch manager approves only in their own store. */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.repository.UserStoreRepository userStoreRepository;

    public ApprovalService(JdbcTemplate jdbc, UserRepository userRepository, PasswordEncoder passwordEncoder,
            AuthorityService authorityService, SecurityPolicyService policy) {
        this.jdbc = jdbc;
        this.userRepository = userRepository;
        this.passwordEncoder = passwordEncoder;
        this.authorityService = authorityService;
        this.policy = policy;
    }

    /** Failed attempts are kept (noRollbackFor) so the refusal cannot be retried forever to guess a password. */
    @Transactional(noRollbackFor = ApiException.class)
    public Issued issue(Request request) {
        String action = request.actionType() == null ? "" : request.actionType().trim().toUpperCase();
        List<String> required = REQUIRED_PERMISSION.get(action);
        if (required == null) {
            throw new ApiException("Unknown approval action: " + request.actionType());
        }
        if (request.amount() == null || request.amount().signum() <= 0) {
            throw new ApiException("A positive amount is required for this approval");
        }
        User requester = userRepository.findByEmail(SecurityUtil.currentUsername()).orElseThrow(() -> new ApiException("Not signed in"));
        User approver = verifyApprover(request.approverEmail(), request.approverPassword());
        if (approver.getId().equals(requester.getId())) {
            throw new ApiException("You cannot approve your own action");
        }
        if (!holdsAny(approver, required)) {
            throw new ApiException(REFUSED);
        }
        if (!sharesStoreOrGlobal(requester, approver)) {
            throw new ApiException(REFUSED);
        }
        byte[] raw = new byte[32];
        RANDOM.nextBytes(raw);
        String token = Base64.getUrlEncoder().withoutPadding().encodeToString(raw);
        int ttl = policy.approvalTtlSeconds();
        jdbc.update("insert into approval_tokens (token_hash, action_type, target_id, amount, requester_id, approver_id, reason, expires_at) "
                + "values (?,?,?,?,?,?,?,TIMESTAMPADD(SECOND, ?, CURRENT_TIMESTAMP(3)))",
                sha256(token), action, request.targetId(), request.amount(), requester.getId(), approver.getId(),
                cut(request.reason(), 255), ttl);
        return new Issued(token, action, approver.getId(), ttl);
    }

    /** The approver's own credentials; shared by the token endpoint and the legacy inline manager e-mail/password fields. */
    @Transactional(noRollbackFor = ApiException.class)
    public User verifyApprover(String email, String password) {
        if (email == null || email.isBlank() || password == null || password.isBlank()) {
            throw new ApiException(REFUSED);
        }
        User approver = userRepository.findByEmail(email.trim()).orElseThrow(() -> new ApiException(REFUSED));
        if (!approver.isActive() || (approver.getLockoutUntil() != null && approver.getLockoutUntil().isAfter(Instant.now()))) {
            throw new ApiException(REFUSED);
        }
        if (!passwordEncoder.matches(password, approver.getPasswordHash())) {
            approver.setFailedLoginAttempts(approver.getFailedLoginAttempts() + 1);
            if (approver.getFailedLoginAttempts() >= 5) {
                approver.setLockoutUntil(Instant.now().plusSeconds(15 * 60));
                approver.setFailedLoginAttempts(0);
            }
            userRepository.save(approver);
            throw new ApiException(REFUSED);
        }
        if (approver.getFailedLoginAttempts() != 0) {
            approver.setFailedLoginAttempts(0);
            userRepository.save(approver);
        }
        return approver;
    }

    /** Whether a user (loaded from the database, not the request) holds a permission; the OWNER role holds all of them. */
    public boolean holds(User user, String permission) {
        return authorityService.snapshot(user.getEmail()).permissions().contains(permission);
    }

    /**
     * A manager with SYSTEM_GLOBAL_ACCESS (Top Management) may approve in any store. Otherwise, when the requester
     * belongs to specific store(s), the approver must share at least one active store with the requester.
     */
    private boolean sharesStoreOrGlobal(User requester, User approver) {
        if (userStoreRepository == null || holds(approver, "SYSTEM_GLOBAL_ACCESS")) {
            return true;
        }
        List<Long> requesterStores = userStoreRepository.findActiveStoreIdsByUserId(requester.getId());
        if (requesterStores.isEmpty()) {
            return true;
        }
        List<Long> approverStores = userStoreRepository.findActiveStoreIdsByUserId(approver.getId());
        return approverStores.stream().anyMatch(requesterStores::contains);
    }

    /** Whether a user holds ANY of the permissions (the new granular name or its legacy equivalent). */
    public boolean holdsAny(User user, java.util.Collection<String> permissions) {
        var held = authorityService.snapshot(user.getEmail()).permissions();
        return permissions.stream().anyMatch(held::contains);
    }

    /**
     * Uses a token for exactly this action. Returns the approver's id, or empty when the token is unknown, used, expired,
     * issued to someone else, or bound to a different action, target or amount (then it is NOT consumed).
     */
    @Transactional
    public Optional<Long> consume(String token, String actionType, Long targetId, BigDecimal amount, String usedRef) {
        if (token == null || token.isBlank()) {
            return Optional.empty();
        }
        String requesterEmail = SecurityUtil.currentUsername();
        List<Map<String, Object>> rows = jdbc.queryForList(
                "select t.id, t.action_type, t.target_id, t.amount, t.approver_id, u.email as requester_email "
                        + "from approval_tokens t left join users u on u.id = t.requester_id "
                        + "where t.token_hash = ? and t.used_at is null and t.expires_at > CURRENT_TIMESTAMP(3) for update",
                sha256(token.trim()));
        if (rows.isEmpty()) {
            return Optional.empty();
        }
        Map<String, Object> row = rows.get(0);
        if (!actionType.equals(row.get("action_type")) || requesterEmail == null || !requesterEmail.equals(row.get("requester_email"))) {
            return Optional.empty();
        }
        Object boundTarget = row.get("target_id");
        if ((boundTarget == null) != (targetId == null) || (boundTarget != null && ((Number) boundTarget).longValue() != targetId)) {
            return Optional.empty();
        }
        BigDecimal boundAmount = (BigDecimal) row.get("amount");
        if (amount != null && boundAmount == null) {
            return Optional.empty();
        }
        if (boundAmount != null && (amount == null || boundAmount.compareTo(amount.setScale(2, java.math.RoundingMode.HALF_UP)) != 0)) {
            return Optional.empty();
        }
        jdbc.update("update approval_tokens set used_at = CURRENT_TIMESTAMP(3), used_ref = ? where id = ?", cut(usedRef, 80), row.get("id"));
        return Optional.of(((Number) row.get("approver_id")).longValue());
    }

    /**
     * Records which cash event a USED cash-out approval approved. Only touches a token this caller used for a
     * CASH_EVENT_OVERLIMIT on that shift and that is not linked yet; anything else changes nothing.
     */
    @Transactional
    public void attachCashEvent(String token, Long shiftId, Long cashEventId) {
        if (token == null || token.isBlank() || cashEventId == null) {
            return;
        }
        jdbc.update("update approval_tokens set cash_event_id = ? where token_hash = ? and action_type = 'CASH_EVENT_OVERLIMIT' "
                + "and target_id = ? and used_at is not null and cash_event_id is null", cashEventId, sha256(token.trim()), shiftId);
    }

    private static String sha256(String s) {
        try {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(s.getBytes(StandardCharsets.UTF_8)));
        } catch (NoSuchAlgorithmException e) {
            throw new IllegalStateException(e);
        }
    }

    private static String cut(String s, int max) {
        return s == null ? null : (s.length() > max ? s.substring(0, max) : s);
    }
}
