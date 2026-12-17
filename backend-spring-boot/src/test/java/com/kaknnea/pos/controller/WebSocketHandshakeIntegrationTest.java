package com.kaknnea.pos.controller;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.security.JwtUtil;
import com.kaknnea.pos.service.QrOrderBroadcastService;
import com.kaknnea.pos.websocket.ConnInfo;
import com.kaknnea.pos.websocket.PairingRateLimiter;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.util.List;
import java.util.Map;
import java.util.concurrent.BlockingQueue;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.context.ApplicationContext;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.util.ReflectionTestUtils;
import org.springframework.web.socket.TextMessage;
import org.springframework.web.socket.WebSocketSession;
import org.springframework.web.socket.client.standard.StandardWebSocketClient;
import org.springframework.web.socket.handler.TextWebSocketHandler;

/**
 * Phase E against a real server and real sockets: {@code /ws/qr-orders} opens with a single-use ticket from {@code POST /api/ws/ticket}
 * (and, with {@code ws.legacy-token.enabled=false}, no longer with the raw JWT); the scanner relay opens only with a server-issued
 * pairing code - the POS side also with a ticket of the code's own user and device - and relays a barcode end to end; wrong codes are
 * rate limited. Data is committed (a real server runs in its own threads) and deleted again.
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
@TestPropertySource(locations = "classpath:application-test.properties", properties = "ws.legacy-token.enabled=false")
class WebSocketHandshakeIntegrationTest {

    @LocalServerPort private int port;
    @Autowired private ApplicationContext ctx;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private DeviceRepository devices;
    @Autowired private JwtUtil jwtUtil;
    @Autowired private QrOrderBroadcastService registry;
    @Autowired private PairingRateLimiter limiter;

    private final ObjectMapper json = new ObjectMapper();
    private final HttpClient http = HttpClient.newHttpClient();
    private final StandardWebSocketClient ws = new StandardWebSocketClient();
    private Phase1Fixtures fx;
    private Store store;
    private User cashier;
    private User other;
    private String terminal;
    private String jwt;
    private String otherJwt;

    @BeforeEach
    void setUp() {
        fx = new Phase1Fixtures(ctx);
        StoreTerminals terminals = new StoreTerminals(devices, ctx.getBean(com.kaknnea.pos.repository.RegisterRepository.class),
                ctx.getBean(com.kaknnea.pos.repository.StoreRepository.class));
        store = fx.store("Wsh");
        cashier = fx.member("wshCashier", store);
        other = fx.member("wshOther", store);
        terminal = terminals.forStore(store.getId());
        jwt = jwtUtil.generateToken(cashier.getEmail(), List.of(), List.of(), terminal, 0);
        otherJwt = jwtUtil.generateToken(other.getEmail(), List.of(), List.of(), terminal, 0);
        ((Map<?, ?>) ReflectionTestUtils.getField(limiter, "failures")).clear();
    }

    @AfterEach
    void cleanUp() {
        jdbc.update("delete from devices where terminal_id = ?", terminal);
        jdbc.update("delete from registers where store_id = ?", store.getId());
        fx.cleanUp();
        ((Map<?, ?>) ReflectionTestUtils.getField(limiter, "failures")).clear();
    }

    // ── helpers ─────────────────────────────────────────────────────────

    private JsonNode post(String path, String bearer, String body) throws Exception {
        HttpResponse<String> r = http.send(HttpRequest.newBuilder(URI.create("http://localhost:" + port + path))
                .header("Authorization", "Bearer " + bearer).header("Content-Type", "application/json")
                .POST(HttpRequest.BodyPublishers.ofString(body)).build(), HttpResponse.BodyHandlers.ofString());
        assertEquals(200, r.statusCode(), path + " -> " + r.body());
        return json.readTree(r.body());
    }

    private String ticket(String bearer) throws Exception {
        return post("/api/ws/ticket", bearer, "").get("ticket").asText();
    }

    private static final class Inbox extends TextWebSocketHandler {
        final BlockingQueue<String> messages = new LinkedBlockingQueue<>();

        @Override
        protected void handleTextMessage(WebSocketSession session, TextMessage message) {
            messages.add(message.getPayload());
        }

        JsonNode next(String type) throws Exception {
            ObjectMapper m = new ObjectMapper();
            for (int i = 0; i < 10; i++) {
                String raw = messages.poll(5, TimeUnit.SECONDS);
                if (raw == null) {
                    break;
                }
                JsonNode node = m.readTree(raw);
                if (type.equals(node.path("type").asText())) {
                    return node;
                }
            }
            throw new AssertionError("no '" + type + "' message");
        }
    }

    private WebSocketSession open(String pathAndQuery, Inbox inbox) throws Exception {
        return ws.execute(inbox, "ws://localhost:" + port + pathAndQuery).get(10, TimeUnit.SECONDS);
    }

    private void refused(String pathAndQuery) {
        ExecutionException e = assertThrows(ExecutionException.class, () -> open(pathAndQuery, new Inbox()));
        assertTrue(e.getCause() != null, pathAndQuery);
    }

    private boolean registered(String terminalId) {
        for (int i = 0; i < 50; i++) {
            if (registry.connections().values().stream().map(ConnInfo::terminalId).anyMatch(terminalId::equals)) {
                return true;
            }
            try {
                Thread.sleep(50);
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
            }
        }
        return false;
    }

    // ── /ws/qr-orders ───────────────────────────────────────────────────

    @Test
    void aTicketOpensTheFeedOnce_andTheRawJwtNoLongerDoes() throws Exception {
        String t = ticket(jwt);
        WebSocketSession s = open("/ws/qr-orders?ticket=" + t, new Inbox());
        try {
            assertTrue(registered(terminal), "the connection is registered with its device");
            ConnInfo info = registry.connections().get(registry.connections().keySet().stream()
                    .filter(k -> terminal.equals(registry.connections().get(k).terminalId())).findFirst().orElseThrow());
            assertEquals(cashier.getId(), info.userId());
            assertEquals(store.getId(), info.storeId(), "the device's store, fixed when the ticket was issued");
        } finally {
            s.close();
        }
        refused("/ws/qr-orders?ticket=" + t); // single use
        refused("/ws/qr-orders?ticket=made-up");
        refused("/ws/qr-orders?token=" + jwt); // ws.legacy-token.enabled=false
        refused("/ws/qr-orders");
    }

    // ── /ws/scanner (the customer display uses the same interceptor) ────

    @Test
    void aServerIssuedCodePairsThePosAndThePhone_andABarcodeGoesThrough() throws Exception {
        JsonNode issued = post("/api/pairing-codes", jwt, "{\"kind\":\"SCANNER\"}");
        String code = issued.get("code").asText();
        assertTrue(code.matches("^[A-HJ-NP-Z2-9]{8}$"));
        assertEquals(300, issued.get("expiresInSeconds").asInt());

        Inbox pos = new Inbox();
        WebSocketSession posSide = open("/ws/scanner?role=pos&session=" + code + "&ticket=" + ticket(jwt), pos);
        Inbox phone = new Inbox();
        WebSocketSession phoneSide = open("/ws/scanner?role=scanner&session=" + code, phone);
        try {
            pos.next("scanner_connected");
            phoneSide.sendMessage(new TextMessage("{\"type\":\"barcode\",\"value\":\"8850001112223\"}"));
            assertEquals("8850001112223", pos.next("barcode").get("value").asText());
        } finally {
            phoneSide.close();
            posSide.close();
        }
    }

    @Test
    void thePosSideNeedsATicketOfTheCodesOwnUser_andThePhoneNeedsARealCode() throws Exception {
        String code = post("/api/pairing-codes", jwt, "{\"kind\":\"SCANNER\"}").get("code").asText();

        refused("/ws/scanner?role=pos&session=" + code);                              // no ticket
        refused("/ws/scanner?role=pos&session=" + code + "&ticket=" + ticket(otherJwt)); // someone else on the same till
        refused("/ws/scanner?role=scanner&session=ABCDEFGH");                          // a code the server never issued
        refused("/ws/customer-display?role=display&session=" + code);                 // a scanner code is not a display code
    }

    @Test
    void tenWrongCodesFromOneAddressAreRefusedForAMinute_evenWithTheRightCodeAfter() throws Exception {
        String code = post("/api/pairing-codes", jwt, "{\"kind\":\"SCANNER\"}").get("code").asText();
        for (int i = 0; i < PairingRateLimiter.MAX_FAILURES; i++) {
            refused("/ws/scanner?role=scanner&session=ZZZZZZZ" + (char) ('A' + i % 8));
        }
        refused("/ws/scanner?role=scanner&session=" + code);
        assertTrue(!limiter.allowed("127.0.0.1") || !limiter.allowed("0:0:0:0:0:0:0:1"), "the address is blocked");
    }
}
