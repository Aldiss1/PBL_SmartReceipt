package com.example.smart_receipt;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import androidx.test.ext.junit.runners.AndroidJUnit4;

import com.example.smart_receipt.support.AppDriver;
import com.example.smart_receipt.support.DbSeed;
import com.example.smart_receipt.support.ScanSupport;

import org.junit.After;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;

import java.util.List;

/**
 * TS-003 … TS-008 — Pemindaian, Review, dan Penyimpanan.
 *
 * <p>The real gallery picker, the real ML Kit OCR and the real TF-IDF/Naive
 * Bayes classifier run for every test that scans; only the photo source is
 * injected (a bundled receipt photo published to MediaStore).
 */
@RunWith(AndroidJUnit4.class)
public class ScanTest {

    @Before
    public void setUp() {
        DbSeed.wipeReceipts(AppDriver.context());
    }

    @After
    public void tearDown() {
        AppDriver.closeActivity();
    }

    /**
     * TC-007 / TC-008 / TC-009 / TC-011 / TC-018 — one real scan exercises the
     * whole chain: gallery -> OCR -> parsing -> classification -> Review.
     */
    @Test
    public void galleryPhotoRunsOcrClassificationAndOpensCompleteReview() {
        AppDriver.launchToDashboard();
        ScanSupport.scanGalleryToReview(ScanSupport.FIXTURE_INDOMARET);

        // Classification result screen -> Review (TC-009).
        assertTrue("Nama toko hasil parsing harus Indomaret",
                AppDriver.has("Indomaret"));
        assertTrue("Tanggal hasil parsing harus 13 Sep 2026",
                AppDriver.has("13 Sep 2026"));
        // Review must expose the parsed items, their categories and totals.
        AppDriver.requireScrolled("INDOMIE GORENG", 8);
        assertTrue("Item pertama hasil OCR harus tampil",
                AppDriver.has("INDOMIE GORENG"));
        assertTrue("Item minuman hasil OCR harus tampil",
                AppDriver.scrollUntil("AQUA", 4));
        assertTrue("Kategori Makanan harus muncul",
                AppDriver.waitForLabel("Makanan", 15_000));
        assertTrue("Kategori Minuman harus muncul",
                AppDriver.scrollUntil("Minuman", 4));
        assertTrue("Subtotal item hasil parsing harus Rp29.500",
                AppDriver.scrollUntil("Rp29.500", 3));
        AppDriver.screenshot("TC-007-review-complete");
    }

    /** TC-010 */
    @Test
    public void processingCannotStartWithoutAnImage() {
        AppDriver.launchToDashboard();
        ScanSupport.openScan();
        assertTrue("Layar scan harus punya aksi kamera", AppDriver.has("Ambil Foto"));
        assertTrue("Layar scan harus punya aksi galeri",
                AppDriver.has("Pilih dari Galeri"));
        assertTrue("Tidak boleh ada tombol proses yang aktif tanpa gambar",
                !AppDriver.has("Process Receipt") || !AppDriver.has("Proses"));
        AppDriver.screenshot("TC-010-scan-idle");
    }

    /** TC-011 — gallery path specifically (pair of TC-007). */
    @Test
    public void galleryImageIsProcessedLikeCamera() {
        AppDriver.launchToDashboard();
        ScanSupport.publishAsset(ScanSupport.FIXTURE_INDOMARET);
        ScanSupport.openScan();
        ScanSupport.pickNewestPhoto();
        // A preview/confirmation step is expected before processing (TC-012),
        // but the app jumps straight into OCR.
        boolean processing = AppDriver.waitForLabel("Memproses OCR", 10_000)
                || AppDriver.has("Klasifikasi Kategori");
        AppDriver.screenshot("TC-011-gallery-processing");
        assertTrue("Gambar galeri harus masuk ke pipeline OCR", processing);
        assertTrue("Hasil OCR harus selesai", ScanSupport.waitForProcessingResult());
    }

    /**
     * TC-012 — UC-02 alternatif 5a: a preview with "Retake Photo" must be shown
     * before processing.
     */
    @Test
    public void retakeBeforeProcessingIsAvailable() {
        AppDriver.launchToDashboard();
        ScanSupport.publishAsset(ScanSupport.FIXTURE_INDOMARET);
        ScanSupport.openScan();
        ScanSupport.pickNewestPhoto();
        boolean preview = AppDriver.waitForAnyLabel(
                new String[]{"Foto Ulang", "Ambil Ulang", "Gunakan Foto"}, 15_000);
        boolean alreadyProcessing = AppDriver.has("Memproses OCR")
                || AppDriver.has("Klasifikasi Kategori");
        AppDriver.screenshot("TC-012-after-pick");
        assertTrue("Setelah memilih gambar harus ada pratinjau dengan opsi ganti "
                        + "foto (aktual: langsung memproses=" + alreadyProcessing
                        + ", pratinjau=" + preview + ")",
                preview);
    }

    /** TC-016 — a corrupt image file must produce an error, not a crash. */
    @Test
    public void corruptImageFileShowsError() {
        AppDriver.launchToDashboard();
        ScanSupport.publishCorruptImage();
        ScanSupport.openScan();
        ScanSupport.pickNewestPhoto();
        boolean error = AppDriver.waitForAnyLabel(
                new String[]{"Gagal", "tidak dapat", "tidak bisa", "OCR Gagal"}, 60_000);
        AppDriver.screenshot("TC-016-corrupt-image");
        assertTrue("Gambar rusak harus menghasilkan pesan galat yang terbaca, "
                + "bukan crash", error);
        assertTrue("Aplikasi harus tetap responsif",
                AppDriver.has("Scan Struk") || AppDriver.has("Coba Lagi"));
    }

