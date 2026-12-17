package com.kaknnea.pos.service;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.dto.DailyCloseDtos;
import com.kaknnea.pos.dto.XReportDtos;
import com.kaknnea.pos.dto.ZReportDtos;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.ShiftZReportRepository;
import com.kaknnea.pos.security.StoreAccessService;
import com.kaknnea.pos.util.BusinessTime;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/**
 * The store daily close (decision 38): a store's day = the sum of the stored Z Reports of all its shifts (every register) finalized that
 * business day. Nothing is recalculated from live sales, so the close always agrees with the Z Reports it lists.
 */
@Service
public class StoreDailyCloseService {

    private final ShiftZReportRepository zReports;
    private final SaleRepository sales;
    private final ObjectMapper objectMapper;
    private final StoreScopeGuard storeScope;
    private final StoreAccessService storeAccess;
    private final SettingsResolver settingsResolver;

    public StoreDailyCloseService(ShiftZReportRepository zReports, SaleRepository sales, ObjectMapper objectMapper, StoreScopeGuard storeScope,
            StoreAccessService storeAccess, SettingsResolver settingsResolver) {
        this.zReports = zReports;
        this.sales = sales;
        this.objectMapper = objectMapper;
        this.storeScope = storeScope;
        this.storeAccess = storeAccess;
        this.settingsResolver = settingsResolver;
    }

    /**
     * The close of {@code date}. {@code storeId}: that store (authorized: AUDIT logs, ENFORCE 403); none sent = the caller's own store; an
     * all-stores caller (or AUDIT with several stores) gets every store's close and their total; a one-store shop gets its one store.
     */
    @Transactional(readOnly = true)
    public DailyCloseDtos.DailyClose dailyClose(LocalDate date, Long storeId) {
        Long scope = storeScope.resolveReportStore(storeId, "store daily close");
        if (scope == null && storeAccess.onlyStoreId() != null) {
            scope = storeAccess.onlyStoreId();
        }
        if (scope != null) {
            return closeOf(storeScope.requireExisting(scope), date);
        }
        DailyCloseDtos.DailyClose total = new DailyCloseDtos.DailyClose();
        total.setDate(date.toString());
        List<DailyCloseDtos.DailyClose> parts = new ArrayList<>();
        List<DailyCloseDtos.ZLine> lines = new ArrayList<>();
        for (Store store : storeScope.allStores()) {
            DailyCloseDtos.DailyClose part = closeOf(store, date);
            parts.add(part);
            add(total, part);
            lines.addAll(part.getShiftReports());
        }
        total.setShiftReports(lines);
        total.setByStore(parts);
        return total;
    }

    private DailyCloseDtos.DailyClose closeOf(Store store, LocalDate date) {
        DailyCloseDtos.DailyClose close = new DailyCloseDtos.DailyClose();
        close.setDate(date.toString());
        close.setStoreId(store.getId());
        close.setStoreName(store.getName());
        SettingsResolver.ReceiptHeader h = settingsResolver.receiptHeader(store.getId());
        ZReportDtos.ZStoreHeader header = new ZReportDtos.ZStoreHeader();
        header.setBusinessName(h.businessName());
        header.setAddress(h.address());
        header.setPhone(h.phone());
        header.setTaxIdLine(h.taxIdLine());
        header.setFooter(h.footer());
        close.setStoreHeader(header);

        List<Long> shiftIds = new ArrayList<>();
        List<DailyCloseDtos.ZLine> lines = new ArrayList<>();
        for (Object[] row : zReports.finalizedInForStore(BusinessTime.startOfDay(date), BusinessTime.endExclusive(date), store.getId())) {
            ZReportDtos.ZReportSnapshot z = read((String) row[2], (Long) row[0]);
            shiftIds.add((Long) row[0]);
            DailyCloseDtos.ZLine line = new DailyCloseDtos.ZLine();
            line.setShiftId((Long) row[0]);
            line.setReportNumber((String) row[1]);
            if (z.getShift() != null) {
                line.setRegisterCode(z.getShift().getRegisterCode());
                line.setRegisterName(z.getShift().getRegisterName());
                line.setOpenedBy(z.getShift().getOpenedBy());
                line.setClosedAt(z.getShift().getClosedAt());
            }
            if (z.getSales() != null) {
                line.setNetSales(z.getSales().getNetSales());
            }
            lines.add(line);
            DailyCloseDtos.DailyClose one = new DailyCloseDtos.DailyClose();
            one.setSales(z.getSales() == null ? new XReportDtos.SalesSection() : z.getSales());
            one.setPayments(z.getPayments() == null ? new XReportDtos.PaymentsSection() : z.getPayments());
            one.setRefunds(z.getRefunds() == null ? new XReportDtos.RefundsSection() : z.getRefunds());
            one.setRepayments(z.getRepayments() == null ? new XReportDtos.RepaymentsSection() : z.getRepayments());
            one.setCashDrawer(z.getCashDrawer() == null ? new XReportDtos.CashDrawerSection() : z.getCashDrawer());
            one.setShiftCount(1);
            add(close, one);
        }
        close.setShiftReports(lines);
        close.setShiftCount(lines.size());
        close.setDiscounts(close.getSales().getDiscounts());
        if (!shiftIds.isEmpty()) {
            Object[] voids = sales.countVoidsInShifts(shiftIds).get(0);
            close.getVoids().setCount(((Number) voids[0]).longValue());
            close.getVoids().setTotal((BigDecimal) voids[1]);
        }
        return close;
    }

