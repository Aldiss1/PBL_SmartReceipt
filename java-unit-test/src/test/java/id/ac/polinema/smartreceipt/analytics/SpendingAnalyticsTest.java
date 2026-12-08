package id.ac.polinema.smartreceipt.analytics;

import id.ac.polinema.smartreceipt.TestFixtures;
import id.ac.polinema.smartreceipt.model.MonthlyTotal;
import id.ac.polinema.smartreceipt.model.Receipt;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Nested;
import org.junit.jupiter.api.Test;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * Unit test untuk {@link SpendingAnalytics}, padanan
 * {@code lib/services/spending_analytics.dart}.
 *
 * <p>Dua sifat yang paling penting dikunci di sini: rentang tanggal bersifat
 * setengah terbuka (batas akhir tidak ikut), dan pengelompokan bulan memakai
 * {@code transactionDate} bukan {@code createdAt}. Sifat kedua adalah regresi
 * nyata: struk yang diinput terlambat harus tetap masuk ke bulan struk.
 */
@DisplayName("Analitik pengeluaran")
class SpendingAnalyticsTest {

    @Nested
    @DisplayName("Aritmetika bulan")
    class MonthArithmetic {

        @Test
        @DisplayName("monthStart menormalkan ke hari pertama")
        void monthStart() {
            assertEquals(LocalDate.of(2026, 10, 1), SpendingAnalytics.monthStart(LocalDate.of(2026, 10, 19)));
        }

        @Test
        @DisplayName("addMonths juga menormalkan hari ke tanggal 1")
        void addMonthsNormalisesDay() {
            assertEquals(LocalDate.of(2026, 11, 1), SpendingAnalytics.addMonths(LocalDate.of(2026, 10, 19), 1));
        }

        @Test
        @DisplayName("addMonths melewati pergantian tahun ke depan")
        void addMonthsForwardAcrossYear() {
            assertEquals(LocalDate.of(2027, 1, 1), SpendingAnalytics.addMonths(LocalDate.of(2026, 12, 15), 1));
        }

        @Test
        @DisplayName("addMonths melewati pergantian tahun ke belakang")
        void addMonthsBackwardAcrossYear() {
            assertEquals(LocalDate.of(2025, 12, 1), SpendingAnalytics.addMonths(LocalDate.of(2026, 1, 1), -1));
        }

        @Test
        @DisplayName("addMonths dengan 12 menggeser tepat satu tahun")
        void addTwelveMonths() {
            assertEquals(LocalDate.of(2027, 10, 1), SpendingAnalytics.addMonths(LocalDate.of(2026, 10, 1), 12));
        }

        @Test
        @DisplayName("addMonths dengan 0 tidak mengubah apa pun selain hari")
        void addZeroMonths() {
            assertEquals(LocalDate.of(2026, 10, 1), SpendingAnalytics.addMonths(LocalDate.of(2026, 10, 1), 0));
        }
    }

    @Nested
    @DisplayName("Rentang setengah terbuka")
    class HalfOpenRange {

        private final LocalDateTime from = LocalDateTime.of(2026, 10, 1, 0, 0);
        private final LocalDateTime toExclusive = LocalDateTime.of(2026, 11, 1, 0, 0);

        @Test
        @DisplayName("instan pertama rentang ikut dihitung")
        void includesFirstInstant() {
            assertTrue(SpendingAnalytics.inRange(from, from, toExclusive));
        }

        @Test
        @DisplayName("instan batas akhir tidak ikut dihitung")
        void excludesUpperBound() {
            assertFalse(SpendingAnalytics.inRange(toExclusive, from, toExclusive));
        }

        @Test
        @DisplayName("satu detik sebelum batas akhir masih ikut")
        void includesLastSecond() {
            assertTrue(SpendingAnalytics.inRange(toExclusive.minusSeconds(1), from, toExclusive));
        }

        @Test
        @DisplayName("tepat sebelum rentang tidak ikut")
        void excludesBeforeRange() {
            assertFalse(SpendingAnalytics.inRange(from.minusSeconds(1), from, toExclusive));
        }

        @Test
        @DisplayName("akhir bulan Oktober pukul 23:59 ikut dihitung")
        void lastMomentOfMonth() {
            assertTrue(SpendingAnalytics.inRange(LocalDateTime.of(2026, 10, 31, 23, 59), from, toExclusive));
        }
    }

