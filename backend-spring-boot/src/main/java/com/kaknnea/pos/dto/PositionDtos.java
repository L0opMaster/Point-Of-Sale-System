package com.kaknnea.pos.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import lombok.Data;

public class PositionDtos {
    @Data
    public static class PositionRequest {
        @NotBlank
        @Size(max = 120)
        private String title;
        @Size(max = 40)
        private String code;
        /** Optional: the department this position belongs to. */
        private Long departmentId;
        @Size(max = 255)
        private String description;
    }

    @Data
    public static class PositionResponse {
        private Long id;
        private String title;
        private String code;
        private Long departmentId;
        private String departmentName;
        private String description;
        private boolean active;
    }
}
