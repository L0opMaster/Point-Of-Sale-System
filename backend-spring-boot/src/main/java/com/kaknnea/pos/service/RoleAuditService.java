package com.kaknnea.pos.service;

import com.kaknnea.pos.util.SecurityUtil;
import java.util.List;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;

/** Who changed which role's permissions, or which user's role, and why. Written in the caller's transaction. */
@Service
public class RoleAuditService {

    private final JdbcTemplate jdbc;

    public RoleAuditService(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    public void log(Long roleId, String roleName, Long userId, String permission, String action, String reason) {
        Long actor = null;
        String email = SecurityUtil.currentUsername();
        if (email != null) {
            List<Long> ids = jdbc.queryForList("select id from users where email = ?", Long.class, email);
            actor = ids.isEmpty() ? null : ids.get(0);
        }
        jdbc.update("insert into role_permission_audit (role_id, role_name, user_id, permission_name, action, actor_id, reason) values (?,?,?,?,?,?,?)",
                roleId, roleName, userId, permission, action, actor, trim(reason));
    }

    private static String trim(String s) {
        return s == null ? null : (s.length() > 255 ? s.substring(0, 255) : s);
    }
}
