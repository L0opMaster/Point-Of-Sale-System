package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.Customer;
import com.kaknnea.pos.domain.PointsTransaction;
import com.kaknnea.pos.domain.Reward;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.dto.LoyaltyDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.CustomerRepository;
import com.kaknnea.pos.repository.PointsTransactionRepository;
import com.kaknnea.pos.repository.RewardRepository;
import com.kaknnea.pos.util.SecurityUtil;
import java.math.BigDecimal;
import java.math.RoundingMode;
import java.util.List;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.domain.Sort;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/**
 * Customer loyalty points: earning on a paid sale, redeeming a {@link
 * Reward} against one, and the append-only {@link PointsTransaction}
 * ledger. Redemption is applied (subtotal discount computed, reward
 * attached to the Sale) as soon as staff pick a reward on the ticket —
 * see {@link #applyReward} — but points are only actually deducted/earned
 * once the sale is PAID (see {@link #settlePoints}, called from {@link
 * SaleService#pay}), guarded by {@link Sale#isPointsApplied()} the same
 * way {@link Sale#isStockApplied()} guards stock deduction — a held ticket
 * that's abandoned or edited before payment never touches a real balance.
 */
@Service
public class LoyaltyService {
    /**
     * Bootstrap default for {@code business_settings.loyalty_earn_rate} —
     * only used if no settings row exists yet at all (shouldn't normally
     * happen; {@link SettingsService} creates one on first read). The live,
     * admin-editable value lives in {@link BusinessSettings} (Settings ->
     * POS), not here — see {@link #currentSettings()}. Kept as a
     * {@code @Value} purely so a fresh install's very first read has a
     * sane number before any settings row is ever created.
     */
    @Value("${app.loyalty.earn-rate:1000}")
    private int defaultEarnRate;

    private final CustomerRepository customerRepository;
    private final RewardRepository rewardRepository;
    private final PointsTransactionRepository pointsTransactionRepository;
    private final BusinessSettingsRepository businessSettingsRepository;

    public LoyaltyService(CustomerRepository customerRepository, RewardRepository rewardRepository,
            PointsTransactionRepository pointsTransactionRepository,
            BusinessSettingsRepository businessSettingsRepository) {
        this.customerRepository = customerRepository;
        this.rewardRepository = rewardRepository;
        this.pointsTransactionRepository = pointsTransactionRepository;
        this.businessSettingsRepository = businessSettingsRepository;
    }

    private BusinessSettings currentSettings() {
        return businessSettingsRepository.findFirstByOrderByIdAsc().orElse(null);
    }

    private boolean isEnabled() {
        BusinessSettings settings = currentSettings();
        return settings == null || settings.isLoyaltyEnabled();
    }

    private int earnRate() {
        BusinessSettings settings = currentSettings();
        return settings == null ? defaultEarnRate : settings.getLoyaltyEarnRate();
    }

    private int minRedeemPoints() {
        BusinessSettings settings = currentSettings();
        return settings == null ? 0 : settings.getLoyaltyMinRedeemPoints();
    }

    /** Whether a combined multi-table payment may attach/select a customer, earn points, or redeem a reward at all — see BusinessSettings#loyaltyCombinedRedeemEnabled. Single-table payment never consults this. */
    @Transactional(readOnly = true)
    public boolean isCombinedRedeemEnabled() {
        BusinessSettings settings = currentSettings();
        return settings == null || settings.isLoyaltyCombinedRedeemEnabled();
    }

    @Transactional(readOnly = true)
    public List<LoyaltyDtos.RewardResponse> listRewards() {
        return rewardRepository.findByActiveTrueOrderByPointsCostAsc().stream()
                .map(this::toRewardResponse)
                .toList();
    }

    @Transactional
    public LoyaltyDtos.RewardResponse createReward(LoyaltyDtos.RewardRequest request) {
        Reward reward = new Reward();
        applyRewardRequest(reward, request);
        return toRewardResponse(rewardRepository.save(reward));
    }

    @Transactional
    public LoyaltyDtos.RewardResponse updateReward(Long id, LoyaltyDtos.RewardRequest request) {
        Reward reward = rewardRepository.findById(id).orElseThrow(() -> new ApiException("Reward not found"));
        applyRewardRequest(reward, request);
        return toRewardResponse(rewardRepository.save(reward));
    }

