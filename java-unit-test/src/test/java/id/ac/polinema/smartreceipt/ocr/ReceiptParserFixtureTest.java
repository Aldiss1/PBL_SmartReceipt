package id.ac.polinema.smartreceipt.ocr;

import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Nested;
import org.junit.jupiter.api.Test;

import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.List;
import java.util.stream.Collectors;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * Unit test tingkat integrasi untuk {@link ReceiptParser} memakai fixture struk
 * Indomaret yang sama dengan {@code test/receipt_parser_test.dart}.
 *
 * <p>Fixture ini penting karena menangkap pola yang tidak muncul di data
 * sintetis: tanggal bertitik, kolom tanpa tanda {@code x}, header supplier di
 * atas nama toko, dan baris ringkasan seperti {@code HARGA JUAL} yang dulu
 * sempat terbaca sebagai item seharga 35.200.
 */
@DisplayName("Parser struk — fixture struk Indomaret")
class ReceiptParserFixtureTest {

    private final ReceiptParser parser = new ReceiptParser();

    // -------------------------------------------------------------------------
    // Pembangun input OCR
    // -------------------------------------------------------------------------

    /** Membangun hasil OCR dari baris teks biasa, seperti ML Kit menyerahkannya. */
    private static OcrRawResult raw(List<String> lines) {
        List<OcrLine> ocrLines = new ArrayList<>();
        for (int i = 0; i < lines.size(); i++) {
            ocrLines.add(new OcrLine(lines.get(i), 0, i * 20.0, 100, i * 20.0 + 18));
        }
        return new OcrRawResult(ocrLines, String.join("\n", lines));
    }

    /**
     * Membangun hasil OCR seperti ML Kit mengembalikan tabel: tiap sel adalah
     * {@code TextLine} sendiri, dengan kotak pembatas yang mencerminkan kolomnya.
     */
    private static OcrRawResult rawTable(List<List<String>> rows) {
        final double nameLeft = 20;
        final double nameRight = 280;
        final double qtyLeft = 300;
        final double qtyRight = 325;
        final double unitLeft = 340;
        final double unitRight = 405;
        final double totalLeft = 430;
        final double totalRight = 505;

        List<OcrLine> lines = new ArrayList<>();
        StringBuilder text = new StringBuilder();
        double[] top = {0};

        for (List<String> row : rows) {
            if (row.size() == 1) {
                addCell(lines, text, row.get(0), nameLeft, nameRight, top[0]);
            } else if (row.size() == 2) {
                // label + nominal, misalnya "TOTAL :" + "33,900"
                addCell(lines, text, row.get(0), nameLeft, nameRight, top[0]);
                addCell(lines, text, row.get(1), totalLeft, totalRight, top[0]);
            } else {
                // nama, qty, unit, total
                addCell(lines, text, row.get(0), nameLeft, nameRight, top[0]);
                addCell(lines, text, row.get(1), qtyLeft, qtyRight, top[0]);
                addCell(lines, text, row.get(2), unitLeft, unitRight, top[0]);
                addCell(lines, text, row.get(3), totalLeft, totalRight, top[0]);
            }
            top[0] += 24;
        }

        return new OcrRawResult(lines, text.toString());
    }

    private static void addCell(
            List<OcrLine> lines, StringBuilder text, String value, double left, double right, double top) {
        if (value.isEmpty()) {
            return;
        }
        lines.add(new OcrLine(value, left, top, right, top + 18));
        text.append(value).append('\n');
    }

    // -------------------------------------------------------------------------
    // Data fixture
    // -------------------------------------------------------------------------

