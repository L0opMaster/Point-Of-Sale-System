package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.lenient;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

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
import java.math.BigDecimal;
import java.util.Optional;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

@ExtendWith(MockitoExtension.class)
class LoyaltyServiceTest {

    @Mock
    private CustomerRepository customerRepository;
    @Mock
    private RewardRepository rewardRepository;
    @Mock
    private PointsTransactionRepository pointsTransactionRepository;
    @Mock
    private BusinessSettingsRepository businessSettingsRepository;

    private LoyaltyService service;
    private Customer customer;

    @BeforeEach
    void setUp() {
        service = new LoyaltyService(customerRepository, rewardRepository, pointsTransactionRepository,
                businessSettingsRepository);

        BusinessSettings settings = new BusinessSettings();
        settings.setLoyaltyEnabled(true);
        settings.setLoyaltyEarnRate(1000);
        settings.setLoyaltyMinRedeemPoints(0);
        lenient().when(businessSettingsRepository.findFirstByOrderByIdAsc()).thenReturn(Optional.of(settings));

        customer = new Customer();
        customer.setId(1L);
        customer.setLoyaltyPoints(200);
        lenient().when(customerRepository.findByIdForUpdate(1L)).thenReturn(Optional.of(customer));
        lenient().when(customerRepository.findById(1L)).thenReturn(Optional.of(customer));
        lenient().when(pointsTransactionRepository.save(any(PointsTransaction.class)))
                .thenAnswer(inv -> inv.getArgument(0));
    }

    private Sale saleWithCustomer(BigDecimal grandTotal) {
        Sale sale = new Sale();
        sale.setId(9L);
        sale.setCustomer(customer);
        sale.setGrandTotal(grandTotal);
        sale.setSubtotal(grandTotal);
        return sale;
    }

    // ── Earn ──────────────────────────────────────────────────────────────

    @Test
    void settlePoints_normalSale_earnsPointsAndWritesLedgerRow() {
        Sale sale = saleWithCustomer(new BigDecimal("40000"));

        int earned = service.settlePoints(sale);

        assertEquals(40, earned);
        assertEquals(240, customer.getLoyaltyPoints());
        assertTrue(sale.isPointsApplied());
        ArgumentCaptor<PointsTransaction> captor = ArgumentCaptor.forClass(PointsTransaction.class);
        verify(pointsTransactionRepository).save(captor.capture());
        assertEquals("EARN", captor.getValue().getType());
        assertEquals(40, captor.getValue().getPoints());
        assertEquals(240, captor.getValue().getBalanceAfter());
    }

    @Test
    void settlePoints_noCustomer_earnsNothing() {
        Sale sale = new Sale();
        sale.setId(9L);
        sale.setGrandTotal(new BigDecimal("40000"));

        int earned = service.settlePoints(sale);

        assertEquals(0, earned);
        verify(customerRepository, never()).findByIdForUpdate(anyLong());
        verify(pointsTransactionRepository, never()).save(any());
    }

    @Test
    void settlePoints_alreadyApplied_isANoOpAndNeverEarnsTwice() {
        Sale sale = saleWithCustomer(new BigDecimal("40000"));
        sale.setPointsApplied(true);

        int earned = service.settlePoints(sale);

        assertEquals(0, earned);
        assertEquals(200, customer.getLoyaltyPoints());
        verify(customerRepository, never()).findByIdForUpdate(anyLong());
        verify(pointsTransactionRepository, never()).save(any());
    }

    // ── Credit repayment (combined-bill only) ───────────────────────────────

    @Test
    void earnOnCreditRepayment_firstOfTwoEqualInstallments_earnsHalfTheTotal() {
        // $20,000 combined credit bill at the default 1000-per-point rate is
        // worth 20 points total; paying the first $10,000 (50%) should earn
        // exactly half of that now, none of the remainder yet.
        Sale sale = saleWithCustomer(new BigDecimal("20000"));
        sale.setPaidAmount(new BigDecimal("10000"));
        when(pointsTransactionRepository.sumPointsBySaleIdAndType(9L, "EARN")).thenReturn(0);

        int earned = service.earnOnCreditRepayment(sale);

        assertEquals(10, earned);
        assertEquals(210, customer.getLoyaltyPoints());
        ArgumentCaptor<PointsTransaction> captor = ArgumentCaptor.forClass(PointsTransaction.class);
        verify(pointsTransactionRepository).save(captor.capture());
        assertEquals("EARN", captor.getValue().getType());
        assertEquals(10, captor.getValue().getPoints());
    }

