package com.kaknnea.pos.security;

import static org.junit.jupiter.api.Assertions.assertDoesNotThrow;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

import com.kaknnea.pos.domain.Device;
import com.kaknnea.pos.exception.CodedApiException;
import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.service.DeviceEnrollmentService;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.HexFormat;
import java.util.Optional;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

/** Database-free: which device sign-ins {@link DeviceSecretPolicy} lets through, with the secret required and not. */
@ExtendWith(MockitoExtension.class)
class DeviceSecretPolicyTest {

    @Mock private DeviceRepository devices;

    private static String sha256(String v) throws Exception {
        return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(v.getBytes(StandardCharsets.UTF_8)));
    }

    private Device device(String terminalId, String secret) throws Exception {
        Device d = new Device();
        d.setTerminalId(terminalId);
        d.setSecretHash(secret == null ? null : sha256(secret));
        when(devices.findByTerminalId(terminalId)).thenReturn(Optional.of(d));
        return d;
    }

    private static String code(Runnable r) {
        return assertThrows(CodedApiException.class, r::run).getCode();
    }

    @Test
    void anEnrolledDeviceMustPresentItsSecret_requiredOrNot() throws Exception {
        for (boolean required : new boolean[] {false, true}) {
            DeviceSecretPolicy policy = new DeviceSecretPolicy(devices, required);
            device("POS-a", "s3cret");
            assertDoesNotThrow(() -> policy.checkLogin("POS-a", "s3cret"));
            assertDoesNotThrow(() -> policy.checkLogin(" POS-a ", " s3cret "), "surrounding spaces do not matter");
            assertEquals("DEVICE_SECRET_INVALID", code(() -> policy.checkLogin("POS-a", null)));
            assertEquals("DEVICE_SECRET_INVALID", code(() -> policy.checkLogin("POS-a", "")));
            assertEquals("DEVICE_SECRET_INVALID", code(() -> policy.checkLogin("POS-a", "guess")));
        }
    }

    @Test
    void aDeviceNeverEnrolled_signsInUntilTheSecretIsRequired() throws Exception {
        device("MOBILE-b", null);
        when(devices.findByTerminalId("MOBILE-new")).thenReturn(Optional.empty());
        DeviceSecretPolicy rollout = new DeviceSecretPolicy(devices, false);
        assertDoesNotThrow(() -> rollout.checkLogin("MOBILE-b", null));
        assertDoesNotThrow(() -> rollout.checkLogin("MOBILE-new", null));

        DeviceSecretPolicy enforced = new DeviceSecretPolicy(devices, true);
        assertEquals("DEVICE_NOT_ENROLLED", code(() -> enforced.checkLogin("MOBILE-b", null)));
        assertEquals("DEVICE_NOT_ENROLLED", code(() -> enforced.checkLogin("MOBILE-new", null)));
    }

    @Test
    void aSignInWithoutATerminalIdIsNotADeviceSignIn() {
        DeviceSecretPolicy enforced = new DeviceSecretPolicy(devices, true);
        assertDoesNotThrow(() -> enforced.checkLogin(null, null));
        assertDoesNotThrow(() -> enforced.checkLogin("  ", null));
        verifyNoInteractions(devices);
    }

    @Test
    void secretMatchesComparesHashes() throws Exception {
        assertTrue(DeviceEnrollmentService.secretMatches(sha256("abc"), "abc"));
        assertFalse(DeviceEnrollmentService.secretMatches(sha256("abc"), "abd"));
        assertFalse(DeviceEnrollmentService.secretMatches(null, "abc"));
        assertFalse(DeviceEnrollmentService.secretMatches(sha256(""), ""), "an empty secret never matches");
    }

    @Test
    void aTerminatedDevicePassesToAuthServiceEvenWhenEnrollmentRequired() throws Exception {
        Device terminated = device("KITCHEN-dead", null);
        terminated.setActive(false);

        DeviceSecretPolicy enforced = new DeviceSecretPolicy(devices, true);
        assertDoesNotThrow(() -> enforced.checkLogin("KITCHEN-dead", null));
    }
}
