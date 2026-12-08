package id.ac.polinema.smartreceipt;

import id.ac.polinema.smartreceipt.model.MonthlyTotal;
import id.ac.polinema.smartreceipt.model.Receipt;
import id.ac.polinema.smartreceipt.model.TransactionItem;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;

/**
 * Data uji bersama. Dibuat sekali supaya kelas test tidak dipenuhi konstruksi
 * objek, dan supaya bentuk data uji tetap seragam dengan helper
 * {@code _receipt()} di {@code test/spending_forecaster_test.dart}.
 */
public final class TestFixtures {

    private TestFixtures() {
    }

    /**
     * Struk dengan satu item per entri {@code items}. Nilai item dipakai apa
     * adanya sebagai {@code totalPrice}, sama seperti di test Dart.
     */
    public static Receipt receipt(
            int id,
            LocalDateTime transactionDate,
            double totalAmount,
            Map<Integer, Double> items,
            LocalDateTime createdAt) {
        List<TransactionItem> transactions = new ArrayList<>();
        for (Map.Entry<Integer, Double> item : items.entrySet()) {
            transactions.add(new TransactionItem(
                    null,
                    id,
                    item.getKey(),
                    "Item",
                    1,
                    item.getValue(),
                    item.getValue(),
                    0,
                    null,
                    transactionDate));
        }
        return Receipt.builder()
                .id(id)
                .storeName("Toko " + id)
                .transactionDate(transactionDate)
                .totalAmount(totalAmount)
                .taxAmount(0)
                .subtotal(totalAmount)
                .createdAt(createdAt)
                .transactions(transactions)
                .build();
    }

    public static Receipt receipt(int id, LocalDateTime transactionDate, double totalAmount) {
        return receipt(id, transactionDate, totalAmount, Map.of(1, 1000.0), transactionDate);
    }

    public static MonthlyTotal monthly(int year, int month, double total) {
        return new MonthlyTotal(LocalDate.of(year, month, 1), total);
    }

    public static List<MonthlyTotal> series(double... totals) {
        List<MonthlyTotal> out = new ArrayList<>();
        for (int i = 0; i < totals.length; i++) {
            out.add(monthly(2026, 5 + i, totals[i]));
        }
        return out;
    }
}
