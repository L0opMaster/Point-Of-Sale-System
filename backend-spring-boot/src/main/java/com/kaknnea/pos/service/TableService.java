package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.RestaurantTable;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.dto.TableDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.TableRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.util.SecurityUtil;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.domain.Pageable;
import org.springframework.data.domain.Sort;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

// Removed unused imports: com.kaknnea.pos.domain.User, java.time.Instant, java.time.LocalDateTime
import java.security.SecureRandom;
import java.util.ArrayList;
import java.util.List;
import java.util.stream.Collectors;

@Service
public class TableService {
    private static final String QR_TOKEN_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789abcdefghijkmnpqrstuvwxyz";
    private static final int QR_TOKEN_LENGTH = 24;
    private static final SecureRandom QR_TOKEN_RANDOM = new SecureRandom();

    private final TableRepository tableRepository;
    private final AuditService auditService;
    private final UserRepository userRepository;

    /** Store scope of tables (AUDIT / ENFORCE). Field-injected and optional so plain unit tests can build the service without it. */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private StoreScopeGuard storeScope;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.repository.DiningSessionRepository diningSessionRepository;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.repository.SaleRepository saleRepository;
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private com.kaknnea.pos.repository.ReservationRepository reservationRepository;
    public TableService(TableRepository tableRepository, AuditService auditService, UserRepository userRepository) {
        this.tableRepository = tableRepository;
        this.auditService = auditService;
        this.userRepository = userRepository;
    }

    @Transactional(readOnly = true)
    public TableDtos.TablePageResponse search(TableDtos.TableSearchRequest request) {
        Pageable pageable = PageRequest.of(
                request.getPage() != null ? request.getPage() : 0,
                request.getSize() != null ? request.getSize() : 20,
                Sort.by("tableNumber").ascending());

        // The filters keep their old precedence (a search ignores status / section; a status ignores the section), now part of ONE query
        // together with the store scope, so the page counts and totals are those of the rows the caller may see.
        String search = request.getSearch() == null ? "" : request.getSearch().trim();
        boolean hasSearch = !search.isEmpty();
        String status = !hasSearch && request.getStatus() != null && !request.getStatus().trim().isEmpty() ? request.getStatus() : null;
        String section = !hasSearch && status == null && request.getSection() != null && !request.getSection().trim().isEmpty()
                ? request.getSection() : null;
        String pattern = hasSearch ? "%" + escapeLike(search.toLowerCase()) + "%" : null;

        StoreScopeGuard.ListScope scope = storeScope == null ? null : storeScope.listScope(request.getStoreId(), "table");
        StoreScopeGuard.QueryScope queryScope = scope != null ? storeScope.queryScope(scope)
                : new StoreScopeGuard.QueryScope(request.getStoreId() != null,
                        request.getStoreId() == null ? java.util.Set.of(-1L) : java.util.Set.of(request.getStoreId()), request.getStoreId() == null);
        Page<RestaurantTable> page = tableRepository.searchScoped(status, section, request.getIsActive(), pattern,
                queryScope.restrict(), queryScope.storeIds(), queryScope.includeUnassigned(), pageable);
        if (scope != null) {
            // already narrowed by the query; in AUDIT mode this only counts (and logs) the rows of other stores that were shown
            storeScope.filterRows(scope, page.getContent(), t -> t.getStore() == null ? null : t.getStore().getId());
        }
        List<TableDtos.TableResponse> content = page.getContent().stream()
                .map(this::toResponse)
                .collect(Collectors.toList());

        TableDtos.TablePageResponse response = new TableDtos.TablePageResponse();
        response.setContent(content);
        response.setPage(page.getNumber());
        response.setSize(page.getSize());
        response.setTotalElements(page.getTotalElements());
        response.setTotalPages(page.getTotalPages());

        return response;
    }

    /** Escapes LIKE wildcards so a search for "50%" or "a_b" matches those characters, as the old substring match did. */
    private static String escapeLike(String raw) {
        return raw.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_");
    }

