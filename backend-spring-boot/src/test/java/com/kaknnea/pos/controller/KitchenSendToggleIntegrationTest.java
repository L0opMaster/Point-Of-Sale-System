package com.kaknnea.pos.controller;

import static org.hamcrest.Matchers.is;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.jayway.jsonpath.JsonPath;
import com.kaknnea.pos.domain.Category;
import com.kaknnea.pos.domain.Product;
import com.kaknnea.pos.domain.RestaurantTable;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.repository.CategoryRepository;
import com.kaknnea.pos.repository.ProductRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.TableRepository;
import com.kaknnea.pos.repository.UserRepository;
import jakarta.persistence.EntityManager;
import java.math.BigDecimal;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.security.test.context.support.WithMockUser;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.transaction.annotation.Transactional;

/**
 * The Send to Kitchen master switch (Settings → General → "Send order to
 * kitchen", read by {@code frontend_flutter_displayscreen_kitchen}'s
 * websocket feed indirectly — no kitchen ticket is ever created while it's
 * off, so nothing is ever broadcast to it):
 * <ul>
 *   <li>OFF: an order still gets accepted normally (automatic sending is a
 *       silent skip, not an error), but a staff member pressing the
 *       existing Send to Kitchen action (single order, or a whole table)
 *       gets a clear refusal instead of it quietly doing nothing.
 *   <li>Not having a kitchen ticket yet already IS the queue — turning the
 *       switch back on does not resend anything by itself; pressing Send to
 *       Kitchen afterward picks up everything that piled up, table orders
 *       and walk-ins alike.
 * </ul>
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
@TestPropertySource(locations = "classpath:application-test.properties")
class KitchenSendToggleIntegrationTest {

    private static final String CASHIER = "cashier@kaknnea.local";

    @Autowired private MockMvc mockMvc;
    @Autowired private EntityManager entityManager;
    @Autowired private CategoryRepository categoryRepository;
    @Autowired private ProductRepository productRepository;
    @Autowired private TableRepository tableRepository;
    @Autowired private UserRepository userRepository;
    @Autowired private ShiftRepository shiftRepository;

    private RestaurantTable table;
    private Product product;

    @BeforeEach
    void setUp() {
        Category category = new Category();
        category.setNameEn("Kitchen Toggle Test");
        category.setNameKm("Kitchen Toggle Test");
        category.setActive(true);
        category = categoryRepository.save(category);

        String suffix = UUID.randomUUID().toString().substring(0, 8);
        product = new Product();
        product.setSku("KST-" + suffix);
        product.setBarcode("KSTBC-" + suffix);
        product.setNameEn("Kitchen Toggle Item " + suffix);
        product.setNameKm("Kitchen Toggle Item");
        product.setPrice(new BigDecimal("5.00"));
        product.setCost(new BigDecimal("1.00"));
        product.setActive(true);
        product.setSellable(true);
        product.setCategory(category);
        product = productRepository.save(product);

        table = new RestaurantTable();
        table.setTableNumber("KST-T-" + suffix);
        table.setDisplayName("Kitchen Toggle Table");
        table.setStatus("AVAILABLE");
        table.setIsActive(true);
        table.setQrToken("qrtok-" + UUID.randomUUID());
        table = tableRepository.save(table);

        User cashier = userRepository.findByEmail(CASHIER)
                .orElseThrow(() -> new IllegalStateException("Seeded cashier@kaknnea.local not found"));
        Shift shift = new Shift();
        shift.setOpenedBy(cashier);
        shift.setStatus("OPEN");
        shift.setOpeningCash(BigDecimal.ZERO);
        shiftRepository.save(shift);
    }

    private void setKitchenSendEnabled(boolean enabled) throws Exception {
        mockMvc.perform(put("/api/settings/general")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{ \"kitchenSendEnabled\": " + enabled + " }"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.kitchenSendEnabled", is(enabled)));
    }

    /** Submits a customer QR order for [table]/[product] (SUBMITTED), returns its saleId. */
    private long submitQrOrder(String roundId) throws Exception {
        String body = """
                { "tableToken": "%s", "roundId": "%s", "items": [ { "productId": %d, "quantity": 1 } ] }
                """.formatted(table.getQrToken(), roundId, product.getId());
        String response = mockMvc.perform(post("/api/public/qr/orders")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(body))
                .andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(response, "$.saleId")).longValue();
    }

    private long activeSessionId() throws Exception {
        String response = mockMvc.perform(get("/api/pos/dining-sessions/active")
                        .param("tableId", String.valueOf(table.getId())))
                .andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(response, "$.id")).longValue();
    }

    /** Null if [saleId] has no kitchen ticket yet — `GET /api/pos/sales/{id}/kitchen-ticket`. */
    private String kitchenTicketOrNull(long saleId) throws Exception {
        entityManager.flush();
        entityManager.clear();
        String response = mockMvc.perform(get("/api/pos/sales/{id}/kitchen-ticket", saleId))
                .andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
        return response.isBlank() || response.equals("null") ? null : response;
    }

    private long createWalkInSale() throws Exception {
        String body = "{ \"lines\": [ { \"productId\": %d, \"quantity\": 1 } ] }".formatted(product.getId());
        String response = mockMvc.perform(post("/api/pos/sales")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(body))
                .andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString();
        return ((Number) JsonPath.read(response, "$.id")).longValue();
    }

    @Test
    @WithMockUser(username = CASHIER, authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_SETTINGS_MANAGE", "PERM_DINING_SESSION_VIEW"})
    void acceptingAnOrder_stillSucceeds_whileKitchenSendingIsOff_justWithNoTicket() throws Exception {
        setKitchenSendEnabled(false);
        long saleId = submitQrOrder("kst-1");

        mockMvc.perform(post("/api/pos/sales/{id}/accept", saleId))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.acceptanceStatus", is("ACCEPTED")));

        assertNull(kitchenTicketOrNull(saleId), "accepted, but no ticket — automatic sending was silently skipped");
    }

    @Test
    @WithMockUser(username = CASHIER, authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_SETTINGS_MANAGE"})
    void aWalkInsManualSendToKitchen_isRefused_whileOff() throws Exception {
        setKitchenSendEnabled(false);
        long saleId = createWalkInSale();

        mockMvc.perform(post("/api/pos/sales/{id}/kitchen-ticket", saleId))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.message", is("Kitchen sending is currently off")));

        assertNull(kitchenTicketOrNull(saleId));
    }

    @Test
    @WithMockUser(username = CASHIER, authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_SETTINGS_MANAGE", "PERM_DINING_SESSION_VIEW"})
    void aTablesManualSendToKitchen_isRefused_whileOff() throws Exception {
        long saleId = submitQrOrder("kst-2");
        mockMvc.perform(post("/api/pos/sales/{id}/accept", saleId)).andExpect(status().isOk());
        long sessionId = activeSessionId();

        setKitchenSendEnabled(false);

        mockMvc.perform(post("/api/pos/dining-sessions/{id}/send-to-kitchen", sessionId))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.message", is("Kitchen sending is currently off")));
    }

    @Test
    @WithMockUser(username = CASHIER, authorities = {"PERM_POS_SALE", "PERM_PAYMENT_PROCESS", "PERM_SHIFT_OPEN", "PERM_SHIFT_CLOSE", "PERM_CASH_EVENT", "PERM_SETTINGS_MANAGE", "PERM_DINING_SESSION_VIEW"})
    void turningItBackOn_resendsNothingByItself_untilSendToKitchenIsPressed() throws Exception {
        setKitchenSendEnabled(false);
        long tableSaleId = submitQrOrder("kst-3");
        mockMvc.perform(post("/api/pos/sales/{id}/accept", tableSaleId)).andExpect(status().isOk());
        long walkInSaleId = createWalkInSale();
        long sessionId = activeSessionId();

        setKitchenSendEnabled(true);

        // Still nothing — turning the switch on doesn't resend by itself.
        assertNull(kitchenTicketOrNull(tableSaleId));
        assertNull(kitchenTicketOrNull(walkInSaleId));

        // Pressing Send to Kitchen now (switch is back on) picks up everything
        // that piled up — the table order via the batch action...
        mockMvc.perform(post("/api/pos/dining-sessions/{id}/send-to-kitchen", sessionId))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$[0].saleId", is((int) tableSaleId)));
        // ...and the walk-in via its own single-order action.
        mockMvc.perform(post("/api/pos/sales/{id}/kitchen-ticket", walkInSaleId))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.saleId", is((int) walkInSaleId)));

        assertNotBlankKitchenTicket(tableSaleId);
        assertNotBlankKitchenTicket(walkInSaleId);
    }

    private void assertNotBlankKitchenTicket(long saleId) throws Exception {
        String ticket = kitchenTicketOrNull(saleId);
        org.junit.jupiter.api.Assertions.assertNotNull(ticket, "expected a kitchen ticket for sale " + saleId);
    }
}
