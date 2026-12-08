package com.example.smart_receipt.support;

import android.content.ContentValues;
import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.net.Uri;
import android.os.Environment;
import android.provider.MediaStore;

import androidx.test.platform.app.InstrumentationRegistry;
import androidx.test.uiautomator.By;
import androidx.test.uiautomator.UiObject2;

import java.io.InputStream;
import java.io.OutputStream;
import java.util.ArrayList;
import java.util.List;

/**
 * Drives the real scan pipeline: photo picker -> ML Kit OCR -> classifier ->
 * Review. The photo picker is a system app, so the image is first published to
 * MediaStore; the picker then lists it as the newest photo.
 */
public final class ScanSupport {

    public static final String FIXTURE_INDOMARET = "receipt_indomaret.png";
    public static final String FIXTURE_BLANK = "receipt_blank.png";

    private ScanSupport() {
    }

    /** Publishes a bundled fixture as a brand-new image in the gallery. */
    public static Uri publishAsset(String assetName) {
        Context app = AppDriver.context();
        Uri collection = MediaStore.Images.Media.EXTERNAL_CONTENT_URI;
        ContentValues values = new ContentValues();
        values.put(MediaStore.Images.Media.DISPLAY_NAME,
                "smartreceipt_" + System.currentTimeMillis() + "_" + assetName);
        values.put(MediaStore.Images.Media.MIME_TYPE, "image/png");
        values.put(MediaStore.Images.Media.RELATIVE_PATH,
                Environment.DIRECTORY_PICTURES + "/SmartReceiptTest");
        values.put(MediaStore.Images.Media.DATE_TAKEN, System.currentTimeMillis());
        values.put(MediaStore.Images.Media.IS_PENDING, 1);

        Uri uri = app.getContentResolver().insert(collection, values);
        if (uri == null) {
            throw new IllegalStateException("MediaStore menolak gambar uji");
        }
        try (InputStream in = InstrumentationRegistry.getInstrumentation()
                .getContext().getAssets().open("fixtures/" + assetName);
             OutputStream out = app.getContentResolver().openOutputStream(uri)) {
            byte[] buffer = new byte[8192];
            int read;
            while ((read = in.read(buffer)) > 0) {
                out.write(buffer, 0, read);
            }
        } catch (Exception e) {
            throw new RuntimeException("gagal menulis gambar uji", e);
        }

        ContentValues done = new ContentValues();
        done.put(MediaStore.Images.Media.IS_PENDING, 0);
        app.getContentResolver().update(uri, done, null, null);
        android.os.SystemClock.sleep(800);
        return uri;
    }

