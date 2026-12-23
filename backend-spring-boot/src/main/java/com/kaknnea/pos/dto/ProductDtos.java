package com.kaknnea.pos.dto;

import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import lombok.Data;

import java.math.BigDecimal;
import java.util.List;

public class ProductDtos {
    @Data
    public static class ProductImageRequest {
        private String url;
        private boolean primary;
    }

    @Data
    public static class ProductImageResponse {
        private Long id;
        private String url;
        private boolean primary;
    }

    @Data
    public static class ProductBundleComponentRequest {
        @NotNull
        private Long componentProductId;
        @NotNull
        private BigDecimal componentQuantity;
    }

    @Data
    public static class ProductBundleComponentResponse {
        private Long id;
        private Long componentProductId;
        private String componentProductNameEn;
        private String componentProductNameKm;
        private BigDecimal componentQuantity;
    }

    /** The one deliberate way to set the cost of an EXISTING product (see ProductService#adjustCost). */
    @Data
    public static class CostAdjustRequest {
        @NotNull
        @DecimalMin("0.00")
        private BigDecimal newCost;
        @NotBlank
        @Size(max = 500)
        private String reason;
    }

    @Data
    public static class ProductRequest {
        @NotBlank
        private String sku;
        @NotBlank
        private String barcode;
        @NotBlank
        private String nameEn;
        @NotBlank
        private String nameKm;
        private String imageUrl;
        private String description;
        @DecimalMin("0.00")
        private BigDecimal cost;
        @NotNull
        private BigDecimal price;
        /** Fraction, e.g. 0.08 for 8% — this product's own tax rate. Kept while {@link #taxEnabled} is false. */
        @NotNull
        private Double taxRate;
        /** Whether this product is taxable at all. Null (a client built before the switch existed) means "taxable iff taxRate > 0". */
        private Boolean taxEnabled;
        private boolean active = true;
        private boolean sellable = true;
        private boolean purchasable = false;
        private boolean trackInventory = false;
        @NotBlank
        private String productType = "SALE_ITEM";
        @NotNull
        private BigDecimal lowStockThreshold = new BigDecimal("5.00");
        @NotNull
        private Long categoryId;
        private Long parentProductId;
        private String variantLabel;
        private String bundleMode;
        private Long saleUnitId;
        private Long purchaseUnitId;
        private Long stockUnitId;
        private BigDecimal initialStock = BigDecimal.ZERO;
        /** The store the opening stock goes to; when left out, the caller's own store (400 when none or several). */
        private Long storeId;
        private List<ProductImageRequest> images;
        private List<ProductBundleComponentRequest> bundleComponents;
    }

    @Data
    public static class SampleSeedRequest {
        private String businessType;
        private Boolean resetAll;
    }

    @Data
    public static class SampleSeedResponse {
        private String businessType;
        private int categoriesCreated;
        private int productsCreated;
    }

    @Data
    public static class ModifierOptionSummary {
        private Long id;
        private String nameEn;
        private String nameKm;
        private BigDecimal priceDelta;
    }

    @Data
    public static class ModifierGroupSummary {
        private Long id;
        private String nameEn;
        private String nameKm;
        private boolean required;
        private boolean multiSelect;
        private List<ModifierOptionSummary> options;
    }

    @Data
    public static class ProductResponse {
        private Long id;
        private String sku;
        private String barcode;
        private String nameEn;
        private String nameKm;
        private String imageUrl;
        private String description;
        private BigDecimal cost;
        private BigDecimal price;
        /** This product's own configured rate (fraction); only charged while {@link #taxEnabled} and the Global Tax switch are both on. */
        private double taxRate;
        /** This product's own Taxable switch. */
        private boolean taxEnabled;
        /**
         * The rate that would actually be charged for this product right now:
         * 0 when the Global Tax switch or {@link #taxEnabled} is off, otherwise
         * {@link #taxRate}. Clients preview tax from this alone, so they never
         * need the global switch themselves.
         */
        private double effectiveTaxRate;
        private BigDecimal resolvedPrice;
        private boolean active;
        private boolean sellable;
        private boolean purchasable;
        private boolean trackInventory;
        private String productType;
        private BigDecimal lowStockThreshold;
        private Long categoryId;
        private String categoryNameEn;
        private String categoryNameKm;
        private Long parentProductId;
        private String parentProductNameEn;
        private String variantLabel;
        private String bundleMode;
        private Long saleUnitId;
        private String saleUnitCode;
        private String saleUnitBaseGroup;
        private BigDecimal saleUnitConversionFactor;
        /** False only when the product has a sale unit that is whole-number-only (no unit = fractions allowed). */
        private boolean saleUnitAllowsFraction = true;
        private Long purchaseUnitId;
        private String purchaseUnitCode;
        private Long stockUnitId;
        private String stockUnitCode;
        private String stockUnitBaseGroup;
        private BigDecimal stockUnitConversionFactor;
        /** False only when the product has a stock unit that is whole-number-only (no unit = fractions allowed). */
        private boolean stockUnitAllowsFraction = true;
        private BigDecimal stock;
        private BigDecimal availableSaleQty;
        private boolean outOfStock;
        private boolean lowStock;
        private List<ProductImageResponse> images;
        private List<ProductBundleComponentResponse> bundleComponents;
        private List<ModifierGroupSummary> modifierGroups;
    }
}
