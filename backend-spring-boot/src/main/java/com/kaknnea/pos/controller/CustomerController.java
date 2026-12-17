package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.CreditCollectionDtos;
import com.kaknnea.pos.dto.CustomerDtos;
import com.kaknnea.pos.dto.PaymentDtos;
import com.kaknnea.pos.service.CreditCollectionService;
import com.kaknnea.pos.service.CustomerService;
import com.kaknnea.pos.service.PaymentService;
import jakarta.validation.Valid;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/customers")
public class CustomerController {
    private final CustomerService customerService;
    private final PaymentService paymentService;
    private final CreditCollectionService creditCollectionService;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.service.FeatureModuleService featureModuleService;

    public CustomerController(CustomerService customerService, PaymentService paymentService, CreditCollectionService creditCollectionService) {
        this.customerService = customerService;
        this.paymentService = paymentService;
        this.creditCollectionService = creditCollectionService;
    }

    @GetMapping
    @PreAuthorize("hasAnyAuthority('PERM_CUSTOMERS_LIST_VIEW', 'PERM_POS_REGISTER_VIEW', 'PERM_POS_REGISTER_SELL', "
            + "'PERM_POS_REGISTER_PAY', 'PERM_POS_REGISTER_PAY_LATER', 'PERM_POS_RECEIPTS_VIEW')")
    public Object list(
            @RequestParam(defaultValue = "") String q,
            @RequestParam(required = false) String type,
            @RequestParam(required = false) String status,
            @RequestParam(required = false) Integer page,
            @RequestParam(defaultValue = "25") int size) {
        if (featureModuleService != null) {
            featureModuleService.requireEnabled(com.kaknnea.pos.service.FeatureModuleService.CUSTOMERS_LOYALTY);
        }
        if (page != null) {
            return com.kaknnea.pos.dto.PageResponse.from(customerService.search(q, type, status, Math.max(0, page), Math.min(Math.max(1, size), 200)));
        }
        return customerService.list(q, type, status);
    }

    @GetMapping("/search")
    @PreAuthorize("hasAnyAuthority('PERM_CUSTOMERS_LIST_VIEW', 'PERM_POS_REGISTER_VIEW', 'PERM_POS_REGISTER_SELL', "
            + "'PERM_POS_REGISTER_PAY', 'PERM_POS_REGISTER_PAY_LATER', 'PERM_POS_RECEIPTS_VIEW')")
    public CustomerDtos.CustomerSearchResponse search(
            @RequestParam(defaultValue = "") String q,
            @RequestParam(required = false) String type,
            @RequestParam(required = false) String status,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "10") int size) {
        if (featureModuleService != null) {
            featureModuleService.requireEnabled(com.kaknnea.pos.service.FeatureModuleService.CUSTOMERS_LOYALTY);
        }
        return CustomerDtos.CustomerSearchResponse.from(customerService.search(q, type, status, page, size));
    }

    @GetMapping("/{id}")
    @PreAuthorize("hasAnyAuthority('PERM_CUSTOMERS_LIST_VIEW', 'PERM_POS_REGISTER_VIEW', 'PERM_POS_REGISTER_SELL', "
            + "'PERM_POS_REGISTER_PAY', 'PERM_POS_REGISTER_PAY_LATER', 'PERM_POS_RECEIPTS_VIEW')")
    public CustomerDtos.CustomerResponse getById(@PathVariable Long id) {
        if (featureModuleService != null) {
            featureModuleService.requireEnabled(com.kaknnea.pos.service.FeatureModuleService.CUSTOMERS_LOYALTY);
        }
        return customerService.getById(id);
    }

    @PostMapping
    @PreAuthorize("hasAnyAuthority('PERM_CUSTOMERS_LIST_CREATE', 'PERM_POS_REGISTER_SELL', 'PERM_POS_REGISTER_PAY_LATER')")
    public CustomerDtos.CustomerResponse create(@Valid @RequestBody CustomerDtos.CustomerRequest request) {
        if (featureModuleService != null) {
            featureModuleService.requireEnabled(com.kaknnea.pos.service.FeatureModuleService.CUSTOMERS_LOYALTY);
        }
        return customerService.create(request);
    }

    @PutMapping("/{id}")
    @PreAuthorize("hasAnyAuthority('PERM_CUSTOMERS_LIST_EDIT')")
    public CustomerDtos.CustomerResponse update(@PathVariable Long id,
            @Valid @RequestBody CustomerDtos.CustomerRequest request) {
        return customerService.update(id, request);
    }

    @DeleteMapping("/{id}")
    @PreAuthorize("hasAnyAuthority('PERM_CUSTOMERS_LIST_DELETE')")
    public void delete(@PathVariable Long id) {
        customerService.delete(id);
    }

    @PostMapping("/{id}/repayments")
    @PreAuthorize("hasAnyAuthority('PERM_CUSTOMERS_CREDIT_COLLECT')")
    public PaymentDtos.PaymentResponse recordRepayment(@PathVariable Long id,
            @Valid @RequestBody CustomerDtos.CustomerRepaymentRequest request) {
        return paymentService.recordCustomerRepayment(id, request);
    }

    @GetMapping("/{id}/history")
    @PreAuthorize("hasAnyAuthority('PERM_CUSTOMERS_LIST_VIEW')")
    public List<CustomerDtos.CustomerSaleResponse> history(@PathVariable Long id,
            @RequestParam(required = false) Integer page,
            @RequestParam(required = false) Integer size) {
        // No page/size → the whole history (unchanged); with either → one page, newest first.
        return customerService.history(id, page, size);
    }

    @GetMapping("/{id}/sales")
    @PreAuthorize("hasAnyAuthority('PERM_CUSTOMERS_LIST_VIEW')")
    public List<CustomerDtos.CustomerSaleResponse> sales(@PathVariable Long id) {
        return customerService.history(id);
    }

    @GetMapping("/{id}/credit-ledger")
    @PreAuthorize("hasAnyAuthority('PERM_CUSTOMERS_CREDIT_VIEW')")
    public CreditCollectionDtos.LedgerResponse getLedger(@PathVariable Long id) {
        return creditCollectionService.getLedger(id);
    }

    @PostMapping("/{id}/opening-balance")
    @PreAuthorize("hasAnyAuthority('PERM_CUSTOMERS_CREDIT_OPENING_BALANCE')")
    public CustomerDtos.OpeningBalanceResponse addOpeningBalance(
            @PathVariable Long id,
            @Valid @RequestBody CustomerDtos.OpeningBalanceRequest request) {
        return creditCollectionService.createOpeningBalance(id, request);
    }

    @PostMapping("/{id}/adjustments")
    @PreAuthorize("hasAnyAuthority('PERM_CUSTOMERS_CREDIT_ADJUST')")
    public CreditCollectionDtos.AdjustmentResponse createAdjustment(
            @PathVariable Long id,
            @Valid @RequestBody CreditCollectionDtos.AdjustmentRequest request) {
        return creditCollectionService.createAdjustment(id, request);
    }

    @GetMapping("/{id}/adjustments")
    @PreAuthorize("hasAnyAuthority('PERM_CUSTOMERS_CREDIT_VIEW')")
    public java.util.List<CreditCollectionDtos.AdjustmentResponse> listAdjustments(@PathVariable Long id) {
        return creditCollectionService.listAdjustments(id);
    }
}