    @Transactional(readOnly = true)
    public List<TableDtos.TableResponse> listActive(Long storeFilter) {
        return scoped(tableRepository.findAllActive(), storeFilter).stream()
                .map(this::toResponse)
                .collect(Collectors.toList());
    }

    /** The tables the caller may see: their stores by default (AUDIT: all, the excess logged), an owner / all-stores caller may filter; unassigned ones are for owners and managers (ENFORCE). */
    private List<RestaurantTable> scoped(List<RestaurantTable> tables, Long storeFilter) {
        if (storeScope == null) {
            return storeFilter == null ? tables
                    : tables.stream().filter(t -> t.getStore() != null && storeFilter.equals(t.getStore().getId())).collect(Collectors.toList());
        }
        StoreScopeGuard.ListScope scope = storeScope.listScope(storeFilter, "table");
        List<RestaurantTable> rows = storeScope.filterRows(scope, tables, t -> t.getStore() == null ? null : t.getStore().getId());
        return storeScope.hideUnassigned(rows, t -> t.getStore() == null ? null : t.getStore().getId());
    }

    /** The caller may work on this table: its store is theirs (AUDIT logs, ENFORCE 403); a table with no store is for owners and managers. */
    private void authorizeTable(RestaurantTable table) {
        if (storeScope != null) {
            storeScope.authorizeTicket(table.getStore() == null ? null : table.getStore().getId(), "table " + table.getId());
        }
    }

    /** True when {@code number} is already used by another table of the same store (tables with no store share one scope). */
    private boolean numberTaken(Store store, String number, Long excludeId) {
        List<RestaurantTable> same = store == null
                ? tableRepository.findUnassignedByTableNumber(number)
                : tableRepository.findByStore_IdAndTableNumber(store.getId(), number);
        return same.stream().anyMatch(other -> excludeId == null || !excludeId.equals(other.getId()));
    }

    @Transactional
    public TableDtos.TableResponse create(TableDtos.TableCreateRequest request) {
        // the store sent (authorized), else the caller's own (bound device, single store, the only store), else none
        Store store = storeScope == null ? null : storeScope.storeForNewTicket(request.getStoreId(), "table");
        StoreFeaturePolicy.requireDiningTables(store);
        if (numberTaken(store, request.getTableNumber(), null)) {
            throw new ApiException("Table number already exists: " + request.getTableNumber());
        }
        RestaurantTable table = new RestaurantTable();
        table.setStore(store);
        table.setTableNumber(request.getTableNumber());
        table.setDisplayName(request.getDisplayName());
        table.setCapacity(request.getCapacity());
        table.setSection(request.getSection());
        table.setNotes(request.getNotes());
        table.setStatus("AVAILABLE");
        table.setIsActive(true);

        RestaurantTable saved = tableRepository.save(table);
        var actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        auditService.log(actor, "TABLE_CREATE", "RestaurantTable", String.valueOf(saved.getId()), null,
                "Created table: " + saved.getTableNumber());

        return toResponse(saved);
    }