    @Test
    void earnOnCreditRepayment_secondOfTwoEqualInstallments_earnsOnlyTheRemainder() {
        // Same $20,000 bill, now fully paid ($10,000 + $10,000) — the first
        // installment already earned 10 (see the ledger sum below), so this
        // second call must earn only the remaining 10, not another 20.
        Sale sale = saleWithCustomer(new BigDecimal("20000"));
        sale.setPaidAmount(new BigDecimal("20000"));
        when(pointsTransactionRepository.sumPointsBySaleIdAndType(9L, "EARN")).thenReturn(10);

        int earned = service.earnOnCreditRepayment(sale);

        assertEquals(10, earned);
        assertEquals(210, customer.getLoyaltyPoints());
        ArgumentCaptor<PointsTransaction> captor = ArgumentCaptor.forClass(PointsTransaction.class);
        verify(pointsTransactionRepository).save(captor.capture());
        assertEquals(10, captor.getValue().getPoints());
    }

    @Test
    void earnOnCreditRepayment_loyaltyDisabled_earnsNothing() {
        BusinessSettings settings = new BusinessSettings();
        settings.setLoyaltyEnabled(false);
        when(businessSettingsRepository.findFirstByOrderByIdAsc()).thenReturn(Optional.of(settings));

        Sale sale = saleWithCustomer(new BigDecimal("20000"));
        sale.setPaidAmount(new BigDecimal("10000"));

        int earned = service.earnOnCreditRepayment(sale);

        assertEquals(0, earned);
        verify(pointsTransactionRepository, never()).save(any());
    }

    @Test
    void earnOnCreditRepayment_noCustomer_earnsNothing() {
        Sale sale = new Sale();
        sale.setId(9L);
        sale.setGrandTotal(new BigDecimal("20000"));
        sale.setPaidAmount(new BigDecimal("10000"));

        int earned = service.earnOnCreditRepayment(sale);

        assertEquals(0, earned);
        verify(customerRepository, never()).findByIdForUpdate(anyLong());
        verify(pointsTransactionRepository, never()).save(any());
    }

    // ── Redeem ───────────────────────────────────────────────────────────

    @Test
    void applyReward_sufficientPoints_fixedDiscount_attachesRewardToSale() {
        Sale sale = saleWithCustomer(new BigDecimal("100"));
        Reward reward = new Reward();
        reward.setId(5L);
        reward.setNameEn("$5 off");
        reward.setPointsCost(100);
        reward.setDiscountType("FIXED");
        reward.setDiscountValue(new BigDecimal("5.00"));
        reward.setActive(true);
        when(rewardRepository.findById(5L)).thenReturn(Optional.of(reward));

        BigDecimal discount = service.applyReward(sale, 5L);

        assertEquals(new BigDecimal("5.00"), discount);
        assertEquals(reward, sale.getRedeemedReward());
        assertEquals(100, sale.getPointsRedeemed());
    }

    @Test
    void applyReward_percentDiscount_resolvesAgainstGivenSubtotal() {
        Sale sale = saleWithCustomer(new BigDecimal("100"));
        Reward reward = new Reward();
        reward.setId(6L);
        reward.setPointsCost(50);
        reward.setDiscountType("PERCENT");
        reward.setDiscountValue(new BigDecimal("10"));
        reward.setActive(true);
        when(rewardRepository.findById(6L)).thenReturn(Optional.of(reward));

        BigDecimal discount = service.applyReward(sale, 6L, new BigDecimal("80.00"));

        assertEquals(new BigDecimal("8.00"), discount);
    }

    @Test
    void applyReward_insufficientPoints_throws() {
        Sale sale = saleWithCustomer(new BigDecimal("100"));
        customer.setLoyaltyPoints(50);
        Reward reward = new Reward();
        reward.setId(5L);
        reward.setPointsCost(100);
        reward.setActive(true);
        when(rewardRepository.findById(5L)).thenReturn(Optional.of(reward));

        assertThrows(ApiException.class, () -> service.applyReward(sale, 5L));
    }

