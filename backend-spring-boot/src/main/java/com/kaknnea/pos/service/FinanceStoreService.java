package com.kaknnea.pos.service;

import com.kaknnea.pos.domain.Employee;
import com.kaknnea.pos.domain.Store;
import com.kaknnea.pos.exception.ApiException;
import com.kaknnea.pos.repository.StoreRepository;
import com.kaknnea.pos.repository.UserStoreRepository;
import com.kaknnea.pos.security.StoreAccessService;
import com.kaknnea.pos.repository.UserRepository;
import com.kaknnea.pos.util.SecurityUtil;
import java.util.List;
import java.util.Map;
import org.springframework.beans.factory.annotation.Autowired;
import java.util.Set;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/**
 * The store tag of finance rows (expenses, other income, daily purchases, payroll; decision 33). A tag is a store, or none = company-wide.
 * Company-wide rows are never allocated to a store automatically.
 * <ul>
 *   <li>A NEW row takes the store sent (the caller must be allowed to use it: AUDIT logs, ENFORCE 403), or {@code companyWide: true}
 *       (only a caller with access to every store: AUDIT logs, ENFORCE 403), else the caller's own store (a bound device's store, their
 *       single membership, the only store of a one-store shop). A caller with several stores who names none must choose (400).</li>
 *   <li>An EXISTING row may be changed only by a caller who may use its store; a company-wide row only by an all-stores caller.</li>
 * </ul>
 */
@Service
public class FinanceStoreService {

    private final StoreScopeGuard storeScope;
    private final StoreAccessService storeAccess;
    private final StoreRepository storeRepository;
    private final UserStoreRepository userStoreRepository;
    @Autowired private AuditService auditService;
    @Autowired private UserRepository userRepository;

    public FinanceStoreService(StoreScopeGuard storeScope, StoreAccessService storeAccess, StoreRepository storeRepository,
            UserStoreRepository userStoreRepository) {
        this.storeScope = storeScope;
        this.storeAccess = storeAccess;
        this.storeRepository = storeRepository;
        this.userStoreRepository = userStoreRepository;
    }

    /** The store of a new row; {@code null} means company-wide (asked for explicitly). */
    @Transactional
    public Store storeForNewRow(Long sentStoreId, Boolean companyWide, String what) {
        if (Boolean.TRUE.equals(companyWide)) {
            if (sentStoreId != null) {
                throw new ApiException("Choose a store or company-wide, not both");
            }
            storeScope.requireAllStores(what + ": company-wide row");
            return null;
        }
        if (sentStoreId != null) {
            return storeScope.authorize(sentStoreId, what);
        }
        Long only = storeAccess.onlyStoreId();
        if (only != null) {
            return storeRepository.findById(only).orElseThrow(() -> new ApiException("Store not found"));
        }
        Set<Long> permitted = storeAccess.permittedStoreIds();
        if (permitted.size() == 1) {
            return storeRepository.findById(permitted.iterator().next()).orElseThrow(() -> new ApiException("Store not found"));
        }
        throw new ApiException("Choose a store or company-wide (send storeId or companyWide)");
    }

    /** The store an edit moves a row to: the one named in the request (same rules as a new row), else {@code current} stays. */
    @Transactional
    public Store storeForEdit(Store current, Long sentStoreId, Boolean companyWide, String what) {
        if (sentStoreId == null && !Boolean.TRUE.equals(companyWide)) {
            return current;
        }
        return storeForNewRow(sentStoreId, companyWide, what);
    }

    /**
     * The store a finance SUMMARY (month totals) is limited to: the store sent (authorized), else the caller's own store, else {@code null} =
     * every store together (decision 35: totals follow the selected store, the same as the lists). Never narrows a one-store shop.
     */
    @Transactional(readOnly = true)
    public Long summaryStore(Long sentStoreId, String what) {
        return storeScope.resolveReportStore(sentStoreId, what);
    }

    /** True in a database with more than one store (the only place where company-wide rows and per-store sections are shown). */
    @Transactional(readOnly = true)
    public boolean multiStore() {
        return storeAccess.onlyStoreId() == null;
    }

    @Transactional(readOnly = true)
    public String storeName(Long storeId) {
        return storeId == null ? null : storeRepository.findById(storeId).map(Store::getName).orElse(null);
    }

    /** Logs a change of a finance row's store tag (decision 34): who, which row, from which store to which (null = company-wide). */
    @Transactional
    public void logRetag(String action, String entity, Long rowId, Store before, Store after) {
        Long b = before == null ? null : before.getId();
        Long a = after == null ? null : after.getId();
        if (java.util.Objects.equals(a, b)) {
            return;
        }
        auditService.log(userRepository.findByEmail(SecurityUtil.currentUsername()).orElse(null), action, entity, String.valueOf(rowId),
                Map.of("store", label(before)), Map.of("store", label(after)));
    }

    private static String label(Store s) {
        return s == null ? "company-wide" : s.getName() + " (#" + s.getId() + ")";
    }

    /** The caller may change the row of {@code rowStoreId} (null = company-wide): AUDIT logs, ENFORCE 403. */
    @Transactional
    public void authorizeRow(Long rowStoreId, String what) {
        if (rowStoreId != null) {
            storeScope.authorize(rowStoreId, what);
        } else {
            storeScope.requireAllStores(what + ": company-wide row");
        }
    }

    /**
     * The default store of a payroll payment: the employee's only store when their linked user has exactly one store membership (the
     * only store of a one-store shop), else {@code null} = company-wide.
     */
    @Transactional(readOnly = true)
    public Store defaultStoreForEmployee(Employee employee) {
        Long only = storeAccess.onlyStoreId();
        if (only != null) {
            return storeRepository.findById(only).orElse(null);
        }
        if (employee == null || employee.getLinkedUser() == null) {
            return null;
        }
        List<Long> stores = userStoreRepository.findActiveStoreIdsByUserId(employee.getLinkedUser().getId());
        return stores.size() == 1 ? storeRepository.findById(stores.get(0)).orElse(null) : null;
    }
}
