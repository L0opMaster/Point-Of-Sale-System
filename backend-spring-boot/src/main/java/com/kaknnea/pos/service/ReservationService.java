package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Customer;
import com.kaknnea.pos.domain.Reservation;
import com.kaknnea.pos.domain.RestaurantTable;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.domain.User;
import com.kaknnea.pos.dto.ReservationDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.CustomerRepository;
import com.kaknnea.pos.repository.ReservationRepository;
import com.kaknnea.pos.repository.TableRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.util.SecurityUtil;
import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.LocalTime;
import java.time.ZoneId;
import java.time.format.DateTimeFormatter;
import java.util.List;
import java.util.Set;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;
import org.springframework.http.HttpStatus;

/**
 * Business logic for staff-entered (phone-in) table reservations. Mirrors
 * HeldTicketService/QrOrderService's shape: constructor DI, readOnly
 * transactions for reads, plain-string status with an explicit legal-
 * transition check rather than a formal state-machine class (same
 * convention as Sale.status), and a Java-side interval-overlap check for
 * conflicts (same style as PriceListService.validateNoScopeOverlap) rather
 * than a database exclusion constraint.
 *
 * Deliberately does NOT touch RestaurantTable.status — that field is
 * documented (see HeldTicketService) as staff-manual-only, so reservation
 * availability is derived purely from this table's own active rows.
 */
@Service
public class ReservationService {
    private static final Set<String> ACTIVE_STATUSES = Set.of("CONFIRMED", "ARRIVED", "SEATED");

    /**
     * No business-timezone field exists on BusinessSettings yet; this
     * matches the same hardcoded zone already used elsewhere for
     * business-day calculations (e.g. ReportService, PurchasingWorkflowService).
     */
    private static final ZoneId BUSINESS_ZONE = ZoneId.of("Asia/Phnom_Penh");

    private final ReservationRepository reservationRepository;
    private final TableRepository tableRepository;
    private final CustomerRepository customerRepository;
    private final UserRepository userRepository;
    private final SettingsService settingsService;

    /** Store scope of reservations (AUDIT / ENFORCE). Field-injected and optional so plain unit tests can build the service without it. */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private StoreScopeGuard storeScope;
    public ReservationService(ReservationRepository reservationRepository,
            TableRepository tableRepository,
            CustomerRepository customerRepository,
            UserRepository userRepository,
            SettingsService settingsService) {
        this.reservationRepository = reservationRepository;
        this.tableRepository = tableRepository;
        this.customerRepository = customerRepository;
        this.userRepository = userRepository;
        this.settingsService = settingsService;
    }

    @Transactional
    public ReservationDtos.ReservationResponse create(ReservationDtos.CreateRequest request) {
        RestaurantTable table = tableRepository.findById(request.getTableId())
                .orElseThrow(() -> new ApiException("Table not found"));

        Customer customer = null;
        if (request.getCustomerId() != null) {
            customer = customerRepository.findById(request.getCustomerId())
                    .orElseThrow(() -> new ApiException("Customer not found"));
        }

        LocalDate date = parseDate(request.getReservationDate());
        LocalTime time = parseTime(request.getReservationTime());
        if (LocalDateTime.of(date, time).isBefore(LocalDateTime.now(BUSINESS_ZONE))) {
            throw new ApiException("Reservation date/time must be in the future");
        }

        Store store = reservationStore(table, request.getStoreId());
        int gracePeriodMinutes = settingsService.getReservationGracePeriodMinutes();
        assertNoConflict(table.getId(), date, time, gracePeriodMinutes, null);
        Reservation reservation = new Reservation();
        reservation.setTable(table);
        reservation.setStore(store);
        reservation.setCustomer(customer);
        reservation.setCustomerName(request.getCustomerName());
        reservation.setCustomerPhone(request.getCustomerPhone());
        reservation.setReservationDate(date);
        reservation.setReservationTime(time);
        reservation.setGuestCount(request.getGuestCount());
        reservation.setNotes(request.getNotes());
        reservation.setStatus("CONFIRMED");
        reservation.setCreatedBy(currentUser());
        reservation.setConfirmedAt(Instant.now());

        Reservation saved = reservationRepository.save(reservation);
        return toResponse(saved, gracePeriodMinutes);
    }

