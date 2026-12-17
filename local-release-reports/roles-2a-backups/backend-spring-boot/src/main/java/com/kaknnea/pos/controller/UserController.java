package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.UserDtos;
import com.kaknnea.pos.dto.UserStoreDtos;
import com.kaknnea.pos.service.UserService;
import com.kaknnea.pos.service.UserStoreService;
import jakarta.validation.Valid;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/users")
public class UserController {
    private final UserService userService;
    private final UserStoreService userStoreService;

    public UserController(UserService userService, UserStoreService userStoreService) {
        this.userService = userService;
        this.userStoreService = userStoreService;
    }

    @GetMapping
    @PreAuthorize("hasAnyAuthority('PERM_PURCHASE_MANAGE', 'PERM_SUPPLIER_MANAGE') or hasAnyRole('ADMIN', 'OWNER', 'MANAGER')")
    public List<UserDtos.UserResponse> list() {
        return userService.list();
    }

    @PostMapping
    @PreAuthorize("hasRole('ADMIN') or hasRole('OWNER')")
    public UserDtos.UserResponse create(@Valid @RequestBody UserDtos.UserCreateRequest request) {
        return userService.create(request);
    }

    @PutMapping("/{id}/status")
    @PreAuthorize("hasRole('ADMIN') or hasRole('OWNER')")
    public UserDtos.UserResponse setStatus(@PathVariable Long id, @RequestBody UserDtos.UserStatusRequest request) {
        return userService.setStatus(id, request.isActive());
    }

    /**
     * The stores the caller may use from an unbound client (Mobile). Resolved from the authenticated user only; it is
     * not a list of all stores, and an empty list is a normal answer.
     */
    @GetMapping("/me/stores")
    @PreAuthorize("isAuthenticated()")
    public List<UserStoreDtos.PermittedStoreResponse> myStores() {
        return userStoreService.listMine();
    }

    @GetMapping("/{id}/stores")
    @PreAuthorize("hasRole('ADMIN') or hasRole('OWNER')")
    public List<UserStoreDtos.MembershipResponse> storesOf(@PathVariable Long id) {
        return userStoreService.listFor(id);
    }

    @PutMapping("/{id}/stores/{storeId}")
    @PreAuthorize("hasRole('ADMIN') or hasRole('OWNER')")
    public UserStoreDtos.MembershipResponse grantStore(@PathVariable Long id, @PathVariable Long storeId) {
        return userStoreService.grant(id, storeId);
    }

    @DeleteMapping("/{id}/stores/{storeId}")
    @PreAuthorize("hasRole('ADMIN') or hasRole('OWNER')")
    public void revokeStore(@PathVariable Long id, @PathVariable Long storeId) {
        userStoreService.revoke(id, storeId);
    }
}
