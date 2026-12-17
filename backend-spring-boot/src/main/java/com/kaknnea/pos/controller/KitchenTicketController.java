package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.KitchenTicketDtos;
import com.kaknnea.pos.service.KitchenTicketService;
import java.util.List;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

/**
 * Kitchen ticket status flow (WAITING -> COOKING -> FINISHED, or
 * WAITING/COOKING -> CANCELLED) — see KitchenTicketService. Ticket
 * *creation* stays on SaleController (POST /api/pos/sales/{id}/kitchen-
 * ticket), since it's inherently an action on a specific sale; these
 * status actions address the ticket by its own id instead, since once it
 * exists it's this controller's resource.
 *
 * Answers to the DINING_KITCHEN_* permissions (V192) (no dedicated kitchen role exists —
 * a future Waiter app will need its own role/permission wiring when that
 * app is actually built, which is out of scope here per "do not build the
 * Kitchen/Waiter Flutter app yet"). Any authenticated POS user with this
 * permission can already GET /{id} to retrieve current kitchen status,
 * which is what satisfies "POS and future Waiter app must be able to
 * retrieve the current kitchen status" for now — the retrieval mechanism
 * (a REST GET) doesn't care which app calls it.
 */
@RestController
@RequestMapping("/api/pos/kitchen-tickets")
public class KitchenTicketController {
    // The kitchen permissions (V192): the Kitchen Display and the Waiter app sign in with accounts that hold them (V192 gave the till users
    // the view and send rights, the kitchen role the operate / cancel / deliver rights).
    // whoever may act on a ticket (the kitchen display, a waiter who sends) must also read the board
    private static final String VIEW = "hasAnyAuthority('PERM_DINING_KITCHEN_VIEW', 'PERM_DINING_KITCHEN_SEND', 'PERM_DINING_KITCHEN_OPERATE', "
            + "'PERM_DINING_KITCHEN_CANCEL', 'PERM_DINING_KITCHEN_DELIVER')";
    private static final String OPERATE = "hasAnyAuthority('PERM_DINING_KITCHEN_OPERATE')";
    private static final String CANCEL = "hasAnyAuthority('PERM_DINING_KITCHEN_CANCEL')";
    private static final String DELIVER = "hasAnyAuthority('PERM_DINING_KITCHEN_DELIVER')";

    private final KitchenTicketService kitchenTicketService;

    public KitchenTicketController(KitchenTicketService kitchenTicketService) {
        this.kitchenTicketService = kitchenTicketService;
    }

    @GetMapping("/{id}")
    @PreAuthorize(VIEW)
    public KitchenTicketDtos.KitchenTicketResponse getById(@PathVariable Long id) {
        return kitchenTicketService.getById(id);
    }

    /**
     * Lists tickets across the given statuses, oldest first — feeds the
     * Waiter app's order-ticket list. Defaults to every non-cancelled status
     * (WAITING, COOKING, FINISHED, CUSTOMER_RECEIVED) when {@code status} is
     * omitted. The Kitchen Display never calls this — its board is built
     * purely from the live WebSocket feed.
     */
    @GetMapping
    @PreAuthorize(VIEW)
    public List<KitchenTicketDtos.KitchenTicketResponse> list(
            @RequestParam(required = false) List<String> status,
            @RequestParam(required = false) Integer page,
            @RequestParam(required = false) Integer size,
            @RequestParam(required = false) Long storeId) {
        // No page/size → every match (unchanged); with either → one page.
        // The caller's own store(s); an owner / all-stores caller may pick one with storeId.
        return kitchenTicketService.list(status, page, size, storeId);
    }

    @PostMapping("/{id}/start-cooking")
    @PreAuthorize(OPERATE)
    public KitchenTicketDtos.KitchenTicketResponse startCooking(@PathVariable Long id) {
        return kitchenTicketService.startCooking(id);
    }

    @PostMapping("/{id}/finish")
    @PreAuthorize(OPERATE)
    public KitchenTicketDtos.KitchenTicketResponse finish(@PathVariable Long id) {
        return kitchenTicketService.finish(id);
    }

    @PostMapping("/{id}/cancel")
    @PreAuthorize(CANCEL)
    public KitchenTicketDtos.KitchenTicketResponse cancel(@PathVariable Long id) {
        return kitchenTicketService.cancel(id);
    }

    /**
     * Waiter-only in practice (no dedicated permission exists yet, so this
     * answers to DINING_KITCHEN_OPERATE like every other action here): FINISHED -&gt;
     * CUSTOMER_RECEIVED, confirming the food has been delivered to the
     * customer. The kitchen never calls this.
     */
    @PostMapping("/{id}/customer-received")
    @PreAuthorize(DELIVER)
    public KitchenTicketDtos.KitchenTicketResponse markCustomerReceived(@PathVariable Long id) {
        return kitchenTicketService.markCustomerReceived(id);
    }
}
