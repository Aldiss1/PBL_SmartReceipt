package com.example.smart_receipt;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import androidx.test.ext.junit.runners.AndroidJUnit4;

import com.example.smart_receipt.support.AppDriver;
import com.example.smart_receipt.support.DbSeed;

import org.junit.After;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;

import java.util.List;

/** TS-016 — Pengaturan (mode gelap, notifikasi, info aplikasi). */
@RunWith(AndroidJUnit4.class)
public class SettingsTest {

    @Before
    public void setUp() {
        DbSeed.wipeReceipts(AppDriver.context());
        DbSeed.insertReceipt(AppDriver.context(), "Toko A", 50_000,
                DbSeed.date(0, 10, 9), "Tunai", DbSeed.item("Beras", 1, 50_000, 1));
    }

    @After
    public void tearDown() {
        AppDriver.closeActivity();
    }

    private void openSettings() {
        AppDriver.launchToDashboard();
        AppDriver.tap("Pengaturan");
        AppDriver.requireLabel("Preferensi");
    }

    private List<AppDriver.Node> switches() {
        return AppDriver.findSwitches();
    }

    /** TC-049 */
    @Test
    public void darkModeToggleChangesThemeImmediatelyAndPersists() {
        openSettings();
        assertEquals("Harus ada dua switch preferensi", 2, switches().size());
        boolean before = switches().get(0).checked();
        AppDriver.tapSwitch(0);
        android.os.SystemClock.sleep(800);
        boolean after = switches().get(0).checked();
        assertTrue("Switch mode gelap harus berubah state", before != after);
        AppDriver.screenshot("TC-049-dark-toggled");

        // The theme must be applied app-wide: navigate away and back.
        AppDriver.tap("Beranda");
        AppDriver.requireLabel("Pengeluaran Bulan Ini");
        assertTrue("Tema tidak boleh reset saat berpindah tab",
                switchesAfterNavigateBack() == after);
        AppDriver.screenshot("TC-049-dashboard-theme");

        // Restore the original preference so the device is left as found.
        AppDriver.tap("Pengaturan");
        if (switches().get(0).checked() != after) {
            AppDriver.tapSwitch(0);
        }
    }

    private boolean switchesAfterNavigateBack() {
        AppDriver.tap("Pengaturan");
        AppDriver.requireLabel("Preferensi");
        return switches().get(0).checked();
    }

    /** TC-050 */
    @Test
    public void notificationToggleKeepsItsState() {
        openSettings();
        boolean before = switches().get(1).checked();
        AppDriver.tapSwitch(1);
        android.os.SystemClock.sleep(600);
        boolean after = switches().get(1).checked();
        assertTrue("Switch notifikasi harus berubah state", before != after);

        AppDriver.tap("Beranda");
        AppDriver.requireLabel("Pengeluaran Bulan Ini");
        AppDriver.tap("Pengaturan");
        AppDriver.requireLabel("Preferensi");
        boolean reopened = switches().get(1).checked();
        AppDriver.screenshot("TC-050-notification");
        assertEquals("Preferensi notifikasi harus bertahan setelah layar dibuka ulang",
                after, reopened);
    }

    /** TC-051 */
    @Test
    public void currencyInfoAndAboutLinkAreAvailable() {
        openSettings();
        boolean hasCurrency = AppDriver.has("Mata Uang") || AppDriver.has("IDR");
        AppDriver.screenshot("TC-051-settings");

        AppDriver.tap("Tentang Aplikasi");
        boolean aboutOpened = AppDriver.waitForAnyLabel(
                new String[]{"Tentang Aplikasi", "Versi", "Smart Receipt"}, 3000);
        // The link itself is the "Tentang Aplikasi" row, so check whether a new
        // surface (dialog/screen) appeared instead of relying on the same label.
        boolean dialog = AppDriver.has("Tutup") || AppDriver.has("Versi 1.0.0")
                || AppDriver.has("SmartReceipt Analyzer");
        AppDriver.screenshot("TC-051-about");

        assertTrue("Info mata uang IDR harus tersedia di Pengaturan", hasCurrency);
        assertTrue("Tautan Tentang Aplikasi harus membuka info", dialog && aboutOpened);
    }
}
