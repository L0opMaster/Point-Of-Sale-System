package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.DepartmentDtos;
import com.kaknnea.pos.service.DepartmentService;
import jakarta.validation.Valid;
import java.util.List;
import lombok.RequiredArgsConstructor;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

/** The department list the employee form picks from. Anyone who can see employees can read it; adding one needs settings or user management. */
@RestController
@RequestMapping("/api/departments")
@RequiredArgsConstructor
public class DepartmentController {

    private static final String READ_ACCESS =
            "hasAnyAuthority('PERM_HR_EMPLOYEES_VIEW', 'PERM_HR_DEPARTMENTS_MANAGE')";
    private static final String WRITE_ACCESS = "hasAnyAuthority('PERM_HR_DEPARTMENTS_MANAGE')";

    private final DepartmentService service;

    /** The active departments, A-Z. */
    @GetMapping
    @PreAuthorize(READ_ACCESS)
    public List<DepartmentDtos.DepartmentResponse> list() {
        return service.listActive();
    }

    @PostMapping
    @PreAuthorize(WRITE_ACCESS)
    public DepartmentDtos.DepartmentResponse create(@Valid @RequestBody DepartmentDtos.DepartmentRequest request) {
        return service.create(request);
    }
}
