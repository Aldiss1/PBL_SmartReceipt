package id.ac.polinema.smartreceipt.ocr;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/**
 * Keluaran mentah OCR: baris yang dikenali beserta geometrinya di gambar, plus
 * teks gabungan. Bebas dari tipe plugin supaya bisa diurai dan diuji tanpa
 * perangkat, padanan dari {@code OcrRawResult} di
 * {@code lib/ocr/ocr_raw_text.dart}.
 */
public final class OcrRawResult {

    private final List<OcrLine> lines;
    private final String fullText;

    public OcrRawResult(List<OcrLine> lines, String fullText) {
        this.lines = Collections.unmodifiableList(new ArrayList<>(lines));
        this.fullText = fullText;
    }

    public static OcrRawResult empty() {
        return new OcrRawResult(List.of(), "");
    }

    public List<OcrLine> getLines() {
        return lines;
    }

    public String getFullText() {
        return fullText;
    }

    public boolean isEmpty() {
        return lines.isEmpty() || fullText.trim().isEmpty();
    }

    /**
     * Rata-rata confidence per baris tidak diekspos ML Kit, jadi kualitas teks
     * didekati dari banyaknya baris yang bisa dipakai.
     */
    public int lineCount() {
        return lines.size();
    }
}