    private void applyRewardRequest(Reward reward, LoyaltyDtos.RewardRequest request) {
        reward.setNameEn(request.getNameEn());
        reward.setNameKm(request.getNameKm());
        reward.setPointsCost(request.getPointsCost());
        reward.setDiscountType(request.getDiscountType());
        reward.setDiscountValue(request.getDiscountValue());
        reward.setMinOrderAmount(request.getMinOrderAmount() == null ? BigDecimal.ZERO : request.getMinOrderAmount());
        reward.setMinOrderRequired(request.isMinOrderRequired());
        reward.setActive(request.isActive());
    }

    /**
     * Points actually earned by this one sale so far, summed across every
     * EARN ledger row it has rather than recomputed from {@link #earnRate}
     * — the rate could change later, so the ledger (written once per
     * earning event) is the only historically-accurate source. Used for
     * receipt reprints (SaleService#receipt), where {@code settlePoints}'s
     * return value is long gone. 0 if this sale never earned anything (no
     * customer, or a zero-point sale).
     *
     * <p>Usually just one row (a single cash/card payment settles the whole
     * sale in one shot), but a combined-bill credit sale can accumulate
     * several as it's repaid in installments — see {@link
     * #earnOnCreditRepayment} — so this sums rather than assumes one.
     */
    @Transactional(readOnly = true)
    public int pointsEarnedForSale(Long saleId) {
        return pointsTransactionRepository.sumPointsBySaleIdAndType(saleId, "EARN");
    }

    /** Page size for {@link #getPointsBalance(Long, Integer, Integer)} when the caller sends a page but no size. */
    private static final int POINTS_HISTORY_DEFAULT_PAGE_SIZE = 15;
    /**
     * Upper bound for one page of a customer's points ledger. Generous on
     * purpose, matching the other paged lists, so a client that re-fetches
     * everything it has scrolled through in one request still fits.
     */
    private static final int POINTS_HISTORY_MAX_PAGE_SIZE = 500;

    @Transactional(readOnly = true)
    public LoyaltyDtos.PointsBalanceResponse getPointsBalance(Long customerId) {
        return getPointsBalance(customerId, null, null);
    }

    /**
     * The customer's points balance plus their ledger, optionally one page
     * of it at a time (the history screen loads a first page and fetches
     * more as the cashier scrolls). The balance is always the full current
     * balance; only {@code history} is sliced.
     *
     * With neither {@code page} nor {@code size} the ledger is the WHOLE
     * history, exactly as before — {@link #getPointsBalance(Long)}'s other
     * callers rely on that. With either, the same rows come back newest
     * first, sliced. {@code id} is the tie-break so two rows with the same
     * {@code createdAt} can't swap places between requests and get skipped or
     * shown twice across pages. A page past the end is simply empty, and a
     * short page (fewer than {@code size}) is how the client knows it
     * reached the end.
     */
    @Transactional(readOnly = true)
    public LoyaltyDtos.PointsBalanceResponse getPointsBalance(Long customerId, Integer page, Integer size) {
        Customer customer = customerRepository.findById(customerId)
                .orElseThrow(() -> new ApiException("Customer not found"));
        LoyaltyDtos.PointsBalanceResponse response = new LoyaltyDtos.PointsBalanceResponse();
        response.setCustomerId(customer.getId());
        response.setLoyaltyPoints(customer.getLoyaltyPoints());
        List<PointsTransaction> history;
        if (page == null && size == null) {
            history = pointsTransactionRepository.findByCustomerIdOrderByCreatedAtDesc(customerId);
        } else {
            int safeSize = Math.min(Math.max(size == null ? POINTS_HISTORY_DEFAULT_PAGE_SIZE : size, 1),
                    POINTS_HISTORY_MAX_PAGE_SIZE);
            int safePage = Math.max(page == null ? 0 : page, 0);
            history = pointsTransactionRepository.findByCustomerId(customerId,
                    PageRequest.of(safePage, safeSize,
                            Sort.by(Sort.Order.desc("createdAt"), Sort.Order.desc("id"))))
                    .getContent();
        }
        response.setHistory(history.stream()
                .map(this::toTransactionResponse)
                .toList());
        return response;
    }