    /**
     * Struk Indomaret asli: tanggal bertitik, tata letak kolom tanpa {@code x},
     * header supplier di atas nama toko, dan baris ringkasan seperti
     * {@code HARGA JUAL}.
     */
    private static final List<String> INDOMARET_ROWS = List.of(
            "PT.INDING FOOD",
            "JL.LETJEN S.PARMAN-SUMEDANG",
            "KM.20 - JABAR SUM",
            "NPWP:22.131.107.6-446.001",
            "JATINANGOR KM.20-SUMEDA",
            "14.09.16- 06:46",
            "2.0. 31 914115/ALIA MU/01",
            "S/ROTI KRIM KEJU 72G 4 4500 18,000",
            "CIMORY MIX BERRY 22S 1 8500 8,500",
            "CAFELA ESPRESSO 200ML 1 3500 3,500",
            "FF LOW FAT VAN 225 1 5200 5,200",
            "PLASTIK SDG 1 1 1",
            "DISKON : (1)",
            "HARGA JUAL : 35,200",
            "DISKON FRISIAN FLAG : (1,300)",
            "TOTAL : 33,900",
            "TUNAI : 40,000",
            "KEMBALI : 6,100",
            "ANDA HEMAT : 1,300",
            "TERIMA KASIH. SELAMAT BELANJA KEMBALI",
            "======= LAYANAN KONSUMEN INDOMARET =======",
            "CALL 1500580 SMS : 0816 500 580",
            "EMAIL : KONTAK@INDOMARET.CO.ID",
            "WWW.INDOMARET.CO.ID/PROMO");

    /** Struk yang sama ketika ML Kit memecah tiap sel tabel ke baris sendiri. */
    private static final List<String> INDOMARET_COLUMNS = List.of(
            "PT.INDING FOOD",
            "JL.LETJEN S.PARMAN-SUMEDANG",
            "JATINANGOR KM.20-SUMEDA",
            "14.09.16- 06:46",
            "2.0. 31 914115/ALIA MU/01",
            "18,000",
            "4 4500",
            "S/ROTI KRIM KEJU 72G",
            "8,500",
            "1 8500",
            "CIMORY MIX BERRY 22S",
            "3,500",
            "1 3500",
            "CAFELA ESPRESSO 200ML",
            "5,200",
            "1 5200",
            "FF LOW FAT VAN 225",
            "1",
            "1 1",
            "PLASTIK SDG",
            "HARGA JUAL : 35,200",
            "TOTAL : 33,900",
            "TUNAI : 40,000",
            "KEMBALI : 6,100",
            "======= LAYANAN KONSUMEN INDOMARET =======");

    private static final List<String> EXPECTED_NAMES = List.of(
            "S/ROTI KRIM KEJU 72G",
            "CIMORY MIX BERRY 22S",
            "CAFELA ESPRESSO 200ML",
            "FF LOW FAT VAN 225",
            "PLASTIK SDG");

    private static final List<Integer> EXPECTED_QTY = List.of(4, 1, 1, 1, 1);
    private static final List<Integer> EXPECTED_PRICE = List.of(4500, 8500, 3500, 5200, 1);
    private static final List<Integer> EXPECTED_SUBTOTAL = List.of(18000, 8500, 3500, 5200, 1);

    private static List<String> names(ParsedReceipt p) {
        return p.getItems().stream().map(ParsedItem::getName).collect(Collectors.toList());
    }

    private static List<Integer> qtys(ParsedReceipt p) {
        return p.getItems().stream().map(ParsedItem::getQty).collect(Collectors.toList());
    }

    private static List<Integer> prices(ParsedReceipt p) {
        return p.getItems().stream().map(ParsedItem::getPrice).collect(Collectors.toList());
    }

    private static List<Integer> subtotals(ParsedReceipt p) {
        return p.getItems().stream().map(ParsedItem::getSubtotal).collect(Collectors.toList());
    }

    // -------------------------------------------------------------------------
    // Test
    // -------------------------------------------------------------------------

    @Nested
    @DisplayName("Struk baris tunggal")
    class SingleLineRows {

