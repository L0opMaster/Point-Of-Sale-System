package com.kaknnea.pos.security;

import io.jsonwebtoken.Jwts;
import io.jsonwebtoken.SignatureAlgorithm;
import io.jsonwebtoken.security.Keys;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

import java.nio.charset.StandardCharsets;
import java.security.Key;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.time.Instant;
import java.util.Date;
import java.util.HexFormat;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.regex.Pattern;

@Component
public class JwtUtil {
    private final Key key;
    private final String issuer;
    private final long accessTokenMinutes;

    /** HS256 needs a key of at least 256 bits; the secret is used as its UTF-8 bytes, so this is a byte count. */
    public static final int MIN_SECRET_BYTES = 32;

    /**
     * SHA-256 (lower-case hex) of every secret-looking value that has been committed to this repository as a default, a
     * documentation example or an example environment file, taken trimmed and lower-cased: the former built-in default, the
     * README / checklist examples, the {@code .env.*.example} values and a value in an incident write-up. They are public (or
     * were exposed) and so must never sign tokens. Hashes are stored so that this source does not repeat the values; the
     * list is a denylist of known-bad values, not a strength test: a secret that is long enough and not listed here is
     * accepted, and only a securely generated random value is actually strong.
     */
    static final Set<String> KNOWN_PLACEHOLDER_SHA256 = Set.of(
            "57e9fc7980f50c7137fc0ea9d56fa35c726bd2b3d1c728340529157148b23a56",
            "d33df8ac54a81ff5e1bf76bc55af1b5ccda3881cbedbffbcade3a75b2dd3ffa2",
            "dbc79ba425cbb008612703022f79ae17a0455cde4aedc758b5f1c6c604672125",
            "dbd215fbefd862e25168566f4b6266faaaefdfe136ad9d9376da1b8e4507cb10",
            "ec7a068d6318abe69fb1a372b198d68fad1a95eeec8590c5fba885b806e9a0b0",
            "f1f24922691553d9c42379a2941b0d076e892cca5156019588b67f21952625d9");

    /**
     * A value wrapped in angle brackets, optionally followed by an inline comment, is a "fill this in" instruction such as
     * {@code <generate with: ...>} that was copied into a real configuration unchanged. Base64 and hex secrets cannot match
     * it; a random secret that is exactly bracket-wrapped is vanishingly unlikely and is refused as well.
     */
    private static final Pattern UNFILLED_PLACEHOLDER = Pattern.compile("^<[^<>]*>(\\s+#.*)?$", Pattern.DOTALL);

    private static final String GENERATE_HINT = "Generate one with a cryptographic generator, e.g. 'openssl rand -base64 48'.";

    /**
     * The secret has no default: a missing property resolves to blank here (not to a built-in value) and is refused by
     * {@link #requireValidSecret}, so the application fails at startup, before any request is served.
     */
    public JwtUtil(@Value("${app.jwt.secret:}") String secret,
            @Value("${app.jwt.issuer}") String issuer,
            @Value("${app.jwt.access-token-minutes}") long accessTokenMinutes) {
        this.key = Keys.hmacShaKeyFor(requireValidSecret(secret));
        this.issuer = issuer;
        this.accessTokenMinutes = accessTokenMinutes;
    }

    /**
     * Returns the secret's bytes, or throws {@link IllegalStateException}. The messages name the property and what to
     * do, and never contain the supplied value.
     */
    static byte[] requireValidSecret(String secret) {
        return requireValidSecret(secret, KNOWN_PLACEHOLDER_SHA256);
    }

