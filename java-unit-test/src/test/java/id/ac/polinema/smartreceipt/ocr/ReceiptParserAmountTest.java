package id.ac.polinema.smartreceipt.ocr;

import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Nested;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.junit.jupiter.params.provider.ValueSource;

import java.util.List;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * Unit test untuk lapisan angka {@link ReceiptParser}: {@code amountValue()},
 * perluasan token pengali, penyambungan nominal yang dipecah OCR, dan pemecahan
 * baris menjadi nama + angka.
 *
 * <p>Bagian ini adalah fondasi seluruh parser. Bila {@code amountValue()} salah
 * membaca {@code 8,} sebagai {@code 8}, seluruh total baris ikut salah tanpa
 * gejala apa pun, jadi kasus batasnya diuji satu per satu.
 */
@DisplayName("Parser struk — lapisan angka")
class ReceiptParserAmountTest {

    private final ReceiptParser parser = new ReceiptParser();

    private ReceiptParser.Row row(String text) {
        return new ReceiptParser.Row(List.of(new ReceiptParser.Cell(text, 0, 0)));
    }

    @Nested
    @DisplayName("amountValue: nominal yang sah")
    class ValidAmounts {

        @ParameterizedTest(name = "\"{0}\" -> {1}")
        @CsvSource({
                "4500, 4500",
                "'18,000', 18000",
                "'18.000', 18000",
                "'1.234.567', 1234567",
                "'Rp 8.500', 8500",
                "'Rp8.500', 8500",
                "'rp 8500', 8500",
                "'(1,300)', -1300",
                "'-1.300', -1300",
                "'1.300-', -1300",
                "'7.000,', 7000",
                "9999999, 9999999",
                "0, 0",
                "1, 1"
        })
        @DisplayName("dibaca sebagai nilai bulat yang benar")
        void parsesToInteger(String raw, int expected) {
            assertEquals(expected, parser.amountValue(raw));
        }
    }

    @Nested
    @DisplayName("amountValue: nilai yang harus ditolak")
    class RejectedAmounts {

        @ParameterizedTest(name = "\"{0}\" ditolak")
        @ValueSource(strings = {
                "#281",
                "",
                "   ",
                "abc",
                "12,34",
                "10000000",
                "1.2345",
                "Rp",
                "--"
        })
        @DisplayName("bukan nominal tercetak, jadi null")
        void returnsNull(String raw) {
            assertNull(parser.amountValue(raw));
        }

        @Test
        @DisplayName("nomor antrean bertanda pagar bukan nominal")
        void queueNumber() {
            assertNull(parser.amountValue("#281"));
        }

        @Test
        @DisplayName("tujuh digit masih sah, delapan digit ditolak")
        void digitLimit() {
            assertEquals(9999999, parser.amountValue("9999999"));
            assertNull(parser.amountValue("10000000"));
        }
    }

    @Nested
    @DisplayName("Perluasan token pengali")
    class MultiplierExpansion {

        @Test
        @DisplayName("1x menjadi 1 dan x")
        void suffix() {
            assertEquals(List.of("1", "x"), parser.expandMultiplierTokens(List.of("1x")));
        }

        @Test
        @DisplayName("Ix dan lx dibaca sebagai kuantitas 1")
        void letterOne() {
            assertEquals(List.of("1", "x"), parser.expandMultiplierTokens(List.of("Ix")));
            assertEquals(List.of("1", "x"), parser.expandMultiplierTokens(List.of("lx")));
        }

        @Test
        @DisplayName("x2 menjadi 2 dan x")
        void prefix() {
            assertEquals(List.of("2", "x"), parser.expandMultiplierTokens(List.of("x2")));
        }

        @Test
        @DisplayName("1x2.000 dipecah menjadi kuantitas, pengali, dan harga")
        void quantityAndPrice() {
            assertEquals(List.of("1", "x", "2.000"), parser.expandMultiplierTokens(List.of("1x2.000")));
        }

        @Test
        @DisplayName("@2.000 dipecah menjadi penanda dan harga")
        void atPrice() {
            assertEquals(List.of("@", "2.000"), parser.expandMultiplierTokens(List.of("@2.000")));
        }

        @Test
        @DisplayName("token biasa tidak berubah")
        void plainToken() {
            assertEquals(List.of("4500"), parser.expandMultiplierTokens(List.of("4500")));
        }
    }

    @Nested
    @DisplayName("Penyambungan nominal yang dipecah OCR")
    class SplitAmountJoining {

        @Test
        @DisplayName("18, dan 000 disambung kembali")
        void thousandsWithComma() {
            assertEquals(List.of("18,000"), parser.joinSplitAmounts(List.of("18,", "000")));
        }