        @Test
        @DisplayName("mengekstrak setiap item beserta kuantitas dan harganya")
        void extractsEveryItem() {
            ParsedReceipt p = parser.parse(raw(INDOMARET_ROWS));
            assertEquals(EXPECTED_NAMES, names(p));
            assertEquals(EXPECTED_QTY, qtys(p));
            assertEquals(EXPECTED_PRICE, prices(p));
        }

        @Test
        @DisplayName("memakai total tercetak, bukan jumlah kolom")
        void usesPrintedTotal() {
            assertEquals(33900, parser.parse(raw(INDOMARET_ROWS)).getTotal());
        }

        @Test
        @DisplayName("membaca tanggal bertitik dan waktu berpisah titik dua")
        void readsDottedDateAndColonTime() {
            assertEquals(LocalDateTime.of(2016, 9, 14, 6, 46),
                    parser.parse(raw(INDOMARET_ROWS)).getDate());
        }

        @Test
        @DisplayName("mengutamakan nama merchant di footer daripada supplier")
        void prefersFooterMerchant() {
            assertEquals("Indomaret", parser.parse(raw(INDOMARET_ROWS)).getStore());
        }

        @Test
        @DisplayName("tidak mengubah baris ringkasan atau metadata menjadi item")
        void ignoresSummaryAndMetadata() {
            ParsedReceipt p = parser.parse(raw(INDOMARET_ROWS));
            List<String> upper = names(p).stream().map(String::toUpperCase).collect(Collectors.toList());

            // Metadata kasir ("2.0. 31 914115/ALIA MU/01").
            assertFalse(upper.stream().anyMatch(n -> n.contains("914115")));
            // Baris ringkasan yang dulu terbaca sebagai item 35.200.
            assertFalse(upper.stream().anyMatch(n -> n.contains("HARGA JUAL")));
            assertFalse(upper.stream().anyMatch(n -> n.contains("DISKON")));
            assertFalse(upper.stream().anyMatch(n -> n.contains("TOTAL")));
        }

        @Test
        @DisplayName("jumlah item cocok dengan total tercetak setelah diskon")
        void reconcilesWithPrintedTotal() {
            ParsedReceipt p = parser.parse(raw(INDOMARET_ROWS));
            assertEquals(35201, p.getItemsTotal());
            assertEquals(1301, p.getDiscountTotal());
            assertEquals(p.getTotal() + p.getDiscountTotal(), p.getItemsTotal());
            assertTrue(p.isTotalFromReceipt());
            assertTrue(p.getWarnings().isEmpty(), "tidak boleh ada peringatan: " + p.getWarnings());
        }
    }

    @Nested
    @DisplayName("Struk dengan sel tabel terpisah")
    class ColumnSplitRows {

        @Test
        @DisplayName("mengekstrak setiap item beserta kuantitas dan harganya")
        void extractsEveryItem() {
            ParsedReceipt p = parser.parse(raw(INDOMARET_COLUMNS));
            assertEquals(EXPECTED_NAMES, names(p));
            assertEquals(EXPECTED_QTY, qtys(p));
            assertEquals(EXPECTED_PRICE, prices(p));
        }

        @Test
        @DisplayName("memakai total tercetak, bukan jumlah kolom")
        void usesPrintedTotal() {
            assertEquals(33900, parser.parse(raw(INDOMARET_COLUMNS)).getTotal());
        }
    }

    @Nested
    @DisplayName("Struk dengan geometri tabel ML Kit")
    class TableGeometry {