    @Transactional(readOnly = true)
    public List<ReservationDtos.ReservationResponse> list(String status, String scope, String search, Long storeFilter) {
        int gracePeriodMinutes = settingsService.getReservationGracePeriodMinutes();
        LocalDate today = LocalDate.now(BUSINESS_ZONE);
        LocalDate dateFrom = null;
        LocalDate dateTo = null;
        if ("today".equalsIgnoreCase(scope)) {
            dateFrom = today;
            dateTo = today;
        } else if ("upcoming".equalsIgnoreCase(scope)) {
            dateFrom = today;
        }
        String normalizedSearch = (search == null || search.isBlank()) ? null : "%" + search.trim().toLowerCase() + "%";
        List<Reservation> rows = reservationRepository.search(
                (status == null || status.isBlank()) ? null : status.toUpperCase(),
                dateFrom, dateTo, normalizedSearch);
        if (storeScope != null) {
            // the caller's stores by default (AUDIT: all, the excess logged); an owner / all-stores caller may filter; no store = owners and managers
            StoreScopeGuard.ListScope listScope = storeScope.listScope(storeFilter, "reservation");
            rows = storeScope.filterRows(listScope, rows, r -> r.getStore() == null ? null : r.getStore().getId());
            rows = storeScope.hideUnassigned(rows, r -> r.getStore() == null ? null : r.getStore().getId());
        } else if (storeFilter != null) {
            rows = rows.stream().filter(r -> r.getStore() != null && storeFilter.equals(r.getStore().getId())).toList();
        }
        return rows.stream()
                .map(r -> toResponse(r, gracePeriodMinutes))
                .toList();
    }

    @Transactional(readOnly = true)
    public ReservationDtos.ReservationResponse getById(Long id) {
        return toResponse(requireReservation(id), settingsService.getReservationGracePeriodMinutes());
    }

    @Transactional
    public ReservationDtos.ReservationResponse arrive(Long id) {
        Reservation reservation = requireReservation(id);
        requireStatus(reservation, "CONFIRMED", "arrive");
        reservation.setStatus("ARRIVED");
        reservation.setArrivedAt(Instant.now());
        return toResponse(reservationRepository.save(reservation), settingsService.getReservationGracePeriodMinutes());
    }

    @Transactional
    public ReservationDtos.ReservationResponse seat(Long id) {
        Reservation reservation = requireReservation(id);
        requireStatus(reservation, "ARRIVED", "seat");
        reservation.setStatus("SEATED");
        reservation.setSeatedAt(Instant.now());
        return toResponse(reservationRepository.save(reservation), settingsService.getReservationGracePeriodMinutes());
    }

    @Transactional
    public ReservationDtos.ReservationResponse complete(Long id) {
        Reservation reservation = requireReservation(id);
        requireStatus(reservation, "SEATED", "complete");
        reservation.setStatus("COMPLETED");
        reservation.setCompletedAt(Instant.now());
        return toResponse(reservationRepository.save(reservation), settingsService.getReservationGracePeriodMinutes());
    }

    @Transactional
    public ReservationDtos.ReservationResponse cancel(Long id) {
        Reservation reservation = requireReservation(id);
        requireStatus(reservation, "CONFIRMED", "cancel");
        reservation.setStatus("CANCELLED");
        reservation.setCancelledAt(Instant.now());
        return toResponse(reservationRepository.save(reservation), settingsService.getReservationGracePeriodMinutes());
    }

    @Transactional
    public ReservationDtos.ReservationResponse markNoShow(Long id) {
        Reservation reservation = requireReservation(id);
        requireStatus(reservation, "CONFIRMED", "mark as no-show");
        int gracePeriodMinutes = settingsService.getReservationGracePeriodMinutes();
        Instant graceExpiresAt = graceExpiresAt(reservation, gracePeriodMinutes);
        if (Instant.now().isBefore(graceExpiresAt)) {
            throw new ApiException("This reservation's grace period has not expired yet");
        }
        reservation.setStatus("NO_SHOW");
        reservation.setNoShowAt(Instant.now());
        return toResponse(reservationRepository.save(reservation), gracePeriodMinutes);
    }

    // ── Internal helpers ──────────────────────────────────────────────

    private void assertNoConflict(Long tableId, LocalDate date, LocalTime time, int gracePeriodMinutes,
            Long excludeReservationId) {
        List<Reservation> existing = reservationRepository.findActiveByTableAndDate(tableId, date, ACTIVE_STATUSES);
        for (Reservation other : existing) {
            if (excludeReservationId != null && excludeReservationId.equals(other.getId())) {
                continue;
            }
            long minutesApart = Math.abs(java.time.Duration.between(other.getReservationTime(), time).toMinutes());
            if (minutesApart < gracePeriodMinutes) {
                throw new ResponseStatusException(HttpStatus.CONFLICT,
                        "This table is no longer available for the selected time.");
            }
        }
    }

