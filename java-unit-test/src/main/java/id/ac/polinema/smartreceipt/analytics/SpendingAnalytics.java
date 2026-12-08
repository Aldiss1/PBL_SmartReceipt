package id.ac.polinema.smartreceipt.analytics;

import id.ac.polinema.smartreceipt.model.MonthlyTotal;
import id.ac.polinema.smartreceipt.model.Receipt;
import id.ac.polinema.smartreceipt.model.TransactionItem;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.YearMonth;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * Agregasi pengeluaran atas struk yang tersimpan, padanan dari
 * {@code SpendingAnalytics} di {@code lib/services/spending_analytics.dart}.
 *
 * <p>Semua total dihitung dari {@code transactionDate} (tanggal yang tercetak di
 * struk), bukan dari {@code createdAt}. Dengan begitu struk yang baru diinput
 * tetap masuk ke bulan struk, bukan bulan input.
 */
public final class SpendingAnalytics {

    private SpendingAnalytics() {
    }

    /** Tengah malam pada hari pertama bulan {@code date}. */
    public static LocalDate monthStart(LocalDate date) {
        return date.withDayOfMonth(1);
    }

    /**
     * Menambah {@code months} bulan kalender, lalu menormalkan ke hari pertama.
     *
     * <p>{@link LocalDate#plusMonths(long)} sudah menangani pergantian tahun dan
     * memotong tanggal ke akhir bulan, sama seperti {@code DateTime(year,
     * month + months)} di Dart yang menormalkan ke hari pertama.
     */
    public static LocalDate addMonths(LocalDate date, int months) {
        return date.withDayOfMonth(1).plusMonths(months);
    }

    /** Apakah {@code date} berada di dalam rentang setengah terbuka {@code [from, toExclusive)}. */
    public static boolean inRange(LocalDateTime date, LocalDateTime from, LocalDateTime toExclusive) {
        return !date.isBefore(from) && date.isBefore(toExclusive);
    }

    /** Jumlah {@code totalAmount} untuk struk di dalam {@code [from, toExclusive)}. */
    public static double totalBetween(List<Receipt> receipts, LocalDateTime from, LocalDateTime toExclusive) {
        double total = 0;
        for (Receipt receipt : receipts) {
            if (inRange(receipt.getTransactionDate(), from, toExclusive)) {
                total += receipt.getTotalAmount();
            }
        }
        return total;
    }

    /** Banyaknya struk di dalam {@code [from, toExclusive)}. */
    public static int countBetween(List<Receipt> receipts, LocalDateTime from, LocalDateTime toExclusive) {
        int count = 0;
        for (Receipt receipt : receipts) {
            if (inRange(receipt.getTransactionDate(), from, toExclusive)) {
                count += 1;
            }
        }
        return count;
    }

    /** Total pengeluaran per kategori, tanpa batas tanggal. */
    public static Map<String, Double> byCategory(List<Receipt> receipts, Map<Integer, String> categoryNames) {
        return byCategory(receipts, categoryNames, null, null);
    }

    /**
     * Pengeluaran per nama kategori, opsional dibatasi {@code [from, toExclusive)}.
     *
     * <p>Yang dijumlahkan adalah total per item, bukan header struk, supaya
     * rincian kategori tetap berjumlah sama dengan total item walau struk
     * membawa pajak atau pembulatan.
     */
    public static Map<String, Double> byCategory(
            List<Receipt> receipts,
            Map<Integer, String> categoryNames,
            LocalDateTime from,
            LocalDateTime toExclusive) {
        Map<String, Double> spending = new LinkedHashMap<>();
        for (Receipt receipt : receipts) {
            if (from != null
                    && toExclusive != null
                    && !inRange(receipt.getTransactionDate(), from, toExclusive)) {
                continue;
            }
            for (TransactionItem item : receipt.getTransactions()) {
                String name = categoryNames.getOrDefault(item.getCategoryId(), "Lainnya");
                spending.merge(name, item.getTotalPrice(), Double::sum);
            }
        }
        return spending;
    }

    /** Enam bulan terakhir, berakhir di bulan {@code now}. */
    public static List<MonthlyTotal> monthlyTotals(List<Receipt> receipts, LocalDateTime now) {
        return monthlyTotals(receipts, 6, now);
    }

    /**
     * Total pengeluaran per bulan untuk {@code months} bulan kalender terakhir,
     * paling lama lebih dulu dan berakhir di bulan berjalan. Bulan tanpa struk
     * tetap hadir dengan total {@code 0} supaya sumbu-x grafik tren tetap rata.
     */
    public static List<MonthlyTotal> monthlyTotals(List<Receipt> receipts, int months, LocalDateTime now) {
        LocalDate current = monthStart(now.toLocalDate());
        List<MonthlyTotal> series = new ArrayList<>();
        for (int offset = months - 1; offset >= 0; offset--) {
            LocalDate start = addMonths(current, -offset);
            series.add(new MonthlyTotal(
                    start,
                    totalBetween(receipts, start.atStartOfDay(), addMonths(start, 1).atStartOfDay())));
        }
        return series;
    }

    /**
     * Membuang bulan-bulan kosong di depan.
     *
     * <p>Tanpa ini, bulan sebelum struk pertama pengguna akan menjadi titik data
     * nol dan menarik garis regresi ke bawah secara artifisial.
     */
    public static List<MonthlyTotal> trimLeadingEmpty(List<MonthlyTotal> series) {
        int firstWithData = -1;
        for (int i = 0; i < series.size(); i++) {
            if (series.get(i).getTotal() > 0) {
                firstWithData = i;
                break;
            }
        }
        if (firstWithData < 0) {
            return new ArrayList<>();
        }
        return new ArrayList<>(series.subList(firstWithData, series.size()));
    }

    /** Helper untuk membuat {@link YearMonth} dari {@link LocalDate}. */
    public static YearMonth yearMonth(LocalDate date) {
        return YearMonth.from(date);
    }
}
