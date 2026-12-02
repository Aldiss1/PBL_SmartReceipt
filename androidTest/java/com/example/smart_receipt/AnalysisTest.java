package com.example.smart_receipt;

import static org.junit.Assert.assertTrue;

import androidx.test.ext.junit.runners.AndroidJUnit4;

import com.example.smart_receipt.support.AppDriver;
import com.example.smart_receipt.support.DbSeed;

import org.junit.After;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;

/** TS-012 / TS-013 — Analisis pengeluaran per periode. */
@RunWith(AndroidJUnit4.class)
public class AnalysisTest {

    @Before
    public void setUp() {
        DbSeed.wipeReceipts(AppDriver.context());
    }

    @After
    public void tearDown() {
        AppDriver.closeActivity();
    }

    private void openAnalysis() {
        AppDriver.launchToDashboard();
        AppDriver.tap("Analisis");
        AppDriver.requireLabel("Analisis Pengeluaran");
    }

    /** TC-037 */
    @Test
    public void periodChipsRecomputeTotals() {
        DbSeed.insertReceipt(AppDriver.context(), "Toko A", 60_000,
                DbSeed.date(0, 5, 9), "Tunai", DbSeed.item("Beras", 1, 60_000, 1));
        DbSeed.insertReceipt(AppDriver.context(), "Toko B", 40_000,
                DbSeed.date(0, 9, 9), "Tunai", DbSeed.item("Teh", 1, 40_000, 2));
        DbSeed.insertReceipt(AppDriver.context(), "Toko C", 50_000,
                DbSeed.date(2, 12, 9), "Tunai", DbSeed.item("Sabun", 1, 50_000, 3));
        DbSeed.insertReceipt(AppDriver.context(), "Toko D", 30_000,
                DbSeed.date(8, 15, 9), "Tunai", DbSeed.item("Pulpen", 1, 30_000, 3));

        openAnalysis();
        assertTrue("Bulan Ini harus Rp100.000",
                AppDriver.waitForLabel("Rp100.000", 20_000));
        AppDriver.screenshot("TC-037-bulan-ini");

        AppDriver.tap("3 Bulan");
        assertTrue("3 Bulan harus Rp150.000 (termasuk 2 bulan lalu)",
                AppDriver.waitForLabel("Rp150.000", 10_000));
        AppDriver.screenshot("TC-037-3-bulan");

        AppDriver.tap("Tahun Ini");
        assertTrue("Tahun Ini harus Rp180.000 (semua bulan di tahun berjalan)",
                AppDriver.waitForLabel("Rp180.000", 10_000));
        AppDriver.screenshot("TC-037-tahun-ini");
    }

    /** TC-038 */
    @Test
    public void growthPercentageIsSaneAndZeroBaselineIsHandled() {
        DbSeed.insertReceipt(AppDriver.context(), "Bulan Lalu", 100_000,
                DbSeed.date(1, 10, 9), "Tunai", DbSeed.item("Belanja", 1, 100_000, 1));
        DbSeed.insertReceipt(AppDriver.context(), "Bulan Ini", 120_000,
                DbSeed.date(0, 6, 9), "Tunai", DbSeed.item("Belanja", 1, 120_000, 1));
        openAnalysis();
        assertTrue("Pertumbuhan harus +20%",
                AppDriver.has("20% lebih tinggi dari periode sebelumnya"));
        AppDriver.screenshot("TC-038-growth");

        // Zero baseline: must degrade gracefully, never NaN/Infinity.
        DbSeed.wipeReceipts(AppDriver.context());
        DbSeed.insertReceipt(AppDriver.context(), "Bulan Ini", 120_000,
                DbSeed.date(0, 6, 9), "Tunai", DbSeed.item("Belanja", 1, 120_000, 1));
        openAnalysis();
        assertTrue("Tanpa data pembanding harus ada pesan yang jelas",
                AppDriver.has("Belum ada data periode sebelumnya"));
        assertTrue("Tidak boleh menampilkan NaN/Infinity",
                !AppDriver.has("NaN") && !AppDriver.has("Infinity"));
    }