    /** TC-014 */
    @Test
    public void photoWithoutReceiptPaperIsRejected() {
        AppDriver.launchToDashboard();
        ScanSupport.publishAsset(ScanSupport.FIXTURE_BLANK);
        ScanSupport.openScan();
        ScanSupport.pickNewestPhoto();
        boolean warned = AppDriver.waitForLabel("Tidak ada teks yang terbaca", 90_000);
        AppDriver.screenshot("TC-014-blank-photo");
        assertTrue("Foto tanpa struk harus memberi pesan 'tidak ada teks terbaca'",
                warned);
        assertTrue("Harus tersedia opsi mengulang",
                AppDriver.has("Coba Lagi") && AppDriver.has("Ambil Ulang Foto"));
        assertTrue("Tidak boleh masuk Review kosong",
                !AppDriver.has("Review Transaksi"));
    }

    /** TC-019 */
    @Test
    public void correctedItemPriceIsPersisted() {
        AppDriver.launchToDashboard();
        ScanSupport.scanGalleryToReview(ScanSupport.FIXTURE_INDOMARET);

        AppDriver.tapItemEditor("INDOMIE GORENG");
        AppDriver.requireLabel("Edit Item");
        List<AppDriver.Node> fields = AppDriver.findEditTexts();
        assertTrue("Editor item harus punya kolom nama dan harga", fields.size() >= 2);
        AppDriver.replaceText(AppDriver.findBottomEditText(), "30000", true);
        AppDriver.screenshot("TC-019-edited-price");
        AppDriver.tap("Simpan Perubahan");
        AppDriver.requireLabel("Review Transaksi");

        ScanSupport.saveReview();
        String price = DbSeed.queryString(AppDriver.context(),
                "SELECT unit_price FROM transactions WHERE item_name LIKE 'INDOMIE%'");
        AppDriver.screenshot("TC-019-corrected-price");
        assertTrue("Harga hasil koreksi harus tersimpan, aktual: " + price,
                "30000".equals(price) || "30000.0".equals(price));
    }

    /** TC-020 */
    @Test
    public void categoryChangeFromReviewIsPersisted() {
        AppDriver.launchToDashboard();
        ScanSupport.scanGalleryToReview(ScanSupport.FIXTURE_INDOMARET);

        AppDriver.requireScrolled("INDOMIE GORENG", 8);
        assertTrue("Chip kategori item harus terlihat",
                AppDriver.scrollUntil("Makanan", 4));
        AppDriver.tapSmallest("Makanan");
        AppDriver.requireLabel("Pilih Kategori");
        AppDriver.tapExact("Minuman");
        AppDriver.requireLabel("Review Transaksi", 10_000);
        assertTrue("Chip kategori item harus berubah ke Minuman",
                AppDriver.waitForLabel("Minuman", 5_000));

        ScanSupport.saveReview();
        String category = DbSeed.queryString(AppDriver.context(),
                "SELECT c.name FROM transactions t JOIN categories c"
                        + " ON c.id = t.category_id WHERE t.item_name LIKE 'INDOMIE%'");
        AppDriver.screenshot("TC-020-category-changed");
        assertEquals("Kategori hasil koreksi harus tersimpan", "Minuman", category);
    }

    /** TC-022 */
    @Test
    public void cancellingReviewReturnsToScanWithoutSaving() {
        AppDriver.launchToDashboard();
        ScanSupport.scanGalleryToReview(ScanSupport.FIXTURE_INDOMARET);
        AppDriver.back();
        boolean backOnScan = AppDriver.waitForLabel("Ambil foto struk belanja", 10_000);
        boolean backOnClassification =
                AppDriver.has("Klasifikasi Kategori");
        AppDriver.screenshot("TC-022-cancelled-review");
        // UC-03 alternatif 7a asks for the Scan screen; the app returns to the
        // classification screen instead, so this stays a Failed assertion
        // unless the flow is corrected.
        assertTrue("Harus kembali ke layar scan (aktual: "
                        + (backOnClassification ? "Klasifikasi Kategori"
                            : backOnScan ? "Scan" : "layar lain") + ")",
                backOnScan);
        assertEquals("Tidak boleh ada data tersimpan", 0,
                DbSeed.countReceipts(AppDriver.context()));
        assertTrue("Tidak boleh ada notifikasi sukses palsu",
                !AppDriver.has("Transaksi Tersimpan"));
    }

    /** TC-024 + TC-003 */
    @Test
    public void savingPersistsReceiptItemsAndRefreshesDashboard() {
        AppDriver.launchToDashboard();
        assertTrue("Awal: dashboard kosong", AppDriver.has("Belum ada pengeluaran"));
        ScanSupport.scanGalleryToReview(ScanSupport.FIXTURE_INDOMARET);
        ScanSupport.saveReview();

        assertEquals("Receipt harus tersimpan", 1, DbSeed.countReceipts(AppDriver.context()));
        int items = DbSeed.countTransactions(AppDriver.context());
        assertTrue("Seluruh item harus tersimpan (5 item)", items == 5);
        String orphan = DbSeed.queryString(AppDriver.context(),
                "SELECT COUNT(*) FROM transactions WHERE receipt_id NOT IN"
                        + " (SELECT id FROM receipts)");
        assertEquals("Tidak boleh ada item yatim", "0", orphan);
        AppDriver.screenshot("TC-024-saved");

        AppDriver.tap("Kembali ke Beranda");
        AppDriver.requireLabel("Beranda", 15_000);
        assertTrue("Dashboard harus menampilkan total struk baru",
                AppDriver.waitForLabel("Rp32.745", 15_000));
        assertTrue("Jumlah struk harus bertambah",
                AppDriver.waitForLabel("1 struk", 10_000));
        AppDriver.screenshot("TC-003-dashboard-refreshed");
    }
}
