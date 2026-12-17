package com.kaknnea.pos.dto;

import com.kaknnea.pos.domain.StoreType;
import com.kaknnea.pos.service.StoreFeaturePolicy;
import jakarta.validation.constraints.NotBlank;
import lombok.Data;

public class StoreDtos {
    @Data
    public static class StoreRequest {
        @NotBlank
        private String name;
        private String address;
        private String phone;
        private String storeType;
    }

    @Data
    public static class StoreResponse {
        private Long id;
        private String name;
        private String address;
        private String phone;
        private StoreType storeType;
        private StoreFeaturePolicy.StoreFeatures features;
    }

    /** The minimum a transfer-destination picker needs: no address, phone or anything else about the store. */
    @Data
    public static class StoreDestinationResponse {
        private Long id;
        private String name;
    }
}
