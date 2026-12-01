package id.ac.polinema.smartreceipt.util;

import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Nested;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.junit.jupiter.params.provider.ValueSource;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * Unit test untuk {@link RupiahFormatter}, padanan perilaku {@code rupiah()} di
 * {@code lib/models/models.dart}.
 *
 * <p>Teknik yang dipakai: <i>equivalence partitioning</i> (nol, satuan,
 * ribuan, jutaan, miliaran), <i>boundary value analysis</i> pada peralihan
 * jumlah digit, dan satu uji properti untuk memastikan aturan pemisah ribuan
 * berlaku untuk semua nilai, bukan hanya contoh yang dipilih.
 */
@DisplayName("Format Rupiah")
class RupiahFormatterTest {

    @Nested
    @DisplayName("Kelompok nilai ekuivalen")
    class EquivalencePartitioning {

        @ParameterizedTest(name = "{0} -> {1}")
        @CsvSource({
                "0,     Rp0",
                "1,     Rp1",
                "9,     Rp9",
                "10,    Rp10",
                "99,    Rp99",
                "100,   Rp100",
                "999,   Rp999",
                "1000,  Rp1.000",
                "9999,  Rp9.999",
                "10000, Rp10.000",
                "999999, Rp999.999",
                "1000000, Rp1.000.000",
                "1234567, Rp1.234.567",
                "1420000, Rp1.420.000",
                "1000000000, Rp1.000.000.000"
        })
        @DisplayName("nilai positif memakai titik sebagai pemisah ribuan")
        void positiveValues(long value, String expected) {
            assertEquals(expected, RupiahFormatter.rupiah(value));
        }
    }

    @Nested
    @DisplayName("Nilai batas peralihan digit")
    class BoundaryValues {

        @Test
        @DisplayName("999 tetap tanpa pemisah, 1000 sudah memakai satu titik")
        void transitionFromThreeToFourDigits() {
            assertEquals("Rp999", RupiahFormatter.rupiah(999));
            assertEquals("Rp1.000", RupiahFormatter.rupiah(1000));
        }

        @Test
        @DisplayName("999999 tetap satu titik, 1000000 menjadi dua titik")
        void transitionFromSixToSevenDigits() {
            assertEquals("Rp999.999", RupiahFormatter.rupiah(999_999));
            assertEquals("Rp1.000.000", RupiahFormatter.rupiah(1_000_000));
        }
    }

    @Nested
    @DisplayName("Nilai negatif")
    class NegativeValues {

        @Test
        @DisplayName("tanda minus berada sebelum Rp, bukan setelahnya")
        void minusBeforeCurrencySymbol() {
            assertEquals("-Rp1.000", RupiahFormatter.rupiah(-1000));
        }

        @Test
        @DisplayName("pemisah ribuan tetap benar pada nilai negatif besar")
        void groupingStillApplied() {
            assertEquals("-Rp1.420.000", RupiahFormatter.rupiah(-1_420_000));
        }

        @Test
        @DisplayName("negatif satu rupiah tetap ditulis lengkap")
        void negativeOne() {
            assertEquals("-Rp1", RupiahFormatter.rupiah(-1));
        }

        @Test
        @DisplayName("nol bukan nilai negatif")
        void zeroIsNotNegative() {
            String formatted = RupiahFormatter.rupiah(0);
            assertFalse(formatted.startsWith("-"));
            assertEquals("Rp0", formatted);
        }
    }

    @Nested
    @DisplayName("Properti hasil format")
    class Properties {

        @ParameterizedTest(name = "{0}")
        @ValueSource(longs = {1, 12, 123, 1234, 12345, 123456, 1234567, 987654321})
        @DisplayName("selalu diawali Rp dan jumlah titik = (jumlah digit - 1) / 3")
        void dotCountFollowsDigitCount(long value) {
            String formatted = RupiahFormatter.rupiah(value);
            assertTrue(formatted.startsWith("Rp"), "harus diawali Rp: " + formatted);

            String digits = Long.toString(value);
            int expectedDots = (digits.length() - 1) / 3;
            long actualDots = formatted.chars().filter(c -> c == '.').count();
            assertEquals(expectedDots, actualDots, "jumlah titik pada " + formatted);
        }
    }
}