    @Test
    void applyReward_inactiveReward_throws() {
        Sale sale = saleWithCustomer(new BigDecimal("100"));
        Reward reward = new Reward();
        reward.setId(5L);
        reward.setPointsCost(50);
        reward.setActive(false);
        when(rewardRepository.findById(5L)).thenReturn(Optional.of(reward));

        assertThrows(ApiException.class, () -> service.applyReward(sale, 5L));
    }

    @Test
    void applyReward_noCustomerOnSale_throws() {
        Sale sale = new Sale();
        sale.setId(9L);
        sale.setSubtotal(new BigDecimal("100"));

        assertThrows(ApiException.class, () -> service.applyReward(sale, 5L));
    }

    @Test
    void applyReward_belowMinimumRedeemFloor_throwsEvenIfRewardItselfIsAffordable() {
        BusinessSettings settings = new BusinessSettings();
        settings.setLoyaltyEnabled(true);
        settings.setLoyaltyEarnRate(1000);
        settings.setLoyaltyMinRedeemPoints(500);
        when(businessSettingsRepository.findFirstByOrderByIdAsc()).thenReturn(Optional.of(settings));

        Sale sale = saleWithCustomer(new BigDecimal("100"));
        Reward reward = new Reward();
        reward.setId(5L);
        reward.setPointsCost(50); // customer's 200 points cover the reward...
        reward.setActive(true);
        when(rewardRepository.findById(5L)).thenReturn(Optional.of(reward));

        // ...but not the 500-point floor required before ANY redemption.
        assertThrows(ApiException.class, () -> service.applyReward(sale, 5L));
    }

    @Test
    void applyReward_belowMinOrderAmountAndRequired_throwsEvenIfPointsSuffice() {
        Sale sale = saleWithCustomer(new BigDecimal("20")); // this order's subtotal
        Reward reward = new Reward();
        reward.setId(5L);
        reward.setPointsCost(50); // customer's 200 points cover the reward...
        reward.setMinOrderAmount(new BigDecimal("50"));
        reward.setMinOrderRequired(true);
        reward.setActive(true);
        when(rewardRepository.findById(5L)).thenReturn(Optional.of(reward));

        // ...but this order only totals $20, short of the $50 floor.
        assertThrows(ApiException.class, () -> service.applyReward(sale, 5L));
    }

    @Test
    void applyReward_meetsMinOrderAmountAndRequired_attachesRewardToSale() {
        Sale sale = saleWithCustomer(new BigDecimal("100"));
        Reward reward = new Reward();
        reward.setId(5L);
        reward.setPointsCost(50);
        reward.setMinOrderAmount(new BigDecimal("50"));
        reward.setMinOrderRequired(true);
        reward.setDiscountValue(new BigDecimal("5.00"));
        reward.setActive(true);
        when(rewardRepository.findById(5L)).thenReturn(Optional.of(reward));

        service.applyReward(sale, 5L);

        assertEquals(reward, sale.getRedeemedReward());
    }

    @Test
    void applyReward_minOrderNotRequired_noFloorAppliedEvenWithAmountStillSet() {
        // The amount is kept in storage (so re-enabling the toggle later
        // doesn't lose it) but minOrderRequired=false means it's not enforced.
        Sale sale = saleWithCustomer(new BigDecimal("1")); // tiny order
        Reward reward = new Reward();
        reward.setId(5L);
        reward.setPointsCost(50);
        reward.setMinOrderAmount(new BigDecimal("50"));
        reward.setDiscountValue(new BigDecimal("5.00"));
        reward.setActive(true);
        when(rewardRepository.findById(5L)).thenReturn(Optional.of(reward));

        service.applyReward(sale, 5L);

        assertEquals(reward, sale.getRedeemedReward());
    }

    @Test
    void applyReward_loyaltyDisabled_throws() {
        BusinessSettings settings = new BusinessSettings();
        settings.setLoyaltyEnabled(false);
        when(businessSettingsRepository.findFirstByOrderByIdAsc()).thenReturn(Optional.of(settings));

        Sale sale = saleWithCustomer(new BigDecimal("100"));

        assertThrows(ApiException.class, () -> service.applyReward(sale, 5L));
    }

