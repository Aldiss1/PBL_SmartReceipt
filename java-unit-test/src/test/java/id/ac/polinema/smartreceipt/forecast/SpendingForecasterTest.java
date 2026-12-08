package id.ac.polinema.smartreceipt.forecast;

import id.ac.polinema.smartreceipt.TestFixtures;
import id.ac.polinema.smartreceipt.model.MonthlyTotal;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Nested;
import org.junit.jupiter.api.Test;

import java.time.LocalDate;
import java.util.List;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * Unit test untuk {@link SpendingForecaster}, padanan
 * {@code lib/services/spending_forecaster.dart}.
 *
 * <p>Selain menguji contoh yang sudah ada di test Dart, kelas ini menambahkan
 * nilai metrik yang dihitung tangan (MAE, RMSE, R&sup2;) supaya test tidak
 * hanya memeriksa "tidak nol", tetapi memeriksa angka yang benar.
 */
@DisplayName("Prediksi pengeluaran (regresi linear)")
class SpendingForecasterTest {

    @Nested
    @DisplayName("Ambang minimal data")
    class MinimumData {

        @Test
        @DisplayName("ambangnya tiga bulan")
        void thresholdIsThree() {
            assertEquals(3, SpendingForecaster.MIN_MONTHS);
        }

        @Test
        @DisplayName("nol bulan: belum cukup data, tanpa error")
        void zeroMonths() {
            ForecastResult result = SpendingForecaster.forecast(List.of());
            assertFalse(result.hasEnoughData());
            assertEquals(0, result.getSampleCount());
            assertEquals(0, result.getPredicted(), 1e-9);
            assertTrue(result.getActual().isEmpty());
            assertTrue(result.getFitted().isEmpty());
        }

        @Test
        @DisplayName("satu bulan: belum cukup data")
        void oneMonth() {
            ForecastResult result = SpendingForecaster.forecast(TestFixtures.series(100000));
            assertFalse(result.hasEnoughData());
            assertEquals(1, result.getSampleCount());
        }

        @Test
        @DisplayName("dua bulan: belum cukup data, tetapi nilai aktual tetap dilaporkan")
        void twoMonths() {
            ForecastResult result = SpendingForecaster.forecast(TestFixtures.series(100000, 200000));
            assertFalse(result.hasEnoughData());
            assertEquals(2, result.getSampleCount());
            assertEquals(0, result.getPredicted(), 1e-9);
            assertEquals(List.of(100000.0, 200000.0), result.getActual());
            assertTrue(result.getFitted().isEmpty());
        }

        @Test
        @DisplayName("tepat tiga bulan: prediksi mulai ditampilkan")
        void exactlyThreeMonths() {
            ForecastResult result = SpendingForecaster.forecast(TestFixtures.series(100000, 200000, 300000));
            assertTrue(result.hasEnoughData());
            assertEquals(3, result.getSampleCount());
        }
    }

    @Nested
    @DisplayName("Deret linear sempurna")
    class PerfectLinearTrend {

        private final ForecastResult result =
                SpendingForecaster.forecast(TestFixtures.series(100000, 150000, 200000, 250000));

        @Test
        @DisplayName("slope sama dengan kenaikan per bulan")
        void slope() {
            assertEquals(50000, result.getSlope(), 1e-6);
        }

        @Test
        @DisplayName("prediksi bulan kelima melanjutkan garis")
        void prediction() {
            assertEquals(300000, result.getPredicted(), 1e-6);
        }

        @Test
        @DisplayName("galat nol karena semua titik tepat di garis")
        void zeroError() {
            assertEquals(0, result.getMae(), 1e-6);
            assertEquals(0, result.getRmse(), 1e-6);
        }

        @Test
        @DisplayName("R kuadrat sempurna")
        void perfectRSquared() {
            assertEquals(1, result.getRSquared(), 1e-9);
        }

        @Test
        @DisplayName("nilai fitted sejajar dengan nilai aktual")
        void fittedAlignsWithActual() {
            assertEquals(result.getActual().size(), result.getFitted().size());
            for (int i = 0; i < result.getActual().size(); i++) {
                assertEquals(result.getActual().get(i), result.getFitted().get(i), 1e-6);
            }
        }

        @Test
        @DisplayName("kenaikan terhadap bulan terakhir 20 persen")
        void changeFromLastMonth() {
            assertEquals(0.2, result.changeFromLastMonth(), 1e-9);
        }

        @Test
        @DisplayName("label bulan mengikuti singkatan Indonesia")
        void labels() {
            assertEquals(List.of("Mei", "Jun", "Jul", "Agu"), result.getLabels());
        }
    }

    @Nested
    @DisplayName("Deret berderau")
    class NoisyTrend {