        private final List<List<String>> tableRows = List.of(
                List.of("PT.INDING FOOD"),
                List.of("JL.LETJEN S.PARMAN-SUMEDANG"),
                List.of("KM.20 - JABAR SUM"),
                List.of("NPWP:22.131.107.6-446.001"),
                List.of("JATINANGOR KM.20-SUMEDA"),
                List.of("14.09.16- 06:46"),
                List.of("2.0. 31 914115/ALIA MU/01"),
                List.of("S/ROTI KRIM KEJU 72G", "4", "4500", "18,000"),
                List.of("CIMORY MIX BERRY 22S", "1", "8500", "8,500"),
                List.of("CAFELA ESPRESSO 200ML", "1", "3500", "3,500"),
                List.of("FF LOW FAT VAN 225", "1", "5200", "5,200"),
                List.of("PLASTIK SDG", "1", "1", "1"),
                List.of("DISKON :", "(1)"),
                List.of("HARGA JUAL :", "35,200"),
                List.of("DISKON FRISIAN FLAG :", "(1,300)"),
                List.of("TOTAL :", "33,900"),
                List.of("TUNAI :", "40,000"),
                List.of("KEMBALI :", "6,100"),
                List.of("ANDA HEMAT :", "1,300"),
                List.of("TERIMA KASIH. SELAMAT BELANJA KEMBALI"),
                List.of("======= LAYANAN KONSUMEN INDOMARET ======="),
                List.of("CALL 1500580 SMS : 0816 500 580"),
                List.of("EMAIL : KONTAK@INDOMARET.CO.ID"),
                List.of("WWW.INDOMARET.CO.ID/PROMO"));

        @Test
        @DisplayName("menempelkan setiap harga ke item yang benar")
        void assignsEachPriceToRightItem() {
            ParsedReceipt p = parser.parse(rawTable(tableRows));
            assertEquals(EXPECTED_NAMES, names(p));
            assertEquals(EXPECTED_QTY, qtys(p));
            assertEquals(EXPECTED_PRICE, prices(p));
            assertEquals(EXPECTED_SUBTOTAL, subtotals(p));
        }

        @Test
        @DisplayName("membaca total tercetak dan metode bayar")
        void readsPrintedTotalAndPayment() {
            ParsedReceipt p = parser.parse(rawTable(tableRows));
            assertEquals(33900, p.getTotal());
            assertEquals("Tunai", p.getPaymentMethod());
        }

        @Test
        @DisplayName("merekonsiliasi jumlah item dengan total tercetak lewat diskon")
        void reconcilesThroughDiscounts() {
            ParsedReceipt p = parser.parse(rawTable(tableRows));
            // 18.000 + 8.500 + 3.500 + 5.200 + 1 = 35.201
            assertEquals(35201, p.getItemsTotal());
            // DISKON (1) + DISKON FRISIAN FLAG (1.300) = 1.301
            assertEquals(1301, p.getDiscountTotal());
            assertEquals(p.getTotal() + p.getDiscountTotal(), p.getItemsTotal());
            assertEquals(-1301, p.difference());
            assertTrue(p.isTotalFromReceipt());
            // Struknya berjumlah pas, jadi tidak ada yang perlu ditandai ke pengguna.
            assertTrue(p.getWarnings().isEmpty());
        }

        @Test
        @DisplayName("label dan nominal di baris terpisah tetap terselesaikan")
        void labelAndAmountOnSeparateLines() {
            List<List<String>> split = new ArrayList<>();
            for (List<String> row : tableRows) {
                if (row.size() == 2 && row.get(0).startsWith("TOTAL")) {
                    split.add(List.of("TOTAL :"));
                    split.add(List.of(row.get(1)));
                } else {
                    split.add(row);
                }
            }
            assertEquals(33900, parser.parse(rawTable(split)).getTotal());
        }

        @Test
        @DisplayName("geometri tanpa tata letak jatuh ke parsing teks")
        void geometryWithoutLayoutFallsBackToText() {
            ParsedReceipt p = parser.parse(raw(INDOMARET_ROWS));
            assertEquals(EXPECTED_NAMES, names(p));
            assertEquals(33900, p.getTotal());
        }
    }

    @Nested
    @DisplayName("Perbaikan kerusakan OCR")
    class OcrDamageRepair {

