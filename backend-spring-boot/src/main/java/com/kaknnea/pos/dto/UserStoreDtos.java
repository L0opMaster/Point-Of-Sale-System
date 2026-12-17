package com.kaknnea.pos.dto;

import com.kaknnea.pos.domain.StoreType;
import com.kaknnea.pos.service.StoreFeaturePolicy;
import java.time.Instant;
import lombok.Data;

public class UserStoreDtos {

    /** A store the caller may use, including its {@code storeType} and resolved {@code features}. */
    @Data
    public static class PermittedStoreResponse {
        private Long id;
        private String name;
        private String address;
        private StoreType storeType;
        private StoreFeaturePolicy.StoreFeatures features;
    }

    /** One membership as an administrator sees it (active and revoked), for GET /api/users/{id}/stores. */
    @Data
    public static class MembershipResponse {
        private Long storeId;
        private String storeName;
        private String address;
        private boolean active;
        private Long grantedBy;
        private Instant updatedAt;
    }
}
