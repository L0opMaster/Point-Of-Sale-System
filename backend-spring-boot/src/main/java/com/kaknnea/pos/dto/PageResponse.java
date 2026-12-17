package com.kaknnea.pos.dto;

import java.util.List;
import org.springframework.data.domain.Page;

/**
 * Standardized pagination envelope returned by paginated GET list/search endpoints
 * whenever {@code page} is supplied as a query parameter.
 */
public record PageResponse<T>(
        List<T> items,
        int page,
        int size,
        long totalElements,
        int totalPages,
        boolean hasNext,
        boolean hasPrevious
) {
    public static <T> PageResponse<T> from(Page<T> springPage) {
        return new PageResponse<>(
                springPage.getContent(),
                springPage.getNumber(),
                springPage.getSize(),
                springPage.getTotalElements(),
                springPage.getTotalPages(),
                springPage.hasNext(),
                springPage.hasPrevious()
        );
    }

    /** Slices an already-filtered list into a standardized PageResponse (1-based index starts at page * size + 1). */
    public static <T> PageResponse<T> slice(List<T> all, int rawPage, int rawSize) {
        int page = Math.max(0, rawPage);
        int size = Math.min(Math.max(1, rawSize), 200);
        int total = all.size();
        int totalPages = total == 0 ? 0 : (int) Math.ceil((double) total / size);
        int from = Math.min(page * size, total);
        int to = Math.min(from + size, total);
        List<T> slice = all.subList(from, to);
        return new PageResponse<>(
                List.copyOf(slice),
                page,
                size,
                total,
                totalPages,
                page + 1 < totalPages,
                page > 0 && totalPages > 0
        );
    }
}
