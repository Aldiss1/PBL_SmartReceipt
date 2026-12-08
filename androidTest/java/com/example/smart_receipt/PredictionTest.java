package com.example.smart_receipt;

import static org.junit.Assert.assertTrue;

import androidx.test.ext.junit.runners.AndroidJUnit4;

import com.example.smart_receipt.support.AppDriver;
import com.example.smart_receipt.support.DbSeed;

import org.junit.After;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;

/** TS-014 / TS-015 — Prediksi pengeluaran bulan berikutnya. */
@RunWith(AndroidJUnit4.class)
public class PredictionTest {

    @Before
    public void setUp() {
        DbSeed.wipeReceipts(AppDriver.context());
    }

    @After
    public void tearDown() {
        AppDriver.closeActivity();
    }

    private void seedMonthly(int months, int firstAmount, int step, int monthOffsetShift) {
        for (int i = 0; i < months; i++) {
            int amount = firstAmount + step * i;
            DbSeed.insertReceipt(AppDriver.context(), "Toko Bulan " + i, amount,
                    DbSeed.date(months - 1 - i + monthOffsetShift, 12, 9), "Tunai",
                    DbSeed.item("Belanja", 1, amount, 1));
        }
    }

    private void openPrediction() {
        AppDriver.launchToDashboard();
        AppDriver.tap("Analisis");
        AppDriver.requireLabel("Analisis Pengeluaran");
        AppDriver.scrollIntoClearArea("Prediksi Bulan Depan", 4);
        AppDriver.tap("Prediksi Bulan Depan");
        AppDriver.requireLabel("Prediksi Pengeluaran", 15_000);
    }

    /** TC-043 */
    @Test
    public void forecastCardAndChartAreShown() {
        seedMonthly(6, 800_000, 50_000, 0);
        openPrediction();
        AppDriver.requireLabel("Prediksi Bulan Depan");
        // y = a + b*n with a=800.000, b=50.000, n=6 -> 1.100.000
        assertTrue("Nilai prediksi harus Rp1.100.000",
                AppDriver.waitForLabel("Rp1.100.000", 10_000));
        assertTrue("Grafik harus punya legenda Aktual",
                AppDriver.scrollUntil("Aktual", 3));
        assertTrue("Grafik harus punya legenda Prediksi", AppDriver.has("Prediksi"));
        AppDriver.screenshot("TC-043-prediction");
    }

    /** TC-044 */
    @Test
    public void evaluationMetricsAreShownAndSane() {
        seedMonthly(6, 800_000, 50_000, 0);
        openPrediction();
        AppDriver.requireScrolled("Metrik Evaluasi Model", 4);
        assertTrue("MAE harus tampil", AppDriver.has("MAE"));
        assertTrue("RMSE harus tampil", AppDriver.has("RMSE"));
        assertTrue("R² harus tampil", AppDriver.has("R²"));
        assertTrue("Trend linear sempurna harus R² = 1.00", AppDriver.has("1.00"));
        AppDriver.screenshot("TC-044-metrics");
    }

    /** TC-045 */
    @Test
    public void onlyTheLastSixMonthsAreUsed() {
        // Three old months with huge values, then six months of the normal trend.
        for (int i = 0; i < 3; i++) {
            DbSeed.insertReceipt(AppDriver.context(), "Lama " + i, 10_000_000,
                    DbSeed.date(8 - i, 12, 9), "Tunai",
                    DbSeed.item("Lama", 1, 10_000_000, 1));
        }
        seedMonthly(6, 800_000, 50_000, 0);
        openPrediction();
        assertTrue("Prediksi harus tetap Rp1.100.000 bila hanya 6 bulan terakhir dipakai",
                AppDriver.waitForLabel("Rp1.100.000", 10_000));
        AppDriver.screenshot("TC-045-window");
    }

    /** TC-046 */
    @Test
    public void chartSurvivesVolatileSeries() {
        seedMonthly(5, 800_000, 0, 0);
        DbSeed.insertReceipt(AppDriver.context(), "Lonjakan", 5_000_000,
                DbSeed.date(0, 20, 9), "Tunai",
                DbSeed.item("Lonjakan", 1, 5_000_000, 1));
        openPrediction();
        AppDriver.requireLabel("Prediksi Bulan Depan");
        assertTrue("Metrik harus tetap terhitung",
                AppDriver.scrollUntil("Metrik Evaluasi Model", 4));
        assertTrue("Tidak boleh ada nilai rusak",
                !AppDriver.has("NaN") && !AppDriver.has("Infinity"));
        AppDriver.screenshot("TC-046-volatile");
    }

    /** TC-047 */
    @Test
    public void insufficientDataShowsMessage() {
        DbSeed.insertReceipt(AppDriver.context(), "Satu Bulan", 500_000,
                DbSeed.date(0, 12, 9), "Tunai",
                DbSeed.item("Belanja", 1, 500_000, 1));
        openPrediction();
        AppDriver.requireLabel("Data Belum Cukup");
        assertTrue("Tidak boleh ada angka prediksi palsu",
                !AppDriver.has("Rp1.100.000"));
        AppDriver.screenshot("TC-047-insufficient");
    }

    /** TC-048 */
    @Test
    public void emptyDatabaseShowsEmptyMessageWithoutRegression() {
        openPrediction();
        AppDriver.requireLabel("Data Belum Cukup");
        assertTrue("Tidak boleh ada NaN pada metrik",
                !AppDriver.has("NaN") && !AppDriver.has("Infinity"));
        AppDriver.screenshot("TC-048-empty-prediction");
    }
}
