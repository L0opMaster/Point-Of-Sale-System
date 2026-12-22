package com.kaknnea.pos.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import lombok.Data;

import java.time.Instant;
import java.util.ArrayList;
import java.util.List;

public class DeviceDtos {

    @Data
    public static class CreateDeviceRequest {
        @NotBlank
        @Size(max = 120)
        private String name;
        @Size(max = 80)
        private String terminalId;
        private Long storeId;
        private Long registerId;
    }

    @Data
    public static class BindRegisterRequest {
        @NotNull
        private Long registerId;
        /**
         * Must be true to move a device that is already bound to a register of ANOTHER store.
         * Never implied; the move is audited.
         */
        private Boolean allowStoreChange = false;
    }

    @Data
    public static class RenameDeviceRequest {
        @NotBlank
        @Size(max = 120)
        private String name;
    }

    @Data
    public static class AssignStoreRequest {
        @NotNull
        private Long storeId;
    }

    @Data
    public static class RegisterSummary {
        private Long id;
        private String code;
        private String name;
        private Long storeId;
        private String storeName;
        private boolean active;
    }

    @Data
    public static class DeviceResponse {
        private Long deviceId;
        private String terminalId;
        private String name;
        private boolean active;
        /** ACTIVE, or TERMINATED once a manager revoked the device (it can no longer sign in or call the API). */
        private String status;
        /** True while the register this device holds has an open shift (or one waiting for manager approval). */
        private boolean inUse;
        /** Who signed in on this device last (the name, else the email); null when nobody has. */
        private String lastUserName;
        /** The last SIGN-IN on this device, not its last request. */
        private Instant lastSeenAt;
        /**
         * The store the device belongs to: its register's store while it holds one, else the store assigned to it (a waiter phone, a kitchen
         * screen, a terminated device). NULL when it belongs to none.
         */
        private Long storeId;
        private String storeName;
        /** NULL while the device is not bound to a register (legacy / unassigned). */
        private RegisterSummary register;
        /** True once the device holds a device secret (enrolled): its terminal id alone no longer signs in. */
        private boolean enrolled;
    }

    /** What the backend currently believes about the calling device. */
    @Data
    public static class CurrentDeviceResponse {
        private String terminalId;
        /** True when the request carries a terminal id that matches an active device. */
        private boolean knownDevice;
        private boolean bound;
        /** Super-Admin policy flag (V222): whether new unplaced tablets must wait for branch assignment. */
        private boolean requireDevicePlacement = false;
        /** Super-Admin policy flag (V222): whether POS devices must bind to a register before selling/opening shifts. */
        private boolean requireRegisterBinding = true;
        private DeviceResponse device;
    }

    /** What a force-unbind released. An empty list means nothing was bound (the call is idempotent). */
    @Data
    public static class ForceUnbindResponse {
        private Long storeId;
        /** Set for a single-register unbind; null for a whole-store unbind. */
        private Long registerId;
        private int unboundCount;
        private List<String> terminalIds = new ArrayList<>();
    }
}
