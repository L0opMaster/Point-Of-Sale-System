package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.StoreDtos;
import com.kaknnea.pos.service.StoreService;
import jakarta.validation.Valid;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/stores")
public class StoreController {
    /**
     * Creating or editing a store: the OWNER or ADMIN role, or the PERM_STORE_MANAGE permission. (That permission is not
     * created by any migration, so before this rule nobody - the owner included - could create a store through the API.)
     * A MANAGER may use the stores but not create them.
     */
    private static final String MANAGE_STORES = "hasAnyRole('OWNER', 'ADMIN') or hasAuthority('PERM_STORE_MANAGE')";

    private final StoreService storeService;

    public StoreController(StoreService storeService) {
        this.storeService = storeService;
    }

    @GetMapping
    @PreAuthorize(
            "hasAnyAuthority('PERM_STORE_MANAGE', 'PERM_POS_SALE', 'PERM_SHIFT_MANAGE', 'PERM_INVENTORY_MANAGE', 'PERM_PURCHASE_MANAGE', 'PERM_TRANSFER_MANAGE') " +
            "or hasAnyRole('OWNER', 'MANAGER', 'ACCOUNTANT', 'ADMIN')"
    )
    public List<StoreDtos.StoreResponse> list() {
        return storeService.list();
    }

    /**
     * Where a transfer may send stock: every store's id and name, nothing else. Guarded by the transfer permission
     * alone (not the broader store-list guard above), and it neither reveals store details nor widens the caller's
     * store memberships - the source store of a transfer is still authorized when it is created / completed.
     */
    @GetMapping("/destinations")
    @PreAuthorize("hasAuthority('PERM_TRANSFER_MANAGE')")
    public List<StoreDtos.StoreDestinationResponse> destinations() {
        return storeService.destinations();
    }

    @PostMapping
    @PreAuthorize(MANAGE_STORES)
    public StoreDtos.StoreResponse create(@Valid @RequestBody StoreDtos.StoreRequest request) {
        return storeService.create(request);
    }

    @PutMapping("/{id}")
    @PreAuthorize(MANAGE_STORES)
    public StoreDtos.StoreResponse update(@PathVariable Long id, @Valid @RequestBody StoreDtos.StoreRequest request) {
        return storeService.update(id, request);
    }
}