    /** Publishes bytes that are not a valid image (TC-016). */
    public static Uri publishCorruptImage() {
        Context app = AppDriver.context();
        ContentValues values = new ContentValues();
        values.put(MediaStore.Images.Media.DISPLAY_NAME,
                "smartreceipt_corrupt_" + System.currentTimeMillis() + ".png");
        values.put(MediaStore.Images.Media.MIME_TYPE, "image/png");
        values.put(MediaStore.Images.Media.RELATIVE_PATH,
                Environment.DIRECTORY_PICTURES + "/SmartReceiptTest");
        values.put(MediaStore.Images.Media.DATE_TAKEN, System.currentTimeMillis());
        values.put(MediaStore.Images.Media.IS_PENDING, 1);
        Uri uri = app.getContentResolver().insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                values);
        if (uri == null) {
            throw new IllegalStateException("MediaStore menolak gambar uji");
        }
        try (OutputStream out = app.getContentResolver().openOutputStream(uri)) {
            byte[] junk = new byte[2048];
            for (int i = 0; i < junk.length; i++) {
                junk[i] = (byte) ((i * 37) % 256);
            }
            out.write(junk);
        } catch (Exception e) {
            throw new RuntimeException("gagal menulis file rusak", e);
        }
        ContentValues done = new ContentValues();
        done.put(MediaStore.Images.Media.IS_PENDING, 0);
        app.getContentResolver().update(uri, done, null, null);
        android.os.SystemClock.sleep(800);
        return uri;
    }

    /** Opens Scan from the floating bottom bar. */
    public static void openScan() {
        AppDriver.tap("Scan");
        AppDriver.requireLabel("Pilih dari Galeri");
    }

    /** Taps "Pilih dari Galeri" and selects the newest photo in the picker. */
    public static void pickNewestPhoto() {
        AppDriver.tap("Pilih dari Galeri");
        boolean ready = AppDriver.device().wait(
                androidx.test.uiautomator.Until.hasObject(By.descContains("Foto diambil pada")),
                20_000);
        if (!ready) {
            AppDriver.screenshot("FAIL-picker-empty");
            throw new AssertionError("Photo picker tidak menampilkan foto");
        }
        UiObject2 newest = null;
        int bestY = Integer.MAX_VALUE;
        int bestX = Integer.MAX_VALUE;
        for (UiObject2 photo : AppDriver.device().findObjects(By.descContains("Foto diambil pada"))) {
            android.graphics.Rect bounds = photo.getVisibleBounds();
            if (bounds.centerY() < bestY
                    || (bounds.centerY() == bestY && bounds.centerX() < bestX)) {
                newest = photo;
                bestY = bounds.centerY();
                bestX = bounds.centerX();
            }
        }
        if (newest == null) {
            AppDriver.screenshot("FAIL-picker-none");
            throw new AssertionError("Tidak ada foto yang bisa dipilih");
        }
        newest.click();
        android.os.SystemClock.sleep(600);
    }

    /**
     * Waits until OCR + classification finish. Returns true when the
     * classification screen is up, false when the OCR error screen is shown.
     */
    public static boolean waitForProcessingResult() {
        long deadline = android.os.SystemClock.uptimeMillis() + 180_000;
        while (android.os.SystemClock.uptimeMillis() < deadline) {
            if (AppDriver.has("Lanjut ke Review")) {
                return true;
            }
            if (AppDriver.has("OCR Gagal")) {
                return false;
            }
            if (AppDriver.has("Struk tidak terdeteksi")) {
                return false;
            }
            android.os.SystemClock.sleep(250);
        }
        AppDriver.screenshot("FAIL-ocr-timeout");
        throw new AssertionError("OCR tidak selesai dalam 180 detik");
    }

    /** Full gallery path, ending on the Review screen. */
    public static void scanGalleryToReview(String assetName) {
        for (int attempt = 0; attempt < 2; attempt++) {
            publishAsset(assetName);
            openScan();
            pickNewestPhoto();
            if (!waitForProcessingResult()) {
                AppDriver.screenshot("FAIL-ocr-error");
                throw new AssertionError("OCR gagal pada gambar uji " + assetName);
            }
            AppDriver.tap("Lanjut ke Review");
            if (AppDriver.waitForLabel("Review Transaksi", 25_000)) {
                return;
            }
            // OCR finished but Review did not open (e.g. the tap landed while
            // the classification screen was still settling): try once more.
            AppDriver.screenshot("FAIL-review-not-opened");
            AppDriver.launchToDashboard();
        }
        throw new AssertionError("Lembar Review tidak terbuka untuk " + assetName);
    }

    /**
     * Taps "Simpan Transaksi" and waits for the confirmation screen.
     *
     * <p>Retries: right after a bottom sheet closes, Flutter's fade-out scrim
     * can still be on top of the button for a few frames and swallow the tap.
     */
    public static void saveReview() {
        for (int attempt = 0; attempt < 3; attempt++) {
            android.os.SystemClock.sleep(700);
            AppDriver.tap("Simpan Transaksi");
            if (AppDriver.waitForLabel("Transaksi Tersimpan", 20_000)) {
                return;
            }
        }
        AppDriver.screenshot("FAIL-save-review");
        throw new AssertionError("Transaksi tidak tersimpan setelah 3 percobaan");
    }

    public static Bitmap decodeAsset(String assetName) throws Exception {
        try (InputStream in = InstrumentationRegistry.getInstrumentation()
                .getContext().getAssets().open("fixtures/" + assetName)) {
            return BitmapFactory.decodeStream(in);
        }
    }

    /** All semantics nodes on screen, for coarse "was it rendered" checks. */
    public static List<UiObject2> allNodes() {
        return new ArrayList<>(AppDriver.device().findObjects(By.clazz("android.view.View")));
    }
}
