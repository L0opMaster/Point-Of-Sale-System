package com.kaknnea.pos.service;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.kaknnea.pos.domain.BusinessSettings;
import com.kaknnea.pos.dto.SettingsDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.BusinessSettingsRepository;
import com.kaknnea.pos.repository.CurrencySettingRepository;
import com.kaknnea.pos.repository.InvoiceSettingsRepository;
import com.kaknnea.pos.repository.PaymentMethodRepository;
import com.kaknnea.pos.repository.UserRepository;
import org.junit.jupiter.api.Test;
import org.springframework.context.ApplicationEventPublisher;

import java.util.Optional;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

class CashDrawerSettingsTest {

    private static SettingsService buildService(BusinessSettingsRepository repo) {
        return new SettingsService(
                repo,
                mock(InvoiceSettingsRepository.class),
                mock(PaymentMethodRepository.class),
                mock(CurrencySettingRepository.class),
                mock(UnitService.class),
                mock(AuditService.class),
                mock(UserRepository.class),
                new ObjectMapper(),
                mock(ApplicationEventPublisher.class)
        );
    }

    @Test
    void posSettings_defaultsCashDrawerOffAndOnPayment() {
        BusinessSettingsRepository repo = mock(BusinessSettingsRepository.class);
        when(repo.findFirstByOrderByIdAsc()).thenReturn(Optional.empty());
        when(repo.save(any(BusinessSettings.class))).thenAnswer(inv -> inv.getArgument(0));

        SettingsService service = buildService(repo);
        SettingsDtos.PosSettingsResponse resp = service.getPosSettings();

        assertFalse(resp.isCashDrawerEnabled());
        assertEquals("ON_PAYMENT", resp.getCashDrawerOpenMode());
    }

    @Test
    void updatePosSettings_updatesCashDrawerSwitchAndModeAndRejectsInvalidMode() {
        BusinessSettings existing = new BusinessSettings();
        existing.setId(1L);
        existing.setBusinessName("KAKNNEA");

        BusinessSettingsRepository repo = mock(BusinessSettingsRepository.class);
        when(repo.findFirstByOrderByIdAsc()).thenReturn(Optional.of(existing));
        when(repo.save(any(BusinessSettings.class))).thenAnswer(inv -> inv.getArgument(0));

        SettingsService service = buildService(repo);
        SettingsDtos.PosSettingsRequest req = new SettingsDtos.PosSettingsRequest();
        req.setCashDrawerEnabled(true);
        req.setCashDrawerOpenMode("on_print");

        SettingsDtos.PosSettingsResponse updated = service.updatePosSettings(req);
        assertTrue(updated.isCashDrawerEnabled());
        assertEquals("ON_PRINT", updated.getCashDrawerOpenMode());

        SettingsDtos.PosSettingsRequest bad = new SettingsDtos.PosSettingsRequest();
        bad.setCashDrawerOpenMode("ALWAYS");
        assertThrows(ApiException.class, () -> service.updatePosSettings(bad));
    }
}
