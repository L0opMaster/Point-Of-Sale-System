package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.kaknnea.pos.domain.Department;
import com.kaknnea.pos.domain.Position;
import com.kaknnea.pos.dto.DepartmentDtos;
import com.kaknnea.pos.dto.PositionDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.DepartmentRepository;
import com.kaknnea.pos.repository.PositionRepository;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

/** The department / position pick lists: unique names (case-insensitive), re-activation instead of duplicates, department link. */
class DepartmentPositionServiceTest {

    DepartmentRepository departments = mock(DepartmentRepository.class);
    PositionRepository positions = mock(PositionRepository.class);
    DepartmentService departmentService;
    PositionService positionService;

    @BeforeEach
    void setUp() {
        departmentService = new DepartmentService(departments);
        positionService = new PositionService(positions, departments);
        when(departments.save(any(Department.class))).thenAnswer(i -> i.getArgument(0));
        when(positions.save(any(Position.class))).thenAnswer(i -> i.getArgument(0));
    }

    static Department department(long id, String name, boolean active) {
        Department d = new Department();
        d.setId(id);
        d.setName(name);
        d.setActive(active);
        return d;
    }

    static Position position(long id, String title, Department department, boolean active) {
        Position p = new Position();
        p.setId(id);
        p.setTitle(title);
        p.setDepartment(department);
        p.setActive(active);
        return p;
    }

    static DepartmentDtos.DepartmentRequest deptRequest(String name) {
        DepartmentDtos.DepartmentRequest r = new DepartmentDtos.DepartmentRequest();
        r.setName(name);
        return r;
    }

    static PositionDtos.PositionRequest posRequest(String title, Long departmentId) {
        PositionDtos.PositionRequest r = new PositionDtos.PositionRequest();
        r.setTitle(title);
        r.setDepartmentId(departmentId);
        return r;
    }

    @Test
    void listActiveReturnsOnlyWhatTheRepositoryReturnsAsActive() {
        when(departments.findAllByActiveTrueOrderByNameAsc()).thenReturn(List.of(department(1, "BOH", true), department(2, "FOH", true)));
        List<DepartmentDtos.DepartmentResponse> list = departmentService.listActive();
        assertEquals(List.of("BOH", "FOH"), list.stream().map(DepartmentDtos.DepartmentResponse::getName).toList());
        verify(departments, never()).findAllByOrderByNameAsc();
    }

    @Test
    void createDepartmentTrimsAndCollapsesTheName() {
        when(departments.findByNameIgnoreCase("Front Desk")).thenReturn(Optional.empty());
        DepartmentDtos.DepartmentResponse created = departmentService.create(deptRequest("  Front   Desk "));
        assertEquals("Front Desk", created.getName());
        assertTrue(created.isActive());
    }

    @Test
    void createDepartmentRefusesAnExistingActiveName() {
        when(departments.findByNameIgnoreCase("foh")).thenReturn(Optional.of(department(1, "FOH", true)));
        ApiException e = assertThrows(ApiException.class, () -> departmentService.create(deptRequest("foh")));
        assertTrue(e.getMessage().contains("already exists"));
        verify(departments, never()).save(any());
    }

    @Test
    void createDepartmentReactivatesAnInactiveOneWithTheSameName() {
        Department hidden = department(3, "Accounting", false);
        when(departments.findByNameIgnoreCase("Accounting")).thenReturn(Optional.of(hidden));
        DepartmentDtos.DepartmentResponse created = departmentService.create(deptRequest("Accounting"));
        assertEquals(3L, created.getId());
        assertTrue(created.isActive());
    }

    @Test
    void blankDepartmentNameIsRefused() {
        assertThrows(ApiException.class, () -> departmentService.create(deptRequest("   ")));
    }

    @Test
    void updateDepartmentCannotTakeAnotherDepartmentsName() {
        when(departments.findById(2L)).thenReturn(Optional.of(department(2, "BOH", true)));
        when(departments.findByNameIgnoreCase("FOH")).thenReturn(Optional.of(department(1, "FOH", true)));
        assertThrows(ApiException.class, () -> departmentService.update(2L, deptRequest("FOH")));
    }

    @Test
    void deactivateHidesTheDepartment() {
        Department d = department(1, "FOH", true);
        when(departments.findById(1L)).thenReturn(Optional.of(d));
        departmentService.deactivate(1L);
        assertFalse(d.isActive());
    }

    @Test
    void createPositionLinksTheDepartmentAndReportsItsName() {
        when(departments.findById(1L)).thenReturn(Optional.of(department(1, "FOH", true)));
        when(positions.findByTitleIgnoreCase("Host")).thenReturn(Optional.empty());
        PositionDtos.PositionResponse created = positionService.create(posRequest("Host", 1L));
        assertEquals("Host", created.getTitle());
        assertEquals(1L, created.getDepartmentId());
        assertEquals("FOH", created.getDepartmentName());
    }

    @Test
    void aPositionMayHaveNoDepartment() {
        when(positions.findByTitleIgnoreCase("Driver")).thenReturn(Optional.empty());
        PositionDtos.PositionResponse created = positionService.create(posRequest("Driver", null));
        assertEquals(null, created.getDepartmentId());
    }

    @Test
    void createPositionWithAnUnknownDepartmentIsRefused() {
        when(departments.findById(99L)).thenReturn(Optional.empty());
        ApiException e = assertThrows(ApiException.class, () -> positionService.create(posRequest("Host", 99L)));
        assertEquals("Department not found", e.getMessage());
        verify(positions, never()).save(any());
    }

    @Test
    void createPositionRefusesAnExistingActiveTitleAndReactivatesAnInactiveOne() {
        when(positions.findByTitleIgnoreCase("cashier")).thenReturn(Optional.of(position(1, "Cashier", null, true)));
        assertThrows(ApiException.class, () -> positionService.create(posRequest("cashier", null)));

        Position hidden = position(2, "Chef", null, false);
        when(positions.findByTitleIgnoreCase("Chef")).thenReturn(Optional.of(hidden));
        PositionDtos.PositionResponse back = positionService.create(posRequest("Chef", null));
        assertEquals(2L, back.getId());
        assertTrue(back.isActive());
    }
}
