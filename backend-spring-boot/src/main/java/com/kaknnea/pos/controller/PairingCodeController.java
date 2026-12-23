package com.kaknnea.pos.controller;

import com.kaknnea.pos.security.AuthorityService;
import com.kaknnea.pos.security.DeviceContextFilter;
import com.kaknnea.pos.security.JwtUtil;
import com.kaknnea.pos.service.RealtimeStoreResolver;
import com.kaknnea.pos.websocket.PairingCodeService;
import com.kaknnea.pos.websocket.WsTicketService;
import jakarta.servlet.http.HttpServletRequest;
import java.util.Map;
import org.springframework.http.HttpStatus;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

/**
 * {@code POST /api/pairing-codes} {"kind": "SCANNER" | "CUSTOMER_DISPLAY"}: a server-issued code for pairing a phone scanner or a
 * customer display with THIS POS (5 minutes to pair). Only a signed-in device gets one: the code is recorded with that device, its
 * store and the user, and only that user on that device may open the POS side of the room (see {@link PairingCodeService}).
 */
@RestController
@RequestMapping("/api/pairing-codes")
public class PairingCodeController {

    private final PairingCodeService codes;
    private final AuthorityService authorityService;
    private final JwtUtil jwtUtil;
    private final RealtimeStoreResolver storeResolver;

    public PairingCodeController(PairingCodeService codes, AuthorityService authorityService, JwtUtil jwtUtil, RealtimeStoreResolver storeResolver) {
        this.codes = codes;
        this.authorityService = authorityService;
        this.jwtUtil = jwtUtil;
        this.storeResolver = storeResolver;
    }

    @PostMapping
    @PreAuthorize("isAuthenticated()")
    public Map<String, Object> issue(@RequestBody Map<String, String> body, HttpServletRequest request) {
        PairingCodeService.Kind kind;
        try {
            kind = PairingCodeService.Kind.valueOf(String.valueOf(body.get("kind")).trim().toUpperCase(java.util.Locale.ROOT));
        } catch (IllegalArgumentException e) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "kind must be SCANNER or CUSTOMER_DISPLAY");
        }
        String terminal = (String) request.getAttribute(DeviceContextFilter.TERMINAL_ATTRIBUTE);
        if (terminal == null || terminal.isBlank()) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Only a signed-in device can pair a scanner or a display");
        }
        String header = request.getHeader("Authorization");
        if (header == null || !header.startsWith("Bearer ")) {
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED, "Invalid token");
        }
        JwtUtil.JwtUser jwt;
        try {
            jwt = jwtUtil.parse(header.substring(7).trim());
        } catch (RuntimeException e) {
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED, "Invalid token");
        }
        AuthorityService.AuthState state = authorityService.authState(jwt.email())
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.UNAUTHORIZED, "Not signed in"));
        Long storeId = storeResolver.identify(jwt, null).storeId();
        String code = codes.issue(kind, storeId, terminal.trim(), state.userId());
        return Map.of("code", code, "kind", kind.name(), "expiresInSeconds", PairingCodeService.UNPAIRED_TTL.toSeconds(),
                "ticketTtlSeconds", WsTicketService.TTL.toSeconds());
    }
}
