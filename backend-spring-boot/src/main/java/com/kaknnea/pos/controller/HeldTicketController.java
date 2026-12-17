package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.HeldTicketDtos;
import com.kaknnea.pos.service.HeldTicketService;
import jakarta.validation.Valid;
import java.util.List;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping({"/api/pos/open-tickets", "/api/pos/held-tickets"})
public class HeldTicketController {
    // Each endpoint accepts the new granular permission (V192 / Step 3) OR the legacy one, so the other apps keep working. These used to share one
    // former class-level till-user guard, which a user holding only the new Register / Dining permissions could not pass.
    /** Reading the held / open tickets: Held Tickets screen and the Register. */
    private static final String VIEW = "hasAnyAuthority('PERM_DINING_TICKETS_VIEW', 'PERM_POS_REGISTER_VIEW')";
    /** Saving a ticket is building a sale. */
    private static final String SELL = "hasAnyAuthority('PERM_POS_REGISTER_SELL')";
    /** No other app calls split / merge, so this one has no legacy fallback: the permission (MANAGER and OWNER by default) is the only way in. */
    private static final String SPLIT_MERGE = "hasAuthority('PERM_DINING_TICKETS_SPLIT_MERGE')";
    private static final String MOVE = "hasAnyAuthority('PERM_DINING_TICKETS_MOVE')";
    /**
     * Deleting a ticket: an empty or never-sent one needs nothing (any till user); one sent to the kitchen or paid on needs the void right or a manager's
     * approval token - the service decides that (HeldTicketService#softDelete), so a till user must be able to ASK.
     */
    private static final String VOID = "hasAnyAuthority('PERM_DINING_TICKETS_VOID', 'PERM_VOID_SALE', 'PERM_POS_RECEIPTS_VOID', 'PERM_POS_REGISTER_SELL')";
    private static final String RELEASE = "hasAnyAuthority('PERM_DINING_TICKETS_RELEASE', 'PERM_HELD_TICKET_RELEASE')";

    private final HeldTicketService heldTicketService;

    public HeldTicketController(HeldTicketService heldTicketService) {
        this.heldTicketService = heldTicketService;
    }

    @GetMapping
    @PreAuthorize(VIEW)
    public List<HeldTicketDtos.HeldTicketResponse> list(
            @RequestParam(required = false) Long storeId,
            @RequestParam(required = false) String terminalId,
            @RequestParam(required = false) Long shiftId) {
        return heldTicketService.list(storeId, terminalId, shiftId);
    }

    @GetMapping("/{id}")
    @PreAuthorize(VIEW)
    public HeldTicketDtos.HeldTicketResponse getById(@PathVariable Long id) {
        return heldTicketService.getById(id);
    }

    @PostMapping
    @PreAuthorize(SELL)
    public HeldTicketDtos.HeldTicketResponse create(@Valid @RequestBody HeldTicketDtos.UpsertRequest request) {
        return heldTicketService.upsert(request, null);
    }

    @PatchMapping("/{id}")
    @PreAuthorize(SELL)
    public HeldTicketDtos.HeldTicketResponse update(
            @PathVariable Long id,
            @Valid @RequestBody HeldTicketDtos.UpsertRequest request) {
        return heldTicketService.upsert(request, id);
    }

    @PostMapping("/{id}/split")
    @PreAuthorize(SPLIT_MERGE)
    public HeldTicketDtos.SplitResponse split(@PathVariable Long id, @Valid @RequestBody HeldTicketDtos.SplitRequest request) {
        return heldTicketService.split(id, request);
    }

    @PostMapping("/merge")
    @PreAuthorize(SPLIT_MERGE)
    public HeldTicketDtos.MergeResponse merge(@Valid @RequestBody HeldTicketDtos.MergeRequest request) {
        return heldTicketService.merge(request);
    }

    @PostMapping("/{id}/move")
    @PreAuthorize(MOVE)
    public HeldTicketDtos.MoveResponse move(@PathVariable Long id, @Valid @RequestBody HeldTicketDtos.MoveRequest request) {
        return heldTicketService.move(id, request);
    }

    @PostMapping("/{id}/assign")
    @PreAuthorize(MOVE)
    public HeldTicketDtos.AssignResponse assign(
            @PathVariable Long id,
            @Valid @RequestBody HeldTicketDtos.AssignRequest request) {
        return heldTicketService.assign(id, request);
    }

    /**
     * Deletes (voids) a held ticket. An empty or never-sent ticket needs nothing; one sent to the kitchen or paid on needs VOID_SALE or
     * a manager's approval token, and a reason. The ticket is kept as a voided record, never removed. Older apps send no body.
     */
    @DeleteMapping("/{id}")
    @PreAuthorize(VOID)
    public void delete(@PathVariable Long id, @RequestBody(required = false) HeldTicketDtos.VoidRequest request) {
        heldTicketService.softDelete(id, request == null ? null : request.getReason(), request == null ? null : request.getApprovalToken());
    }

    /** Same as DELETE, for clients that cannot send a body with DELETE. */
    @PostMapping("/{id}/void")
    @PreAuthorize(VOID)
    public void voidTicket(@PathVariable Long id, @RequestBody(required = false) HeldTicketDtos.VoidRequest request) {
        heldTicketService.softDelete(id, request == null ? null : request.getReason(), request == null ? null : request.getApprovalToken());
    }

    /** Manager/admin recovery for a ticket stuck IN_PROGRESS — see HeldTicketService#release. */
    @PostMapping("/{id}/release")
    @PreAuthorize(RELEASE)
    public HeldTicketDtos.HeldTicketResponse release(
            @PathVariable Long id,
            @RequestBody(required = false) HeldTicketDtos.ReleaseRequest request) {
        return heldTicketService.release(id, request);
    }
}