    /** {@link #requireValidSecret(String)} against an explicit denylist of SHA-256 hashes (lets tests use safe fixtures). */
    static byte[] requireValidSecret(String secret, Set<String> knownPlaceholderSha256) {
        if (secret == null || secret.isBlank()) {
            throw new IllegalStateException("JWT signing secret is not configured. Set the JWT_SECRET environment variable "
                    + "(property app.jwt.secret) to a securely generated random value of at least " + MIN_SECRET_BYTES
                    + " bytes. " + GENERATE_HINT);
        }
        String trimmed = secret.trim();
        if (UNFILLED_PLACEHOLDER.matcher(trimmed).matches()) {
            throw new IllegalStateException("JWT signing secret (JWT_SECRET / app.jwt.secret) is an unfilled placeholder "
                    + "(a value wrapped in angle brackets, copied from an example). Replace it with a generated secret. "
                    + GENERATE_HINT);
        }
        byte[] bytes = secret.getBytes(StandardCharsets.UTF_8);
        if (bytes.length < MIN_SECRET_BYTES) {
            throw new IllegalStateException("JWT signing secret (JWT_SECRET / app.jwt.secret) is too short: HS256 needs at "
                    + "least " + MIN_SECRET_BYTES + " bytes but " + bytes.length + " were supplied. " + GENERATE_HINT);
        }
        if (knownPlaceholderSha256.contains(sha256Hex(trimmed.toLowerCase(Locale.ROOT)))) {
            throw new IllegalStateException("JWT signing secret (JWT_SECRET / app.jwt.secret) is a known placeholder or "
                    + "documentation example and must not be used. " + GENERATE_HINT);
        }
        return bytes;
    }

    static String sha256Hex(String normalized) {
        try {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(normalized.getBytes(StandardCharsets.UTF_8)));
        } catch (NoSuchAlgorithmException e) {
            throw new IllegalStateException("SHA-256 is not available", e);
        }
    }

    public String generateToken(String subject, List<String> roles, List<String> permissions) {
        return generateToken(subject, roles, permissions, null);
    }

    /** @param terminalId the device the user logged in from (claim "tid"), or null when none was sent */
    public String generateToken(String subject, List<String> roles, List<String> permissions, String terminalId) {
        return generateToken(subject, roles, permissions, terminalId, null);
    }

    /**
     * @param tokenVersion the user's {@code token_version} at login (claim "ver"); null writes no claim (a token without it
     *                     is read as version 0). A later change of the user's version makes this token invalid.
     */
    public String generateToken(String subject, List<String> roles, List<String> permissions, String terminalId, Integer tokenVersion) {
        Instant now = Instant.now();
        Instant exp = now.plusSeconds(accessTokenMinutes * 60);
        var builder = Jwts.builder()
                .setIssuer(issuer)
                .setSubject(subject)
                .setIssuedAt(Date.from(now))
                .setExpiration(Date.from(exp))
                .addClaims(Map.of("roles", roles, "permissions", permissions));
        if (terminalId != null && !terminalId.isBlank()) {
            builder.claim("tid", terminalId.trim());
        }
        if (tokenVersion != null) {
            builder.claim("ver", tokenVersion);
        }
        return builder.signWith(key, SignatureAlgorithm.HS256).compact();
    }

    public JwtUser parse(String token) {
        var claims = Jwts.parserBuilder().setSigningKey(key).build().parseClaimsJws(token).getBody();
        String email = claims.getSubject();
        @SuppressWarnings("unchecked")
        List<String> roles = (List<String>) claims.get("roles", List.class);
        @SuppressWarnings("unchecked")
        List<String> permissions = (List<String>) claims.get("permissions", List.class);
        Integer ver = claims.get("ver", Integer.class);
        Date exp = claims.getExpiration();
        return new JwtUser(email, roles, permissions, claims.get("tid", String.class), ver == null ? 0 : ver,
                exp == null ? null : exp.toInstant());
    }

    /** @param expiresAt when the token stops being valid (claim "exp"); a live connection opened with it is closed then. */
    public record JwtUser(String email, List<String> roles, List<String> permissions, String terminalId, int tokenVersion, Instant expiresAt) {
        public JwtUser(String email, List<String> roles, List<String> permissions, String terminalId, int tokenVersion) {
            this(email, roles, permissions, terminalId, tokenVersion, null);
        }

        public JwtUser(String email, List<String> roles, List<String> permissions, String terminalId) {
            this(email, roles, permissions, terminalId, 0, null);
        }
    }
}
