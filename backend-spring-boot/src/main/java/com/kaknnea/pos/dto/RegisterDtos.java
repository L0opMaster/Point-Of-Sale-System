package com.kaknnea.pos.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import lombok.Data;

public class RegisterDtos {

    @Data
    public static class CreateRegisterRequest {
        @NotNull
        private Long storeId;
        @NotBlank
        @Size(max = 40)
        private String code;
        @NotBlank
        @Size(max = 120)
        private String name;
    }

    @Data
    public static class UpdateRegisterRequest {
        @Size(max = 120)
        private String name;
        private Boolean active;
    }

    @Data
    public static class RegisterResponse {
        private Long id;
        private Long storeId;
        private String storeName;
        private String code;
        private String name;
        private boolean active;
        /** True while a shift (OPEN or PENDING_APPROVAL) holds this register. */
        private boolean inUse;
        private Long boundDeviceId;
        private String boundDeviceName;
        private String boundTerminalId;
    }
}
