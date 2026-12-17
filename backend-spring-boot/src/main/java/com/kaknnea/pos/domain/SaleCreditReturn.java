package com.kaknnea.pos.domain;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.FetchType;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.JoinColumn;
import jakarta.persistence.ManyToOne;
import jakarta.persistence.Table;
import lombok.AccessLevel;
import lombok.Getter;
import lombok.NoArgsConstructor;

import java.math.BigDecimal;
import java.time.Instant;

/**
 * One dated return of goods against a CREDIT sale.
 *
 * <p>A credit return lowers what the customer owes: {@code Sale.grandTotal} is reduced in place and the cumulative
 * {@code credit_return_*} columns grow, but neither says WHEN, and a return that moves no money has no payment row. This
 * row is the event: the instant, the shift that processed it, the value returned and the cash (if any) handed back.
 * The Daily Report shows it on the day it happened and restores the original sale amount, so a return can never rewrite
 * the day the sale was made.
 *
 * <p>Append-only: every column is non-updatable and there are no setters.
 */
@Entity
@Table(name = "sale_credit_returns")
@Getter
@NoArgsConstructor(access = AccessLevel.PROTECTED)
public class SaleCreditReturn {

    public static final String SOURCE_LIVE = "LIVE";

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "sale_id", nullable = false, updatable = false)
    private Sale sale;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "customer_id", updatable = false)
    private Customer customer;

    /** The shift that processed the return: the one whose store and register the event belongs to. */
    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "shift_id", updatable = false)
    private Shift shift;

    /** The returned value, tax included. */
    @Column(name = "returned_amount", nullable = false, updatable = false, precision = 18, scale = 2)
    private BigDecimal returnedAmount;

    /** The tax part of {@link #returnedAmount}. */
    @Column(name = "returned_tax", nullable = false, updatable = false, precision = 18, scale = 2)
    private BigDecimal returnedTax;

    /** Money handed back because the customer had paid more than the reduced total (the refund payment itself is a Payment row). */
    @Column(name = "cash_refunded", nullable = false, updatable = false, precision = 18, scale = 2)
    private BigDecimal cashRefunded;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "created_by", updatable = false)
    private User createdBy;

    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt;

    @Column(name = "source", nullable = false, updatable = false, length = 20)
    private String source = SOURCE_LIVE;

    public SaleCreditReturn(Sale sale, Shift shift, BigDecimal returnedAmount, BigDecimal returnedTax,
            BigDecimal cashRefunded, User createdBy) {
        this.sale = sale;
        this.customer = sale.getCustomer();
        this.shift = shift;
        this.returnedAmount = returnedAmount;
        this.returnedTax = returnedTax;
        this.cashRefunded = cashRefunded;
        this.createdBy = createdBy;
        this.createdAt = Instant.now();
    }
}