    @Test
    void applyReward_nullRewardId_clearsAnyExistingRedemption() {
        Sale sale = saleWithCustomer(new BigDecimal("100"));
        Reward reward = new Reward();
        reward.setId(5L);
        sale.setRedeemedReward(reward);
        sale.setPointsRedeemed(100);

        BigDecimal discount = service.applyReward(sale, null);

        assertEquals(BigDecimal.ZERO, discount);
        assertNull(sale.getRedeemedReward());
        assertEquals(0, sale.getPointsRedeemed());
    }

    // ── Refund reversal ──────────────────────────────────────────────────

    @Test
    void reverseForRefund_fullRefundAfterEarning_reversesAllEarnedPoints() {
        Sale sale = saleWithCustomer(new BigDecimal("40000"));
        sale.setPointsApplied(true);
        sale.setPaidAmount(BigDecimal.ZERO);
        when(pointsTransactionRepository.sumPointsBySaleIdAndType(9L, "EARN")).thenReturn(40);
        when(pointsTransactionRepository.sumPointsBySaleIdAndType(9L, "EARN_REVERSE")).thenReturn(0);
        customer.setLoyaltyPoints(240);

        service.reverseForRefund(sale, true);

        assertEquals(200, customer.getLoyaltyPoints());
        ArgumentCaptor<PointsTransaction> captor = ArgumentCaptor.forClass(PointsTransaction.class);
        verify(pointsTransactionRepository).save(captor.capture());
        assertEquals("EARN_REVERSE", captor.getValue().getType());
        assertEquals(-40, captor.getValue().getPoints());
    }

    @Test
    void reverseForRefund_fullRefundAfterRedeeming_restoresRedeemedPoints() {
        Sale sale = saleWithCustomer(new BigDecimal("100"));
        sale.setPointsApplied(true);
        sale.setPaidAmount(BigDecimal.ZERO);
        Reward reward = new Reward();
        reward.setId(5L);
        reward.setNameEn("$5 off");
        sale.setRedeemedReward(reward);
        sale.setPointsRedeemed(100);
        // sumPointsBySaleIdAndType(9L, "EARN") defaults to 0 (Mockito's
        // unstubbed int return) — this sale never earned anything.
        when(pointsTransactionRepository.existsBySaleIdAndType(9L, "REDEEM_REVERSE")).thenReturn(false);
        customer.setLoyaltyPoints(100);

        service.reverseForRefund(sale, true);

        assertEquals(200, customer.getLoyaltyPoints());
        ArgumentCaptor<PointsTransaction> captor = ArgumentCaptor.forClass(PointsTransaction.class);
        verify(pointsTransactionRepository).save(captor.capture());
        assertEquals("REDEEM_REVERSE", captor.getValue().getType());
        assertEquals(100, captor.getValue().getPoints());
    }

    @Test
    void reverseForRefund_partialRefund_reversesProportionalShareOnly() {
        // Earned 40 on a $40 sale; refunding $10 (25%) should reverse 10 points
        // and leave the redemption (if any) untouched.
        Sale sale = saleWithCustomer(new BigDecimal("40.00"));
        sale.setPointsApplied(true);
        sale.setPaidAmount(new BigDecimal("30.00")); // $10 already refunded off a $40 sale
        when(pointsTransactionRepository.sumPointsBySaleIdAndType(9L, "EARN")).thenReturn(40);
        when(pointsTransactionRepository.sumPointsBySaleIdAndType(9L, "EARN_REVERSE")).thenReturn(0);
        customer.setLoyaltyPoints(240);

        service.reverseForRefund(sale, false);

        assertEquals(230, customer.getLoyaltyPoints());
        verify(pointsTransactionRepository, never()).existsBySaleIdAndType(anyLong(), eq("REDEEM_REVERSE"));
        ArgumentCaptor<PointsTransaction> captor = ArgumentCaptor.forClass(PointsTransaction.class);
        verify(pointsTransactionRepository).save(captor.capture());
        assertEquals(-10, captor.getValue().getPoints());
    }

