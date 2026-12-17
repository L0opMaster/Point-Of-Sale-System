package com.kaknnea.pos.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import com.kaknnea.pos.domain.Role;
import com.kaknnea.pos.repository.RoleRepository;
import com.kaknnea.pos.repository.UserRepository;
import java.util.List;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.crypto.password.PasswordEncoder;

/** The role names the account form offers: everything for an OWNER, everything but OWNER and SYSTEM_ADMIN for anyone else. */
class AssignableRoleNamesTest {

    private final RoleRepository roles = mock(RoleRepository.class);
    private final UserService service = new UserService(mock(UserRepository.class), roles, mock(PasswordEncoder.class));

    private static Role role(String name) {
        Role r = new Role();
        r.setName(name);
        return r;
    }

    private void callerIs(String... authorities) {
        SecurityContextHolder.getContext().setAuthentication(new UsernamePasswordAuthenticationToken("u@k", "n",
                java.util.Arrays.stream(authorities).map(SimpleGrantedAuthority::new).toList()));
        when(roles.findAll()).thenReturn(List.of(role("SYSTEM_ADMIN"), role("MANAGER"), role("OWNER"), role("CASHIER"), role("ACCOUNTANT")));
    }

    @AfterEach
    void clear() {
        SecurityContextHolder.clearContext();
    }

    @Test
    void aBranchManagerGetsEveryRoleExceptOwnerAndSystemAdmin_sorted() {
        callerIs("ROLE_MANAGER", "PERM_USERS_MANAGE");
        assertEquals(List.of("ACCOUNTANT", "CASHIER", "MANAGER"), service.listAssignableRoleNames());
    }

    @Test
    void aSystemAdminIsNotOfferedOwnerOrSystemAdminEither() {
        callerIs("ROLE_SYSTEM_ADMIN", "PERM_USERS_MANAGE");
        assertEquals(List.of("ACCOUNTANT", "CASHIER", "MANAGER"), service.listAssignableRoleNames());
    }

    @Test
    void anOwnerMayGiveAnyRole() {
        callerIs("ROLE_OWNER", "PERM_USERS_MANAGE");
        assertEquals(List.of("ACCOUNTANT", "CASHIER", "MANAGER", "OWNER", "SYSTEM_ADMIN"), service.listAssignableRoleNames());
    }
}
