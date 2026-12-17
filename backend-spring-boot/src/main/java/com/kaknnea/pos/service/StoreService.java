package com.kaknnea.pos.service;

import com.kaknnea.pos.config.CacheConfig;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.StoreType;
import com.kaknnea.pos.dto.StoreDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.StoreRepository;
import org.springframework.stereotype.Service;

import java.util.List;

@Service
public class StoreService {
    private final StoreRepository storeRepository;

    public StoreService(StoreRepository storeRepository) {
        this.storeRepository = storeRepository;
    }

    @org.springframework.cache.annotation.Cacheable(cacheNames = CacheConfig.STORES, key = "'list'")
    public List<StoreDtos.StoreResponse> list() {
        return storeRepository.findAll().stream().map(this::toResponse).toList();
    }

    /** Every store, as id + name only, ordered by name - the choices for where a transfer can send stock. */
    @org.springframework.cache.annotation.Cacheable(cacheNames = CacheConfig.STORES, key = "'destinations'")
    public List<StoreDtos.StoreDestinationResponse> destinations() {
        return storeRepository.findAll().stream()
                .sorted(java.util.Comparator.comparing(Store::getName, String.CASE_INSENSITIVE_ORDER)
                        .thenComparing(Store::getId))
                .map(store -> {
                    StoreDtos.StoreDestinationResponse response = new StoreDtos.StoreDestinationResponse();
                    response.setId(store.getId());
                    response.setName(store.getName());
                    return response;
                })
                .toList();
    }

    /** Field-injected and optional so plain unit tests can build the service. */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.repository.StoreSettingsRepository storeSettingsRepository;

    /** A new store gets its settings row at once - every value empty, so it inherits all the company values. */
    @org.springframework.cache.annotation.CacheEvict(cacheNames = CacheConfig.STORES, allEntries = true)
    @org.springframework.transaction.annotation.Transactional
    public StoreDtos.StoreResponse create(StoreDtos.StoreRequest request) {
        Store store = new Store();
        apply(store, request);
        Store saved = storeRepository.save(store);
        if (storeSettingsRepository != null && !storeSettingsRepository.existsById(saved.getId())) {
            com.kaknnea.pos.domain.StoreSettings row = new com.kaknnea.pos.domain.StoreSettings();
            row.setStoreId(saved.getId());
            if (storeRepository.count() > 1) {
                // a store added to a shop that already numbers its documents gets its own default prefix, so it can issue numbers at once
                // (the first store keeps today's format); it can be changed in Company & store settings
                row.setInvoicePrefix("S" + saved.getId() + "-");
            }
            storeSettingsRepository.save(row);
        }
        return toResponse(saved);
    }

    @org.springframework.cache.annotation.CacheEvict(cacheNames = CacheConfig.STORES, allEntries = true)
    public StoreDtos.StoreResponse update(Long id, StoreDtos.StoreRequest request) {
        Store store = storeRepository.findById(id).orElseThrow(() -> new ApiException("Store not found"));
        apply(store, request);
        return toResponse(storeRepository.save(store));
    }

    private void apply(Store store, StoreDtos.StoreRequest request) {
        store.setName(request.getName().trim());
        store.setAddress(request.getAddress() == null ? null : request.getAddress().trim());
        store.setPhone(request.getPhone() == null ? null : request.getPhone().trim());
        StoreType fallback = store.getStoreType() == null ? StoreType.RESTAURANT : store.getStoreType();
        store.setStoreType(StoreType.fromStringOrDefault(request.getStoreType(), fallback));
    }

    private StoreDtos.StoreResponse toResponse(Store store) {
        StoreType type = store.getStoreType() == null ? StoreType.RESTAURANT : store.getStoreType();
        StoreDtos.StoreResponse response = new StoreDtos.StoreResponse();
        response.setId(store.getId());
        response.setName(store.getName());
        response.setAddress(store.getAddress());
        response.setPhone(store.getPhone());
        response.setStoreType(type);
        response.setFeatures(StoreFeaturePolicy.forType(type));
        return response;
    }
}
