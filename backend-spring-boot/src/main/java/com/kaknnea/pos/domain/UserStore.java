package com.kaknnea.pos.domain;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.Setter;

/**
 * An explicit grant: this user may operate this store from an UNBOUND client (see StoreAccessService). One row per
 * (user, store); revoking sets {@code active = false} and granting again reactivates the same row. Roles never imply
 * a row - there is no automatic membership for OWNER / MANAGER / ADMIN.
 */
@Entity
@Table(name = "user_stores", uniqueConstraints = @UniqueConstraint(name = "uk_user_stores_user_store", columnNames = {"user_id", "store_id"}))
@Getter
@Setter
public class UserStore extends BaseEntity {
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "user_id", nullable = false)
    private User user;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "store_id", nullable = false)
    private Store store;

    @Column(nullable = false)
    private boolean active = true;

    /** The administrator who last granted or reactivated this membership. */
    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "granted_by")
    private User grantedBy;
}
