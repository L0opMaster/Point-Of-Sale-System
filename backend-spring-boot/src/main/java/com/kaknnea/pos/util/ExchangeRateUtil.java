package com.kaknnea.pos.util;

import com.kaknnea.pos.domain.CurrencySetting;
import com.kaknnea.pos.repository.CurrencySettingRepository;
import java.math.BigDecimal;

/**
 * Shared "what's the KHR-per-USD rate right now" lookup — extracted from
 * SaleService (which used it privately, only when creating a Sale via
 * SaleService#create/#createEstimate) so HeldTicketService can freeze the
 * same rate onto a Sale it creates via the separate POS "Hold" flow
 * (POST /api/pos/open-tickets), without copying the lookup a second time.
 * Every Sale-creating path should call this exactly once, at creation, and
 * never again — see Sale.exchangeRateKhr's doc comment: it's a frozen
 * snapshot, not a live value.
 */
public final class ExchangeRateUtil {
    private ExchangeRateUtil() {
    }

    /** The KHR-per-USD rate currently configured in Settings, or null if KHR isn't set up. */
    public static BigDecimal currentKhrRate(CurrencySettingRepository currencySettingRepository) {
        return currencySettingRepository.findByCode("KHR")
                .map(CurrencySetting::getExchangeRate)
                .orElse(null);
    }
}
