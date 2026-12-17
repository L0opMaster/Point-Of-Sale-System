package com.kaknnea.pos.service;

import com.kaknnea.pos.config.CacheConfig;
import com.kaknnea.pos.domain.Discount;
import com.kaknnea.pos.dto.DiscountDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.DiscountRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;

/**
 * CRUD for the named discount catalog (writes OWNER/MANAGER only; reads open
 * to anyone who can ring up a sale) — a reusable list of FIXED/PERCENT
 * discounts. A cashier picks one from the cart's discount dialog; the client
 * resolves it to an amount and sends only that plus the discount's name
 * (SaleDtos.SaleCreateRequest#discountReason), so nothing here is referenced
 * by a Sale and a discount can be deleted outright.
 */
@Service
@RequiredArgsConstructor
public class DiscountService {
    private final DiscountRepository discountRepository;

    @org.springframework.cache.annotation.Cacheable(cacheNames = CacheConfig.DISCOUNTS)
    @Transactional(readOnly = true)
    public List<DiscountDtos.DiscountResponse> list() {
        return discountRepository.findAllByOrderByNameEnAsc().stream().map(this::toResponse).toList();
    }

    @org.springframework.cache.annotation.CacheEvict(cacheNames = CacheConfig.DISCOUNTS, allEntries = true)
    @Transactional
    public DiscountDtos.DiscountResponse create(DiscountDtos.DiscountRequest request) {
        Discount discount = new Discount();
        applyRequest(discount, request);
        return toResponse(discountRepository.save(discount));
    }

    @org.springframework.cache.annotation.CacheEvict(cacheNames = CacheConfig.DISCOUNTS, allEntries = true)
    @Transactional
    public DiscountDtos.DiscountResponse update(Long id, DiscountDtos.DiscountRequest request) {
        Discount discount = discountRepository.findById(id).orElseThrow(() -> new ApiException("Discount not found"));
        applyRequest(discount, request);
        return toResponse(discountRepository.save(discount));
    }

    @org.springframework.cache.annotation.CacheEvict(cacheNames = CacheConfig.DISCOUNTS, allEntries = true)
    @Transactional
    public void delete(Long id) {
        Discount discount = discountRepository.findById(id).orElseThrow(() -> new ApiException("Discount not found"));
        discountRepository.delete(discount);
    }

    private void applyRequest(Discount discount, DiscountDtos.DiscountRequest request) {
        discount.setNameEn(request.getNameEn().trim());
        discount.setNameKm(request.getNameKm() == null ? null : request.getNameKm().trim());
        discount.setDiscountType(request.getDiscountType());
        discount.setDiscountValue(request.getDiscountValue());
        discount.setActive(request.isActive());
    }

    private DiscountDtos.DiscountResponse toResponse(Discount discount) {
        DiscountDtos.DiscountResponse response = new DiscountDtos.DiscountResponse();
        response.setId(discount.getId());
        response.setNameEn(discount.getNameEn());
        response.setNameKm(discount.getNameKm());
        response.setDiscountType(discount.getDiscountType());
        response.setDiscountValue(discount.getDiscountValue());
        response.setActive(discount.isActive());
        return response;
    }
}