    @Transactional
    public TableDtos.TableResponse update(Long id, TableDtos.TableUpdateRequest request) {
        RestaurantTable table = tableRepository.findById(id)
                .orElseThrow(() -> new ApiException("Table not found"));
        authorizeTable(table);
        StoreFeaturePolicy.requireDiningTables(table.getStore());
        String before = table.toString();

        if (request.getTableNumber() != null) {
            String number = request.getTableNumber().trim();
            if (number.isEmpty()) {
                throw new ApiException("Table number is required");
            }
            if (!number.equals(table.getTableNumber())) {
                if (numberTaken(table.getStore(), number, id)) {
                    throw new ApiException("Table number already exists: " + number);
                }
                table.setTableNumber(number);
            }
        }
        if (request.getDisplayName() != null)
            table.setDisplayName(request.getDisplayName());
        if (request.getCapacity() != null)
            table.setCapacity(request.getCapacity());
        if (request.getSection() != null)
            table.setSection(request.getSection());
        if (request.getNotes() != null)
            table.setNotes(request.getNotes());
        if (request.getStatus() != null) {
            String normalizedStatus = request.getStatus().trim().toUpperCase();
            if (!ALLOWED_TABLE_STATUSES.contains(normalizedStatus)) {
                throw new ApiException("Invalid table status: " + request.getStatus());
            }
            if (!"OCCUPIED".equals(normalizedStatus) && diningSessionRepository != null
                    && diningSessionRepository.findFirstByTableIdAndStatusOrderByIdDesc(table.getId(), "OPEN").isPresent()) {
                throw new ApiException("Cannot change status while an open dining session exists on this table");
            }
            table.setStatus(normalizedStatus);
        }
        if (request.getIsActive() != null) {
            if (!Boolean.TRUE.equals(request.getIsActive()) && diningSessionRepository != null
                    && diningSessionRepository.findFirstByTableIdAndStatusOrderByIdDesc(table.getId(), "OPEN").isPresent()) {
                throw new ApiException("Cannot deactivate table while an open dining session exists");
            }
            table.setIsActive(request.getIsActive());
        }

        RestaurantTable saved = tableRepository.save(table);
        var actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        auditService.log(actor, "TABLE_UPDATE", "RestaurantTable", String.valueOf(saved.getId()), before,
                saved.toString());

        return toResponse(saved);
    }

    @Transactional
    public void delete(Long id) {
        RestaurantTable table = tableRepository.findById(id)
                .orElseThrow(() -> new ApiException("Table not found"));
        authorizeTable(table);
        StoreFeaturePolicy.requireDiningTables(table.getStore());
        // Check if table has active sales
        if (table.getStatus().equals("OCCUPIED")
                || (diningSessionRepository != null
                        && diningSessionRepository.findFirstByTableIdAndStatusOrderByIdDesc(table.getId(), "OPEN").isPresent())) {
            throw new ApiException("Cannot delete table that is currently occupied or has an open dining session");
        }

        String before = table.toString();
        tableRepository.delete(table);
        var actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        auditService.log(actor, "TABLE_DELETE", "RestaurantTable", String.valueOf(id), before, null);
    }

    private static final java.util.Set<String> ALLOWED_TABLE_STATUSES = java.util.Set.of(
            "AVAILABLE", "OCCUPIED", "RESERVED", "CLEANING", "OUT_OF_ORDER");

    @Transactional
    public List<TableDtos.TableResponse> bulkUpdateStatus(List<Long> tableIds, String status) {
        String normalizedStatus = status == null ? "" : status.trim().toUpperCase();
        if (!ALLOWED_TABLE_STATUSES.contains(normalizedStatus)) {
            throw new ApiException("Invalid table status: " + status);
        }
        List<RestaurantTable> tables = tableRepository.findAllById(tableIds);
        tables.forEach(t -> {
            authorizeTable(t);
            StoreFeaturePolicy.requireDiningTables(t.getStore());
        });
        List<TableDtos.TableResponse> responses = new ArrayList<>();

        for (RestaurantTable table : tables) {
            if (!"OCCUPIED".equals(normalizedStatus) && diningSessionRepository != null
                    && diningSessionRepository.findFirstByTableIdAndStatusOrderByIdDesc(table.getId(), "OPEN").isPresent()) {
                throw new ApiException("Cannot change status of table " + table.getTableNumber()
                        + " while an open dining session exists");
            }
        }
        for (RestaurantTable table : tables) {
            String before = table.getStatus();
            table.setStatus(normalizedStatus);
            table.setUpdatedAt(java.time.Instant.now());
            RestaurantTable saved = tableRepository.save(table);
            responses.add(toResponse(saved));

            var actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
            auditService.log(actor, "TABLE_BULK_UPDATE", "RestaurantTable",
                    table.getId().toString(), "status: " + before, "status: " + normalizedStatus);
        }

        return responses;
    }

