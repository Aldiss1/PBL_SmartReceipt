package com.example.smart_receipt;

import static org.junit.Assert.assertTrue;

import androidx.test.ext.junit.runners.AndroidJUnit4;

import com.example.smart_receipt.support.AppDriver;
import com.example.smart_receipt.support.DbSeed;

import org.junit.After;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;

import java.io.File;

/**
 * TS-002 E1 / TS-009 E1 — behaviour when the local database cannot be read.
 *
 * <p>Kept in its own class, named to sort last, because the failure is induced by
 * overwriting the database file: it is the only suite that mutates storage, and
 * isolating it keeps the functional suites from inheriting a half-broken file.
 */
@RunWith(AndroidJUnit4.class)
public class ZResilienceTest {

    private File backup;

    @Before
    public void setUp() {
        DbSeed.wipeReceipts(AppDriver.context());
        DbSeed.insertReceipt(AppDriver.context(), "Toko Rusak", 50_000,
                DbSeed.date(0, 10, 9), "Tunai", DbSeed.item("Beras", 1, 50_000, 1));
    }

    @After
    public void tearDown() {
        AppDriver.closeActivity();
        if (backup != null) {
            DbSeed.restore(AppDriver.context(), backup);
            backup = null;
        }
        // Fresh activity so the next suite starts from a working database.
        AppDriver.relaunch();
        AppDriver.waitForLabel("Beranda", 30_000);
    }

    /** TC-005 — dashboard must explain the failure instead of showing zeros. */
    @Test
    public void dashboardShowsFriendlyErrorWhenDatabaseIsUnreadable() {
        AppDriver.launchToDashboard();
        AppDriver.requireLabel("Pengeluaran Bulan Ini", 25_000);

        AppDriver.closeActivity();
        backup = DbSeed.corrupt(AppDriver.context());
        AppDriver.relaunch();

        boolean friendly = AppDriver.waitForAnyLabel(
                new String[]{"Gagal memuat data", "Terjadi kesalahan",
                        "database", "Gagal"},
                20_000);
        AppDriver.screenshot("TC-005-database-error");
        boolean stillUsable = AppDriver.has("Beranda") || AppDriver.has("Pengaturan");
        boolean showsMisleadingZero = AppDriver.has("Rp0");

        assertTrue("Aplikasi harus tetap dapat dinavigasi, tidak force close",
                stillUsable);
        assertTrue("Harus ada pesan galat yang terlihat pengguna (bukan dashboard "
                + "nol tanpa penjelasan; aktual menampilkan 'Rp0'="
                + showsMisleadingZero + ")", friendly);
    }

    /** TC-029 — the history tab must report the read failure. */
    @Test
    public void historyShowsFriendlyErrorWhenDatabaseIsUnreadable() {
        AppDriver.launchToDashboard();
        AppDriver.tap("Riwayat");
        AppDriver.requireLabel("Riwayat Transaksi");

        AppDriver.closeActivity();
        backup = DbSeed.corrupt(AppDriver.context());
        AppDriver.relaunch();
        AppDriver.requireLabel("Beranda", 25_000);
        AppDriver.tap("Riwayat");

        boolean friendly = AppDriver.waitForAnyLabel(
                new String[]{"Gagal memuat data", "Terjadi kesalahan", "Gagal"},
                20_000);
        AppDriver.screenshot("TC-029-history-error");
        assertTrue("Riwayat harus menampilkan pesan galat saat data gagal dibaca",
                friendly);
    }
}
