package id.ac.polinema.smartreceipt.util;

/**
 * Format angka Rupiah, padanan dari fungsi {@code rupiah()} di
 * {@code lib/models/models.dart}.
 *
 * <p>Aturannya: pemisah ribuan memakai titik, tidak ada desimal, nilai negatif
 * diberi tanda minus sebelum {@code Rp}. Contoh: {@code 1420000} menjadi
 * {@code Rp1.420.000}, sedangkan {@code -1000} menjadi {@code -Rp1.000}.
 */
public final class RupiahFormatter {

    private RupiahFormatter() {
    }

    public static String rupiah(long value) {
        String digits = Long.toString(Math.abs(value));
        StringBuilder buffer = new StringBuilder();
        for (int i = 0; i < digits.length(); i++) {
            if (i > 0 && (digits.length() - i) % 3 == 0) {
                buffer.append('.');
            }
            buffer.append(digits.charAt(i));
        }
        return (value < 0 ? "-" : "") + "Rp" + buffer;
    }
}
