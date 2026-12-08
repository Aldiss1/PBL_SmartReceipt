package id.ac.polinema.smartreceipt.model;

import java.time.LocalDate;

/**
 * Total pengeluaran satu bulan kalender, padanan dari {@code MonthlyTotal} di
 * {@code lib/models/receipt_model.dart}.
 */
public final class MonthlyTotal {

    private final LocalDate month;
    private final double total;

    public MonthlyTotal(LocalDate month, double total) {
        this.month = month;
        this.total = total;
    }

    /** Hari pertama bulan tersebut, pukul 00:00. */
    public LocalDate getMonth() {
        return month;
    }

    public double getTotal() {
        return total;
    }

    @Override
    public String toString() {
        return "MonthlyTotal{" + month + ", total=" + total + '}';
    }
}