    /**
     * Attaches (or clears) a reward redemption on a not-yet-paid sale and
     * returns the currency discount it's worth — the caller (SaleService
     * create/update) folds this into the same invoice-discount total it
     * already computes, so redemption reuses the existing discount/tax
     * pipeline instead of a parallel one. Validates the customer holds
     * enough points and, if the reward sets one, that this order's own
     * subtotal reaches {@link Reward#getMinOrderAmount()} — but does NOT
     * deduct the points yet (see class doc).
     *
     * @param rewardId null clears any previously-attached reward.
     */
    @Transactional
    public BigDecimal applyReward(Sale sale, Long rewardId) {
        return applyReward(sale, rewardId, sale.getSubtotal());
    }

    /**
     * Same as {@link #applyReward(Sale, Long)}, but resolves a PERCENT
     * reward against {@code discountBasisSubtotal} instead of {@code
     * sale.getSubtotal()} — used by {@code SaleService}'s dining-session
     * bill settlement, where the meaningful "subtotal" a percentage should
     * apply to is the whole table's combined bill, not just whichever one
     * underlying Sale happens to carry the redemption.
     */
    @Transactional
    public BigDecimal applyReward(Sale sale, Long rewardId, BigDecimal discountBasisSubtotal) {
        if (rewardId == null) {
            sale.setRedeemedReward(null);
            sale.setPointsRedeemed(0);
            return BigDecimal.ZERO;
        }
        if (!isEnabled()) {
            throw new ApiException("Loyalty rewards are currently disabled");
        }
        if (sale.getCustomer() == null) {
            throw new ApiException("A customer must be attached to redeem a reward");
        }
        Reward reward = rewardRepository.findById(rewardId)
                .orElseThrow(() -> new ApiException("Reward not found"));
        if (!reward.isActive()) {
            throw new ApiException("This reward is no longer available");
        }
        Customer customer = sale.getCustomer();
        int minRedeemPoints = minRedeemPoints();
        if (minRedeemPoints > 0 && customer.getLoyaltyPoints() < minRedeemPoints) {
            throw new ApiException("Customer needs at least " + minRedeemPoints + " points before redeeming any reward");
        }
        if (customer.getLoyaltyPoints() < reward.getPointsCost()) {
            throw new ApiException("Customer does not have enough points for this reward");
        }
        BigDecimal minOrderAmount = reward.getMinOrderAmount();
        BigDecimal orderTotal = discountBasisSubtotal == null ? BigDecimal.ZERO : discountBasisSubtotal;
        if (reward.isMinOrderRequired() && minOrderAmount != null && minOrderAmount.compareTo(BigDecimal.ZERO) > 0
                && orderTotal.compareTo(minOrderAmount) < 0) {
            throw new ApiException("This order needs to total at least " + minOrderAmount + " to use this reward");
        }
        sale.setRedeemedReward(reward);
        sale.setPointsRedeemed(reward.getPointsCost());
        return rewardDiscountAmount(reward, discountBasisSubtotal);
    }

    /**
     * The currency value {@code rewardId} would take off {@code subtotal} —
     * read-only, for previewing a bill before the reward is actually
     * redeemed. Unlike {@link #applyReward} it attaches nothing to any sale;
     * redemption at payment time still validates the customer's points.
     */
    @Transactional(readOnly = true)
    public BigDecimal rewardValue(Long rewardId, BigDecimal subtotal) {
        Reward reward = rewardRepository.findById(rewardId)
                .orElseThrow(() -> new ApiException("Reward not found"));
        if (!reward.isActive()) {
            throw new ApiException("This reward is no longer available");
        }
        return rewardDiscountAmount(reward, subtotal);
    }

    /** PERCENT rewards are resolved against the sale's own subtotal so the discount always matches what's printed on that receipt. */
    private BigDecimal rewardDiscountAmount(Reward reward, BigDecimal subtotal) {
        if ("PERCENT".equals(reward.getDiscountType())) {
            BigDecimal base = subtotal == null ? BigDecimal.ZERO : subtotal;
            return base.multiply(reward.getDiscountValue())
                    .divide(new BigDecimal("100"), 2, RoundingMode.HALF_UP);
        }
        return reward.getDiscountValue();
    }