        @Test
        @DisplayName("menyambung nominal yang dipecah pada pemisah ribuan")
        void joinsAmountsSplitAtThousandsSeparator() {
            ParsedReceipt p = parser.parse(raw(List.of(
                    "INDOMARET",
                    "S/ROTI KRIM KEJU 72G 4 4500 18, 000",
                    "CIMORY MIX BERRY 22S 1 8500 8, 500",
                    "PLASTIK SDG 1 1 1",
                    "TOTAL : 27, 501")));

            assertEquals(List.of(
                    "S/ROTI KRIM KEJU 72G",
                    "CIMORY MIX BERRY 22S",
                    "PLASTIK SDG"), names(p));
            assertEquals(List.of(18000, 8500, 1), subtotals(p));
            assertEquals(27501, p.getTotal());
        }

        @Test
        @DisplayName("menyambung total baris yang terpecah menjadi dua token")
        void joinsLineTotalSplitAcrossTwoTokens() {
            ParsedReceipt p = parser.parse(raw(List.of(
                    "INDOMARET",
                    "CIMORY MIX BERRY 22S 1 8500 8, 500",
                    "TOTAL : 8, 500")));

            ParsedItem item = p.getItems().get(0);
            assertEquals(8500, item.getSubtotal());
            assertEquals(8500, item.getPrice());
            assertEquals(8500, p.getTotal());
        }

        @Test
        @DisplayName("mengenali nama merchant yang rusak karena OCR")
        void recognisesMangledMerchantName() {
            ParsedReceipt p = parser.parse(raw(List.of(
                    "Sndon Oomane",
                    "JATINANGOR KM. 20-SUMEDA",
                    "PLASTIK SDG 1 1 1",
                    "CALL 1500580 SUMEN INDOMAREMBALI")));

            assertEquals("Indomaret", p.getStore());
        }
    }

    @Nested
    @DisplayName("Urutan OCR blok per kolom")
    class ColumnBlockOrder {

        /**
         * Mode kegagalan yang benar-benar terlihat di perangkat: ML Kit
         * mengembalikan struk <b>blok demi blok</b>, jadi semua nama produk
         * datang sebelum angka apa pun. Hanya kotak pembatas yang
         * menghubungkan {@code S/ROTI...} dengan {@code 4}, {@code 4500}, dan
         * {@code 18,000}.
         */
        @Test
        @DisplayName("memasangkan nama dan angka dari geometri, bukan urutan teks")
        void pairsNamesAndNumbersFromGeometry() {
            List<String> names = List.of(
                    "S/ROTI KRIM KEJU 72G",
                    "CIMORY MIX BERRY 225",
                    "CAFELA EXPRESO 200ML",
                    "FF LOW FAT VAN 225",
                    "PLASTIK SDG");
            List<String> qty = List.of("4", "1", "1", "1", "1");
            List<String> unit = List.of("4500", "8500", "3500", "5200", "1");
            List<String> total = List.of("18, 000", "8,", "3, 500", "5, 200", "1");

            List<OcrLine> lines = new ArrayList<>();
            for (int i = 0; i < names.size(); i++) {
                addLine(lines, names.get(i), 40, 400, i);
            }
            for (int i = 0; i < qty.size(); i++) {
                addLine(lines, qty.get(i), 420, 460, i);
            }
            for (int i = 0; i < unit.size(); i++) {
                addLine(lines, unit.get(i), 470, 560, i);
            }
            for (int i = 0; i < total.size(); i++) {
                // "8," dan "500" mendarat di baris terpisah tetapi baris visual
                // yang sama.
                if ("8,".equals(total.get(i))) {
                    addLine(lines, "8,", 570, 600, i);
                    addLine(lines, "500", 605, 680, i);
                } else {
                    addLine(lines, total.get(i), 570, 680, i);
                }
            }
            addLine(lines, "Sndon Oomane", 40, 400, -2);
            addLine(lines, "JATINANGOR KM. 20-SUMEDA", 40, 400, -1);
            addLine(lines, "DISKON :", 40, 300, names.size());
            addLine(lines, "TOTAL :", 40, 300, names.size() + 1);
            addLine(lines, "33, 900", 570, 680, names.size() + 1);
            addLine(lines, "TUNAI :", 40, 300, names.size() + 2);
            addLine(lines, "40", 570, 680, names.size() + 2);

            ParsedReceipt p = parser.parse(new OcrRawResult(lines, ""));

            assertEquals(names, names(p));
            assertEquals(List.of(4, 1, 1, 1, 1), qtys(p));
            assertEquals(List.of(4500, 8500, 3500, 5200, 1), prices(p));
            assertEquals(List.of(18000, 8500, 3500, 5200, 1), subtotals(p));
        }

