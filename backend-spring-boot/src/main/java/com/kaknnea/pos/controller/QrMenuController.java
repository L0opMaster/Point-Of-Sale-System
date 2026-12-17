package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.QrPublicDtos;
import com.kaknnea.pos.service.QrOrderService;
import jakarta.validation.Valid;
import java.util.List;
import org.springframework.web.bind.annotation.*;

/**
 * Unauthenticated customer-facing API behind /api/public/qr/** (see
 * SecurityConfig's permitAll matcher for this prefix). Every write here
 * re-validates everything a POS operator's UI would normally guarantee —
 * table identity, product availability, modifier rules, pricing — since
 * this is the one path where the caller is untrusted.
 */
@RestController
@RequestMapping("/api/public/qr")
public class QrMenuController {
    private final QrOrderService qrOrderService;

    public QrMenuController(QrOrderService qrOrderService) {
        this.qrOrderService = qrOrderService;
    }

    @GetMapping("/tables/{token}")
    public QrPublicDtos.TableInfoResponse getTable(@PathVariable String token) {
        return qrOrderService.resolveTable(token);
    }

    @GetMapping("/categories")
    public List<QrPublicDtos.CategoryResponse> listCategories(@RequestParam(required = false) String tableToken) {
        return qrOrderService.listCategories(tableToken);
    }

    @GetMapping("/products")
    public List<QrPublicDtos.ProductResponse> listProducts(@RequestParam(required = false) Integer page,
            @RequestParam(required = false) Integer size,
            @RequestParam(required = false) String q,
            @RequestParam(required = false) Long categoryId,
            @RequestParam(required = false) String tableToken) {
        // No page/size → the whole menu (unchanged, older builds rely on it);
        // with either → one page. q / categoryId narrow it, and page the result.
        // With a tableToken the availability shown is that table's store's;
        // without one (older menu builds) it is every store together, as before.
        return qrOrderService.listProducts(page, size, q, categoryId, tableToken);
    }

    @PostMapping("/orders")
    public QrPublicDtos.QrOrderResponse submitOrder(@Valid @RequestBody QrPublicDtos.QrOrderSubmitRequest request) {
        return qrOrderService.submitOrder(request);
    }

    @GetMapping("/orders/{saleId}")
    public QrPublicDtos.QrOrderStatusResponse getOrderStatus(@PathVariable Long saleId, @RequestParam String token) {
        return qrOrderService.getOrderStatus(saleId, token);
    }
}
