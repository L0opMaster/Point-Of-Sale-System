package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Device;
import com.kaknnea.pos.domain.DeviceEnrollmentCode;
import com.kaknnea.pos.exception.CodedApiException;
import com.kaknnea.pos.repository.DeviceEnrollmentCodeRepository;
import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.websocket.PairingRateLimiter;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.security.SecureRandom;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.Base64;
import java.util.HexFormat;
import java.util.Locale;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

/**
 * Device enrollment (Master Plan phase J): the answer to terminal id spoofing.
 *
 * <ol>
 *   <li>A system administrator issues a one-time <b>enrollment code</b> ({@link #issue}): 10 characters, valid for {@link #CODE_TTL},
 *       one use. Only its SHA-256 hash is stored, with who issued it.</li>
 *   <li>The new device exchanges the code for a <b>device secret</b> ({@link #enroll}): 32 random bytes, returned once. The device keeps it
 *       in its secure storage; the server keeps only its SHA-256 hash ({@code devices.secret_hash}).</li>
 *   <li>From then on a sign-in with that terminal id must present the secret ({@code DeviceSecretPolicy}): knowing a terminal id is no
 *       longer enough to sign in as that device.</li>
 * </ol>
 *
 * Enrolling a device that already holds a secret replaces it (a reinstalled POS): the old secret stops working. A terminated device cannot
 * be enrolled. Wrong codes are counted per address with the same brake as the pairing codes ({@link PairingRateLimiter}): at most 10 a
 * minute against 32^10 possible codes alive for 15 minutes.
 */
@Service
public class DeviceEnrollmentService {

    public static final Duration CODE_TTL = Duration.ofMinutes(15);
    public static final int CODE_LENGTH = 10;
    public static final String CODE_INVALID = "ENROLLMENT_CODE_INVALID";
    public static final String DEVICE_TERMINATED = "DEVICE_TERMINATED";

    /** A-Z and 2-9 without the look-alikes I, O, 0, 1 (the pairing codes' alphabet: easy to read out and type). */
    private static final String ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
    private static final int SECRET_BYTES = 32;

    /** One issued code, in clear text exactly once (the caller shows it to the administrator). */
    public record IssuedCode(String code, Instant expiresAt) {}

    private final DeviceEnrollmentCodeRepository codes;
    private final DeviceRepository devices;
    private final UserRepository users;
    private final PairingRateLimiter limiter = new PairingRateLimiter();
    private final SecureRandom random = new SecureRandom();
    private final Clock clock;

    @Autowired(required = false)
    private AuditService auditService;

    @Autowired
    public DeviceEnrollmentService(DeviceEnrollmentCodeRepository codes, DeviceRepository devices, UserRepository users) {
        this(codes, devices, users, Clock.systemUTC());
    }

    DeviceEnrollmentService(DeviceEnrollmentCodeRepository codes, DeviceRepository devices, UserRepository users, Clock clock) {
        this.codes = codes;
        this.devices = devices;
        this.users = users;
        this.clock = clock;
    }

    /** A new one-time code, issued by the signed-in user {@code issuerEmail} (who must hold the bind-device right; the controller checks). */
    @Transactional
    public IssuedCode issue(String issuerEmail) {
        Instant now = clock.instant();
        codes.deleteExpiredBefore(now.minus(Duration.ofDays(1)));
        String code;
        String hash;
        do {
            StringBuilder b = new StringBuilder(CODE_LENGTH);
            for (int i = 0; i < CODE_LENGTH; i++) {
                b.append(ALPHABET.charAt(random.nextInt(ALPHABET.length())));
            }
            code = b.toString();
            hash = sha256Hex(code);
        } while (codes.findByCodeHash(hash).isPresent());
        DeviceEnrollmentCode row = new DeviceEnrollmentCode();
        row.setCodeHash(hash);
        row.setIssuedBy(issuerEmail == null ? null : users.findByEmail(issuerEmail).orElse(null));
        row.setCreatedAt(now);
        row.setExpiresAt(now.plus(CODE_TTL));
        codes.save(row);
        if (auditService != null) {
            auditService.log(row.getIssuedBy(), "DEVICE_ENROLLMENT_CODE_ISSUE", "DeviceEnrollmentCode",
                    row.getId() == null ? "" : String.valueOf(row.getId()),
                    null,
                    java.util.Map.of("expiresAt", row.getExpiresAt().toString()));
        }
        return new IssuedCode(code, row.getExpiresAt());
    }