    /**
     * Settles this sale's loyalty effect exactly once — deducts {@link
     * Sale#getPointsRedeemed()} (if a reward was attached) and earns new
     * points on the grand total, in one ledger write each. Called from
     * {@link SaleService#pay} right where it flips a sale to PAID, guarded
     * by {@link Sale#isPointsApplied()} the same way stock deduction is
     * guarded by {@link Sale#isStockApplied()} — a split payment or a
     * pay+credit race can only ever settle points once.
     *
     * @return points earned by this call (0 if already settled, or no
     * customer is attached) — the caller surfaces this on the payment
     * response for the receipt; it can't be derived afterward from the
     * customer's balance alone.
     */
    @Transactional
    public int settlePoints(Sale sale) {
        if (sale.isPointsApplied() || sale.getCustomer() == null) {
            return 0;
        }
        Customer customer = customerRepository.findByIdForUpdate(sale.getCustomer().getId())
                .orElseThrow(() -> new ApiException("Customer not found"));

        if (sale.getRedeemedReward() != null && sale.getPointsRedeemed() > 0) {
            // Honored even if loyalty has since been disabled — this sale
            // already committed to the redemption back when it was applied
            // (see #applyReward), so the discount it already printed/priced
            // in must still be backed by an actual points deduction.
            redeem(customer, sale, sale.getPointsRedeemed());
        }
        int earned = (!isEnabled() || sale.getGrandTotal() == null) ? 0
                : sale.getGrandTotal().divide(BigDecimal.valueOf(earnRate()), 0, RoundingMode.DOWN).intValueExact();
        if (earned > 0) {
            earn(customer, sale, earned);
        }
        customerRepository.save(customer);
        sale.setPointsApplied(true);
        return earned;
    }

    private void earn(Customer customer, Sale sale, int points) {
        customer.setLoyaltyPoints(customer.getLoyaltyPoints() + points);
        writeLedgerRow(customer, sale, "EARN", points, "Earned on sale " + sale.getId());
    }

    /**
     * Earns loyalty points incrementally as a combined-bill credit sale
     * ({@link Sale#getCombinedBillNumber()} set) is repaid in installments —
     * called from {@code SaleService#repayCreditSale} right after it
     * records the repayment and updates {@code sale.getPaidAmount()}, and
     * only for a sale whose {@code combinedBillNumber} is set — a plain
     * single-table credit sale never earns points on repayment.
     *
     * <p>Computes how many of this sale's total {@link #earnRate}-based
     * points should be earned so far given {@code paidAmount/grandTotal},
     * then earns only the difference against what {@link
     * #pointsEarnedForSale} already shows — the same "target minus already
     * settled" shape {@link #reverseEarnedPoints} uses for refunds, just
     * accumulating upward as repayments come in instead of downward as
     * refunds do. So a $20-equivalent bill repaid as $10 then $10 earns the
     * same total as paying it in one shot, split proportionally across each
     * installment rather than all at once on the first partial payment.
     *
     * @return points earned by this call (0 if loyalty is disabled, no
     * customer is attached, or nothing new to earn yet at this payment
     * fraction).
     */
    @Transactional
    public int earnOnCreditRepayment(Sale sale) {
        if (!isEnabled() || sale.getCustomer() == null || sale.getGrandTotal() == null
                || sale.getGrandTotal().compareTo(BigDecimal.ZERO) <= 0) {
            return 0;
        }
        int fullPoints = sale.getGrandTotal().divide(BigDecimal.valueOf(earnRate()), 0, RoundingMode.DOWN)
                .intValueExact();
        if (fullPoints <= 0) {
            return 0;
        }
        int alreadyEarned = pointsEarnedForSale(sale.getId());
        BigDecimal paidAmount = sale.getPaidAmount() == null ? BigDecimal.ZERO : sale.getPaidAmount();
        BigDecimal paidFraction = paidAmount.divide(sale.getGrandTotal(), 8, RoundingMode.HALF_UP)
                .max(BigDecimal.ZERO).min(BigDecimal.ONE);
        int targetEarned = paidFraction.multiply(BigDecimal.valueOf(fullPoints))
                .setScale(0, RoundingMode.DOWN).intValueExact();
        int incremental = targetEarned - alreadyEarned;
        if (incremental <= 0) {
            return 0;
        }
        Customer customer = customerRepository.findByIdForUpdate(sale.getCustomer().getId())
                .orElseThrow(() -> new ApiException("Customer not found"));
        customer.setLoyaltyPoints(customer.getLoyaltyPoints() + incremental);
        writeLedgerRow(customer, sale, "EARN", incremental, "Earned on credit repayment of sale " + sale.getId());
        customerRepository.save(customer);
        return incremental;
    }

