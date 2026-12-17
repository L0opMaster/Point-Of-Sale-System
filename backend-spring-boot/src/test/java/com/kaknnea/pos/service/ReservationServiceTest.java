package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Reservation;
import com.kaknnea.pos.domain.RestaurantTable;
import com.kaknnea.pos.dto.ReservationDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.CustomerRepository;
import com.kaknnea.pos.repository.ReservationRepository;
import com.kaknnea.pos.repository.TableRepository;
import com.kaknnea.pos.repository.UserRepository;
import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.LocalTime;
import java.time.ZoneId;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.web.server.ResponseStatusException;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.*;

@ExtendWith(MockitoExtension.class)
class ReservationServiceTest {

    @Mock
    private ReservationRepository reservationRepository;
    @Mock
    private TableRepository tableRepository;
    @Mock
    private CustomerRepository customerRepository;
    @Mock
    private UserRepository userRepository;
    @Mock
    private SettingsService settingsService;

    private ReservationService reservationService;

    private final LocalDate FUTURE_DATE = LocalDate.now().plusDays(30);

    @BeforeEach
    void setUp() {
        reservationService = new ReservationService(reservationRepository, tableRepository, customerRepository,
                userRepository, settingsService);

        lenient().when(settingsService.getReservationGracePeriodMinutes()).thenReturn(15);
        lenient().when(reservationRepository.save(any(Reservation.class))).thenAnswer(invocation -> {
            Reservation r = invocation.getArgument(0);
            if (r.getId() == null) {
                r.setId(1L);
            }
            return r;
        });
    }

    private RestaurantTable table() {
        RestaurantTable table = new RestaurantTable();
        table.setId(5L);
        table.setTableNumber("T05");
        table.setDisplayName("Table 5");
        return table;
    }

    private ReservationDtos.CreateRequest request(String time) {
        ReservationDtos.CreateRequest req = new ReservationDtos.CreateRequest();
        req.setTableId(5L);
        req.setCustomerName("John");
        req.setCustomerPhone("012345678");
        req.setReservationDate(FUTURE_DATE.toString());
        req.setReservationTime(time);
        req.setGuestCount(4);
        return req;
    }

    private static LocalDateTime businessNow() {
        return LocalDateTime.now(ZoneId.of("Asia/Phnom_Penh")).withSecond(0).withNano(0);
    }

    /**
     * Date and time both come from the same instant, so an offset that crosses
     * midnight (e.g. 23:58 + 5 min) lands on the next day instead of wrapping
     * back to 00:03 of the current day.
     */
    private Reservation reservationAt(LocalDateTime when) {
        Reservation r = existingReservation("CONFIRMED", when.toLocalTime().toString());
        r.setReservationDate(when.toLocalDate());
        return r;
    }

    private Reservation existingReservation(String status, String time) {
        Reservation r = new Reservation();
        r.setId(9L);
        r.setTable(table());
        r.setStatus(status);
        r.setReservationDate(FUTURE_DATE);
        r.setReservationTime(LocalTime.parse(time));
        r.setGuestCount(2);
        return r;
    }

    @Test
    void create_succeedsWhenTableAvailable() {
        when(tableRepository.findById(5L)).thenReturn(Optional.of(table()));
        when(reservationRepository.findActiveByTableAndDate(eq(5L), eq(FUTURE_DATE), any()))
                .thenReturn(List.of());

        ReservationDtos.ReservationResponse response = reservationService.create(request("19:00"));

        assertEquals("CONFIRMED", response.getStatus());
        assertEquals("T05", response.getTableNumber());
        assertNotNull(response.getGraceExpiresAt());
        assertFalse(response.isLate());
    }

    @Test
    void create_rejectsConflictWithinGracePeriodWindow() {
        when(tableRepository.findById(5L)).thenReturn(Optional.of(table()));
        when(reservationRepository.findActiveByTableAndDate(eq(5L), eq(FUTURE_DATE), any()))
                .thenReturn(List.of(existingReservation("CONFIRMED", "19:00")));

        // 19:10 is only 10 minutes after an existing 19:00 reservation — inside the 15-minute grace window.
        ResponseStatusException ex = assertThrows(ResponseStatusException.class,
                () -> reservationService.create(request("19:10")));
        assertTrue(ex.getReason().contains("no longer available"));
    }

    @Test
    void create_allowsReservationOutsideGracePeriodWindow() {
        when(tableRepository.findById(5L)).thenReturn(Optional.of(table()));
        when(reservationRepository.findActiveByTableAndDate(eq(5L), eq(FUTURE_DATE), any()))
                .thenReturn(List.of(existingReservation("CONFIRMED", "19:00")));

        // 20:00 is a full hour after the existing 19:00 reservation — outside the grace window.
        ReservationDtos.ReservationResponse response = reservationService.create(request("20:00"));
        assertEquals("CONFIRMED", response.getStatus());
    }

    @Test
    void cancel_rejectsInvalidTransitionFromArrived() {
        Reservation arrived = existingReservation("ARRIVED", "19:00");
        when(reservationRepository.findById(9L)).thenReturn(Optional.of(arrived));

        ApiException ex = assertThrows(ApiException.class, () -> reservationService.cancel(9L));
        assertTrue(ex.getMessage().contains("ARRIVED"));
    }

    @Test
    void arrive_transitionsConfirmedToArrived() {
        Reservation confirmed = existingReservation("CONFIRMED", "19:00");
        when(reservationRepository.findById(9L)).thenReturn(Optional.of(confirmed));

        ReservationDtos.ReservationResponse response = reservationService.arrive(9L);
        assertEquals("ARRIVED", response.getStatus());
    }

    @Test
    void markNoShow_rejectedBeforeGracePeriodExpires() {
        // Reservation time is 5 minutes from now — grace period (15 min) has not elapsed yet.
        Reservation confirmed = reservationAt(businessNow().plusMinutes(5));
        when(reservationRepository.findById(9L)).thenReturn(Optional.of(confirmed));

        ApiException ex = assertThrows(ApiException.class, () -> reservationService.markNoShow(9L));
        assertTrue(ex.getMessage().contains("grace period"));
    }

    @Test
    void markNoShow_allowedAfterGracePeriodExpires() {
        // Reservation was over an hour ago — well past the 15-minute grace period.
        Reservation confirmed = reservationAt(businessNow().minusHours(1));
        when(reservationRepository.findById(9L)).thenReturn(Optional.of(confirmed));

        ReservationDtos.ReservationResponse response = reservationService.markNoShow(9L);
        assertEquals("NO_SHOW", response.getStatus());
    }
}