    @Test
    void reverseForRefund_secondPartialRefundOnSameSale_reversesOnlyTheIncrementalShare() {
        // First partial refund already reversed 10 of the 40 earned points
        // (recorded in the ledger); a second partial refund that brings
        // paidAmount down to $20 (50% of the $40 sale) should reverse only
        // the additional 10 needed to reach 20 reversed total, not another 10.
        Sale sale = saleWithCustomer(new BigDecimal("40.00"));
        sale.setPointsApplied(true);
        sale.setPaidAmount(new BigDecimal("20.00"));
        when(pointsTransactionRepository.sumPointsBySaleIdAndType(9L, "EARN")).thenReturn(40);
        when(pointsTransactionRepository.sumPointsBySaleIdAndType(9L, "EARN_REVERSE")).thenReturn(-10);
        customer.setLoyaltyPoints(230);

        service.reverseForRefund(sale, false);

        assertEquals(220, customer.getLoyaltyPoints());
        ArgumentCaptor<PointsTransaction> captor = ArgumentCaptor.forClass(PointsTransaction.class);
        verify(pointsTransactionRepository).save(captor.capture());
        assertEquals(-10, captor.getValue().getPoints());
    }

    @Test
    void reverseForRefund_duplicateFullRefundCall_reversesNothingTheSecondTime() {
        Sale sale = saleWithCustomer(new BigDecimal("40000"));
        sale.setPointsApplied(true);
        sale.setPaidAmount(BigDecimal.ZERO);
        when(pointsTransactionRepository.sumPointsBySaleIdAndType(9L, "EARN")).thenReturn(40);
        // Simulates the state after the first reverseForRefund call already ran.
        when(pointsTransactionRepository.sumPointsBySaleIdAndType(9L, "EARN_REVERSE")).thenReturn(-40);

        service.reverseForRefund(sale, true);

        // No redeemedReward on this sale, so restoreRedeemedPoints never even
        // reaches existsBySaleIdAndType — earn-reversal alone is what's being
        // proven idempotent here.
        verify(pointsTransactionRepository, never()).save(any());
    }

    @Test
    void reverseForRefund_saleNeverSettledPoints_isANoOp() {
        Sale sale = saleWithCustomer(new BigDecimal("40000"));
        sale.setPointsApplied(false);

        service.reverseForRefund(sale, true);

        verify(customerRepository, never()).findByIdForUpdate(anyLong());
        verify(pointsTransactionRepository, never()).save(any());
    }

    // ── Manual adjustment ────────────────────────────────────────────────

    @Test
    void adjustPoints_positive_increasesBalanceAndWritesAdjustLedgerRow() {
        LoyaltyDtos.PointsAdjustmentRequest request = new LoyaltyDtos.PointsAdjustmentRequest();
        request.setPoints(100);
        request.setReason("Goodwill gesture");

        service.adjustPoints(1L, request);

        assertEquals(300, customer.getLoyaltyPoints());
        ArgumentCaptor<PointsTransaction> captor = ArgumentCaptor.forClass(PointsTransaction.class);
        verify(pointsTransactionRepository).save(captor.capture());
        assertEquals("ADJUST", captor.getValue().getType());
        assertEquals(100, captor.getValue().getPoints());
        assertNull(captor.getValue().getSale());
    }

    @Test
    void adjustPoints_negativeWithinBalance_decreasesBalance() {
        LoyaltyDtos.PointsAdjustmentRequest request = new LoyaltyDtos.PointsAdjustmentRequest();
        request.setPoints(-50);
        request.setReason("Correcting a miscount");

        service.adjustPoints(1L, request);

        assertEquals(150, customer.getLoyaltyPoints());
    }

    @Test
    void adjustPoints_wouldMakeBalanceNegative_throwsAndNeverSaves() {
        LoyaltyDtos.PointsAdjustmentRequest request = new LoyaltyDtos.PointsAdjustmentRequest();
        request.setPoints(-500);
        request.setReason("Too much");

        assertThrows(ApiException.class, () -> service.adjustPoints(1L, request));

        assertEquals(200, customer.getLoyaltyPoints());
        verify(pointsTransactionRepository, never()).save(any());
    }

    @Test
    void adjustPoints_zeroPoints_throws() {
        LoyaltyDtos.PointsAdjustmentRequest request = new LoyaltyDtos.PointsAdjustmentRequest();
        request.setPoints(0);
        request.setReason("No-op");

        assertThrows(ApiException.class, () -> service.adjustPoints(1L, request));
    }

    @Test
    void adjustPoints_blankReason_throws() {
        LoyaltyDtos.PointsAdjustmentRequest request = new LoyaltyDtos.PointsAdjustmentRequest();
        request.setPoints(10);
        request.setReason("   ");

        assertThrows(ApiException.class, () -> service.adjustPoints(1L, request));
    }
}
