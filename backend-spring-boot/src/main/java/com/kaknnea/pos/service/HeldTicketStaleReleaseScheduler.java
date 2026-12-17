package com.kaknnea.pos.service;

import java.time.Duration;
import java.time.Instant;
import java.util.List;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;

/**
 * Automatic recovery for a held ticket stuck IN_PROGRESS because the
 * terminal that resumed it disappeared (browser refresh, crash, network
 * drop, device switch, staff walked away) before Hold/Pay/Clear ever ran —
 * the scheduled counterpart to {@link HeldTicketService#release} (the
 * manager/admin manual recovery). Same {@code @Scheduled} scheduling
 * architecture {@link RecurringInvoiceService#scheduledGeneration()}
 * already uses (see {@code KaknneaPosApplication}'s {@code
 * @EnableScheduling}) — no second scheduling mechanism introduced.
 *
 * <p>Deliberately a separate bean from {@link HeldTicketService} rather
 * than a private helper on it: {@link HeldTicketService#autoReleaseIfStillStale}
 * must run in its own {@code @Transactional} boundary per candidate ticket
 * (see its own doc comment on why), and Spring's transaction proxy doesn't
 * intercept a method calling another method on {@code this} — only a call
 * that actually goes through the bean from outside it, which this class's
 * one-candidate-at-a-time loop provides.
 */
@Component
public class HeldTicketStaleReleaseScheduler {
    private static final Logger log = LoggerFactory.getLogger(HeldTicketStaleReleaseScheduler.class);

    private final HeldTicketService heldTicketService;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private FeatureModuleService featureModuleService;

    public HeldTicketStaleReleaseScheduler(HeldTicketService heldTicketService) {
        this.heldTicketService = heldTicketService;
    }

    /**
     * Runs every 5 minutes — frequent enough that a stuck ticket is
     * recovered within a few minutes of crossing the configured timeout
     * (Settings -> POS, default 30 minutes — see
     * {@link BusinessSettings#getHeldTicketStaleTimeoutMinutes()}), without
     * hammering the sales table on a busy server.
     */
    @Scheduled(cron = "0 */5 * * * ?")
    public void releaseStaleInProgressTickets() {
        if (featureModuleService != null && !featureModuleService.isEnabled(FeatureModuleService.DINING_WAITER)) {
            return;
        }
        int timeoutMinutes = heldTicketService.shortestStaleTimeoutMinutes();
        Instant cutoff = Instant.now().minus(Duration.ofMinutes(timeoutMinutes));

        List<Long> candidates = heldTicketService.findStaleInProgressTicketIds(cutoff);
        if (candidates.isEmpty()) {
            return;
        }

        int released = 0;
        for (Long ticketId : candidates) {
            try {
                // Bean-to-bean call (not `this.`) — see the class doc
                // comment on why that matters for the per-ticket
                // transaction/lock this method needs.
                if (heldTicketService.autoReleaseIfStillStale(ticketId, cutoff)) {
                    released++;
                }
            } catch (Exception e) {
                // One bad ticket must never abort the sweep for the rest —
                // it'll simply be picked up again on the next tick.
                log.warn("Stale-ticket sweep failed for held ticket #{}: {}", ticketId, e.getMessage());
            }
        }
        log.info("Stale-ticket sweep: {} candidate(s) checked, {} released after {}-minute timeout",
                candidates.size(), released, timeoutMinutes);
    }

    private static final Duration ABANDONED_DRAFT_TIMEOUT = Duration.ofMinutes(30);

    /** Voids unpaid DRAFT sales left behind by a cancelled/abandoned Charge so they stop showing as ghost tickets. */
    @Scheduled(cron = "0 */5 * * * ?")
    public void voidAbandonedDrafts() {
        if (featureModuleService != null && !featureModuleService.isEnabled(FeatureModuleService.DINING_WAITER)) {
            return;
        }
        Instant cutoff = Instant.now().minus(ABANDONED_DRAFT_TIMEOUT);
        List<Long> candidates = heldTicketService.findAbandonedDraftIds(cutoff);
        if (candidates.isEmpty()) {
            return;
        }
        int voided = 0;
        for (Long saleId : candidates) {
            try {
                if (heldTicketService.autoVoidAbandonedDraft(saleId, cutoff)) {
                    voided++;
                }
            } catch (Exception e) {
                log.warn("Abandoned-draft sweep failed for sale #{}: {}", saleId, e.getMessage());
            }
        }
        log.info("Abandoned-draft sweep: {} candidate(s) checked, {} voided", candidates.size(), voided);
    }
}
