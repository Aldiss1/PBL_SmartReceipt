package com.example.smart_receipt;

import static org.junit.Assert.assertTrue;

import androidx.test.ext.junit.runners.AndroidJUnit4;

import com.example.smart_receipt.support.AppDriver;
import com.example.smart_receipt.support.DbSeed;

import org.junit.After;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;

/** TS-009 / TS-010 — Riwayat, pencarian, dan filter. */
@RunWith(AndroidJUnit4.class)
public class HistoryTest {

    @Before
    public void setUp() {
        DbSeed.wipeReceipts(AppDriver.context());
    }

    @After
    public void tearDown() {
        AppDriver.closeActivity();
    }

    private void seedFiveReceipts() {
        DbSeed.insertReceipt(AppDriver.context(), "Indomaret", 75_000,
                DbSeed.date(0, 18, 10), "Tunai",
                DbSeed.item("Beras", 1, 75_000, 1));
        DbSeed.insertReceipt(AppDriver.context(), "INDOMARET Point", 30_000,
                DbSeed.date(0, 17, 11), "Debit",
                DbSeed.item("Teh Botol", 2, 15_000, 2));
        DbSeed.insertReceipt(AppDriver.context(), "Alfamart", 45_000,
                DbSeed.date(0, 16, 12), "Tunai",
                DbSeed.item("Sabun Mandi", 1, 45_000, 3));
        DbSeed.insertReceipt(AppDriver.context(), "Toko Sumber", 20_000,
                DbSeed.date(0, 15, 13), "Tunai",
                DbSeed.item("Pulpen", 1, 20_000, 3));
        DbSeed.insertReceipt(AppDriver.context(), "Warung Bu Sri", 15_000,
                DbSeed.date(0, 14, 14), "Tunai",
                DbSeed.item("Aqua", 1, 15_000, 2));
    }

    private void openHistory() {
        AppDriver.launchToDashboard();
        AppDriver.tap("Riwayat");
        AppDriver.requireLabel("Riwayat Transaksi");
    }

    private int topOf(String label) {
        AppDriver.Node node = AppDriver.find(label);
        return node == null ? Integer.MAX_VALUE : node.bounds().top;
    }

    /** TC-027 */
    @Test
    public void historyIsSortedByDateDescendingWithCorrectCount() {
        seedFiveReceipts();
        openHistory();
        AppDriver.requireLabel("5 transaksi tercatat");
        AppDriver.screenshot("TC-027-history-top");
        AppDriver.check(AppDriver.waitForLabel("Indomaret", 10_000),
                "Kartu Indomaret (terbaru) harus tampil");
        AppDriver.check(AppDriver.waitForLabel("Warung Bu Sri", 10_000),
                "Kartu Warung Bu Sri (terlama) harus tampil");
        AppDriver.check(topOf("Indomaret") < topOf("Warung Bu Sri"),
                "Urutan harus tanggal menurun: Indomaret di atas Warung Bu Sri");
        AppDriver.check(AppDriver.has("1 item"), "Jumlah item per kartu harus tampil");
        AppDriver.screenshot("TC-027-history");
    }

    /** TC-028 */
    @Test
    public void emptyHistoryShowsEmptyState() {
        openHistory();
        AppDriver.requireLabel("Belum Ada Transaksi");
        assertTrue("Harus ada arahan untuk memindai struk",
                AppDriver.has("Scan Struk Sekarang"));
        AppDriver.screenshot("TC-028-empty-history");
    }

    /** TC-030 */
    @Test
    public void searchByStoreIsCaseInsensitive() {
        seedFiveReceipts();
        openHistory();
        AppDriver.tapEditText();
        AppDriver.typeIntoField("indomaret");
        AppDriver.hideKeyboard();
        AppDriver.requireLabel("2 dari 5 transaksi");
        AppDriver.screenshot("TC-030-search-result");
        AppDriver.check(AppDriver.waitForLabel("Indomaret", 10_000),
                "Transaksi Indomaret pertama harus tampil");
        AppDriver.check(AppDriver.waitForLabel("INDOMARET Point", 10_000),
                "Transaksi INDOMARET Point harus tampil (pencarian tidak case-sensitive)");
        AppDriver.check(!AppDriver.has("Alfamart"),
                "Alfamart tidak boleh ikut tampil");
        AppDriver.screenshot("TC-030-search");
    }

    /** TC-031 */
    @Test
    public void categoryChipFiltersTheList() {
        seedFiveReceipts();
        openHistory();
        AppDriver.tapSmallest("Minuman");
        AppDriver.requireLabel("2 dari 5 transaksi");
        AppDriver.screenshot("TC-031-filter-chip");
        AppDriver.check(AppDriver.waitForLabel("INDOMARET Point", 10_000),
                "Transaksi beritem Minuman harus tampil");
        AppDriver.check(AppDriver.waitForLabel("Warung Bu Sri", 10_000),
                "Transaksi beritem Minuman kedua harus tampil");
        AppDriver.check(!AppDriver.has("Alfamart"),
                "Transaksi tanpa item Minuman harus tersaring");
        AppDriver.screenshot("TC-031-filter-chip");
    }

    /** TC-032 */
    @Test
    public void emptySearchResultOffersResetFilter() {
        seedFiveReceipts();
        openHistory();
        AppDriver.tapEditText();
        AppDriver.typeIntoField("zzzz-tidak-ada");
        AppDriver.hideKeyboard();
        AppDriver.requireLabel("Transaksi Tidak Ditemukan");
        AppDriver.screenshot("TC-032-no-result");
        AppDriver.tapClear("Reset Filter");
        AppDriver.screenshot("TC-032-after-reset");
        assertTrue("Daftar harus kembali penuh setelah reset",
                AppDriver.waitForLabel("5 transaksi tercatat", 10_000));
        assertTrue("Kartu transaksi harus muncul lagi",
                AppDriver.waitForLabel("Indomaret", 10_000));
    }

    /** TC-033 */
    @Test
    public void clearingKeywordRestoresFullList() {
        seedFiveReceipts();
        openHistory();
        AppDriver.tapEditText();
        AppDriver.typeIntoField("alfamart");
        AppDriver.hideKeyboard();
        AppDriver.requireLabel("1 dari 5 transaksi");
        AppDriver.tapEditText();
        AppDriver.clearTextField(8);
        AppDriver.requireLabel("5 transaksi tercatat", 10_000);
        AppDriver.screenshot("TC-033-cleared");
    }
}
