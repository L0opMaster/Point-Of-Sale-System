package com.kaknnea.pos.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import lombok.Data;

public class DepartmentDtos {
    @Data
    public static class DepartmentRequest {
        @NotBlank
        @Size(max = 120)
        private String name;
        @Size(max = 40)
        private String code;
        @Size(max = 255)
        private String description;
    }

    @Data
    public static class DepartmentResponse {
        private Long id;
        private String name;
        private String code;
        private String description;
        private boolean active;
    }
}
