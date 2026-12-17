package com.kaknnea.pos.testsupport;

import java.util.ArrayList;
import java.util.List;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.GrantedAuthority;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContext;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.test.context.support.WithSecurityContextFactory;

public class SeededRoleSecurityContextFactory implements WithSecurityContextFactory<AsSeededRole> {

    @Autowired private JdbcTemplate jdbc;

    @Override
    public SecurityContext createSecurityContext(AsSeededRole annotation) {
        String role = annotation.value();
        List<String> permissions = "OWNER".equals(role)
                ? jdbc.queryForList("select name from permissions", String.class).stream().filter(p -> !com.kaknnea.pos.security.InfrastructurePermissions.contains(p)).toList()
                : jdbc.queryForList("select p.name from role_permissions rp join roles r on r.id = rp.role_id "
                        + "join permissions p on p.id = rp.permission_id where r.name = ?", String.class, role);
        List<GrantedAuthority> authorities = new ArrayList<>();
        authorities.add(new SimpleGrantedAuthority("ROLE_" + role));
        permissions.forEach(p -> authorities.add(new SimpleGrantedAuthority(p.startsWith("PERM_") ? p : "PERM_" + p)));
        String username = annotation.username().isBlank() ? role.toLowerCase() + "@kaknnea.local" : annotation.username();
        SecurityContext context = SecurityContextHolder.createEmptyContext();
        context.setAuthentication(new UsernamePasswordAuthenticationToken(username, "password", authorities));
        return context;
    }
}
