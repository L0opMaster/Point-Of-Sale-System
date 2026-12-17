package com.kaknnea.pos.service;

import org.springframework.stereotype.Component;
import org.springframework.web.context.request.RequestAttributes;
import org.springframework.web.context.request.RequestContextHolder;

/**
 * The store a store-scoped report is limited to for the current HTTP request, or none (all stores). It is worked out once per
 * request by {@code ReportStoreScopeInterceptor} (sent store authorized, else the caller's own store; all stores only for an
 * owner / all-stores caller) and read by the report queries, so a report that has no store parameter of its own is scoped too.
 * It lives in the request, so nothing leaks between requests, and outside a web request (a scheduled job, a direct service call)
 * it is simply "no limit".
 */
@Component
public class ReportStoreScope {

    private static final String KEY = ReportStoreScope.class.getName() + ".storeId";
    private static final String SET = ReportStoreScope.class.getName() + ".set";

    /** Records the resolved store (null = all stores) for this request. */
    public void set(Long storeId) {
        RequestAttributes request = RequestContextHolder.getRequestAttributes();
        if (request != null) {
            request.setAttribute(SET, Boolean.TRUE, RequestAttributes.SCOPE_REQUEST);
            request.setAttribute(KEY, storeId, RequestAttributes.SCOPE_REQUEST);
        }
    }

    /** The store this request's reports are limited to, or null for all stores / no web request. */
    public Long current() {
        RequestAttributes request = RequestContextHolder.getRequestAttributes();
        return request == null ? null : (Long) request.getAttribute(KEY, RequestAttributes.SCOPE_REQUEST);
    }

    /** The store a report method filters by: the request's resolved store when there is one, else the method's own argument. */
    public Long effective(Long ownArgument) {
        RequestAttributes request = RequestContextHolder.getRequestAttributes();
        if (request != null && request.getAttribute(SET, RequestAttributes.SCOPE_REQUEST) != null) {
            return (Long) request.getAttribute(KEY, RequestAttributes.SCOPE_REQUEST);
        }
        return ownArgument;
    }

    /** True when {@code storeOfSale} belongs to the request's store (or the request has none). A sale with no store is not in a store. */
    public boolean admits(Long storeOfSale) {
        Long limit = current();
        return limit == null || limit.equals(storeOfSale);
    }
}