    /** TC-039 */
    @Test
    public void statsAndCategoryDistributionAreConsistent() {
        DbSeed.insertReceipt(AppDriver.context(), "S1", 100_000,
                DbSeed.date(0, 3, 9), "Tunai", DbSeed.item("Beras", 1, 100_000, 1));
        DbSeed.insertReceipt(AppDriver.context(), "S2", 80_000,
                DbSeed.date(0, 6, 9), "Tunai", DbSeed.item("Beras", 1, 80_000, 1));
        DbSeed.insertReceipt(AppDriver.context(), "S3", 30_000,
                DbSeed.date(0, 9, 9), "Tunai", DbSeed.item("Teh", 1, 30_000, 2));
        DbSeed.insertReceipt(AppDriver.context(), "S4", 20_000,
                DbSeed.date(0, 12, 9), "Tunai", DbSeed.item("Teh", 1, 20_000, 2));
        DbSeed.insertReceipt(AppDriver.context(), "S5", 15_000,
                DbSeed.date(0, 15, 9), "Tunai", DbSeed.item("Sabun", 1, 15_000, 3));
        DbSeed.insertReceipt(AppDriver.context(), "S6", 5_000,
                DbSeed.date(0, 17, 9), "Tunai", DbSeed.item("Sabun", 1, 5_000, 3));

        openAnalysis();
        assertTrue("Jumlah struk harus 6",
                AppDriver.waitForLabel("6 struk", 20_000));
        assertTrue("Rata-rata per hari harus tampil", AppDriver.has("Rata-rata / Hari"));
        assertTrue("Kategori Makanan harus tampil", AppDriver.has("Makanan"));
        assertTrue("Kategori Minuman harus tampil", AppDriver.has("Minuman"));
        assertTrue("Kategori Rumah Tangga harus tampil", AppDriver.has("Rumah Tangga"));
        AppDriver.screenshot("TC-039-analysis-stats");
    }

    /** TC-040 */
    @Test
    public void analysisStaysResponsiveWithHundredsOfReceipts() {
        for (int i = 0; i < 120; i++) {
            DbSeed.insertReceipt(AppDriver.context(), "Massal " + i, 10_000,
                    DbSeed.date(i % 6, 1 + (i % 27), 9), "Tunai",
                    DbSeed.item("Item " + i, 1, 10_000, 1 + (i % 3)));
        }
        openAnalysis();
        long start = System.currentTimeMillis();
        AppDriver.tap("Tahun Ini");
        boolean shown = AppDriver.waitForLabel("Rp1.200.000", 10_000);
        long elapsed = System.currentTimeMillis() - start;
        AppDriver.screenshot("TC-040-analysis-120");
        assertTrue("Total 120 struk harus Rp1.200.000", shown);
        assertTrue("Perpindahan periode harus di bawah 3 detik, aktual "
                + elapsed + " ms", elapsed < 3000);
    }

    /** TC-041 */
    @Test
    public void emptyAnalysisShowsMessageInsteadOfEmptyChart() {
        openAnalysis();
        assertTrue("Harus ada pesan data kosong",
                AppDriver.has("Belum ada data pengeluaran"));
        AppDriver.screenshot("TC-041-analysis-empty");
    }

    /** TC-042 */
    @Test
    public void predictionCtaOpensPredictionScreen() {
        DbSeed.insertReceipt(AppDriver.context(), "Toko A", 100_000,
                DbSeed.date(0, 5, 9), "Tunai", DbSeed.item("Beras", 1, 100_000, 1));
        openAnalysis();
        AppDriver.scrollIntoClearArea("Prediksi Bulan Depan", 4);
        AppDriver.tap("Prediksi Bulan Depan");
        AppDriver.requireLabel("Prediksi Pengeluaran", 15_000);
        AppDriver.screenshot("TC-042-prediction-cta");
    }
}
