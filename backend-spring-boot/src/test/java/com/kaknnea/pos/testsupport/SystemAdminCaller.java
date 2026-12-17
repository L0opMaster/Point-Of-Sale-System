package com.kaknnea.pos.testsupport;

import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;

import java.util.List;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.test.web.servlet.request.RequestPostProcessor;

/**
 * Who sets up the infrastructure a test stands on. Registers and devices are SYSTEM_ADMIN's since V207, so a test about sales or shifts creates
 * its register as the system administrator would, not as the owner or the manager it is otherwise signed in as.
 */
public final class SystemAdminCaller {

    private SystemAdminCaller() {}

    public static RequestPostProcessor systemAdmin() {
        return user("system.admin@kaknnea.local").authorities(List.of(
                new SimpleGrantedAuthority("ROLE_SYSTEM_ADMIN"),
                new SimpleGrantedAuthority("PERM_SYSTEM_GLOBAL_ACCESS"),
                new SimpleGrantedAuthority("PERM_SHIFTS_REGISTERS_MANAGE"),
                new SimpleGrantedAuthority("PERM_SHIFTS_REGISTERS_BIND_DEVICE"),
                new SimpleGrantedAuthority("PERM_SHIFTS_REGISTERS_VIEW")));
    }
}
