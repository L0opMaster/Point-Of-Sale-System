package com.kaknnea.pos.util;

import java.math.BigDecimal;
import java.util.Locale;

/**
 * Shared currency display formatting — extracted from SaleService (which
 * used it privately for receipts) so the public QR-menu endpoints can format
 * amounts the same way without copying the KHR/USD rules a second time.
 */
public final class MoneyFormatter {
    private MoneyFormatter() {
    }

    public static String symbol(String currency) {
        if (currency == null) {
            return "";
        }
        String code = currency.trim().toUpperCase(Locale.US);
        if ("KHR".equals(code)) {
            return "៛";
        }
        if ("USD".equals(code)) {
            return "$";
        }
        return code + " ";
    }

    public static String format(BigDecimal amount, String currency) {
        BigDecimal safe = amount == null ? BigDecimal.ZERO : amount;
        if (currency != null && "KHR".equalsIgnoreCase(currency)) {
            return String.format(Locale.US, "%,.0f", safe);
        }
        return String.format(Locale.US, "%,.2f", safe);
    }
}
