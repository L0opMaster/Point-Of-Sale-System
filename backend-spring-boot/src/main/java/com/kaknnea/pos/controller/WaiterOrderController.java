package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.WaiterOrderDtos;
import com.kaknnea.pos.service.WaiterOrderService;
import jakarta.validation.Valid;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

/**
 * Authenticated waiter-ordering endpoint — the staff-facing counterpart to
 * {@link QrMenuController}'s unauthenticated customer QR flow. A waiter's
 * device authenticates as a normal staff user (same {@code POST
 * /api/auth/login} every other app uses) and submits an order for a table
 * they select themselves (no QR token needed, unlike the customer flow).
 *
 * <p>Answers to {@code PERM_DINING_KITCHEN_SEND} (no dedicated waiter role/permission
 * exists yet — see {@code KitchenTicketController}'s doc comment for the
 * same situation/rationale). Deliberately exposes ONLY submission — accept/
 * reject stay on {@link SaleController} (which the Waiter Flutter app does
 * not call): a waiter can submit an order, but only POS can accept or
 * reject it.
 */
@RestController
@RequestMapping("/api/pos/waiter-orders")
public class WaiterOrderController {
    private final WaiterOrderService waiterOrderService;

    public WaiterOrderController(WaiterOrderService waiterOrderService) {
        this.waiterOrderService = waiterOrderService;
    }

    @PostMapping
    @PreAuthorize("hasAnyAuthority('PERM_DINING_KITCHEN_SEND')")
    public WaiterOrderDtos.WaiterOrderResponse submit(
            @Valid @RequestBody WaiterOrderDtos.WaiterOrderSubmitRequest request) {
        return waiterOrderService.submitOrder(request);
    }
}
