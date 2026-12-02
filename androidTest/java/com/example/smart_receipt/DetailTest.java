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

/** TS-011 / TS-017 / TS-018 — Detail, hapus, dan edit transaksi. */
@RunWith(AndroidJUnit4.class)
public class DetailTest {

    private long receiptId;

    @Before
    public void setUp() {
        DbSeed.wipeReceipts(AppDriver.context());
        receiptId = DbSeed.insertReceipt(AppDriver.context(), "Toko ABC", 60_000,
                DbSeed.date(0, 18, 9), "Tunai",
                DbSeed.item("Kopi", 1, 20_000, 1),
                DbSeed.item("Teh", 2, 10_000, 2),
                DbSeed.item("Sabun", 2, 10_000, 3));
        AppDriver.launchToDashboard();
        AppDriver.tap("Riwayat");
        AppDriver.requireLabel("Riwayat Transaksi");
        AppDriver.tap("Toko ABC");
        AppDriver.requireLabel("Detail Transaksi");
    }

    @After
    public void tearDown() {
        DbSeed.makeWritable(AppDriver.context());
        AppDriver.closeActivity();
    }

    /** TC-034 */
    @Test
    public void detailShowsHeaderItemsAndTotals() {
        assertTrue("Nama toko harus tampil", AppDriver.has("Toko ABC"));
        assertTrue("Metode bayar harus tampil", AppDriver.has("Tunai"));
        assertTrue("Total pembayaran harus tampil", AppDriver.has("Rp60.000"));
        assertTrue("Daftar item harus tampil", AppDriver.has("Rincian Item"));
        assertTrue("Item Kopi harus tampil", AppDriver.has("Kopi"));
        assertTrue("Item Teh harus tampil", AppDriver.has("Teh"));
        assertTrue("Item Sabun harus tampil", AppDriver.has("Sabun"));
        // itemCount counts lines, not quantities: 3 lines (qty 1 + 2 + 2).
        AppDriver.check(AppDriver.has("3 item"), "Jumlah baris item harus 3");
        assertTrue("Subtotal harus tampil", AppDriver.scrollUntil("Subtotal", 3));
        assertTrue("Total harus tampil", AppDriver.has("Total"));
        AppDriver.screenshot("TC-034-detail");
    }

    /** TC-035 */
    @Test
    public void editAndDeleteActionsAreAvailableFromDetail() {
        AppDriver.tapTopBarAction(0);
        if (!AppDriver.waitForLabel("Edit Transaksi", 5000)) {
            AppDriver.tapTopBarAction(0);
        }
        AppDriver.requireLabel("Edit Transaksi");
        AppDriver.back();
        AppDriver.requireLabel("Detail Transaksi");
        AppDriver.tapTopBarAction(1);
        AppDriver.requireLabel("Hapus transaksi?");
        AppDriver.tapExact("Batal");
        AppDriver.requireLabel("Detail Transaksi");
        AppDriver.screenshot("TC-035-detail-actions");
    }

    /** TC-052 */
    @Test
    public void deleteWithConfirmationRemovesReceiptAndItems() {
        int transactionsBefore = DbSeed.countTransactions(AppDriver.context());
        assertEquals("Pre-condition: 3 item tersimpan", 3, transactionsBefore);

        AppDriver.tapTopBarAction(1);
        AppDriver.requireLabel("Hapus transaksi?");
        AppDriver.tapExact("Hapus");
        AppDriver.requireLabel("Riwayat Transaksi", 10_000);
        assertEquals("Receipt harus terhapus", 0, DbSeed.countReceipts(AppDriver.context()));
        assertEquals("Item harus ikut terhapus (CASCADE)", 0,
                DbSeed.countTransactions(AppDriver.context()));
        AppDriver.requireLabel("Belum Ada Transaksi");
        AppDriver.screenshot("TC-052-delete");
    }

    /** TC-053 */
    @Test
    public void cancelDeleteKeepsData() {
        AppDriver.tapTopBarAction(1);
        AppDriver.requireLabel("Hapus transaksi?");
        AppDriver.tapExact("Batal");
        AppDriver.requireLabel("Detail Transaksi");
        assertEquals("Data tidak boleh berubah", 1,
                DbSeed.countReceipts(AppDriver.context()));
        assertTrue("Detail harus tetap menampilkan transaksi",
                AppDriver.has("Toko ABC"));
    }

    /** TC-055 */
    @Test
    public void editAndSaveUpdatesDatabaseAndScreen() {
        AppDriver.tapTopBarAction(0);
        if (!AppDriver.waitForLabel("Edit Transaksi", 5000)) {
            AppDriver.tapTopBarAction(0);
        }
        AppDriver.requireLabel("Edit Transaksi");
        AppDriver.tap("Toko ABC");
        AppDriver.requireLabel("Edit Nama Toko");
        AppDriver.replaceText(AppDriver.findEditText(), "Toko Baru", false);
        AppDriver.tap("Simpan Nama Toko");
        AppDriver.requireLabel("Edit Transaksi");
        AppDriver.tap("Simpan Perubahan");
        boolean saved = AppDriver.waitForLabel("Perubahan transaksi disimpan", 10_000)
                || AppDriver.waitForLabel("Toko Baru", 5_000);
        AppDriver.screenshot("TC-055-edit-saved");
        assertEquals("Nama toko di database harus berubah", "Toko Baru",
                DbSeed.queryString(AppDriver.context(),
                        "SELECT store_name FROM receipts WHERE id = ?",
                        String.valueOf(receiptId)));
        assertTrue("Perubahan harus terlihat di layar", saved);
    }

    /** TC-056 */
    @Test
    public void cancelEditLeavesDataUnchanged() {
        AppDriver.tapTopBarAction(0);
        if (!AppDriver.waitForLabel("Edit Transaksi", 5000)) {
            AppDriver.tapTopBarAction(0);
        }
        AppDriver.requireLabel("Edit Transaksi");
        AppDriver.tap("Toko ABC");
        AppDriver.requireLabel("Edit Nama Toko");
        AppDriver.replaceText(AppDriver.findEditText(), "Toko Lain", false);
        AppDriver.tapExact("Batal");
        AppDriver.requireLabel("Edit Transaksi");
        AppDriver.back();
        AppDriver.requireLabel("Detail Transaksi");
        assertEquals("Nama toko tidak boleh berubah", "Toko ABC",
                DbSeed.queryString(AppDriver.context(),
                        "SELECT store_name FROM receipts WHERE id = ?",
                        String.valueOf(receiptId)));
        assertTrue("Detail harus menampilkan nama lama", AppDriver.has("Toko ABC"));
    }

}
