package com.kaknnea.pos.controller;

import com.kaknnea.pos.security.AuthorityService;
import com.kaknnea.pos.security.DeviceContextFilter;
import com.kaknnea.pos.security.JwtUtil;
import com.kaknnea.pos.service.RealtimeStoreResolver;
import com.kaknnea.pos.websocket.ConnInfo;
import com.kaknnea.pos.websocket.WsTicketService;
import jakarta.servlet.http.HttpServletRequest;
import java.util.Map;
import org.springframework.http.HttpStatus;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

/**
 * {@code POST /api/ws/ticket}: a 30-second, single-use ticket for opening a live WebSocket ({@code /ws/qr-orders?ticket=...}, and the
 * POS side of the scanner / customer-display relays). The ticket fixes, now, who the connection belongs to - user, device, token
 * version, token expiry - and which store it watches (the same resolution as the socket used to do itself; Top Management may name a
 * store with {@code ?storeId=}).
 */
@RestController
@RequestMapping("/api/ws")
public class WsTicketController {

    private final WsTicketService tickets;
    private final JwtUtil jwtUtil;
    private final AuthorityService authorityService;
    private final RealtimeStoreResolver storeResolver;

    public WsTicketController(WsTicketService tickets, JwtUtil jwtUtil, AuthorityService authorityService, RealtimeStoreResolver storeResolver) {
        this.tickets = tickets;
        this.jwtUtil = jwtUtil;
        this.authorityService = authorityService;
        this.storeResolver = storeResolver;
    }

    @PostMapping("/ticket")
    @PreAuthorize("isAuthenticated()")
    public Map<String, Object> ticket(@RequestParam(required = false) Long storeId, HttpServletRequest request) {
        String header = request.getHeader("Authorization");
        if (header == null || !header.startsWith("Bearer ")) {
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED, "A bearer token is required");
        }
        JwtUtil.JwtUser jwt;
        try {
            jwt = jwtUtil.parse(header.substring(7).trim());
        } catch (RuntimeException e) {
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED, "Invalid token");
        }
        // JwtAuthFilter already refused a disabled user or a stale token version on this request; read the user id here.
        AuthorityService.AuthState state = authorityService.authState(jwt.email())
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.UNAUTHORIZED, "Not signed in"));
        String terminal = (String) request.getAttribute(DeviceContextFilter.TERMINAL_ATTRIBUTE);
        RealtimeStoreResolver.Connection connection = storeResolver.identify(jwt, storeId);
        ConnInfo info = new ConnInfo(state.userId(), jwt.email(), terminal == null || terminal.isBlank() ? null : terminal.trim(),
                connection.storeId(), connection.allStores(), jwt.tokenVersion(), jwt.expiresAt());
        return Map.of("ticket", tickets.issue(info, connection.how()), "expiresInSeconds", WsTicketService.TTL.toSeconds());
    }
}
