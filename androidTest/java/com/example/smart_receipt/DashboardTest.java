package com.example.smart_receipt;

import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;

import androidx.test.ext.junit.runners.AndroidJUnit4;

import com.example.smart_receipt.support.AppDriver;
import com.example.smart_receipt.support.DbSeed;

import org.junit.After;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;

import java.util.Date;

/**
 * TS-001 / TS-002 — Beranda (dashboard).
 *
 * <p>Every value asserted below is computed from the rows seeded into the real
 * SQLite database, so a mismatch is a product defect, not a fixture problem.
 */
@RunWith(AndroidJUnit4.class)
public class DashboardTest {

    private final Date today = new Date();

    @Before
    public void setUp() {
        DbSeed.wipeReceipts(AppDriver.context());
    }

    @After
    public void tearDown() {
        AppDriver.closeActivity();
    }

    private void seedThreeCategories() {
        DbSeed.insertReceipt(AppDriver.context(), "Toko Maju Jaya", 100_000,
                DbSeed.date(0, 3, 9), "Tunai",
                DbSeed.item("Beras", 1, 100_000, 1));
        DbSeed.insertReceipt(AppDriver.context(), "Warung Bu Sri", 50_000,
                DbSeed.date(0, 5, 12), "Tunai",
                DbSeed.item("Es Teh", 2, 25_000, 2));
        DbSeed.insertReceipt(AppDriver.context(), "Indomaret", 25_000,
                DbSeed.date(0, 8, 18), "Debit",
                DbSeed.item("Sabun", 1, 25_000, 3));
        // Last month, so the growth badge has a baseline.
        DbSeed.insertReceipt(AppDriver.context(), "Alfamart", 100_000,
                DbSeed.date(1, 10, 10), "Tunai",
                DbSeed.item("Snack", 1, 100_000, 1));
    }

    /** TC-001 */
    @Test
    public void dashboardShowsMonthlyTotalGrowthAndStats() {
        seedThreeCategories();
        AppDriver.launchToDashboard();
        AppDriver.requireLabel("Pengeluaran Bulan Ini");
        assertTrue("Total bulan ini harus Rp175.000 (100k + 50k + 25k)",
                AppDriver.waitForLabel("Rp175.000", 20_000));
        assertTrue("Pertumbuhan vs bulan lalu harus +75%",
                AppDriver.waitForLabel("75% lebih tinggi dari bulan lalu", 10_000));
        assertTrue("Jumlah struk bulan ini harus 3",
                AppDriver.waitForLabel("3 struk", 10_000));
        assertTrue("Kartu rata-rata per hari harus tampil",
                AppDriver.has("Rata-rata / Hari"));
        assertTrue("Distribusi kategori harus tampil",
                AppDriver.has("Pengeluaran per Kategori"));
        AppDriver.screenshot("TC-001-dashboard");
    }

    /** TC-002 */
    @Test
    public void categoryDistributionAndRecentTransactionsMatchData() {
        seedThreeCategories();
        // Five extra receipts so we can prove only the newest five are listed.
        for (int i = 1; i <= 5; i++) {
            DbSeed.insertReceipt(AppDriver.context(), "Riwayat " + i, 10_000 * i,
                    DbSeed.date(0, 9 + i, 8), "Tunai",
                    DbSeed.item("Item " + i, 1, 10_000 * i, 1));
        }
        AppDriver.launchToDashboard();
        AppDriver.requireLabel("Pengeluaran per Kategori");
        AppDriver.check(AppDriver.waitForLabel("Makanan", 20_000),
                "Kategori Makanan harus muncul");
        AppDriver.check(AppDriver.has("Minuman"),
                "Kategori Minuman harus muncul");
        AppDriver.check(AppDriver.has("Rumah Tangga"),
                "Kategori Rumah Tangga harus muncul");
        // The "Transaksi Terbaru" list sits below the fold.
        assertTrue("Transaksi terbaru (Riwayat 5) harus tampil",
                AppDriver.scrollUntil("Riwayat 5", 3));
        AppDriver.screenshot("TC-002-recent-list");
        // ...and the oldest of the seven (Toko Maju Jaya, day 3) must be pushed
        // out of the five-item "Transaksi Terbaru" list.
        assertTrue("Daftar terbaru dibatasi 5, transaksi tertua tidak boleh tampil",
                !AppDriver.has("Toko Maju Jaya"));
        AppDriver.screenshot("TC-002-dashboard-kategori");
    }

    /** TC-004 */
    @Test
    public void emptyDashboardShowsEmptyState() {
        AppDriver.launchToDashboard();
        assertTrue("Harus ada pesan kosong yang jelas",
                AppDriver.has("Belum ada pengeluaran"));
        assertTrue("Tidak boleh ada angka total menyesatkan",
                !AppDriver.has("Rp0\n"));
        assertTrue("Kartu jumlah struk harus menjelaskan belum ada struk",
                AppDriver.has("Belum ada struk periode ini"));
        AppDriver.screenshot("TC-004-empty-dashboard");
    }

    /** TC-006 */
    @Test
    public void dashboardFitsSmallScreen() {
        seedThreeCategories();
        try {
            AppDriver.shell("wm size 720x1280");
            AppDriver.shell("wm density 320");
            android.os.SystemClock.sleep(1500);
            AppDriver.launchToDashboard();
            assertTrue("Dashboard harus memuat data di layar kecil",
                    AppDriver.waitForLabel("Rp175.000", 25_000));
            AppDriver.requireScrolled("Pengeluaran per Kategori", 4);
            AppDriver.requireScrolled("Transaksi Terbaru", 4);
            AppDriver.screenshot("TC-006-small-screen-bottom");
            AppDriver.screenshot("TC-006-small-screen");
        } finally {
            AppDriver.closeActivity();
            AppDriver.shell("wm size reset");
            AppDriver.shell("wm density reset");
            android.os.SystemClock.sleep(1000);
        }
    }
}
