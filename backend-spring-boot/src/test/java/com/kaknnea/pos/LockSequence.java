package com.kaknnea.pos;

import java.util.ArrayList;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Set;
import org.mockito.Mockito;
import org.mockito.invocation.Invocation;

/**
 * Reads, from the Mockito mocks / spies of the two lock-taking repositories, the order in which rows were FIRST locked:
 * {@code P<productId>} for a product row ({@code ProductRepository.findByIdForUpdate}) and {@code S<productId>@<storeId>}
 * for a stock row ({@code StockItemRepository.findByProductIdAndStoreIdForUpdate}). A row locked again later in the
 * same transaction is reentrant and adds nothing, so what is left is the real acquisition order across both repositories.
 */
public final class LockSequence {

    private LockSequence() {}

    public static List<String> firstAcquisitions(Object productRepository, Object stockItemRepository) {
        List<Invocation> all = new ArrayList<>(Mockito.mockingDetails(productRepository).getInvocations());
        all.addAll(Mockito.mockingDetails(stockItemRepository).getInvocations());
        all.sort(java.util.Comparator.comparingInt(Invocation::getSequenceNumber));
        Set<String> seen = new LinkedHashSet<>();
        for (Invocation call : all) {
            String method = call.getMethod().getName();
            if (method.equals("findByIdForUpdate")) {
                seen.add("P" + call.getArgument(0));
            } else if (method.equals("findByProductIdAndStoreIdForUpdate")) {
                seen.add("S" + call.getArgument(0) + "@" + call.getArgument(1));
            }
        }
        return new ArrayList<>(seen);
    }
}