    @Transactional
    public void bulkDelete(List<Long> tableIds) {
        List<RestaurantTable> tables = tableRepository.findAllById(tableIds);
        tables.forEach(t -> {
            authorizeTable(t);
            StoreFeaturePolicy.requireDiningTables(t.getStore());
        });
        for (RestaurantTable table : tables) {
            if (table.getStatus().equals("OCCUPIED")) {
                throw new ApiException("Cannot delete table " + table.getTableNumber() + " that is currently occupied");
            }
            var actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
            auditService.log(actor, "TABLE_BULK_DELETE", "RestaurantTable",
                    table.getId().toString(), table.toString(), null);
        }
        tableRepository.deleteAllById(tableIds);
    }

    @Transactional(readOnly = true)
    public TableDtos.TableResponse getById(Long id) {
        RestaurantTable table = tableRepository.findById(id)
                .orElseThrow(() -> new ApiException("Table not found"));
        authorizeTable(table);
        StoreFeaturePolicy.requireDiningTables(table.getStore());
        return toResponse(table);
    }

    @Transactional(readOnly = true)
    public TableDtos.TableStatsResponse getStats(Long storeFilter) {
        List<RestaurantTable> mine = scoped(tableRepository.findAll(), storeFilter);
        long totalTables = mine.size();
        long activeTables = mine.stream().filter(t -> Boolean.TRUE.equals(t.getIsActive())).count();
        long availableTables = mine.stream().filter(t -> Boolean.TRUE.equals(t.getIsActive()) && "AVAILABLE".equals(t.getStatus())).count();
        long occupiedTables = mine.stream().filter(t -> Boolean.TRUE.equals(t.getIsActive()) && "OCCUPIED".equals(t.getStatus())).count();
        long reservedTables = mine.stream().filter(t -> Boolean.TRUE.equals(t.getIsActive()) && "RESERVED".equals(t.getStatus())).count();

        TableDtos.TableStatsResponse stats = new TableDtos.TableStatsResponse();
        stats.setTotalTables(totalTables);
        stats.setActiveTables(activeTables);
        stats.setAvailableTables(availableTables);
        stats.setOccupiedTables(occupiedTables);
        stats.setReservedTables(reservedTables);

        return stats;
    }

    /**
     * Puts a table in a store: placing a table that has none, or moving it to another store - which is refused while the table has an open
     * session, an open ticket or a live reservation, so nothing already started changes store under the guests. The caller must be allowed
     * to use the target store (AUDIT logs, ENFORCE 403); the number must be free there. Its reservations follow the table.
     */
    @Transactional
    public TableDtos.TableResponse assignStore(Long id, Long storeId) {
        RestaurantTable table = tableRepository.findById(id).orElseThrow(() -> new ApiException("Table not found"));
        if (storeScope == null) {
            throw new ApiException("Store scope is not available");
        }
        authorizeTable(table);
        Long current = table.getStore() == null ? null : table.getStore().getId();
        Store target = storeScope.authorize(storeId, "table " + id);
        StoreFeaturePolicy.requireDiningTables(target);
        if (target.getId().equals(current)) {
            return toResponse(table);
        }
        if (current != null) {
            if (diningSessionRepository != null
                    && diningSessionRepository.findFirstByTableIdAndStatusOrderByIdDesc(id, "OPEN").isPresent()) {
                throw new ApiException("Table " + table.getTableNumber() + " has an open session: close it before moving the table to another store");
            }
            if (saleRepository != null && saleRepository.findOpenTickets(null).stream()
                    .anyMatch(t -> t.getTable() != null && id.equals(t.getTable().getId()))) {
                throw new ApiException("Table " + table.getTableNumber() + " has an open ticket: settle or void it before moving the table to another store");
            }
        }
        if (numberTaken(target, table.getTableNumber(), id)) {
            throw new ApiException("Table number already exists in that store: " + table.getTableNumber());
        }
        String before = "store " + current;
        table.setStore(target);
        RestaurantTable saved = tableRepository.save(table);
        if (reservationRepository != null) {
            reservationRepository.findAll().stream()
                    .filter(r -> r.getTable() != null && id.equals(r.getTable().getId()))
                    .forEach(r -> {
                        r.setStore(target);
                        reservationRepository.save(r);
                    });
        }
        var actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        auditService.log(actor, "TABLE_ASSIGN_STORE", "RestaurantTable", String.valueOf(id), before, "store " + target.getId());
        return toResponse(saved);
    }

