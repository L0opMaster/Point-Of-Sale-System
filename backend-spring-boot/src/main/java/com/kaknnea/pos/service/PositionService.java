package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Department;
import com.kaknnea.pos.domain.Position;
import com.kaknnea.pos.dto.PositionDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.DepartmentRepository;
import com.kaknnea.pos.repository.PositionRepository;
import java.util.List;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/** The position list the employee form picks from. Titles are unique (case-insensitively); a deactivated title is re-activated, not duplicated. */
@Service
public class PositionService {
    private final PositionRepository repository;
    private final DepartmentRepository departments;

    public PositionService(PositionRepository repository, DepartmentRepository departments) {
        this.repository = repository;
        this.departments = departments;
    }

    @Transactional(readOnly = true)
    public List<PositionDtos.PositionResponse> listActive() {
        return repository.findAllByActiveTrueOrderByTitleAsc().stream().map(PositionService::toResponse).toList();
    }

    @Transactional(readOnly = true)
    public List<PositionDtos.PositionResponse> listAll() {
        return repository.findAllByOrderByTitleAsc().stream().map(PositionService::toResponse).toList();
    }

    @Transactional(readOnly = true)
    public PositionDtos.PositionResponse get(Long id) {
        return toResponse(find(id));
    }

    @Transactional
    public PositionDtos.PositionResponse create(PositionDtos.PositionRequest request) {
        String title = DepartmentService.clean(request.getTitle());
        if (title.isEmpty()) {
            throw new ApiException("Position title is required");
        }
        Department department = department(request.getDepartmentId());
        Position existing = repository.findByTitleIgnoreCase(title).orElse(null);
        if (existing != null) {
            if (existing.isActive()) {
                throw new ApiException("Position already exists: " + existing.getTitle());
            }
            apply(existing, request, title, department);
            existing.setActive(true);
            return toResponse(repository.save(existing));
        }
        Position position = new Position();
        apply(position, request, title, department);
        return toResponse(repository.save(position));
    }

    @Transactional
    public PositionDtos.PositionResponse update(Long id, PositionDtos.PositionRequest request) {
        Position position = find(id);
        String title = DepartmentService.clean(request.getTitle());
        if (title.isEmpty()) {
            throw new ApiException("Position title is required");
        }
        repository.findByTitleIgnoreCase(title).filter(other -> !other.getId().equals(id)).ifPresent(other -> {
            throw new ApiException("Position already exists: " + other.getTitle());
        });
        apply(position, request, title, department(request.getDepartmentId()));
        return toResponse(repository.save(position));
    }

    /** Hides the position from the pick list; employees that already carry its title keep it. */
    @Transactional
    public void deactivate(Long id) {
        Position position = find(id);
        position.setActive(false);
        repository.save(position);
    }

    private Position find(Long id) {
        return repository.findById(id).orElseThrow(() -> new ApiException("Position not found"));
    }

    private Department department(Long id) {
        return id == null ? null : departments.findById(id).orElseThrow(() -> new ApiException("Department not found"));
    }

    private static void apply(Position position, PositionDtos.PositionRequest request, String title, Department department) {
        position.setTitle(title);
        position.setCode(DepartmentService.blankToNull(request.getCode()));
        position.setDepartment(department);
        position.setDescription(DepartmentService.blankToNull(request.getDescription()));
    }

    static PositionDtos.PositionResponse toResponse(Position position) {
        PositionDtos.PositionResponse response = new PositionDtos.PositionResponse();
        response.setId(position.getId());
        response.setTitle(position.getTitle());
        response.setCode(position.getCode());
        if (position.getDepartment() != null) {
            response.setDepartmentId(position.getDepartment().getId());
            response.setDepartmentName(position.getDepartment().getName());
        }
        response.setDescription(position.getDescription());
        response.setActive(position.isActive());
        return response;
    }
}