    /**
     * The device {@code terminalId} redeems {@code code} and receives its device secret (returned in clear text this once).
     *
     * @throws ResponseStatusException 429 when {@code address} sent too many wrong codes
     * @throws CodedApiException {@link #CODE_INVALID} (unknown, used or expired code), {@link #DEVICE_TERMINATED}
     */
    @Transactional
    public String enroll(String terminalId, String code, String address) {
        if (terminalId == null || terminalId.isBlank() || terminalId.trim().length() > 80) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "terminalId is required (at most 80 characters)");
        }
        if (!limiter.allowed(address)) {
            throw new ResponseStatusException(HttpStatus.TOO_MANY_REQUESTS, "Too many wrong enrollment codes; wait a minute");
        }
        String tid = terminalId.trim();
        Instant now = clock.instant();
        DeviceEnrollmentCode row = code == null ? null : codes.findByCodeHash(sha256Hex(normalize(code))).orElse(null);
        if (row == null || row.getUsedAt() != null || !row.getExpiresAt().isAfter(now)) {
            limiter.recordFailure(address);
            throw new CodedApiException(CODE_INVALID, "This enrollment code is not valid (unknown, already used or expired)");
        }
        Device device = devices.findByTerminalId(tid).orElse(null);
        if (device != null && !device.isActive()) {
            throw new CodedApiException(DEVICE_TERMINATED, "This device has been terminated and cannot be enrolled");
        }
        // one winner per code, even when two devices race for it
        if (codes.redeem(row.getId(), tid, now) != 1) {
            limiter.recordFailure(address);
            throw new CodedApiException(CODE_INVALID, "This enrollment code is not valid (unknown, already used or expired)");
        }
        if (device == null) {
            device = new Device();
            device.setTerminalId(tid);
            device.setName("Terminal " + tid);
            device.setActive(true);
        }
        byte[] raw = new byte[SECRET_BYTES];
        random.nextBytes(raw);
        String secret = Base64.getUrlEncoder().withoutPadding().encodeToString(raw);
        device.setSecretHash(sha256Hex(secret));
        device.setSecretIssuedAt(now);
        Device saved = devices.save(device);
        if (auditService != null) {
            auditService.log(row.getIssuedBy(), "DEVICE_ENROLL", "Device",
                    saved.getId() == null ? tid : String.valueOf(saved.getId()),
                    null,
                    java.util.Map.of("terminalId", tid, "enrolledAt", now.toString()));
        }
        return secret;
    }

    /** Does {@code presented} hash to {@code storedHash}? Compared in constant time; a missing secret never matches. */
    public static boolean secretMatches(String storedHash, String presented) {
        if (storedHash == null || presented == null || presented.isBlank()) {
            return false;
        }
        return MessageDigest.isEqual(
                storedHash.getBytes(StandardCharsets.US_ASCII), sha256Hex(presented.trim()).getBytes(StandardCharsets.US_ASCII));
    }

    static String normalize(String code) {
        return code.replace("-", "").replace(" ", "").trim().toUpperCase(Locale.ROOT);
    }

    static String sha256Hex(String value) {
        try {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(value.getBytes(StandardCharsets.UTF_8)));
        } catch (NoSuchAlgorithmException e) {
            throw new IllegalStateException("SHA-256 is not available", e);
        }
    }
}
