package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Department;
import com.kaknnea.pos.dto.DepartmentDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.DepartmentRepository;
import java.util.List;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/** The department list the employee form picks from. Names are unique (case-insensitively); a deactivated name is re-activated, not duplicated. */
@Service
public class DepartmentService {
    private final DepartmentRepository repository;

    public DepartmentService(DepartmentRepository repository) {
        this.repository = repository;
    }

    @Transactional(readOnly = true)
    public List<DepartmentDtos.DepartmentResponse> listActive() {
        return repository.findAllByActiveTrueOrderByNameAsc().stream().map(DepartmentService::toResponse).toList();
    }

    @Transactional(readOnly = true)
    public List<DepartmentDtos.DepartmentResponse> listAll() {
        return repository.findAllByOrderByNameAsc().stream().map(DepartmentService::toResponse).toList();
    }

    @Transactional(readOnly = true)
    public DepartmentDtos.DepartmentResponse get(Long id) {
        return toResponse(find(id));
    }

    @Transactional
    public DepartmentDtos.DepartmentResponse create(DepartmentDtos.DepartmentRequest request) {
        String name = clean(request.getName());
        if (name.isEmpty()) {
            throw new ApiException("Department name is required");
        }
        Department existing = repository.findByNameIgnoreCase(name).orElse(null);
        if (existing != null) {
            if (existing.isActive()) {
                throw new ApiException("Department already exists: " + existing.getName());
            }
            apply(existing, request, name);
            existing.setActive(true);
            return toResponse(repository.save(existing));
        }
        Department department = new Department();
        apply(department, request, name);
        return toResponse(repository.save(department));
    }

    @Transactional
    public DepartmentDtos.DepartmentResponse update(Long id, DepartmentDtos.DepartmentRequest request) {
        Department department = find(id);
        String name = clean(request.getName());
        if (name.isEmpty()) {
            throw new ApiException("Department name is required");
        }
        repository.findByNameIgnoreCase(name).filter(other -> !other.getId().equals(id)).ifPresent(other -> {
            throw new ApiException("Department already exists: " + other.getName());
        });
        apply(department, request, name);
        return toResponse(repository.save(department));
    }

    /** Hides the department from the pick list; employees that already carry its name keep it. */
    @Transactional
    public void deactivate(Long id) {
        Department department = find(id);
        department.setActive(false);
        repository.save(department);
    }

    private Department find(Long id) {
        return repository.findById(id).orElseThrow(() -> new ApiException("Department not found"));
    }

    private static void apply(Department department, DepartmentDtos.DepartmentRequest request, String name) {
        department.setName(name);
        department.setCode(blankToNull(request.getCode()));
        department.setDescription(blankToNull(request.getDescription()));
    }

    static String clean(String value) {
        return value == null ? "" : value.trim().replaceAll("\\s+", " ");
    }

    static String blankToNull(String value) {
        String cleaned = clean(value);
        return cleaned.isEmpty() ? null : cleaned;
    }

    static DepartmentDtos.DepartmentResponse toResponse(Department department) {
        DepartmentDtos.DepartmentResponse response = new DepartmentDtos.DepartmentResponse();
        response.setId(department.getId());
        response.setName(department.getName());
        response.setCode(department.getCode());
        response.setDescription(department.getDescription());
        response.setActive(department.isActive());
        return response;
    }
}