    private void redeem(Customer customer, Sale sale, int points) {
        customer.setLoyaltyPoints(customer.getLoyaltyPoints() - points);
        writeLedgerRow(customer, sale, "REDEEM", -points,
                "Redeemed " + sale.getRedeemedReward().getNameEn() + " on sale " + sale.getId());
    }

    private void writeLedgerRow(Customer customer, Sale sale, String type, int delta, String note) {
        PointsTransaction tx = new PointsTransaction();
        tx.setCustomer(customer);
        tx.setSale(sale);
        tx.setType(type);
        tx.setPoints(delta);
        tx.setBalanceAfter(customer.getLoyaltyPoints());
        tx.setNote(note);
        tx.setCreatedBy(SecurityUtil.currentUsername());
        pointsTransactionRepository.save(tx);
    }

    /**
     * Reverses this sale's loyalty effect after a refund — called from
     * {@link SaleService#refund} and defensively from {@link
     * SaleService#voidSale} for the (UI-unreachable but endpoint-allowed)
     * case of voiding an already-paid sale. No-op if the sale never
     * attached a customer or never actually settled points.
     *
     * <p>Earned-points clawback is proportional to how much of the sale's
     * grand total remains paid after this refund — recomputed from the
     * ledger every time (rather than tracked as a running counter) so that
     * several partial refunds against the same sale each reverse only
     * their own incremental share: {@code alreadyReversed} is read back
     * from prior EARN_REVERSE rows, and only the difference between that
     * and the newly-computed target is posted. A {@code fullRefund} always
     * targets 100% reversed, matching the once-only VOID case exactly.
     *
     * <p>A redeemed reward's points are restored in full, but only on a
     * full refund — the discount they bought applied to the whole sale,
     * not a specific line, so a partial refund leaves the redemption as-is
     * (business decision confirmed with the product owner). Guarded by a
     * REDEEM_REVERSE ledger row already existing for this sale, so this is
     * safe to call more than once for the same sale.
     */
    @Transactional
    public void reverseForRefund(Sale sale, boolean fullRefund) {
        if (sale.getCustomer() == null || !sale.isPointsApplied()) {
            return;
        }
        Customer customer = customerRepository.findByIdForUpdate(sale.getCustomer().getId())
                .orElseThrow(() -> new ApiException("Customer not found"));

        reverseEarnedPoints(customer, sale, fullRefund);
        if (fullRefund) {
            restoreRedeemedPoints(customer, sale);
        }
        customerRepository.save(customer);
    }

    private void reverseEarnedPoints(Customer customer, Sale sale, boolean fullRefund) {
        int earned = pointsEarnedForSale(sale.getId());
        if (earned <= 0) {
            return;
        }
        // EARN_REVERSE rows are stored negative (opposite sign of the EARN
        // they claw back) — negate the ledger sum to get a positive magnitude.
        int alreadyReversed = -pointsTransactionRepository.sumPointsBySaleIdAndType(sale.getId(), "EARN_REVERSE");

        int targetReversedTotal;
        if (fullRefund) {
            targetReversedTotal = earned;
        } else {
            BigDecimal grandTotal = sale.getGrandTotal();
            if (grandTotal == null || grandTotal.compareTo(BigDecimal.ZERO) <= 0) {
                targetReversedTotal = earned;
            } else {
                BigDecimal paidAmount = sale.getPaidAmount() == null ? BigDecimal.ZERO : sale.getPaidAmount();
                BigDecimal remainingFraction = paidAmount.divide(grandTotal, 8, RoundingMode.HALF_UP)
                        .max(BigDecimal.ZERO).min(BigDecimal.ONE);
                int targetRemaining = remainingFraction.multiply(BigDecimal.valueOf(earned))
                        .setScale(0, RoundingMode.DOWN).intValueExact();
                targetReversedTotal = earned - targetRemaining;
            }
        }

        int incremental = Math.min(targetReversedTotal, earned) - alreadyReversed;
        if (incremental <= 0) {
            return;
        }
        customer.setLoyaltyPoints(customer.getLoyaltyPoints() - incremental);
        writeLedgerRow(customer, sale, "EARN_REVERSE", -incremental,
                (fullRefund ? "Reversed on full refund of sale " : "Reversed on partial refund of sale ") + sale.getId());
    }

