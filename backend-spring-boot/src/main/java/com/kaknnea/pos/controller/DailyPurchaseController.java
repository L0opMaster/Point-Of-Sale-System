package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.DailyPurchaseDtos;
import com.kaknnea.pos.service.DailyPurchaseService;
import jakarta.validation.Valid;
import java.util.List;
import lombok.RequiredArgsConstructor;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

/** Day-to-day purchases with no supplier (Inventory → Daily Purchases). */
@RestController
@RequestMapping("/api/daily-purchases")
@RequiredArgsConstructor
public class DailyPurchaseController {

    private static final String READ_ACCESS =
            "hasAnyAuthority('PERM_INV_DAILY_PURCHASE_VIEW', 'PERM_INV_SUMMARY_VIEW')";

    private static final String WRITE_ACCESS =
            "hasAnyAuthority('PERM_INV_DAILY_PURCHASE_MANAGE')";

    private static final String DELETE_ACCESS =
            "hasAnyAuthority('PERM_INV_DAILY_PURCHASE_DELETE')";

    private final DailyPurchaseService dailyPurchaseService;

    @GetMapping
    @PreAuthorize(READ_ACCESS)
    public List<DailyPurchaseDtos.DailyPurchaseResponse> list(
            @RequestParam(required = false) String from,
            @RequestParam(required = false) String to,
            @RequestParam(required = false) Long storeId) {
        return dailyPurchaseService.list(from, to, storeId);
    }

    @GetMapping("/summary")
    @PreAuthorize(READ_ACCESS)
    public DailyPurchaseDtos.DailyPurchaseSummary summary(
            @RequestParam(required = false) String from,
            @RequestParam(required = false) String to,
            @RequestParam(required = false) Long storeId) {
        return dailyPurchaseService.summary(from, to, storeId);
    }

    @PostMapping
    @PreAuthorize(WRITE_ACCESS)
    public DailyPurchaseDtos.DailyPurchaseResponse create(
            @Valid @RequestBody DailyPurchaseDtos.DailyPurchaseRequest request) {
        return dailyPurchaseService.create(request);
    }

    @PutMapping("/{id}")
    @PreAuthorize(WRITE_ACCESS)
    public DailyPurchaseDtos.DailyPurchaseResponse update(
            @PathVariable Long id, @Valid @RequestBody DailyPurchaseDtos.DailyPurchaseRequest request) {
        return dailyPurchaseService.update(id, request);
    }

    @DeleteMapping("/{id}")
    @PreAuthorize(DELETE_ACCESS)
    public void delete(@PathVariable Long id) {
        dailyPurchaseService.delete(id);
    }
}
