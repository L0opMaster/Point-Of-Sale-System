package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.TableDtos;
import com.kaknnea.pos.security.AuthConstants;
import com.kaknnea.pos.service.TableService;
import jakarta.validation.Valid;
import lombok.Data;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/tables")
public class TableController {
    // The table permissions (V192): each write has its own DINING_TABLES_* right.
    /** The floor plan is read by the register (table picker), reservations, held tickets and table management. */
    private static final String READ = "hasAnyAuthority('PERM_DINING_TABLES_VIEW', 'PERM_DINING_RESERVATIONS_VIEW', 'PERM_DINING_TICKETS_VIEW', "
            + AuthConstants.ANY_POS_REGISTER_AUTHORITIES
            + ")";
    private static final String READ_ONE = "hasAnyAuthority('PERM_DINING_TABLES_VIEW', 'PERM_DINING_TABLES_EDIT')";
    private static final String EDIT = "hasAnyAuthority('PERM_DINING_TABLES_EDIT')";
    private static final String DELETE = "hasAnyAuthority('PERM_DINING_TABLES_DELETE')";
    private static final String QR = "hasAnyAuthority('PERM_DINING_TABLES_QR')";
    private static final String QR_REGENERATE = "hasAnyAuthority('PERM_DINING_TABLES_QR_REGENERATE')";
    private static final String ASSIGN_STORE = "hasAnyAuthority('PERM_DINING_TABLES_ASSIGN_STORE')";

    private final TableService tableService;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.service.FeatureModuleService featureModuleService;

    public TableController(TableService tableService) {
        this.tableService = tableService;
    }

    @GetMapping
    @PreAuthorize(READ)
    public TableDtos.TablePageResponse search(TableDtos.TableSearchRequest request) {
        if (featureModuleService != null) {
            featureModuleService.requireEnabled(com.kaknnea.pos.service.FeatureModuleService.DINING_WAITER);
        }
        return tableService.search(request);
    }

    @GetMapping("/active")
    @PreAuthorize(READ)
    public List<TableDtos.TableResponse> listActive(@RequestParam(required = false) Long storeId) {
        if (featureModuleService != null) {
            featureModuleService.requireEnabled(com.kaknnea.pos.service.FeatureModuleService.DINING_WAITER);
        }
        return tableService.listActive(storeId);
    }

    @GetMapping("/stats")
    @PreAuthorize(READ)
    public TableDtos.TableStatsResponse getStats(@RequestParam(required = false) Long storeId) {
        if (featureModuleService != null) {
            featureModuleService.requireEnabled(com.kaknnea.pos.service.FeatureModuleService.DINING_WAITER);
        }
        return tableService.getStats(storeId);
    }

    @GetMapping("/{id}")
    @PreAuthorize(READ_ONE)
    public TableDtos.TableResponse getById(@PathVariable Long id) {
        return tableService.getById(id);
    }

    @PostMapping
    @PreAuthorize(EDIT)
    public TableDtos.TableResponse create(@Valid @RequestBody TableDtos.TableCreateRequest request) {
        return tableService.create(request);
    }

    @PutMapping("/{id}")
    @PreAuthorize(EDIT)
    public TableDtos.TableResponse update(@PathVariable Long id,
            @Valid @RequestBody TableDtos.TableUpdateRequest request) {
        return tableService.update(id, request);
    }

    /** Places a table in a store (or moves it, when it has no open session): table management. */
    @PutMapping("/{id}/store")
    @PreAuthorize(ASSIGN_STORE)
    public TableDtos.TableResponse assignStore(@PathVariable Long id, @Valid @RequestBody TableDtos.AssignStoreRequest request) {
        return tableService.assignStore(id, request.getStoreId());
    }

    @DeleteMapping("/{id}")
    @PreAuthorize(DELETE)
    public void delete(@PathVariable Long id) {
        tableService.delete(id);
    }

    @PostMapping("/{id}/qr-token")
    @PreAuthorize(QR)
    public TableDtos.TableQrTokenResponse getOrCreateQrToken(@PathVariable Long id) {
        return tableService.getOrCreateQrToken(id);
    }

    @PostMapping("/{id}/qr-token/regenerate")
    @PreAuthorize(QR_REGENERATE)
    public TableDtos.TableQrTokenResponse regenerateQrToken(@PathVariable Long id) {
        return tableService.regenerateQrToken(id);
    }

    @PutMapping("/bulk/status")
    @PreAuthorize(EDIT)
    public List<TableDtos.TableResponse> bulkUpdateStatus(@RequestBody BulkStatusUpdateRequest request) {
        return tableService.bulkUpdateStatus(request.getTableIds(), request.getStatus());
    }

    @PostMapping("/bulk/delete")
    @PreAuthorize(DELETE)
    public void bulkDelete(@RequestBody BulkDeleteRequest request) {
        tableService.bulkDelete(request.getTableIds());
    }

    @Data
    public static class BulkStatusUpdateRequest {
        private List<Long> tableIds;
        private String status;
    }

    @Data
    public static class BulkDeleteRequest {
        private List<Long> tableIds;
    }
}