    private void restoreRedeemedPoints(Customer customer, Sale sale) {
        if (sale.getRedeemedReward() == null || sale.getPointsRedeemed() <= 0) {
            return;
        }
        if (pointsTransactionRepository.existsBySaleIdAndType(sale.getId(), "REDEEM_REVERSE")) {
            return;
        }
        int points = sale.getPointsRedeemed();
        customer.setLoyaltyPoints(customer.getLoyaltyPoints() + points);
        writeLedgerRow(customer, sale, "REDEEM_REVERSE", points,
                "Restored on full refund of sale " + sale.getId());
    }

    /**
     * Manager-initiated correction to a customer's points balance — same
     * shape as {@link CreditCollectionService#createAdjustment} for credit
     * (signed amount + mandatory reason, one append-only ledger row, never
     * a direct balance write). {@code sale} is null on the written row,
     * same convention the original migration/schema already reserved for
     * type ADJUST.
     */
    @Transactional
    public LoyaltyDtos.PointsBalanceResponse adjustPoints(Long customerId, LoyaltyDtos.PointsAdjustmentRequest request) {
        if (request.getPoints() == null || request.getPoints() == 0) {
            throw new ApiException("Adjustment points must be a non-zero amount");
        }
        if (request.getReason() == null || request.getReason().trim().isEmpty()) {
            throw new ApiException("Adjustment reason is required");
        }
        Customer customer = customerRepository.findByIdForUpdate(customerId)
                .orElseThrow(() -> new ApiException("Customer not found"));
        int next = customer.getLoyaltyPoints() + request.getPoints();
        if (next < 0) {
            throw new ApiException("This adjustment would make the customer's points balance negative");
        }
        customer.setLoyaltyPoints(next);
        customerRepository.save(customer);
        writeLedgerRow(customer, null, "ADJUST", request.getPoints(), request.getReason().trim());
        return getPointsBalance(customerId);
    }

    private LoyaltyDtos.RewardResponse toRewardResponse(Reward reward) {
        LoyaltyDtos.RewardResponse response = new LoyaltyDtos.RewardResponse();
        response.setId(reward.getId());
        response.setNameEn(reward.getNameEn());
        response.setNameKm(reward.getNameKm());
        response.setPointsCost(reward.getPointsCost());
        response.setDiscountType(reward.getDiscountType());
        response.setDiscountValue(reward.getDiscountValue());
        response.setMinOrderAmount(reward.getMinOrderAmount());
        response.setMinOrderRequired(reward.isMinOrderRequired());
        response.setActive(reward.isActive());
        return response;
    }

    private LoyaltyDtos.PointsTransactionResponse toTransactionResponse(PointsTransaction tx) {
        LoyaltyDtos.PointsTransactionResponse response = new LoyaltyDtos.PointsTransactionResponse();
        response.setId(tx.getId());
        response.setType(tx.getType());
        response.setPoints(tx.getPoints());
        response.setBalanceAfter(tx.getBalanceAfter());
        response.setNote(tx.getNote());
        response.setSaleId(tx.getSale() != null ? tx.getSale().getId() : null);
        response.setCreatedAt(tx.getCreatedAt() != null ? tx.getCreatedAt().toString() : null);
        response.setCreatedBy(tx.getCreatedBy());
        return response;
    }
}