        private void addLine(List<OcrLine> lines, String text, double left, double right, int row) {
            lines.add(new OcrLine(text, left, 100 + row * 30.0, right, 100 + row * 30.0 + 20));
        }
    }

    @Nested
    @DisplayName("Kolom ML Kit yang compang-camping")
    class RaggedColumns {

        /**
         * Mereproduksi keluaran perangkat yang dulu mematahkan parser lama:
         * blok teks dikeluarkan kolom demi kolom, kolom kuantitas punya lebih
         * sedikit baris daripada nama (ML Kit menggabungkan sel), dan
         * {@code 8.500} terpecah menjadi dua kotak.
         */
        @Test
        @DisplayName("menempelkan angka berdasarkan kedekatan vertikal, bukan jumlah baris")
        void attachesNumbersByVerticalProximity() {
            List<OcrLine> lines = new ArrayList<>();
            List<String> names = List.of(
                    "S/ROTI KRIM KEJU 72G",
                    "CIMORY MIX BERRY 225",
                    "CAFELA EXPRESO 200ML",
                    "FF LOW FAT VAN 225",
                    "PLASTIK SDG");
            List<String> units = List.of("4500", "8500", "3500", "5200", "1");

            addLine(lines, "Sndon Omane", 40, 400, 40);
            addLine(lines, "JATINANGOR KM. 20-SUMEDA", 40, 400, 70);
            addLine(lines, "14. 09. 16- 06:46", 40, 400, 100);
            addLine(lines, "2.0. 31 914115/ALIA MU/01", 40, 400, 130);
            for (int i = 0; i < names.size(); i++) {
                addLine(lines, names.get(i), 40, 400, 160 + i * 30);
            }
            // Hanya dua sel kuantitas yang bertahan.
            addLine(lines, "4", 420, 460, 160);
            addLine(lines, "1", 420, 460, 190);
            for (int i = 0; i < units.size(); i++) {
                addLine(lines, units.get(i), 470, 560, 160 + i * 30);
            }
            // Total baris; yang kedua terpecah dan sedikit bergeser.
            addLine(lines, "18, 000", 570, 680, 160);
            addLine(lines, "8,", 570, 600, 190);
            addLine(lines, "500", 605, 680, 194);
            addLine(lines, "3, 500", 570, 680, 220);
            addLine(lines, "5, 200", 570, 680, 250);
            addLine(lines, "1", 570, 600, 280);
            // Blok ringkasan.
            addLine(lines, "DISKON :", 40, 300, 310);
            addLine(lines, "(1)", 570, 620, 310);
            addLine(lines, "HARGA JUAL :", 40, 300, 340);
            addLine(lines, "35, 200", 570, 680, 340);
            addLine(lines, "DISKON FRISIAN FLAG :", 40, 300, 370);
            addLine(lines, "(1, 300)", 570, 680, 370);
            addLine(lines, "TOTAL :", 40, 300, 400);
            addLine(lines, "33, 900", 570, 680, 400);
            addLine(lines, "TUNAI :", 40, 300, 430);
            addLine(lines, "40", 570, 600, 430);
            addLine(lines, "000", 605, 680, 434);
            addLine(lines, "KEMBALI :", 40, 300, 460);
            addLine(lines, "6, 100", 570, 680, 460);
            addLine(lines, "CALL 1500580 SUMEN INDOMAREMBALI", 40, 400, 490);

            ParsedReceipt p = parser.parse(new OcrRawResult(lines, ""));

            assertEquals(names, names(p));
            assertEquals(List.of(4, 1, 1, 1, 1), qtys(p));
            assertEquals(List.of(4500, 8500, 3500, 5200, 1), prices(p));
            assertEquals(List.of(18000, 8500, 3500, 5200, 1), subtotals(p));
            assertEquals(33900, p.getTotal());
            assertEquals("Indomaret", p.getStore());
        }

