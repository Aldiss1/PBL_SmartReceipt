package id.ac.polinema.smartreceipt.ocr;

/**
 * Satu baris teks hasil OCR beserta kotak pembatasnya dalam piksel gambar,
 * padanan dari {@code OcrLine} di {@code lib/ocr/ocr_raw_text.dart}.
 */
public final class OcrLine {

    private final String text;
    private final double left;
    private final double top;
    private final double right;
    private final double bottom;

    public OcrLine(String text, double left, double top, double right, double bottom) {
        this.text = text;
        this.left = left;
        this.top = top;
        this.right = right;
        this.bottom = bottom;
    }

    public String getText() {
        return text;
    }

    public double getLeft() {
        return left;
    }

    public double getTop() {
        return top;
    }

    public double getRight() {
        return right;
    }

    public double getBottom() {
        return bottom;
    }

    public double centerY() {
        return (top + bottom) / 2;
    }

    @Override
    public String toString() {
        return "OcrLine(\"" + text + "\")";
    }
}