        @Test
        @DisplayName("8, dan 500 disambung kembali")
        void shortThousands() {
            assertEquals(List.of("8,500"), parser.joinSplitAmounts(List.of("8,", "500")));
        }

        @Test
        @DisplayName("(1, dan 300) disambung kembali menjadi nominal negatif")
        void parenthesisedDiscount() {
            assertEquals(List.of("(1,300)"), parser.joinSplitAmounts(List.of("(1,", "300)")));
        }

        @Test
        @DisplayName("18 dan .000 disambung menjadi 18.000")
        void dotStartsNewToken() {
            assertEquals(List.of("18.000"), parser.joinSplitAmounts(List.of("18", ".000")));
        }

        @Test
        @DisplayName("18, titik, dan 000 disambung menjadi 18.000")
        void isolatedSeparator() {
            assertEquals(List.of("18.000"), parser.joinSplitAmounts(List.of("18", ".", "000")));
        }

        @Test
        @DisplayName("token yang tidak berpasangan dibiarkan")
        void unpairedToken() {
            assertEquals(List.of("4500"), parser.joinSplitAmounts(List.of("4500")));
            assertEquals(List.of("18,000", "4500"), parser.joinSplitAmounts(List.of("18,", "000", "4500")));
        }
    }

    @Nested
    @DisplayName("Pemecahan baris menjadi nama dan angka")
    class RowSplitting {

        @Test
        @DisplayName("baris item normal: nama lalu qty, harga, total")
        void regularItemRow() {
            ReceiptParser.RowParts parts = parser.splitRow(row("S/ROTI KRIM KEJU 72G 4 4500 18,000"));
            assertEquals("S/ROTI KRIM KEJU 72G", parts.name);
            assertEquals(List.of(4, 4500, 18000), parts.numbers);
            assertFalse(parts.hasMultiplier);
        }

        @Test
        @DisplayName("ukuran kemasan di nama tidak dianggap harga")
        void packSizeStaysInName() {
            ReceiptParser.RowParts parts = parser.splitRow(row("FF LOW FAT VAN 225 1 5200 5,200"));
            assertEquals("FF LOW FAT VAN 225", parts.name);
            assertEquals(List.of(1, 5200, 5200), parts.numbers);
        }

        @Test
        @DisplayName("baris total dipisah menjadi label dan nominal")
        void totalRow() {
            ReceiptParser.RowParts parts = parser.splitRow(row("TOTAL : 33,900"));
            assertEquals("TOTAL", parts.name);
            assertEquals(List.of(33900), parts.numbers);
        }

        @Test
        @DisplayName("diskon dalam kurung dibaca negatif")
        void discountRow() {
            ReceiptParser.RowParts parts = parser.splitRow(row("DISKON : (1,300)"));
            assertEquals("DISKON", parts.name);
            assertEquals(List.of(-1300), parts.numbers);
        }

        @Test
        @DisplayName("baris pengali saja tidak menghasilkan nama")
        void multiplierOnlyRow() {
            ReceiptParser.RowParts parts = parser.splitRow(row("1x 2.000"));
            assertTrue(parts.name.isEmpty());
            assertTrue(parts.hasMultiplier);
            assertEquals(List.of(1, 2000), parts.numbers);
        }

        @Test
        @DisplayName("baris nama plus total kanan plus pengali di bawahnya")
        void partialNameWithMultiplierRow() {
            ReceiptParser.RowParts parts = parser.splitRow(row("Cimory 2.000 1x 2.000"));
            assertEquals("Cimory", parts.name);
            assertTrue(parts.hasMultiplier);
            assertEquals(List.of(2000, 1, 2000), parts.numbers);
        }

        @Test
        @DisplayName("harga yang menempel pada pengali tetap terbaca")
        void attachedQuantityAndPrice() {
            ReceiptParser.RowParts parts = parser.splitRow(row("Cimory 1x2.000"));
            assertEquals("Cimory", parts.name);
            assertTrue(parts.hasMultiplier);
            assertEquals(List.of(1, 2000), parts.numbers);
        }

        @Test
        @DisplayName("harga tunggal di bawah Rp1.000 tanpa tanda baca dianggap bagian nama")
        void singleSmallAmountStaysInName() {
            // Perilaku ini disengaja: "ROKOK MILD 16" lebih sering berupa ukuran
            // kemasan daripada harga. Konsekuensinya, item seharga di bawah
            // Rp1.000 tanpa pemisah ribuan tidak terbaca sebagai item.
            ReceiptParser.RowParts parts = parser.splitRow(row("PLASTIK 500"));
            assertEquals("PLASTIK 500", parts.name);
            assertTrue(parts.numbers.isEmpty());
        }
    }
}
