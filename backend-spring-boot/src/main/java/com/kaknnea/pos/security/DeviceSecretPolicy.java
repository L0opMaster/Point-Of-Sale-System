package com.kaknnea.pos.security;

import com.kaknnea.pos.domain.Device;
import com.kaknnea.pos.exception.CodedApiException;
import com.kaknnea.pos.repository.DeviceRepository;
import com.kaknnea.pos.service.DeviceEnrollmentService;
import com.kaknnea.pos.service.PlatformSecurityPolicyService;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

/**
 * A terminal id alone no longer signs in as a device (Master Plan phase J). At login, before the password is even looked at:
 * <ul>
 *   <li>an <b>enrolled</b> device (it holds a device secret, see {@link DeviceEnrollmentService}) must present that secret in the
 *       {@value #SECRET_HEADER} header, or the sign-in is refused with {@code 400 DEVICE_SECRET_INVALID} - someone who copied the terminal id
 *       of an enrolled POS cannot sign in "as" it;</li>
 *   <li>a device that was never enrolled signs in as before while {@code app.security.require-device-secret} is off (the default, so the
 *       satellite apps keep working until each of them enrolls); with it on, it is refused with {@code 400 DEVICE_NOT_ENROLLED} and must
 *       be enrolled with a system administrator's code first.</li>
 * </ul>
 * A sign-in without a terminal id (the admin web panel) is not a device sign-in: {@link ClientIdentityPolicy} decides whether it is allowed.
 */
@Component
public class DeviceSecretPolicy {

    public static final String SECRET_HEADER = "X-Device-Secret";
    public static final String SECRET_INVALID = "DEVICE_SECRET_INVALID";
    public static final String NOT_ENROLLED = "DEVICE_NOT_ENROLLED";

    private final DeviceRepository devices;
    private final boolean required;

    @Autowired(required = false)
    private PlatformSecurityPolicyService securityPolicyService;

    public DeviceSecretPolicy(DeviceRepository devices, @Value("${app.security.require-device-secret:false}") boolean required) {
        this.devices = devices;
        this.required = required;
    }

    /** @throws CodedApiException {@link #SECRET_INVALID} or {@link #NOT_ENROLLED} */
    public void checkLogin(String terminalId, String presentedSecret) {
        if (terminalId == null || terminalId.isBlank()) {
            return;
        }
        Device device = devices.findByTerminalId(terminalId.trim()).orElse(null);
        if (device != null && !device.isActive()) {
            // Terminated devices clear secretHash; let AuthService reject credentials / return DEVICE_TERMINATED cleanly.
            return;
        }
        if (device != null && device.isEnrolled()) {
            if (!DeviceEnrollmentService.secretMatches(device.getSecretHash(), presentedSecret)) {
                throw new CodedApiException(SECRET_INVALID, "This device could not prove its identity. Enroll it again with a system administrator's code.");
            }
            return;
        }
        boolean enforceEnrollment = securityPolicyService != null
                ? securityPolicyService.isRequireDeviceSecret()
                : required;
        if (enforceEnrollment) {
            throw new CodedApiException(NOT_ENROLLED, "This device is not enrolled. Ask a system administrator for an enrollment code.");
        }
    }
}