    private TableDtos.TableResponse toResponse(RestaurantTable table) {
        TableDtos.TableResponse response = new TableDtos.TableResponse();
        response.setId(table.getId());
        response.setTableNumber(table.getTableNumber());
        response.setDisplayName(table.getDisplayName());
        response.setStatus(table.getStatus());
        response.setCapacity(table.getCapacity());
        response.setSection(table.getSection());
        response.setNotes(table.getNotes());
        response.setIsActive(table.getIsActive());
        response.setCreatedAt(table.getCreatedAt() != null ? table.getCreatedAt().toString() : null);
        response.setUpdatedAt(table.getUpdatedAt() != null ? table.getUpdatedAt().toString() : null);
        response.setStoreId(table.getStore() == null ? null : table.getStore().getId());
        response.setStoreName(table.getStore() == null ? null : table.getStore().getName());
        response.setQrToken(table.getQrToken());
        return response;
    }

    /**
     * Returns this table's existing QR token, generating one on first use.
     * Regenerating (below) is the only way to invalidate a previously
     * printed QR card.
     */
    @Transactional
    public TableDtos.TableQrTokenResponse getOrCreateQrToken(Long id) {
        RestaurantTable table = tableRepository.findById(id)
                .orElseThrow(() -> new ApiException("Table not found"));
        authorizeTable(table);
        StoreFeaturePolicy.requireDiningTables(table.getStore());
        if (table.getQrToken() == null || table.getQrToken().isBlank()) {
            table.setQrToken(generateUniqueQrToken());
            tableRepository.save(table);
        }
        return toQrTokenResponse(table);
    }

    /** Issues a brand new token, permanently invalidating whatever QR card was already printed. */
    @Transactional
    public TableDtos.TableQrTokenResponse regenerateQrToken(Long id) {
        RestaurantTable table = tableRepository.findById(id)
                .orElseThrow(() -> new ApiException("Table not found"));
        authorizeTable(table);
        StoreFeaturePolicy.requireDiningTables(table.getStore());
        table.setQrToken(generateUniqueQrToken());
        tableRepository.save(table);
        var actor = userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
        auditService.log(actor, "TABLE_QR_REGENERATE", "RestaurantTable", String.valueOf(table.getId()), null,
                "Regenerated QR token for table: " + table.getTableNumber());
        return toQrTokenResponse(table);
    }

    private TableDtos.TableQrTokenResponse toQrTokenResponse(RestaurantTable table) {
        TableDtos.TableQrTokenResponse response = new TableDtos.TableQrTokenResponse();
        response.setTableId(table.getId());
        response.setQrToken(table.getQrToken());
        return response;
    }

    private String generateUniqueQrToken() {
        String token;
        do {
            StringBuilder sb = new StringBuilder(QR_TOKEN_LENGTH);
            for (int i = 0; i < QR_TOKEN_LENGTH; i++) {
                sb.append(QR_TOKEN_ALPHABET.charAt(QR_TOKEN_RANDOM.nextInt(QR_TOKEN_ALPHABET.length())));
            }
            token = sb.toString();
        } while (tableRepository.existsByQrToken(token));
        return token;
    }
}