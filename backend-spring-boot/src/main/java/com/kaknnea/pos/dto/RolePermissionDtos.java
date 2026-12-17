package com.kaknnea.pos.dto;

import lombok.Data;

import java.util.List;

public class RolePermissionDtos {
    @Data
    public static class RolePermissionUpdate {
        private List<String> permissions;
        /** Optional note recorded in the role change audit. */
        private String reason;
    }

    /** {@code POST /api/roles}: a new role, optionally with its first permissions (each one the creator may hand out). */
    @Data
    public static class RoleCreate {
        private String name;
        private List<String> permissions;
        /** Optional note recorded in the role change audit. */
        private String reason;
    }
}
