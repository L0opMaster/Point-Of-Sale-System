package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.domain.Reservation;
import com.kaknnea.pos.domain.RestaurantTable;
import com.kaknnea.pos.domain.Sale;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.dto.NeedsStoreDtos;
import com.kaknnea.pos.dto.TableDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.ReservationRepository;
import com.kaknnea.pos.repository.SaleRepository;
import com.kaknnea.pos.repository.TableRepository;
import com.kaknnea.pos.util.RoleUtil;
import java.time.Duration;
import java.time.Instant;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/**
 * The "Needs a store" list for owners and managers: what no store has been assigned to - open tickets, tables, reservations - and the
 * actions that assign one. An unassigned open ticket is never auto-voided; it is highlighted once it is older than the configured number
 * of hours so a manager notices it. A manager is a holder of {@code DINING_TABLES_ASSIGN_STORE}; a holder of SYSTEM_GLOBAL_ACCESS may do everything.
 */
@Service
public class NeedsStoreService {

    static final int DEFAULT_ALERT_HOURS = 4;
    private static final Set<String> OPEN_STATUSES = Set.of("HOLD", "IN_PROGRESS", "DRAFT");
    private static final Set<String> LIVE_RESERVATIONS = Set.of("CONFIRMED", "ARRIVED", "SEATED");

    private final SaleRepository saleRepository;
    private final TableRepository tableRepository;
    private final ReservationRepository reservationRepository;
    private final BusinessSettingsRepository businessSettingsRepository;
    private final StoreScopeGuard storeScope;
    private final TableService tableService;
    private final PolicyGate policyGate;

    public NeedsStoreService(SaleRepository saleRepository, TableRepository tableRepository, ReservationRepository reservationRepository,
            BusinessSettingsRepository businessSettingsRepository, StoreScopeGuard storeScope, TableService tableService, PolicyGate policyGate) {
        this.saleRepository = saleRepository;
        this.tableRepository = tableRepository;
        this.reservationRepository = reservationRepository;
        this.businessSettingsRepository = businessSettingsRepository;
        this.storeScope = storeScope;
        this.tableService = tableService;
        this.policyGate = policyGate;
    }

    private void requireManager() {
        if (!RoleUtil.hasAuthority(com.kaknnea.pos.security.AuthConstants.PERM_SYSTEM_GLOBAL_ACCESS) && !policyGate.callerAny(DiningPermissions.ASSIGN_STORE)) {
            throw new AccessDeniedException("Only owners and managers can place tickets, tables and reservations in a store");
        }
    }

    /** Optional so plain unit tests can build the service. */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private SettingsResolver settingsResolver;

    /** The manager's own store's value (else the company's): an unassigned ticket has no store of its own. */
    private int alertHours() {
        if (settingsResolver != null) {
            return settingsResolver.unassignedTicketAlertHours(settingsResolver.currentStoreId());
        }
        return businessSettingsRepository.findFirstByOrderByIdAsc()
                .map(BusinessSettings::getUnassignedTicketAlertHours)
                .filter(h -> h > 0)
                .orElse(DEFAULT_ALERT_HOURS);
    }

