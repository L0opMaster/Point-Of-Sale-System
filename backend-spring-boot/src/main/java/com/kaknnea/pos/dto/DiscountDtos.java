package com.kaknnea.pos.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import lombok.Data;

import java.math.BigDecimal;

public class DiscountDtos {
    private DiscountDtos() {}

    @Data
    public static class DiscountRequest {
        @NotBlank
        private String nameEn;
        private String nameKm;
        @NotBlank
        private String discountType = "FIXED";
        @NotNull
        private BigDecimal discountValue;
        private boolean active = true;
    }

    @Data
    public static class DiscountResponse {
        private Long id;
        private String nameEn;
        private String nameKm;
        private String discountType;
        private BigDecimal discountValue;
        private boolean active;
    }
}
