package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.PositionDtos;
import com.kaknnea.pos.service.PositionService;
import jakarta.validation.Valid;
import java.util.List;
import lombok.RequiredArgsConstructor;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

/** The position list the employee form picks from. Anyone who can see employees can read it; adding one needs HR_POSITIONS_MANAGE (or settings / user management). */
@RestController
@RequestMapping("/api/positions")
@RequiredArgsConstructor
public class PositionController {

    private static final String READ_ACCESS =
            "hasAnyAuthority('PERM_HR_EMPLOYEES_VIEW', 'PERM_HR_POSITIONS_MANAGE')";
    private static final String WRITE_ACCESS = "hasAnyAuthority('PERM_HR_POSITIONS_MANAGE')";

    private final PositionService service;

    /** The active positions, A-Z. */
    @GetMapping
    @PreAuthorize(READ_ACCESS)
    public List<PositionDtos.PositionResponse> list() {
        return service.listActive();
    }

    @PostMapping
    @PreAuthorize(WRITE_ACCESS)
    public PositionDtos.PositionResponse create(@Valid @RequestBody PositionDtos.PositionRequest request) {
        return service.create(request);
    }
}