    private ZReportDtos.ZReportSnapshot read(String json, Long shiftId) {
        try {
            return objectMapper.readValue(json, ZReportDtos.ZReportSnapshot.class);
        } catch (JsonProcessingException e) {
            throw new IllegalStateException("The stored Z Report of shift #" + shiftId + " cannot be read", e);
        }
    }

    // ── adding up ───────────────────────────────────────────────────────

    private static BigDecimal n(BigDecimal v) {
        return v == null ? BigDecimal.ZERO : v;
    }

    private static void add(DailyCloseDtos.DailyClose to, DailyCloseDtos.DailyClose from) {
        to.setShiftCount(to.getShiftCount() + from.getShiftCount());
        XReportDtos.SalesSection a = to.getSales();
        XReportDtos.SalesSection b = from.getSales();
        a.setSalesCount(a.getSalesCount() + b.getSalesCount());
        a.setGrossSales(n(a.getGrossSales()).add(n(b.getGrossSales())));
        a.setDiscounts(n(a.getDiscounts()).add(n(b.getDiscounts())));
        a.setTax(n(a.getTax()).add(n(b.getTax())));
        a.setNetSales(n(a.getNetSales()).add(n(b.getNetSales())));
        a.setCreditSalesCount(a.getCreditSalesCount() + b.getCreditSalesCount());
        a.setCreditSales(n(a.getCreditSales()).add(n(b.getCreditSales())));
        a.setRefundedSalesCount(a.getRefundedSalesCount() + b.getRefundedSalesCount());
        a.setCreditReturns(n(a.getCreditReturns()).add(n(b.getCreditReturns())));
        to.setDiscounts(a.getDiscounts());

        XReportDtos.PaymentsSection p = to.getPayments();
        p.setCash(n(p.getCash()).add(n(from.getPayments().getCash())));
        p.setNonCash(n(p.getNonCash()).add(n(from.getPayments().getNonCash())));
        p.setTotal(n(p.getTotal()).add(n(from.getPayments().getTotal())));
        p.setByMethod(merge(p.getByMethod(), from.getPayments().getByMethod()));

        XReportDtos.RefundsSection r = to.getRefunds();
        r.setCashRefunds(n(r.getCashRefunds()).add(n(from.getRefunds().getCashRefunds())));
        r.setNonCashRefunds(n(r.getNonCashRefunds()).add(n(from.getRefunds().getNonCashRefunds())));
        r.setTotalRefunds(n(r.getTotalRefunds()).add(n(from.getRefunds().getTotalRefunds())));
        r.setByMethod(merge(r.getByMethod(), from.getRefunds().getByMethod()));

        XReportDtos.RepaymentsSection rp = to.getRepayments();
        rp.setCashRepayments(n(rp.getCashRepayments()).add(n(from.getRepayments().getCashRepayments())));
        rp.setNonCashRepayments(n(rp.getNonCashRepayments()).add(n(from.getRepayments().getNonCashRepayments())));
        rp.setTotalRepayments(n(rp.getTotalRepayments()).add(n(from.getRepayments().getTotalRepayments())));
        rp.setByMethod(merge(rp.getByMethod(), from.getRepayments().getByMethod()));

        XReportDtos.CashDrawerSection c = to.getCashDrawer();
        XReportDtos.CashDrawerSection d = from.getCashDrawer();
        c.setOpeningCash(n(c.getOpeningCash()).add(n(d.getOpeningCash())));
        c.setCashSales(n(c.getCashSales()).add(n(d.getCashSales())));
        c.setCashRepayments(n(c.getCashRepayments()).add(n(d.getCashRepayments())));
        c.setCashRefunds(n(c.getCashRefunds()).add(n(d.getCashRefunds())));
        c.setCashIn(n(c.getCashIn()).add(n(d.getCashIn())));
        c.setPaidIn(n(c.getPaidIn()).add(n(d.getPaidIn())));
        c.setCashOut(n(c.getCashOut()).add(n(d.getCashOut())));
        c.setPaidOut(n(c.getPaidOut()).add(n(d.getPaidOut())));
        c.setExpectedCash(n(c.getExpectedCash()).add(n(d.getExpectedCash())));
        c.setClosingCash(sum(c.getClosingCash(), d.getClosingCash()));
        c.setVariance(sum(c.getVariance(), d.getVariance()));

        to.getVoids().setCount(to.getVoids().getCount() + from.getVoids().getCount());
        to.getVoids().setTotal(n(to.getVoids().getTotal()).add(n(from.getVoids().getTotal())));
    }

    private static BigDecimal sum(BigDecimal a, BigDecimal b) {
        return a == null ? b : b == null ? a : a.add(b);
    }

    private static List<XReportDtos.MethodTotal> merge(List<XReportDtos.MethodTotal> a, List<XReportDtos.MethodTotal> b) {
        Map<String, XReportDtos.MethodTotal> by = new LinkedHashMap<>();
        for (List<XReportDtos.MethodTotal> list : java.util.Arrays.asList(a, b)) {
            for (XReportDtos.MethodTotal m : list == null ? List.<XReportDtos.MethodTotal>of() : list) {
                XReportDtos.MethodTotal into = by.computeIfAbsent(m.getMethod(), k -> {
                    XReportDtos.MethodTotal fresh = new XReportDtos.MethodTotal();
                    fresh.setMethod(k);
                    return fresh;
                });
                into.setTotal(n(into.getTotal()).add(n(m.getTotal())));
                into.setCount(into.getCount() + m.getCount());
            }
        }
        return new ArrayList<>(by.values());
    }
}
