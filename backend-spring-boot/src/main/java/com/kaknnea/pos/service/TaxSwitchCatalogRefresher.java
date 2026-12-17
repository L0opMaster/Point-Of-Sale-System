package com.kaknnea.pos.service;

import org.springframework.context.event.EventListener;
import org.springframework.stereotype.Component;

/**
 * Tells every catalog client to refetch when the Global Tax switch flips.
 * Each product's {@code effectiveTaxRate} (what the POS, mobile, waiter and
 * QR apps preview tax from) depends on that switch, so a client holding a
 * cached catalog would otherwise keep showing yesterday's tax until it next
 * refreshed on its own. The broadcast services already defer the actual send
 * until the surrounding transaction commits.
 *
 * <p>A separate listener rather than a call from {@link SettingsService}
 * because {@link QrOrderBroadcastService} depends on SettingsService.
 */
@Component
public class TaxSwitchCatalogRefresher {
    private final QrOrderBroadcastService staffBroadcastService;
    private final CatalogBroadcastService catalogBroadcastService;

    public TaxSwitchCatalogRefresher(QrOrderBroadcastService staffBroadcastService,
            CatalogBroadcastService catalogBroadcastService) {
        this.staffBroadcastService = staffBroadcastService;
        this.catalogBroadcastService = catalogBroadcastService;
    }

    @EventListener
    public void onTaxSwitchChanged(SettingsService.TaxSwitchChanged event) {
        staffBroadcastService.broadcastCatalogUpdated();
        catalogBroadcastService.broadcastCatalogUpdated();
    }
}