        private void addLine(List<OcrLine> lines, String text, double left, double right, double top) {
            lines.add(new OcrLine(text, left, top, right, top + 20));
        }
    }

    @Nested
    @DisplayName("Format tanggal")
    class DateFormats {

        private ParsedReceipt parseWithDate(String line) {
            return parser.parse(raw(List.of(
                    "TOKO MAJU",
                    line,
                    "INDOMIE GORENG 7,000",
                    "TOTAL 7,000")));
        }

        @Test
        @DisplayName("menerima dd.mm.yy")
        void acceptsDottedDate() {
            assertEquals(LocalDateTime.of(2016, 9, 14, 6, 46), parseWithDate("14.09.16 - 06:46").getDate());
        }

        @Test
        @DisplayName("menerima dd/mm/yyyy")
        void acceptsSlashDate() {
            assertEquals(LocalDateTime.of(2026, 9, 14, 19, 14), parseWithDate("14/09/2026 19:14").getDate());
        }

        @Test
        @DisplayName("tidak membaca nominal bertitik sebagai tanggal")
        void doesNotReadAmountAsDate() {
            ParsedReceipt p = parser.parse(raw(List.of(
                    "TOKO MAJU",
                    "INDOMIE GORENG 7.000",
                    "TOTAL 7.000")));
            assertNull(p.getDate());
        }

        @Test
        @DisplayName("tanggal di baris NPWP atau telepon diabaikan")
        void ignoresNoiseLines() {
            ParsedReceipt p = parser.parse(raw(List.of(
                    "NPWP:22.131.107.6-446.001",
                    "TOKO MAJU",
                    "INDOMIE GORENG 7,000",
                    "TOTAL 7,000")));
            assertNull(p.getDate());
        }
    }

    @Nested
    @DisplayName("Input kosong dan tidak informatif")
    class EmptyAndUninformative {

        @Test
        @DisplayName("OCR kosong tidak melempar error dan melaporkan tidak ada item")
        void emptyInput() {
            ParsedReceipt p = parser.parse(OcrRawResult.empty());
            assertTrue(p.getItems().isEmpty());
            assertEquals(0, p.getTotal());
            assertTrue(p.isEmpty());
            assertTrue(p.getWarnings().contains("Tidak ada item yang terbaca dari struk."));
        }

        @Test
        @DisplayName("tanpa nama toko yang bisa dipakai, dipakai nama cadangan")
        void storeFallback() {
            ParsedReceipt p = parser.parse(raw(List.of("NPWP:22.131.107.6-446.001")));
            assertEquals("Struk Tanpa Nama", p.getStore());
        }

        @Test
        @DisplayName("struk tanpa baris TOTAL memakai jumlah item dan memberi peringatan")
        void totalComputedFromItems() {
            ParsedReceipt p = parser.parse(raw(List.of(
                    "TOKO MAJU",
                    "INDOMIE GORENG 2 3500 7,000")));
            assertEquals(7000, p.getTotal());
            assertFalse(p.isTotalFromReceipt());
            assertTrue(p.getWarnings().stream().anyMatch(w -> w.startsWith("Baris TOTAL tidak terbaca")));
        }
    }
}
