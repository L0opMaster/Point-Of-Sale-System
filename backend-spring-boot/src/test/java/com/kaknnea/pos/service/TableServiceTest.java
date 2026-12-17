package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.RestaurantTable;
import com.kaknnea.pos.dto.TableDtos;
import com.kaknnea.pos.repository.TableRepository;
import com.kaknnea.pos.repository.UserRepository;
import java.util.Optional;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.*;

@ExtendWith(MockitoExtension.class)
class TableServiceTest {

    @Mock
    private TableRepository tableRepository;
    @Mock
    private AuditService auditService;
    @Mock
    private UserRepository userRepository;

    private TableService tableService;

    @BeforeEach
    void setUp() {
        tableService = new TableService(tableRepository, auditService, userRepository);
        lenient().when(userRepository.findByEmail(any())).thenReturn(Optional.empty());
        lenient().when(tableRepository.save(any(RestaurantTable.class))).thenAnswer(inv -> inv.getArgument(0));
    }

    private RestaurantTable table(Long id) {
        RestaurantTable table = new RestaurantTable();
        table.setId(id);
        table.setTableNumber("T05");
        return table;
    }

    @Test
    void getOrCreateQrToken_generatesTokenOnFirstCall() {
        RestaurantTable table = table(15L);
        when(tableRepository.findById(15L)).thenReturn(Optional.of(table));
        when(tableRepository.existsByQrToken(anyString())).thenReturn(false);

        TableDtos.TableQrTokenResponse response = tableService.getOrCreateQrToken(15L);

        assertNotNull(response.getQrToken());
        assertFalse(response.getQrToken().isBlank());
        assertEquals(15L, response.getTableId());
    }

    @Test
    void getOrCreateQrToken_returnsSameTokenOnSubsequentCalls() {
        RestaurantTable table = table(15L);
        table.setQrToken("EXISTING123");
        when(tableRepository.findById(15L)).thenReturn(Optional.of(table));

        TableDtos.TableQrTokenResponse response = tableService.getOrCreateQrToken(15L);

        assertEquals("EXISTING123", response.getQrToken());
        verify(tableRepository, never()).save(any());
    }

    @Test
    void regenerateQrToken_replacesExistingToken() {
        RestaurantTable table = table(15L);
        table.setQrToken("OLD-TOKEN");
        when(tableRepository.findById(15L)).thenReturn(Optional.of(table));
        when(tableRepository.existsByQrToken(anyString())).thenReturn(false);

        TableDtos.TableQrTokenResponse response = tableService.regenerateQrToken(15L);

        assertNotEquals("OLD-TOKEN", response.getQrToken());
        verify(tableRepository).save(table);
    }

    @Test
    void getOrCreateQrToken_retriesOnCollision() {
        RestaurantTable table = table(15L);
        when(tableRepository.findById(15L)).thenReturn(Optional.of(table));
        // First generated token collides, second is free.
        when(tableRepository.existsByQrToken(anyString())).thenReturn(true, false);

        TableDtos.TableQrTokenResponse response = tableService.getOrCreateQrToken(15L);

        assertNotNull(response.getQrToken());
        verify(tableRepository, times(2)).existsByQrToken(anyString());
    }

    // ── update: renaming ──

    private TableDtos.TableUpdateRequest update(String tableNumber) {
        TableDtos.TableUpdateRequest request = new TableDtos.TableUpdateRequest();
        request.setTableNumber(tableNumber);
        return request;
    }

    @Test
    void update_renamesTheTable() {
        RestaurantTable table = table(1L);
        when(tableRepository.findById(1L)).thenReturn(Optional.of(table));
        // numbers are unique per store; this table has none, so the check is among the tables without a store
        when(tableRepository.findUnassignedByTableNumber("A1")).thenReturn(java.util.List.of());

        TableDtos.TableResponse response = tableService.update(1L, update("  A1  "));

        assertEquals("A1", table.getTableNumber(), "trimmed");
        assertEquals("A1", response.getTableNumber());
    }

    @Test
    void update_withoutATableNumber_leavesItAlone() {
        RestaurantTable table = table(1L);
        when(tableRepository.findById(1L)).thenReturn(Optional.of(table));

        tableService.update(1L, update(null));

        assertEquals("T05", table.getTableNumber());
        verify(tableRepository, never()).findUnassignedByTableNumber(anyString());
    }

    @Test
    void update_refusesANumberAnotherTableAlreadyHas() {
        RestaurantTable table = table(1L);
        RestaurantTable other = table(2L);
        other.setTableNumber("A1");
        when(tableRepository.findById(1L)).thenReturn(Optional.of(table));
        when(tableRepository.findUnassignedByTableNumber("A1")).thenReturn(java.util.List.of(other));

        assertThrows(com.kaknnea.pos.exception.ApiException.class,
                () -> tableService.update(1L, update("A1")));

        assertEquals("T05", table.getTableNumber());
        verify(tableRepository, never()).save(any(RestaurantTable.class));
    }

    @Test
    void update_savingItsOwnNumberAgainIsFine() {
        RestaurantTable table = table(1L);
        when(tableRepository.findById(1L)).thenReturn(Optional.of(table));

        tableService.update(1L, update("T05"));

        assertEquals("T05", table.getTableNumber());
        verify(tableRepository, never()).findUnassignedByTableNumber(anyString());
    }

    @Test
    void update_refusesABlankNumber() {
        RestaurantTable table = table(1L);
        when(tableRepository.findById(1L)).thenReturn(Optional.of(table));

        assertThrows(com.kaknnea.pos.exception.ApiException.class,
                () -> tableService.update(1L, update("   ")));

        assertEquals("T05", table.getTableNumber());
    }
}