    @Nested
    @DisplayName("Total dan hitungan dalam rentang")
    class TotalsAndCounts {

        private final List<Receipt> receipts = List.of(
                TestFixtures.receipt(1, LocalDateTime.of(2026, 10, 1, 0, 0), 1000),
                TestFixtures.receipt(2, LocalDateTime.of(2026, 10, 31, 23, 59), 2000),
                TestFixtures.receipt(3, LocalDateTime.of(2026, 11, 1, 0, 0), 4000));

        private final LocalDateTime from = LocalDateTime.of(2026, 10, 1, 0, 0);
        private final LocalDateTime toExclusive = LocalDateTime.of(2026, 11, 1, 0, 0);

        @Test
        @DisplayName("totalBetween hanya menjumlahkan yang ada di dalam rentang")
        void totalBetween() {
            assertEquals(3000, SpendingAnalytics.totalBetween(receipts, from, toExclusive), 1e-9);
        }

        @Test
        @DisplayName("countBetween menghitung dua struk, bukan tiga")
        void countBetween() {
            assertEquals(2, SpendingAnalytics.countBetween(receipts, from, toExclusive));
        }

        @Test
        @DisplayName("rentang kosong menghasilkan nol")
        void emptyRange() {
            assertEquals(0, SpendingAnalytics.totalBetween(receipts,
                    LocalDateTime.of(2025, 1, 1, 0, 0),
                    LocalDateTime.of(2025, 2, 1, 0, 0)), 1e-9);
            assertEquals(0, SpendingAnalytics.countBetween(receipts,
                    LocalDateTime.of(2025, 1, 1, 0, 0),
                    LocalDateTime.of(2025, 2, 1, 0, 0)));
        }

        @Test
        @DisplayName("daftar kosong menghasilkan nol tanpa error")
        void emptyList() {
            assertEquals(0, SpendingAnalytics.totalBetween(List.of(), from, toExclusive), 1e-9);
            assertEquals(0, SpendingAnalytics.countBetween(List.of(), from, toExclusive));
        }
    }

    @Nested
    @DisplayName("Pengeluaran per kategori")
    class PerCategory {

        private final Map<Integer, String> names = Map.of(1, "Makanan", 3, "Rumah Tangga");

        private final List<Receipt> receipts = List.of(
                TestFixtures.receipt(1, LocalDateTime.of(2026, 10, 5, 0, 0), 30000,
                        Map.of(1, 20000.0, 3, 10000.0), LocalDateTime.of(2026, 10, 5, 0, 0)),
                TestFixtures.receipt(2, LocalDateTime.of(2026, 10, 6, 0, 0), 5000,
                        Map.of(99, 5000.0), LocalDateTime.of(2026, 10, 6, 0, 0)));

        @Test
        @DisplayName("menjumlahkan total per item dan memakai Lainnya untuk id tak dikenal")
        void sumsItemTotals() {
            Map<String, Double> byCategory = SpendingAnalytics.byCategory(receipts, names);
            assertEquals(20000, byCategory.get("Makanan"), 1e-9);
            assertEquals(10000, byCategory.get("Rumah Tangga"), 1e-9);
            assertEquals(5000, byCategory.get("Lainnya"), 1e-9);
        }

        @Test
        @DisplayName("rincian kategori berjumlah sama dengan total item, bukan total struk")
        void breakdownMatchesItemSum() {
            Map<String, Double> byCategory = SpendingAnalytics.byCategory(receipts, names);
            double sum = byCategory.values().stream().mapToDouble(Double::doubleValue).sum();
            // Total struk 30000 + 5000 = 35000, dan total item juga 35000.
            assertEquals(35000, sum, 1e-9);
        }

        @Test
        @DisplayName("batas tanggal menyaring struk di luar rentang")
        void filtersByRange() {
            Map<String, Double> byCategory = SpendingAnalytics.byCategory(
                    receipts, names,
                    LocalDateTime.of(2026, 10, 6, 0, 0),
                    LocalDateTime.of(2026, 11, 1, 0, 0));
            assertEquals(1, byCategory.size());
            assertEquals(5000, byCategory.get("Lainnya"), 1e-9);
        }