        private final ForecastResult result =
                SpendingForecaster.forecast(TestFixtures.series(100000, 300000, 200000, 400000));

        @Test
        @DisplayName("MAE sama dengan nilai yang dihitung tangan")
        void mae() {
            assertEquals(60000, result.getMae(), 1e-6);
        }

        @Test
        @DisplayName("RMSE sama dengan nilai yang dihitung tangan")
        void rmse() {
            assertEquals(67082.03932499369, result.getRmse(), 1e-6);
        }

        @Test
        @DisplayName("R kuadrat 0,64")
        void rSquared() {
            assertEquals(0.64, result.getRSquared(), 1e-9);
        }

        @Test
        @DisplayName("RMSE tidak pernah lebih kecil dari MAE")
        void rmseAtLeastMae() {
            assertTrue(result.getRmse() >= result.getMae());
        }

        @Test
        @DisplayName("prediksi dan perubahan bulanan sesuai perhitungan tangan")
        void prediction() {
            assertEquals(450000, result.getPredicted(), 1e-6);
            assertEquals(0.125, result.changeFromLastMonth(), 1e-9);
        }
    }

    @Nested
    @DisplayName("Kasus batas matematis")
    class MathematicalEdges {

        @Test
        @DisplayName("tren turun tidak menghasilkan prediksi negatif")
        void negativePredictionIsClampedToZero() {
            ForecastResult result = SpendingForecaster.forecast(TestFixtures.series(900000, 500000, 100000));
            assertEquals(-400000, result.getSlope(), 1e-6);
            assertEquals(0, result.getPredicted(), 1e-9);
        }

        @Test
        @DisplayName("riwayat datar menghasilkan prediksi datar dan R kuadrat 1")
        void flatHistory() {
            ForecastResult result = SpendingForecaster.forecast(TestFixtures.series(200000, 200000, 200000));
            assertEquals(0, result.getSlope(), 1e-9);
            assertEquals(200000, result.getPredicted(), 1e-6);
            assertEquals(1, result.getRSquared(), 1e-9);
            assertEquals(0, result.changeFromLastMonth(), 1e-9);
        }

        @Test
        @DisplayName("perubahan null bila bulan terakhir tanpa pengeluaran")
        void nullWhenLastMonthIsZero() {
            ForecastResult result = SpendingForecaster.forecast(TestFixtures.series(100000, 100000, 0));
            assertNull(result.changeFromLastMonth());
        }

        @Test
        @DisplayName("perubahan null bila belum ada data aktual")
        void nullWithoutActualData() {
            assertNull(ForecastResult.INSUFFICIENT.changeFromLastMonth());
        }

        @Test
        @DisplayName("hasil tidak cukup data tetap membawa label bulan")
        void insufficientKeepsLabels() {
            ForecastResult result = SpendingForecaster.forecast(TestFixtures.series(100000, 200000));
            assertEquals(List.of("Mei", "Jun"), result.getLabels());
        }
    }

    @Nested
    @DisplayName("Label bulan")
    class MonthLabels {

        @Test
        @DisplayName("label memakai singkatan Indonesia")
        void label() {
            assertEquals("Sep", SpendingForecaster.label(LocalDate.of(2026, 9, 1)));
            assertEquals("Agu", SpendingForecaster.label(LocalDate.of(2026, 8, 1)));
        }

        @Test
        @DisplayName("label bulan berikutnya membungkus Desember ke Januari")
        void nextLabelWrapsDecember() {
            assertEquals("Jan", SpendingForecaster.nextLabel(LocalDate.of(2026, 12, 1)));
        }

        @Test
        @DisplayName("label bulan berikutnya pada bulan biasa")
        void nextLabel() {
            assertEquals("Des", SpendingForecaster.nextLabel(LocalDate.of(2026, 11, 1)));
            assertEquals("Feb", SpendingForecaster.nextLabel(LocalDate.of(2026, 1, 1)));
        }
    }

    @Nested
    @DisplayName("Bentuk hasil")
    class ResultShape {

        @Test
        @DisplayName("jumlah sampel sama dengan panjang deret")
        void sampleCount() {
            List<MonthlyTotal> series = TestFixtures.series(1, 2, 3, 4, 5, 6);
            assertEquals(6, SpendingForecaster.forecast(series).getSampleCount());
        }

        @Test
        @DisplayName("hasil tidak cukup data bernilai nol pada semua metrik")
        void insufficientResultIsZeroed() {
            assertFalse(ForecastResult.INSUFFICIENT.hasEnoughData());
            assertEquals(0, ForecastResult.INSUFFICIENT.getMae(), 1e-9);
            assertEquals(0, ForecastResult.INSUFFICIENT.getRmse(), 1e-9);
            assertEquals(0, ForecastResult.INSUFFICIENT.getRSquared(), 1e-9);
        }
    }
}
