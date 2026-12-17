package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.PriceListDtos;
import com.kaknnea.pos.service.PriceListService;
import jakarta.validation.Valid;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/price-lists")
public class PriceListController {
    private final PriceListService priceListService;

    public PriceListController(PriceListService priceListService) {
        this.priceListService = priceListService;
    }

    @GetMapping
    @PreAuthorize("hasAnyAuthority('PERM_CATALOG_PRICE_LISTS_VIEW')")
    public List<PriceListDtos.PriceListResponse> list() {
        return priceListService.list();
    }

    @PostMapping
    @PreAuthorize("hasAnyAuthority('PERM_CATALOG_PRICE_LISTS_MANAGE')")
    public PriceListDtos.PriceListResponse create(@Valid @RequestBody PriceListDtos.PriceListRequest request) {
        return priceListService.create(request);
    }

    @PutMapping("/{id}")
    @PreAuthorize("hasAnyAuthority('PERM_CATALOG_PRICE_LISTS_MANAGE')")
    public PriceListDtos.PriceListResponse update(@PathVariable Long id, @Valid @RequestBody PriceListDtos.PriceListRequest request) {
        return priceListService.update(id, request);
    }
}
