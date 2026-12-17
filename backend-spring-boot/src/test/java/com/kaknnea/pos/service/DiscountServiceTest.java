package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.kaknnea.pos.domain.Discount;
import com.kaknnea.pos.dto.DiscountDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.DiscountRepository;
import java.math.BigDecimal;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

@ExtendWith(MockitoExtension.class)
class DiscountServiceTest {

    @Mock
    private DiscountRepository discountRepository;

    private DiscountService service;

    @BeforeEach
    void setUp() {
        service = new DiscountService(discountRepository);
    }

    private DiscountDtos.DiscountRequest request(String nameEn, String type, String value) {
        DiscountDtos.DiscountRequest request = new DiscountDtos.DiscountRequest();
        request.setNameEn(nameEn);
        request.setNameKm(" ឈ្មោះ ");
        request.setDiscountType(type);
        request.setDiscountValue(new BigDecimal(value));
        request.setActive(true);
        return request;
    }

    @Test
    void list_returnsEveryDiscountRegardlessOfActiveFlag() {
        Discount active = new Discount();
        active.setId(1L);
        active.setNameEn("Staff discount");
        active.setActive(true);
        Discount inactive = new Discount();
        inactive.setId(2L);
        inactive.setNameEn("Old promo");
        inactive.setActive(false);
        when(discountRepository.findAllByOrderByNameEnAsc()).thenReturn(List.of(active, inactive));

        List<DiscountDtos.DiscountResponse> result = service.list();

        assertEquals(2, result.size());
        assertFalse(result.get(1).isActive());
    }

    @Test
    void create_percentType_savesTrimmedFieldsAndReturnsResponse() {
        when(discountRepository.save(any(Discount.class))).thenAnswer(inv -> {
            Discount d = inv.getArgument(0);
            d.setId(10L);
            return d;
        });

        DiscountDtos.DiscountResponse response =
                service.create(request("  10% off  ".trim(), "PERCENT", "10.00"));

        ArgumentCaptor<Discount> captor = ArgumentCaptor.forClass(Discount.class);
        verify(discountRepository).save(captor.capture());
        assertEquals("10% off", captor.getValue().getNameEn());
        assertEquals("ឈ្មោះ", captor.getValue().getNameKm());
        assertEquals("PERCENT", captor.getValue().getDiscountType());
        assertEquals(new BigDecimal("10.00"), captor.getValue().getDiscountValue());
        assertEquals(10L, response.getId());
    }

    @Test
    void update_existingDiscount_appliesEveryField() {
        Discount existing = new Discount();
        existing.setId(5L);
        existing.setNameEn("Old name");
        existing.setDiscountType("FIXED");
        existing.setDiscountValue(new BigDecimal("1.00"));
        when(discountRepository.findById(5L)).thenReturn(Optional.of(existing));
        when(discountRepository.save(any(Discount.class))).thenAnswer(inv -> inv.getArgument(0));

        DiscountDtos.DiscountResponse response = service.update(5L, request("New name", "PERCENT", "15.00"));

        assertEquals("New name", response.getNameEn());
        assertEquals("PERCENT", response.getDiscountType());
        assertEquals(new BigDecimal("15.00"), response.getDiscountValue());
    }

    @Test
    void update_unknownId_throwsAndNeverSaves() {
        when(discountRepository.findById(99L)).thenReturn(Optional.empty());

        assertThrows(ApiException.class, () -> service.update(99L, request("X", "FIXED", "1.00")));

        verify(discountRepository, never()).save(any());
    }

    @Test
    void delete_existingDiscount_removesTheRow() {
        Discount existing = new Discount();
        existing.setId(7L);
        when(discountRepository.findById(7L)).thenReturn(Optional.of(existing));

        service.delete(7L);

        verify(discountRepository).delete(existing);
    }

    @Test
    void delete_unknownId_throwsAndNeverDeletes() {
        when(discountRepository.findById(42L)).thenReturn(Optional.empty());

        assertThrows(ApiException.class, () -> service.delete(42L));

        verify(discountRepository, never()).delete(any());
    }
}
