package com.kaknnea.pos.controller;

import com.kaknnea.pos.dto.CategoryDtos;
import com.kaknnea.pos.security.AuthConstants;
import com.kaknnea.pos.service.CategoryService;
import jakarta.validation.Valid;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/categories")
public class CategoryController {
    private final CategoryService categoryService;

    public CategoryController(CategoryService categoryService) {
        this.categoryService = categoryService;
    }

    @GetMapping
    @PreAuthorize("hasAnyAuthority('PERM_CATALOG_CATEGORIES_VIEW', 'PERM_CATALOG_ITEMS_VIEW', 'PERM_CATALOG_ITEMS_CREATE', 'PERM_CATALOG_ITEMS_EDIT', " + AuthConstants.ANY_POS_REGISTER_AUTHORITIES + ", " + AuthConstants.ANY_REPORT_VIEW_AUTHORITIES + ")")
    public List<CategoryDtos.CategoryResponse> list() {
        return categoryService.list();
    }

    @PostMapping
    @PreAuthorize("hasAnyAuthority('PERM_CATALOG_CATEGORIES_CREATE')")
    public CategoryDtos.CategoryResponse create(@Valid @RequestBody CategoryDtos.CategoryRequest request) {
        return categoryService.create(request);
    }

    @PutMapping("/{id}")
    @PreAuthorize("hasAnyAuthority('PERM_CATALOG_CATEGORIES_EDIT')")
    public CategoryDtos.CategoryResponse update(@PathVariable Long id, @Valid @RequestBody CategoryDtos.CategoryRequest request) {
        return categoryService.update(id, request);
    }
}
