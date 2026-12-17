package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.ReservationDtos;
import com.kaknnea.pos.service.ReservationService;
import jakarta.validation.Valid;
import java.util.List;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

/** Staff-only — reservations are entered by whoever answers the phone, never by a customer. */
@RestController
@RequestMapping("/api/pos/reservations")
public class ReservationController {
    private static final String VIEW = "hasAnyRole('CASHIER','MANAGER','OWNER') or hasAnyAuthority('PERM_RESERVATION_VIEW','PERM_RESERVATION_MANAGE')";
    private static final String MANAGE = "hasAnyRole('CASHIER','MANAGER','OWNER') or hasAuthority('PERM_RESERVATION_MANAGE')";

    private final ReservationService reservationService;

    public ReservationController(ReservationService reservationService) {
        this.reservationService = reservationService;
    }

    @GetMapping
    @PreAuthorize(VIEW)
    public List<ReservationDtos.ReservationResponse> list(
            @RequestParam(required = false) String status,
            @RequestParam(required = false) String scope,
            @RequestParam(required = false) String search) {
        return reservationService.list(status, scope, search);
    }

    @GetMapping("/{id}")
    @PreAuthorize(VIEW)
    public ReservationDtos.ReservationResponse getById(@PathVariable Long id) {
        return reservationService.getById(id);
    }

    @PostMapping
    @PreAuthorize(MANAGE)
    public ReservationDtos.ReservationResponse create(@Valid @RequestBody ReservationDtos.CreateRequest request) {
        return reservationService.create(request);
    }

    @PostMapping("/{id}/arrive")
    @PreAuthorize(MANAGE)
    public ReservationDtos.ReservationResponse arrive(@PathVariable Long id) {
        return reservationService.arrive(id);
    }

    @PostMapping("/{id}/seat")
    @PreAuthorize(MANAGE)
    public ReservationDtos.ReservationResponse seat(@PathVariable Long id) {
        return reservationService.seat(id);
    }

    @PostMapping("/{id}/complete")
    @PreAuthorize(MANAGE)
    public ReservationDtos.ReservationResponse complete(@PathVariable Long id) {
        return reservationService.complete(id);
    }

    @PostMapping("/{id}/cancel")
    @PreAuthorize(MANAGE)
    public ReservationDtos.ReservationResponse cancel(@PathVariable Long id) {
        return reservationService.cancel(id);
    }

    @PostMapping("/{id}/no-show")
    @PreAuthorize(MANAGE)
    public ReservationDtos.ReservationResponse markNoShow(@PathVariable Long id) {
        return reservationService.markNoShow(id);
    }
}