    private void requireStatus(Reservation reservation, String requiredStatus, String actionDescription) {
        if (!requiredStatus.equals(reservation.getStatus())) {
            throw new ApiException("Cannot " + actionDescription + " a reservation with status "
                    + reservation.getStatus());
        }
    }

    private Reservation requireReservation(Long id) {
        Reservation reservation = reservationRepository.findById(id)
                .orElseThrow(() -> new ApiException("Reservation not found"));
        if (storeScope != null) {
            storeScope.authorizeTicket(reservation.getStore() == null ? null : reservation.getStore().getId(), "reservation " + id);
        }
        return reservation;
    }

    /**
     * The store of a new reservation: its table's store - the caller must be allowed to use it (AUDIT logs, ENFORCE 403) and a different
     * store sent with it is a 400. A table with no store: the store sent (authorized), else the caller's own, else none.
     */
    private Store reservationStore(RestaurantTable table, Long sentStoreId) {
        if (table.getStore() != null) {
            if (sentStoreId != null && !sentStoreId.equals(table.getStore().getId())) {
                throw new ApiException("A reservation must be in the same store as its table");
            }
            if (storeScope != null) {
                storeScope.authorize(table.getStore().getId(), "table " + table.getId());
            }
            return table.getStore();
        }
        return storeScope == null ? null : storeScope.storeForNewTicket(sentStoreId, "reservation");
    }

    private User currentUser() {
        return userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null);
    }

    private Instant graceExpiresAt(Reservation reservation, int gracePeriodMinutes) {
        LocalDateTime reservedFor = LocalDateTime.of(reservation.getReservationDate(), reservation.getReservationTime());
        return reservedFor.plusMinutes(gracePeriodMinutes).atZone(BUSINESS_ZONE).toInstant();
    }

    private LocalDate parseDate(String value) {
        try {
            return LocalDate.parse(value);
        } catch (Exception e) {
            throw new ApiException("Invalid reservation date");
        }
    }

    private LocalTime parseTime(String value) {
        try {
            return LocalTime.parse(value, DateTimeFormatter.ofPattern("H:mm"));
        } catch (Exception e) {
            throw new ApiException("Invalid reservation time");
        }
    }

    private ReservationDtos.ReservationResponse toResponse(Reservation r, int gracePeriodMinutes) {
        ReservationDtos.ReservationResponse resp = new ReservationDtos.ReservationResponse();
        resp.setId(r.getId());
        resp.setTableId(r.getTable() == null ? null : r.getTable().getId());
        resp.setTableNumber(r.getTable() == null ? null : r.getTable().getTableNumber());
        resp.setTableDisplayName(r.getTable() == null ? null : r.getTable().getDisplayName());
        resp.setStoreId(r.getStore() == null ? null : r.getStore().getId());
        resp.setStoreName(r.getStore() == null ? null : r.getStore().getName());
        resp.setCustomerId(r.getCustomer() == null ? null : r.getCustomer().getId());
        resp.setCustomerName(r.getCustomerName());
        resp.setCustomerPhone(r.getCustomerPhone());
        resp.setReservationDate(r.getReservationDate() == null ? null : r.getReservationDate().toString());
        resp.setReservationTime(r.getReservationTime() == null ? null : r.getReservationTime().toString());
        resp.setGuestCount(r.getGuestCount());
        resp.setStatus(r.getStatus());
        resp.setNotes(r.getNotes());
        resp.setCreatedByName(r.getCreatedBy() == null ? null : r.getCreatedBy().getFullName());
        resp.setCreatedAt(r.getCreatedAt() == null ? null : r.getCreatedAt().toString());
        resp.setConfirmedAt(r.getConfirmedAt() == null ? null : r.getConfirmedAt().toString());
        resp.setArrivedAt(r.getArrivedAt() == null ? null : r.getArrivedAt().toString());
        resp.setSeatedAt(r.getSeatedAt() == null ? null : r.getSeatedAt().toString());
        resp.setCompletedAt(r.getCompletedAt() == null ? null : r.getCompletedAt().toString());
        resp.setCancelledAt(r.getCancelledAt() == null ? null : r.getCancelledAt().toString());
        resp.setNoShowAt(r.getNoShowAt() == null ? null : r.getNoShowAt().toString());

        Instant graceExpiresAt = graceExpiresAt(r, gracePeriodMinutes);
        resp.setGraceExpiresAt(graceExpiresAt.toString());
        resp.setLate("CONFIRMED".equals(r.getStatus()) && Instant.now().isAfter(graceExpiresAt));
        return resp;
    }
}