        @Test
        @DisplayName("kategori tanpa transaksi tidak muncul di peta")
        void absentCategoryIsNotPresent() {
            Map<String, Double> byCategory = SpendingAnalytics.byCategory(receipts, names);
            assertFalse(byCategory.containsKey("Transportasi"));
        }
    }

    @Nested
    @DisplayName("Deret bulanan")
    class MonthlySeries {

        @Test
        @DisplayName("memakai transactionDate, bukan createdAt, dan mengisi bulan kosong dengan nol")
        void usesTransactionDateAndZeroFills() {
            LocalDateTime now = LocalDateTime.of(2026, 10, 19, 0, 0);
            List<Receipt> receipts = List.of(
                    // Diinput terlambat (createdAt Oktober) tetapi milik Agustus.
                    TestFixtures.receipt(1, LocalDateTime.of(2026, 8, 31, 23, 30), 100000,
                            Map.of(1, 1000.0), LocalDateTime.of(2026, 10, 1, 0, 0)),
                    TestFixtures.receipt(2, LocalDateTime.of(2026, 10, 2, 0, 0), 50000));

            List<MonthlyTotal> series = SpendingAnalytics.monthlyTotals(receipts, 6, now);

            assertEquals(6, series.size());
            assertEquals(LocalDate.of(2026, 5, 1), series.get(0).getMonth());
            assertEquals(LocalDate.of(2026, 10, 1), series.get(5).getMonth());
            assertEquals(0, series.get(0).getTotal(), 1e-9);
            assertEquals(100000, series.get(3).getTotal(), 1e-9);
            assertEquals(0, series.get(4).getTotal(), 1e-9);
            assertEquals(50000, series.get(5).getTotal(), 1e-9);
        }

        @Test
        @DisplayName("jumlah bulan bisa diatur")
        void configurableLength() {
            List<MonthlyTotal> series = SpendingAnalytics.monthlyTotals(
                    List.of(), 3, LocalDateTime.of(2026, 10, 19, 0, 0));
            assertEquals(3, series.size());
            assertEquals(LocalDate.of(2026, 8, 1), series.get(0).getMonth());
            assertEquals(LocalDate.of(2026, 10, 1), series.get(2).getMonth());
        }

        @Test
        @DisplayName("tanpa data, semua bulan tetap hadir dengan total nol")
        void allZeroWithoutData() {
            List<MonthlyTotal> series = SpendingAnalytics.monthlyTotals(
                    List.of(), 6, LocalDateTime.of(2026, 10, 19, 0, 0));
            assertTrue(series.stream().allMatch(m -> m.getTotal() == 0));
        }
    }

    @Nested
    @DisplayName("Pemangkasan bulan kosong di depan")
    class TrimLeadingEmpty {

        @Test
        @DisplayName("membuang bulan kosong sebelum struk pertama")
        void dropsLeadingEmptyMonths() {
            List<MonthlyTotal> trimmed = SpendingAnalytics.trimLeadingEmpty(List.of(
                    TestFixtures.monthly(2026, 5, 0),
                    TestFixtures.monthly(2026, 6, 0),
                    TestFixtures.monthly(2026, 7, 120000),
                    TestFixtures.monthly(2026, 8, 130000)));

            assertEquals(2, trimmed.size());
            assertEquals(LocalDate.of(2026, 7, 1), trimmed.get(0).getMonth());
        }

        @Test
        @DisplayName("mengembalikan daftar kosong bila semua bulan kosong")
        void emptyWhenAllZero() {
            assertTrue(SpendingAnalytics.trimLeadingEmpty(List.of(
                    TestFixtures.monthly(2026, 9, 0))).isEmpty());
        }

        @Test
        @DisplayName("tidak memangkas bulan kosong di tengah")
        void keepsInteriorGaps() {
            List<MonthlyTotal> trimmed = SpendingAnalytics.trimLeadingEmpty(List.of(
                    TestFixtures.monthly(2026, 5, 0),
                    TestFixtures.monthly(2026, 6, 100000),
                    TestFixtures.monthly(2026, 7, 0),
                    TestFixtures.monthly(2026, 8, 200000)));

            assertEquals(3, trimmed.size());
            assertEquals(LocalDate.of(2026, 6, 1), trimmed.get(0).getMonth());
            assertEquals(0, trimmed.get(1).getTotal(), 1e-9);
        }
    }
}
