package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyCollection;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.lenient;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.kaknnea.pos.domain.Device;
import com.kaknnea.pos.domain.Register;
import com.kaknnea.pos.domain.Shift;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.dto.DeviceDtos;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.repository.RegisterRepository;
import com.kaknnea.pos.repository.ShiftRepository;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.security.DeviceContextFilter;
import com.kaknnea.pos.security.StoreAccessService;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.web.context.request.RequestContextHolder;
import org.springframework.web.context.request.ServletRequestAttributes;

@ExtendWith(MockitoExtension.class)
class DeviceServiceCreateDeleteTest {

    @Mock private DeviceRepository deviceRepository;
    @Mock private RegisterRepository registerRepository;
    @Mock private ShiftRepository shiftRepository;
    @Mock private UserRepository userRepository;
    @Mock private AuditService auditService;
    @Mock private StoreAccessService storeAccessService;
    @Mock private StoreRepository storeRepository;

    private DeviceService service;

    @BeforeEach
    void setUp() {
        service = new DeviceService(deviceRepository, registerRepository, shiftRepository, userRepository, auditService,
                storeAccessService, storeRepository);
        lenient().when(userRepository.findByEmail(any())).thenReturn(Optional.empty());
        lenient().when(shiftRepository.findByRegisterIdAndStatusIn(anyLong(), anyCollection())).thenReturn(List.of());
        lenient().when(deviceRepository.saveAndFlush(any(Device.class))).thenAnswer(i -> {
            Device d = i.getArgument(0);
            if (d.getId() == null) d.setId(42L);
            return d;
        });
    }

    @AfterEach
    void clearRequest() {
        RequestContextHolder.resetRequestAttributes();
    }

    @Test
    void createAutoGeneratesTerminalIdAndBindsRegister() {
        Store store = new Store();
        store.setId(1L);
        store.setName("Main Store");
        Register register = new Register();
        register.setId(5L);
        register.setCode("REG-1");
        register.setName("Counter 1");
        register.setStore(store);
        register.setActive(true);

        when(storeAccessService.hasAllStoresAccess()).thenReturn(true);
        when(registerRepository.findById(5L)).thenReturn(Optional.of(register));
        when(deviceRepository.findByTerminalId(any())).thenReturn(Optional.empty());
        when(deviceRepository.findByRegisterId(5L)).thenReturn(Optional.empty());

        DeviceDtos.CreateDeviceRequest req = new DeviceDtos.CreateDeviceRequest();
        req.setName("Front Counter");
        req.setRegisterId(5L);

        DeviceDtos.DeviceResponse out = service.create(req);
        assertEquals("Front Counter", out.getName());
        assertNotNull(out.getTerminalId());
        assertTrue(out.getTerminalId().startsWith("POS-"));
        assertEquals("REG-1", out.getRegister().getCode());
        verify(auditService).log(any(), eq("DEVICE_CREATE"), eq("Device"), eq("42"), any(), any());
    }

    @Test
    void deleteRejectsOwnDeviceAndActiveShift_andDeletesIdleDevice() {
        Store store = new Store();
        store.setId(1L);
        Register register = new Register();
        register.setId(5L);
        register.setCode("REG-1");
        register.setStore(store);

        Device d = new Device();
        d.setId(10L);
        d.setTerminalId("POS-10");
        d.setName("Counter");
        d.setRegister(register);

        when(deviceRepository.findById(10L)).thenReturn(Optional.of(d));
        when(storeAccessService.hasAllStoresAccess()).thenReturn(true);

        MockHttpServletRequest request = new MockHttpServletRequest();
        request.setAttribute(DeviceContextFilter.TERMINAL_ATTRIBUTE, "POS-10");
        RequestContextHolder.setRequestAttributes(new ServletRequestAttributes(request));
        assertThrows(ApiException.class, () -> service.delete(10L));

        RequestContextHolder.resetRequestAttributes();
        when(shiftRepository.findByRegisterIdAndStatusIn(5L, ShiftResolver.ACTIVE_STATUSES))
                .thenReturn(List.of(new Shift()));
        assertThrows(ApiException.class, () -> service.delete(10L));

        when(shiftRepository.findByRegisterIdAndStatusIn(5L, ShiftResolver.ACTIVE_STATUSES))
                .thenReturn(List.of());
        service.delete(10L);
        verify(deviceRepository).delete(d);
        verify(deviceRepository).flush();
        verify(auditService).log(any(), eq("DEVICE_DELETE"), eq("Device"), eq("10"), any(), any());
    }
}