    @Transactional(readOnly = true)
    public NeedsStoreDtos.NeedsStoreResponse list() {
        requireManager();
        int alertHours = alertHours();
        Instant now = Instant.now();

        List<Sale> tickets = saleRepository.findOpenTickets(null).stream().filter(s -> s.getStore() == null).toList();
        // read the creation time straight from the database (not a cached copy), so the age is the real one
        Map<Long, Instant> createdAt = new HashMap<>();
        if (!tickets.isEmpty()) {
            for (Object[] row : saleRepository.findCreatedAtByIds(tickets.stream().map(Sale::getId).toList())) {
                createdAt.put((Long) row[0], (Instant) row[1]);
            }
        }
        NeedsStoreDtos.NeedsStoreResponse response = new NeedsStoreDtos.NeedsStoreResponse();
        response.setAlertHours(alertHours);
        response.setTickets(tickets.stream().map(s -> {
            NeedsStoreDtos.TicketRow row = new NeedsStoreDtos.TicketRow();
            Instant created = createdAt.getOrDefault(s.getId(), s.getCreatedAt());
            long age = created == null ? 0 : Duration.between(created, now).toHours();
            row.setId(s.getId());
            row.setStatus(s.getStatus());
            row.setDisplayName(s.getDisplayName());
            row.setTableNumber(s.getTable() == null ? null : s.getTable().getTableNumber());
            row.setCreatedAt(created == null ? null : created.toString());
            row.setAgeHours(age);
            row.setOverdue(age >= alertHours);
            row.setCreatedBy(s.getCreatedBy() == null ? null : s.getCreatedBy().getFullName());
            return row;
        }).toList());
        response.setStores(storeScope.allStores().stream().map(st -> {
            NeedsStoreDtos.StoreRow row = new NeedsStoreDtos.StoreRow();
            row.setId(st.getId());
            row.setName(st.getName());
            return row;
        }).toList());
        response.setTables(tableRepository.findUnassigned().stream().map(t -> {
            NeedsStoreDtos.TableRow row = new NeedsStoreDtos.TableRow();
            row.setId(t.getId());
            row.setTableNumber(t.getTableNumber());
            row.setDisplayName(t.getDisplayName());
            row.setSection(t.getSection());
            return row;
        }).toList());
        response.setReservations(reservationRepository.findAll().stream()
                .filter(r -> r.getStore() == null && LIVE_RESERVATIONS.contains(r.getStatus()))
                .map(r -> {
                    NeedsStoreDtos.ReservationRow row = new NeedsStoreDtos.ReservationRow();
                    row.setId(r.getId());
                    row.setTableNumber(r.getTable() == null ? null : r.getTable().getTableNumber());
                    row.setCustomerName(r.getCustomerName());
                    row.setReservationDate(r.getReservationDate() == null ? null : r.getReservationDate().toString());
                    row.setReservationTime(r.getReservationTime() == null ? null : r.getReservationTime().toString());
                    row.setStatus(r.getStatus());
                    return row;
                }).toList());
        return response;
    }

    /** Places an open ticket in a store. A ticket on a table takes the table's store, so any other store is refused. */
    @Transactional
    public void assignTicket(Long id, Long storeId) {
        requireManager();
        Sale ticket = saleRepository.findById(id).orElseThrow(() -> new ApiException("Ticket not found"));
        if (!OPEN_STATUSES.contains(ticket.getStatus())) {
            throw new ApiException("Only an open ticket can be placed in a store");
        }
        Store target = storeScope.requireExisting(storeId);
        RestaurantTable table = ticket.getTable();
        if (table != null && table.getStore() != null && !table.getStore().getId().equals(target.getId())) {
            throw new ApiException("This ticket is on table " + table.getTableNumber() + ", which belongs to another store");
        }
        ticket.setStore(target);
        saleRepository.save(ticket);
    }

    /** Places a table in a store (the same rules as moving a table: see {@link TableService#assignStore}). */
    @Transactional
    public TableDtos.TableResponse assignTable(Long id, Long storeId) {
        requireManager();
        return tableService.assignStore(id, storeId);
    }

    /** Places a reservation in a store; when its table has one, the reservation must be in that store. */
    @Transactional
    public void assignReservation(Long id, Long storeId) {
        requireManager();
        Reservation reservation = reservationRepository.findById(id).orElseThrow(() -> new ApiException("Reservation not found"));
        Store target = storeScope.requireExisting(storeId);
        RestaurantTable table = reservation.getTable();
        if (table != null && table.getStore() != null && !table.getStore().getId().equals(target.getId())) {
            throw new ApiException("A reservation must be in the same store as its table");
        }
        reservation.setStore(target);
        reservationRepository.save(reservation);
    }
}
