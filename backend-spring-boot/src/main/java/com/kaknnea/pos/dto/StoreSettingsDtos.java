package com.kaknnea.pos.dto;

import java.util.List;
import java.util.Map;
import lombok.Data;

/** Company / store settings API (multi-store step 7). Values are numbers, booleans or text, keyed by the names of {@code SettingKey}. */
public class StoreSettingsDtos {

    /** One setting of one store: its own value (null = inherits), the company's, and the one that applies. */
    @Data
    public static class Field {
        private Object value;
        private boolean inherited;
        private Object company;
        private Object effective;
    }

    @Data
    public static class StoreSettingsResponse {
        private Long storeId;
        private String storeName;
        private Map<String, Field> fields;
    }

    /** {@code values}: settings to set (blank text = inherit); {@code clear}: settings to put back to "use the company value". */
    @Data
    public static class StoreSettingsRequest {
        private Map<String, Object> values;
        private List<String> clear;
    }

    /** A store's theme colour only ({@code GET /api/settings/stores/{id}/theme}). */
    @Data
    public static class StoreThemeResponse {
        private Long storeId;
        /** "#RRGGBB", or null when none is set. */
        private String primaryColor;
    }

    @Data
    public static class CompanySettingsResponse {
        private Map<String, Object> values;
    }

    @Data
    public static class CompanySettingsRequest {
        private Map<String, Object> values;
    }
}
