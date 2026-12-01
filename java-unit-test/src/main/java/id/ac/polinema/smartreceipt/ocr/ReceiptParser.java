package id.ac.polinema.smartreceipt.ocr;

import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.Comparator;
import java.util.IdentityHashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import java.util.stream.Collectors;

/**
 * Mengurai teks OCR struk Indonesia menjadi item, kuantitas, harga, dan total.
 * Padanan dari {@code ReceiptParser} di {@code lib/ocr/receipt_parser.dart}.
 *
 * <p>Pipeline-nya sengaja bertahap supaya setiap langkah bisa dipikirkan dan
 * diuji terpisah:
 *
 * <ol>
 *   <li><b>Rows</b> — menyusun ulang baris visual dari baris per-sel keluaran
 *       ML Kit memakai kotak pembatas. Tanpa geometri, jatuh ke baris teks dan
 *       menyambung sel yang bertumpuk.</li>
 *   <li><b>Classify</b> — melabeli tiap baris sebagai item / total / pembayaran
 *       / diskon / noise memakai kumpulan kata kunci.</li>
 *   <li><b>Interpret</b> — mengubah angka di ujung baris item menjadi
 *       {@code qty}, harga satuan, dan total baris, sambil menyimpan setiap
 *       pembacaan yang masuk akal (printer berbeda soal urutan kolom).</li>
 *   <li><b>Reconcile</b> — bila struk mencetak {@code TOTAL}, pilih pembacaan
 *       yang jumlahnya cocok dengan {@code total + diskon}. Inilah yang
 *       mencegah harga menempel ke item yang salah.</li>
 * </ol>
 */
public final class ReceiptParser {

    // -------------------------------------------------------------------------
    // Kosakata
    // -------------------------------------------------------------------------

    /** Kata yang menandai baris total/ringkasan, bukan item yang dibeli. */
    private static final Pattern TOTAL_WORDS = Pattern.compile(
            "\\b(grand\\s*total|total\\s*bayar|total|jumlah|sub\\s*total|subtotal|"
                    + "tagihan|amount\\s*due)\\b",
            Pattern.CASE_INSENSITIVE | Pattern.UNICODE_CASE);

    /** {@code SUB TOTAL} tidak boleh menang atas {@code TOTAL}. */
    private static final Pattern SUBTOTAL_WORDS = Pattern.compile(
            "\\b(sub\\s*total|subtotal)\\b",
            Pattern.CASE_INSENSITIVE | Pattern.UNICODE_CASE);

    private static final Pattern PAYMENT_WORDS = Pattern.compile(
            "\\b(tunai|cash|debit|kredit|qris|gopay|go-?pay|ovo|dana|shopeepay|"
                    + "linkaja|bca|mandiri|bri|bni|cimb|permata)\\b",
            Pattern.CASE_INSENSITIVE | Pattern.UNICODE_CASE);

    private static final Pattern DISCOUNT_WORDS = Pattern.compile(
            "\\b(diskon|discount|potongan|voucher|hemat)\\b",
            Pattern.CASE_INSENSITIVE | Pattern.UNICODE_CASE);

    /**
     * Ringkasan hemat yang mengulang diskon yang sudah dihitung, misalnya
     * {@code ANDA HEMAT : 1,300}. Menghitungnya lagi akan menggandakan diskon.
     */
    private static final Pattern SAVINGS_SUMMARY = Pattern.compile(
            "(anda|total)\\s*hemat|harga\\s*jual",
            Pattern.CASE_INSENSITIVE | Pattern.UNICODE_CASE);

    /** Baris yang menandakan jumlah item/unit, bukan total uang. */
    private static final Pattern ITEM_COUNT_WORDS = Pattern.compile(
            "\\b(item|items|qty|kuantitas|pcs|barang|kupon|poin|point)\\b",
            Pattern.CASE_INSENSITIVE | Pattern.UNICODE_CASE);

    /** Baris kembalian yang mungkin menyertakan atau mengikuti kata 'total'. */
    private static final Pattern CHANGE_WORDS = Pattern.compile(
            "\\b(kembali|kembalian|change|kembaliannya)\\b",
            Pattern.CASE_INSENSITIVE | Pattern.UNICODE_CASE);

    /** Baris yang membawa metadata struk, bukan produk yang dibeli. */
    private static final Pattern NOISE_WORDS = Pattern.compile(
            "\\b(kembali|kembalian|change|tunai|cash|debit|kredit|qris|gopay|go-?pay|"
                    + "ovo|dana|shopeepay|linkaja|ppn|pajak|tax|diskon|discount|potongan|hemat|"
                    + "voucher|poin|point|saldo|sisa|bayar|pembayaran|total|subtotal|"
                    + "sub\\s*total|jumlah|tagihan|grand\\s*total|terima\\s*kasih|terimakasih|"
                    + "npwp|harga\\s*jual|anda\\s*hemat|lunas|dikembalikan|dibeli|"
                    + "kasir|npk|struk|nota|invoice|kwitansi|tanggal|jam|waktu|telp|tel|"
                    + "fax|phone|jl\\.?|jalan|persero|layanan|konsumen|call|sms|email|www)\\b",
            Pattern.CASE_INSENSITIVE | Pattern.UNICODE_CASE);

    /** Angka telanjang / nomor telepon yang tidak boleh menjadi nama toko. */
    private static final Pattern NON_STORE_LINE = Pattern.compile("^[\\d\\s\\-+().,:#]+$");

    /**
     * Nama merchant yang tercetak sebagai teks di suatu tempat pada struk. Logo
     * berupa gambar, jadi OCR membacanya sebagai noise; namanya hampir selalu
     * muncul di footer seperti {@code LAYANAN KONSUMEN INDOMARET}.
     */
    private static final List<String> KNOWN_MERCHANTS = List.of(
            "indomaret",
            "alfamart",
            "alfamidi",
            "alfa express",
            "lawson",
            "circle k",
            "familymart",
            "hypermart",
            "transmart",
            "carrefour",
            "superindo",
            "indogrosir",
            "yogya",
            "lotte mart",
            "ranch market");

    /**
     * Batang nama merchant yang bertahan terhadap galat OCR. Diperiksa berurutan
     * setelah nama persis di {@link #KNOWN_MERCHANTS} gagal.
     */
    private static final Map<String, String> MERCHANT_STEMS;

    static {
        Map<String, String> stems = new LinkedHashMap<>();
        stems.put("indomar", "Indomaret");
        stems.put("alfam", "Alfamart");
        stems.put("alfami", "Alfamidi");
        stems.put("lawson", "Lawson");
        stems.put("circle k", "Circle K");
        stems.put("familymart", "FamilyMart");
        stems.put("superindo", "Superindo");
        stems.put("indogrosir", "Indogrosir");
        stems.put("transmart", "Transmart");
        stems.put("hypermart", "Hypermart");
        MERCHANT_STEMS = Collections.unmodifiableMap(stems);
    }

    // -------------------------------------------------------------------------
    // Angka
    // -------------------------------------------------------------------------

    /** Nominal tercetak: {@code 4500}, {@code 18,000}, {@code 18.000}, {@code Rp 4.500}, {@code (1,300)}. */
    private static final Pattern AMOUNT_SHAPE =
            Pattern.compile("^(?:\\d{1,3}(?:[.,]\\d{3})+|\\d{1,7})$");

    /** Token pengali kuantitas menempel seperti {@code 1x}, {@code 2x}, {@code 10x}, {@code Ix}, {@code lx}. */
    private static final Pattern ATTACHED_QTY_SUFFIX =
            Pattern.compile("^([0-9]{1,3}|[Il])[xX*]$");
    private static final Pattern ATTACHED_QTY_PREFIX =
            Pattern.compile("^[xX*]([0-9]{1,3}|[Il])$");
    private static final Pattern ATTACHED_QTY_AND_PRICE =
            Pattern.compile("^([0-9]{1,3}|[Il])[xX*](\\d[\\d.,]*)$");
    private static final Pattern ATTACHED_AT_PRICE =
            Pattern.compile("^@(\\d[\\d.,]*)$");

    private static final Pattern PUNCTUATION_AT_END = Pattern.compile("[,:;]+$");
    private static final Pattern RP_PREFIX = Pattern.compile("^rp\\.?", Pattern.CASE_INSENSITIVE);
    private static final Pattern SEPARATOR_AT_END = Pattern.compile("[.,]$");
    private static final Pattern THREE_DIGITS = Pattern.compile("^\\d{3}[.,;:)\\]]*$");
    private static final Pattern PLAIN_THREE_DIGITS = Pattern.compile("^\\d{3}$");
    private static final Pattern UP_TO_THREE_DIGITS = Pattern.compile("^\\d{1,3}$");
    private static final Pattern STARTS_WITH_DOT_DIGITS = Pattern.compile("^[.]\\d{3}");
    private static final Pattern AMOUNT_PUNCTUATION = Pattern.compile("[.,()\\-]");
    private static final Pattern LETTERS = Pattern.compile("[A-Za-z]");
    private static final Pattern NON_DIGITS = Pattern.compile("[^0-9]");
    private static final Pattern NON_LETTERS = Pattern.compile("[^A-Za-z]");

    // -------------------------------------------------------------------------
    // Tanggal
    // -------------------------------------------------------------------------

    private static final Pattern DATE_PATTERN =
            Pattern.compile("(\\d{1,2})[/\\-.](\\d{1,2})[/\\-.](\\d{2,4})");

    private static final Pattern TIME_PATTERN = Pattern.compile("(\\d{1,2})[:.](\\d{2})");

    /**
     * Waktu berpisah titik dua, lebih dipilih daripada {@link #TIME_PATTERN}
     * karena tanggal bertitik ({@code 14.09.16}) juga terlihat seperti
     * {@code hh.mm}.
     */
    private static final Pattern TIME_COLON = Pattern.compile("(\\d{1,2}):(\\d{2})");

    /**
     * Mencocokkan tanggal yang masuk akal: {@code dd/mm/yyyy}, {@code dd-mm-yy},
     * {@code dd.mm.yy}, atau {@code yyyy-mm-dd}. Toleran terhadap spasi di
     * sekitar pemisah ({@code 13/09/ 2026}) dan memakai {@code (?!\d)} supaya
     * tidak menyala di dalam NPWP.
     */
    private static final Pattern DATE_CANDIDATE =
            Pattern.compile("(?<!\\d)(\\d{1,4})\\s*([/\\-.])\\s*(\\d{1,2})\\s*\\2\\s*(\\d{1,4})(?!\\d)");

    private static final Pattern DATE_NOISE = Pattern.compile(
            "\\b(npwp|telp|tel|phone|hp|no\\.?\\s*(telp|hp)|fax)\\b",
            Pattern.CASE_INSENSITIVE | Pattern.UNICODE_CASE);

    private static final Pattern PRODUCT_FRAGMENT = Pattern.compile(
            "^(?:[0-9IlOo]{1,3}[xX*]|[xX*][0-9IlOo]{1,3}|pcs?|qty)$",
            Pattern.CASE_INSENSITIVE);

    // -------------------------------------------------------------------------
    // Titik masuk
    // -------------------------------------------------------------------------

    /**
     * Kedua rekonstruksi dicoba dan dinilai, karena tidak ada yang bisa dipercaya
     * sendirian: geometri bisa salah bila ML Kit memberi kotak yang tidak
     * berguna, dan urutan teks salah untuk struk sungguhan. Skornya menghargai
     * total tercetak yang cocok dengan item, lalu jumlah item.
     */
    public ParsedReceipt parse(OcrRawResult raw) {
        List<ParsedReceipt> candidates = new ArrayList<>();

        List<Row> geometry = rowsFromGeometry(raw.getLines());
        if (geometry != null) {
            candidates.add(parseRows(mergeStackedCells(geometry), raw, "geometri"));
        }

        List<Row> nearest = rowsFromNearestName(raw.getLines());
        if (nearest != null) {
            candidates.add(parseRows(mergeStackedCells(nearest), raw, "kolom"));
        }

        candidates.add(parseRows(mergeStackedCells(rowsFromText(raw.getLines())), raw, "teks"));

        candidates.sort((a, b) -> {
            int byScore = Integer.compare(scoreOf(b), scoreOf(a));
            if (byScore != 0) {
                return byScore;
            }
            // Geometri dipilih saat seri: hanya rekonstruksi ini yang
            // menghormati tata letak tabel struk.
            boolean aGeometry = "geometri".equals(a.getSource());
            boolean bGeometry = "geometri".equals(b.getSource());
            if (aGeometry == bGeometry) {
                return 0;
            }
            return aGeometry ? -1 : 1;
        });
        return candidates.get(0);
    }

    /**
     * Memberi peringkat hasil parsing. Total tercetak adalah bukti terkuat bahwa
     * baris disusun ulang dengan benar, jadi struk yang jumlahnya cocok
     * mengalahkan struk yang sekadar menemukan lebih banyak baris.
     */
    public static int scoreOf(ParsedReceipt p) {
        int score = p.getItems().size() * 10;
        if (p.isTotalFromReceipt()) {
            score += 20;
            int gap = Math.abs(p.getTotal() + p.getDiscountTotal() - p.getItemsTotal());
            if (gap <= 1) {
                score += 100;
            } else if (gap <= 100) {
                score += 10;
            }
        }
        if (p.getItems().isEmpty()) {
            score -= 50;
        }
        return score;
    }

    private ParsedReceipt parseRows(List<Row> rows, OcrRawResult raw, String source) {
        String store = extractStore(rows);
        LocalDateTime date = extractDate(raw.getFullText());
        String payment = extractPayment(rows);
        Integer printedTotal = extractTotal(rows);
        int discounts = extractDiscounts(rows);

        List<ItemDraft> drafts = new ArrayList<>();
        for (Row row : rows) {
            ItemDraft draft = readItem(row);
            if (draft != null) {
                drafts.add(draft);
            }
        }

        // Rekonsiliasi: pilih pembacaan tiap baris ambigu yang membuat item
        // berjumlah sama dengan total tercetak (ditambah diskon tingkat struk).
        Integer target = printedTotal == null ? null : printedTotal + discounts;
        reconcile(drafts, target);

        List<ParsedItem> items = new ArrayList<>();
        for (ItemDraft draft : drafts) {
            ItemCandidate selected = draft.selected();
            items.add(new ParsedItem(draft.name, selected.qty, selected.unit, selected.lineTotal));
        }

        int itemsTotal = 0;
        for (ParsedItem item : items) {
            itemsTotal += item.getSubtotal();
        }
        List<String> warnings = new ArrayList<>();

        int total;
        if (printedTotal != null) {
            total = printedTotal;
        } else {
            total = itemsTotal;
            if (!items.isEmpty()) {
                warnings.add("Baris TOTAL tidak terbaca; total dihitung dari item.");
            }
        }

        if (items.isEmpty()) {
            warnings.add("Tidak ada item yang terbaca dari struk.");
        } else if (printedTotal != null) {
            int gap = total + discounts - itemsTotal;
            if (Math.abs(gap) > 1) {
                warnings.add("Total struk dan jumlah item berbeda "
                        + Math.abs(gap) + " rupiah. Periksa harga item.");
            }
        }

        List<String> rowDump = new ArrayList<>();
        for (Row row : rows) {
            if (!row.text().trim().isEmpty()) {
                rowDump.add(row.text() + "   => " + splitRow(row).numbers);
            }
        }

        return new ParsedReceipt(
                store,
                date,
                items,
                total,
                payment,
                itemsTotal,
                discounts,
                printedTotal != null,
                source,
                rowDump,
                warnings);
    }

    // -------------------------------------------------------------------------
    // Tahap 1 — menyusun ulang baris visual
    // -------------------------------------------------------------------------

    /**
     * Mengelompokkan sel OCR menjadi baris visual.
     *
     * <p>ML Kit <b>tidak</b> mengembalikan struk dalam urutan baca: ia
     * mengeluarkan blok teks, dan pada struk blok-blok itu adalah kolom tabel.
     * Teks mentahnya karena itu terbaca "semua nama produk, lalu semua
     * kuantitas, lalu semua harga", yang tidak berguna sendirian. Kotak
     * pembatas adalah satu-satunya penghubung antara produk dan angkanya, jadi
     * baris disusun ulang dengan mengelompokkan garis pada titik tengah
     * vertikalnya lalu mengurutkan tiap kelompok dari kiri ke kanan.
     */
    private List<Row> rowsFromGeometry(List<OcrLine> lines) {
        if (lines.size() < 3) {
            return null;
        }

        // Median tinggi baris adalah satuan toleransi vertikal yang wajar: baris
        // struk berjarak sekitar satu baris, dan kotak pada baris yang sama
        // jarang berbeda lebih dari setengah baris.
        List<Double> heights = new ArrayList<>();
        for (OcrLine line : lines) {
            double height = Math.abs(line.getBottom() - line.getTop());
            if (height > 0) {
                heights.add(height);
            }
        }
        if (heights.isEmpty()) {
            return null;
        }
        Collections.sort(heights);
        double medianHeight = heights.get(heights.size() / 2);
        double tolerance = Math.max(medianHeight * 0.6, 1.0);

        List<OcrLine> sorted = new ArrayList<>(lines);
        sorted.sort(Comparator
                .comparingDouble(OcrLine::centerY)
                .thenComparingDouble(OcrLine::getLeft));

        List<List<OcrLine>> groups = new ArrayList<>();
        for (OcrLine line : sorted) {
            if (!groups.isEmpty()) {
                List<OcrLine> current = groups.get(groups.size() - 1);
                double meanY = current.stream().mapToDouble(OcrLine::centerY).average().orElse(0);
                if (Math.abs(line.centerY() - meanY) <= tolerance) {
                    current.add(line);
                    continue;
                }
            }
            List<OcrLine> group = new ArrayList<>();
            group.add(line);
            groups.add(group);
        }

        List<Row> rows = new ArrayList<>();
        for (List<OcrLine> group : groups) {
            List<OcrLine> byLeft = new ArrayList<>(group);
            byLeft.sort(Comparator.comparingDouble(OcrLine::getLeft));
            List<Cell> cells = new ArrayList<>();
            for (OcrLine line : byLeft) {
                cells.add(new Cell(line.getText(), line.getLeft(), line.getRight()));
            }
            rows.add(new Row(cells));
        }
        return rows;
    }

    /**
     * Memasangkan tiap sel angka dengan baris teks pemiliknya memakai kedekatan
     * vertikal, tanpa mengasumsikan kedua kolom punya jumlah baris yang sama.
     *
     * <p>Ini jaring pengaman untuk keluaran ML Kit sungguhan. Recognizer
     * mengembalikan struk sebagai blok teks (satu per kolom) dan menggabungkan
     * sel yang dianggapnya berdampingan, jadi kolom kuantitas bisa punya dua
     * baris sementara kolom nama punya lima. Pengelompokan baris lalu
     * menghasilkan baris yang compang-camping; berjangkar pada baris teks dan
     * menempelkan angka terdekat di kanannya kebal terhadap itu.
     */
    private List<Row> rowsFromNearestName(List<OcrLine> lines) {
        if (lines.size() < 4) {
            return null;
        }

        List<OcrLine> anchors = new ArrayList<>();
        List<OcrLine> numbers = new ArrayList<>();
        for (OcrLine line : lines) {
            if (isNumericLine(line)) {
                numbers.add(line);
            } else {
                anchors.add(line);
            }
        }
        if (anchors.isEmpty() || numbers.isEmpty()) {
            return null;
        }

        // Hanya bermakna bila angka benar-benar berada di kanan teks, yaitu
        // keluaran OCR memang tersusun sebagai kolom.
        boolean columnLayout = false;
        for (OcrLine number : numbers) {
            for (OcrLine anchor : anchors) {
                if (number.getLeft() > anchor.getLeft() + 1) {
                    columnLayout = true;
                    break;
                }
            }
            if (columnLayout) {
                break;
            }
        }
        if (!columnLayout) {
            return null;
        }

        Map<OcrLine, List<OcrLine>> attached = new IdentityHashMap<>();
        for (OcrLine number : numbers) {
            OcrLine best = null;
            double bestDistance = Double.POSITIVE_INFINITY;
            for (OcrLine anchor : anchors) {
                // Izinkan angka yang berada di kanan ATAU sedikit menjorok di
                // bawah nama produk (seperti {@code 1x 2.000} di bawah Cimory).
                if (number.getLeft() <= anchor.getLeft() - 10) {
                    continue;
                }
                double distance = Math.abs(number.centerY() - anchor.centerY());
                if (distance < bestDistance) {
                    bestDistance = distance;
                    best = anchor;
                }
            }
            if (best != null) {
                attached.computeIfAbsent(best, k -> new ArrayList<>()).add(number);
            }
        }

        List<Row> rows = new ArrayList<>();
        for (OcrLine anchor : anchors) {
            List<Cell> cells = new ArrayList<>();
            cells.add(new Cell(anchor.getText(), anchor.getLeft(), anchor.getRight()));
            List<OcrLine> attachedLines = attached.getOrDefault(anchor, new ArrayList<>());
            attachedLines.sort(Comparator.comparingDouble(OcrLine::getLeft));
            for (OcrLine number : attachedLines) {
                cells.add(new Cell(number.getText(), number.getLeft(), number.getRight()));
            }
            rows.add(new Row(cells));
        }
        return rows;
    }

    private boolean isNumericLine(OcrLine line) {
        RowParts parts = splitRow(new Row(List.of(new Cell(line.getText(), line.getLeft(), line.getRight()))));
        String withoutMultipliers = stripMultiplierTokens(line.getText());
        return !parts.numbers.isEmpty() && !hasLetters(withoutMultipliers);
    }

    private List<Row> rowsFromText(List<OcrLine> lines) {
        List<Row> rows = new ArrayList<>();
        for (OcrLine line : lines) {
            rows.add(new Row(List.of(new Cell(line.getText(), line.getLeft(), line.getRight()))));
        }
        return rows;
    }

    /**
     * Menyambung baris-baris yang sebenarnya satu kesatuan tetapi dikeluarkan
     * sebagai baris terpisah.
     *
     * <p>Menangani tiga tata letak struk yang umum:
     *
     * <ol>
     *   <li>Angka tercetak di atas nama produk (Indomaret kolom-terpisah):
     *       {@code 18,000} / {@code 4 4500} / {@code S/ROTI KRIM...}</li>
     *   <li>Angka tercetak di bawah nama produk (Alfamart / POS 2-baris):
     *       {@code Cimory} / {@code 1x 2.000} / {@code 2.000}</li>
     *   <li>Baris geometri hibrida di mana total baris kanan bergabung dengan
     *       nama produk ({@code Cimory 2.000}), sementara {@code 1x 2.000}
     *       berada tepat di baris bawahnya.</li>
     * </ol>
     */
    private List<Row> mergeStackedCells(List<Row> rows) {
        int n = rows.size();
        RowParts[] rowParts = new RowParts[n];
        for (int i = 0; i < n; i++) {
            rowParts[i] = splitRow(rows.get(i));
        }
        boolean[] isPureName = new boolean[n];
        boolean[] isPartialName = new boolean[n];
        boolean[] isNumbers = new boolean[n];

        for (int i = 0; i < n; i++) {
            RowParts parts = rowParts[i];
            String withoutMultipliers = stripMultiplierTokens(rows.get(i).text());
            isNumbers[i] = !parts.numbers.isEmpty() && !hasLetters(withoutMultipliers);

            boolean validName = hasLetters(parts.name)
                    && !NOISE_WORDS.matcher(rows.get(i).text()).find()
                    && !DATE_CANDIDATE.matcher(rows.get(i).text()).find()
                    && looksLikeProductName(parts.name);

            isPureName[i] = parts.numbers.isEmpty() && validName;
            // Baris produk yang sudah mendapat 1 angka (total baris kolom kanan)
            // dari pengelompokan geometri, tetapi masih punya baris pengali
            // {@code 1x 2.000} tepat di bawah/atasnya.
            isPartialName[i] = parts.numbers.size() == 1 && !parts.hasMultiplier && validName;
        }

        int[] owner = new int[n];
        Arrays.fill(owner, -1);
        for (int i = 0; i < n; i++) {
            if (isPureName[i]) {
                List<Integer> before = new ArrayList<>();
                for (int j = i - 1; j >= 0 && j >= i - 2; j--) {
                    if (!isNumbers[j] || owner[j] != -1) {
                        break;
                    }
                    before.add(0, j);
                }
                if (!before.isEmpty()) {
                    for (int j : before) {
                        owner[j] = i;
                    }
                    continue;
                }

                for (int j = i + 1; j < n && j <= i + 2; j++) {
                    if (!isNumbers[j] || owner[j] != -1) {
                        break;
                    }
                    owner[j] = i;
                }
            } else if (isPartialName[i]) {
                // Baris yang sudah punya nama produk + total kolom kanan
                // (`Cimory 2.000`) mengklaim baris pengali tepat setelahnya
                // (`1x 2.000`).
                int next = i + 1;
                if (next < n
                        && isNumbers[next]
                        && owner[next] == -1
                        && rowParts[next].hasMultiplier) {
                    owner[next] = i;
                }
            }
        }

        List<Row> out = new ArrayList<>();
        for (int i = 0; i < n; i++) {
            if (owner[i] != -1) {
                continue; // diklaim oleh nama produk
            }
            if (isPureName[i] || isPartialName[i]) {
                List<Integer> claimed = new ArrayList<>();
                for (int j = 0; j < n; j++) {
                    if (owner[j] == i) {
                        claimed.add(j);
                    }
                }
                if (!claimed.isEmpty()) {
                    // Nama produk lebih dulu, lalu baris pengali/satuan yang
                    // diklaim, lalu total baris yang sudah ada di baris `i`.
                    StringBuilder text = new StringBuilder(rowParts[i].name);
                    for (int j : claimed) {
                        text.append(' ').append(rows.get(j).text());
                    }
                    for (int existingNum : rowParts[i].numbers) {
                        text.append(' ').append(existingNum);
                    }
                    out.add(new Row(List.of(new Cell(text.toString().trim(), 0, 0))));
                    continue;
                }
            }
            out.add(rows.get(i));
        }
        return out;
    }

    // -------------------------------------------------------------------------
    // Tahap 2 — memecah baris menjadi token nama dan angka di ujung
    // -------------------------------------------------------------------------

    /**
     * Memecah token pengali kuantitas menempel ({@code 1x}, {@code 2x},
     * {@code Ix}, {@code lx}, {@code 1x2.000}, {@code @2.000}) menjadi token
     * terpisah sebelum parsing nominal.
     */
    List<String> expandMultiplierTokens(List<String> rawTokens) {
        List<String> out = new ArrayList<>();
        for (String token : rawTokens) {
            Matcher suffix = ATTACHED_QTY_SUFFIX.matcher(token);
            if (suffix.matches()) {
                out.add(quantityOf(suffix.group(1)));
                out.add("x");
                continue;
            }
            Matcher prefix = ATTACHED_QTY_PREFIX.matcher(token);
            if (prefix.matches()) {
                out.add(quantityOf(prefix.group(1)));
                out.add("x");
                continue;
            }
            Matcher both = ATTACHED_QTY_AND_PRICE.matcher(token);
            if (both.matches()) {
                out.add(quantityOf(both.group(1)));
                out.add("x");
                out.add(both.group(2));
                continue;
            }
            Matcher at = ATTACHED_AT_PRICE.matcher(token);
            if (at.matches()) {
                out.add("@");
                out.add(at.group(1));
                continue;
            }
            out.add(token);
        }
        return out;
    }

    private static String quantityOf(String rawQuantity) {
        return ("I".equals(rawQuantity) || "l".equals(rawQuantity)) ? "1" : rawQuantity;
    }

    /**
     * Memperbaiki nominal yang dipecah ML Kit pada pemisah ribuan.
     *
     * <p>Pada struk sungguhan, recognizer sering mengeluarkan {@code 18,} +
     * {@code 000}, {@code 8,} + {@code 500}, atau {@code (1,} + {@code 300)}
     * sebagai token terpisah, terutama bila kolomnya sempit. Menyambungnya
     * kembali sangat penting: dibaca sendiri-sendiri, {@code 8,} menjadi
     * {@code 8} dan {@code 500} menjadi {@code 500}, yang diam-diam merusak
     * total baris.
     */
    List<String> joinSplitAmounts(List<String> tokens) {
        List<String> out = new ArrayList<>();

        for (int i = 0; i < tokens.size(); i++) {
            String token = tokens.get(i);
            boolean endsWithSeparator = SEPARATOR_AT_END.matcher(token).find();
            if (endsWithSeparator && i + 1 < tokens.size()) {
                String next = tokens.get(i + 1);
                // `18,` + `000`  -> `18,000`;  `(1,` + `300)` -> `(1,300)`
                if (THREE_DIGITS.matcher(next).matches()) {
                    out.add(token + next);
                    i++;
                    continue;
                }
                // `8,` + `500` di mana token berikutnya membawa tanda baca di ujung.
                if (PLAIN_THREE_DIGITS.matcher(next).matches()) {
                    out.add(token + next);
                    i++;
                    continue;
                }
            }

            // `18` + `.000` -> `18.000` — OCR memecah pada pemisah ribuan
            // Indonesia (titik) ketika titiknya memulai token baru.
            if (i + 1 < tokens.size()
                    && UP_TO_THREE_DIGITS.matcher(token).matches()
                    && STARTS_WITH_DOT_DIGITS.matcher(tokens.get(i + 1)).find()) {
                out.add(token + tokens.get(i + 1));
                i++;
                continue;
            }

            // `18` + `.` + `000` -> `18.000` — token pemisah berdiri sendiri.
            if (i + 2 < tokens.size()
                    && UP_TO_THREE_DIGITS.matcher(token).matches()
                    && (".".equals(tokens.get(i + 1)) || ",".equals(tokens.get(i + 1)))
                    && THREE_DIGITS.matcher(tokens.get(i + 2)).matches()) {
                out.add(token + "." + tokens.get(i + 2));
                i += 2;
                continue;
            }

            out.add(token);
        }
        return out;
    }

    RowParts splitRow(Row row) {
        List<String> rawTokens = Arrays.stream(row.text().split("\\s+"))
                .filter(t -> !t.isEmpty())
                .collect(Collectors.toList());
        List<String> tokens = joinSplitAmounts(expandMultiplierTokens(rawTokens));

        // Pindai dari kanan untuk blok angka di ujung.
        boolean hasMultiplier = false;
        int cut = tokens.size();
        while (cut > 0) {
            String token = tokens.get(cut - 1);
            if (amountValue(token) != null) {
                cut--;
                continue;
            }
            if (isMultiplier(token) && cut < tokens.size()) {
                hasMultiplier = true;
                cut--;
                continue;
            }
            break;
        }

        // Posisi token nominal di dalam blok angka.
        List<Integer> amountPositions = new ArrayList<>();
        for (int i = cut; i < tokens.size(); i++) {
            if (amountValue(tokens.get(i)) != null) {
                amountPositions.add(i);
            }
        }

        // Bilangan bulat kecil yang berdiri sendiri jauh lebih mungkin bagian
        // dari nama produk ("ROKOK MILD 16", "TELUR 1 KG") daripada harga.
        if (amountPositions.size() == 1 && !hasMultiplier) {
            String token = tokens.get(amountPositions.get(0));
            int value = amountValue(token);
            // Nilai dalam kurung/minus adalah diskon, tidak pernah bagian nama.
            if (value > 0 && value < 1000 && !AMOUNT_PUNCTUATION.matcher(token).find()) {
                amountPositions.clear();
                cut = tokens.size();
            }
        }

        // Hanya tiga angka terakhir yang merupakan `qty`, `unit`, dan total
        // baris. Apa pun sebelum itu bagian dari nama produk, misalnya `225` di
        // "FF LOW FAT VAN 225 1 5200 5,200".
        if (amountPositions.size() > 3) {
            cut = amountPositions.get(amountPositions.size() - 3);
        }

        // Tiga angka yang tidak saling mengalikan biasanya berarti angka pertama
        // adalah ukuran kemasan, bukan kuantitas: "FF LOW FAT VAN 225 5200
        // 5,200". Kuantitas sungguhan kecil (struk jarang menjual 100+ unit),
        // jadi nilai di atas 99 pada posisi itu dilipat kembali ke nama.
        if (amountPositions.size() == 3 && !hasMultiplier) {
            int a = amountValue(tokens.get(amountPositions.get(0)));
            int b = amountValue(tokens.get(amountPositions.get(1)));
            int c = amountValue(tokens.get(amountPositions.get(2)));
            boolean multiplies = a * b == c || b * c == a || a * c == b;
            if (!multiplies && a > 99 && a < 1000 && c >= 1000) {
                cut = amountPositions.get(0) + 1;
            }
        }

        List<Integer> numbers = new ArrayList<>();
        for (int i = cut; i < tokens.size(); i++) {
            Integer value = amountValue(tokens.get(i));
            if (value != null) {
                numbers.add(value);
            }
        }

        List<String> nameTokens = new ArrayList<>();
        for (int i = 0; i < cut; i++) {
            String token = tokens.get(i);
            if (!token.trim().isEmpty()) {
                nameTokens.add(token);
            }
        }
        while (!nameTokens.isEmpty()
                && nameTokens.get(nameTokens.size() - 1).toLowerCase(Locale.ROOT).replace(".", "").equals("rp")) {
            nameTokens.remove(nameTokens.size() - 1);
        }

        return new RowParts(cleanName(String.join(" ", nameTokens)), numbers, hasMultiplier);
    }

    // -------------------------------------------------------------------------
    // Tahap 3 — membaca baris sebagai item
    // -------------------------------------------------------------------------

    private ItemDraft readItem(Row row) {
        RowParts parts = splitRow(row);
        if (parts.numbers.isEmpty() || parts.name.isEmpty()) {
            return null;
        }
        if (NOISE_WORDS.matcher(parts.name).find() || TOTAL_WORDS.matcher(parts.name).find()) {
            return null;
        }
        if (DATE_CANDIDATE.matcher(parts.name).find()) {
            return null;
        }
        if (!looksLikeProductName(parts.name)) {
            return null;
        }

        List<ItemCandidate> candidates = candidates(parts.numbers, parts.hasMultiplier);
        if (candidates.isEmpty()) {
            return null;
        }
        return new ItemDraft(parts.name, candidates);
    }

    /**
     * Setiap pembacaan {@code (qty, unit, lineTotal)} yang masuk akal dari angka
     * di ujung baris.
     *
     * <p>Kandidat pertama yang paling mungkin; sisanya ada supaya
     * {@link #reconcile} bisa berpindah ke urutan kolom lain ketika total struk
     * membuktikannya.
     */
    List<ItemCandidate> candidates(List<Integer> numbers, boolean hasMultiplier) {
        if (numbers.isEmpty()) {
            return new ArrayList<>();
        }

        // Simpan hanya tiga angka terakhir; yang lebih awal bagian dari nama.
        List<Integer> nums = numbers.size() > 3
                ? numbers.subList(numbers.size() - 3, numbers.size())
                : numbers;

        if (nums.size() >= 3) {
            int a = nums.get(nums.size() - 3);
            int b = nums.get(nums.size() - 2);
            int c = nums.get(nums.size() - 1);
            List<ItemCandidate> out = new ArrayList<>();

            // `qty x unit total` — pengali eksplisit menentukan urutannya.
            if (hasMultiplier && a > 0 && a <= 999 && b >= 0) {
                out.add(new ItemCandidate(a, b, c));
            }
            // `qty unit total`
            if (a > 0 && a <= 999 && a * b == c) {
                out.add(new ItemCandidate(a, b, c));
            }
            // `total qty unit` (Indomaret mencetak total baris di atas nama)
            if (b > 0 && b <= 999 && b * c == a) {
                out.add(new ItemCandidate(b, c, a));
            }
            // `qty total unit`
            if (a > 0 && a <= 999 && a * c == b) {
                out.add(new ItemCandidate(a, c, b));
            }
            // Sesuai cetakan, walau tidak saling mengalikan (diskon per baris).
            if (a > 0 && a <= 999 && c > 0) {
                out.add(new ItemCandidate(a, b, c));
            }
            return dedupe(out);
        }

        if (nums.size() == 2) {
            int a = nums.get(0);
            int b = nums.get(1);
            List<ItemCandidate> out = new ArrayList<>();

            // `qty lineTotal` — struk mencetak total baris, jadi bila terbagi
            // rata angka pertama adalah kuantitas.
            if (a > 0 && a <= 99 && b % a == 0 && b / a >= 100) {
                out.add(new ItemCandidate(a, b / a, b));
            }
            // `qty unit`
            if (a > 0 && a <= 99) {
                out.add(new ItemCandidate(a, b, a * b));
            }
            // `unit total`
            if (a > 0 && b > 0 && b % a == 0 && b / a <= 99) {
                out.add(new ItemCandidate(b / a, a, b));
            }
            return dedupe(out);
        }

        // Satu nominal: satu unit dengan harga tersebut.
        return new ArrayList<>(List.of(new ItemCandidate(1, nums.get(0), nums.get(0))));
    }

    private List<ItemCandidate> dedupe(List<ItemCandidate> candidates) {
        List<ItemCandidate> out = new ArrayList<>();
        List<String> seen = new ArrayList<>();
        for (ItemCandidate c : candidates) {
            if (c.qty <= 0 || c.unit < 0 || c.lineTotal < 0) {
                continue;
            }
            String key = c.qty + ":" + c.unit + ":" + c.lineTotal;
            if (!seen.contains(key)) {
                seen.add(key);
                out.add(c);
            }
        }
        return out;
    }

    /**
     * Memilih, untuk tiap baris ambigu, pembacaan yang membawa jumlah item
     * paling dekat dengan total struk. Dua lintasan cukup untuk menyelesaikan
     * pilihan yang saling mempengaruhi.
     */
    private void reconcile(List<ItemDraft> drafts, Integer target) {
        if (target == null || drafts.isEmpty()) {
            return;
        }

        for (int pass = 0; pass < 2; pass++) {
            for (ItemDraft draft : drafts) {
                if (draft.candidates.size() < 2) {
                    continue;
                }
                int current = sumOf(drafts);
                int bestIndex = draft.index;
                int bestDiff = Math.abs(current - target);
                for (int i = 0; i < draft.candidates.size(); i++) {
                    if (i == draft.index) {
                        continue;
                    }
                    int candidateSum = current - draft.selected().subtotal() + draft.candidates.get(i).subtotal();
                    int diff = Math.abs(candidateSum - target);
                    if (diff < bestDiff) {
                        bestDiff = diff;
                        bestIndex = i;
                    }
                }
                draft.index = bestIndex;
            }
        }
    }

    private int sumOf(List<ItemDraft> drafts) {
        int sum = 0;
        for (ItemDraft draft : drafts) {
            sum += draft.selected().subtotal();
        }
        return sum;
    }

    // -------------------------------------------------------------------------
    // Tahap 4 — total, diskon, pembayaran
    // -------------------------------------------------------------------------

    /**
     * Mencari total tercetak.
     *
     * <p>Dicari dari bawah ke atas, mengutamakan {@code GRAND TOTAL} dan
     * melewati {@code SUB TOTAL}, karena struk mencetak subtotal di atas total
     * akhir.
     */
    Integer extractTotal(List<Row> rows) {
        Integer best = null;
        int bestRank = -1;

        for (int i = rows.size() - 1; i >= 0; i--) {
            Row row = rows.get(i);
            String text = row.text();
            if (!TOTAL_WORDS.matcher(text).find()
                    || SUBTOTAL_WORDS.matcher(text).find()
                    || ITEM_COUNT_WORDS.matcher(text).find()
                    || CHANGE_WORDS.matcher(text).find()) {
                continue;
            }
            if (PAYMENT_WORDS.matcher(text).find()) {
                continue;
            }
            int rank = totalRank(text);
            Integer value = valueForLabel(rows, i);
            if (value == null || value <= 0) {
                continue;
            }
            // Pada struk Indonesia, total uang dalam Rupiah tidak pernah di
            // bawah 100 (produk hampir selalu >= 500 IDR). Nilai kecil adalah
            // jumlah item.
            if (value < 100) {
                continue;
            }
            if (rank > bestRank || (rank == bestRank && (best == null || value > best))) {
                best = value;
                bestRank = rank;
            }
        }
        return best;
    }

    private int totalRank(String text) {
        String t = text.toLowerCase(Locale.ROOT);
        if (t.contains("grand")) {
            return 4;
        }
        if (t.contains("total bayar")
                || t.contains("total akhir")
                || t.contains("total belanja")
                || t.contains("total tagihan")
                || t.contains("total pembelian")
                || t.contains("total harga")) {
            return 3;
        }
        if (t.contains("total")) {
            return 2;
        }
        if (t.contains("jumlah") || t.contains("tagihan")) {
            return 1;
        }
        return 0;
    }

    /** Jumlah seluruh baris diskon, sebagai bilangan positif. */
    int extractDiscounts(List<Row> rows) {
        int total = 0;
        for (int i = 0; i < rows.size(); i++) {
            Row row = rows.get(i);
            if (!DISCOUNT_WORDS.matcher(row.text()).find()
                    || TOTAL_WORDS.matcher(row.text()).find()
                    || SAVINGS_SUMMARY.matcher(row.text()).find()) {
                continue;
            }
            Integer value = valueForLabel(rows, i);
            if (value != null) {
                total += Math.abs(value);
            }
        }
        return total;
    }

    /**
     * Nominal milik baris label: angka paling kanan pada baris itu, atau angka
     * pertama pada baris berikutnya bila OCR memisahkan label dari nilainya.
     */
    Integer valueForLabel(List<Row> rows, int index) {
        RowParts parts = splitRow(rows.get(index));
        if (!parts.numbers.isEmpty()) {
            return parts.numbers.get(parts.numbers.size() - 1);
        }
        // "TOTAL :" di satu baris, "33,900" di baris berikutnya.
        for (int j = index + 1; j < rows.size() && j <= index + 2; j++) {
            RowParts next = splitRow(rows.get(j));
            if (next.numbers.isEmpty()) {
                if (rows.get(j).text().trim().isEmpty()) {
                    continue;
                }
                return null;
            }
            if (hasLetters(rows.get(j).text())) {
                return null;
            }
            return next.numbers.get(0);
        }
        return null;
    }

    String extractPayment(List<Row> rows) {
        for (int i = rows.size() - 1; i >= 0; i--) {
            Matcher m = PAYMENT_WORDS.matcher(rows.get(i).text());
            if (!m.find()) {
                continue;
            }
            return normalizePayment(m.group(1));
        }
        return "Tunai";
    }

    String normalizePayment(String raw) {
        switch (raw.toLowerCase(Locale.ROOT).replace("-", "")) {
            case "cash":
                return "Tunai";
            case "gopay":
                return "GoPay";
            case "ovo":
                return "OVO";
            case "dana":
                return "DANA";
            case "qris":
                return "QRIS";
            case "shopeepay":
                return "ShopeePay";
            case "linkaja":
                return "LinkAja";
            default:
                String t = raw.trim();
                if (t.isEmpty()) {
                    return "Tunai";
                }
                return t.substring(0, 1).toUpperCase(Locale.ROOT) + t.substring(1).toLowerCase(Locale.ROOT);
        }
    }

    // -------------------------------------------------------------------------
    // Toko
    // -------------------------------------------------------------------------

    String extractStore(List<Row> rows) {
        String haystack = rows.stream()
                .map(Row::text)
                .collect(Collectors.joining(" "))
                .toLowerCase(Locale.ROOT);
        for (String merchant : KNOWN_MERCHANTS) {
            if (haystack.contains(merchant)) {
                return titleCase(merchant);
            }
        }
        // OCR merusak nama merchant di footer ("INDOMAREMBALI", "ALFAMART"
        // dengan huruf hilang). Cocokkan pada batang yang khas, bukan nama
        // lengkapnya, supaya tokonya tetap dikenali.
        for (Map.Entry<String, String> alias : MERCHANT_STEMS.entrySet()) {
            if (haystack.contains(alias.getKey())) {
                return alias.getValue();
            }
        }

        int limit = Math.min(6, rows.size());
        for (int i = 0; i < limit; i++) {
            String t = rows.get(i).text().trim();
            if (t.length() < 3 || t.length() > 40) {
                continue;
            }
            if (NON_STORE_LINE.matcher(t).matches() || DATE_PATTERN.matcher(t).find()) {
                continue;
            }
            if (NOISE_WORDS.matcher(t).find() || PAYMENT_WORDS.matcher(t).find()) {
                continue;
            }
            if (digitRatio(t) > 0.4) {
                continue;
            }
            String letters = NON_LETTERS.matcher(t).replaceAll("");
            if (letters.length() >= 3) {
                return titleCase(t);
            }
        }
        return "Struk Tanpa Nama";
    }

    private double digitRatio(String s) {
        if (s.isEmpty()) {
            return 0;
        }
        return (double) NON_DIGITS.matcher(s).replaceAll("").length() / s.length();
    }

    private String titleCase(String s) {
        String[] words = s.toLowerCase(Locale.ROOT).split(" ", -1);
        List<String> out = new ArrayList<>();
        for (String word : words) {
            if (word.isEmpty()) {
                out.add(word);
            } else {
                out.add(word.substring(0, 1).toUpperCase(Locale.ROOT) + word.substring(1));
            }
        }
        return String.join(" ", out);
    }

    // -------------------------------------------------------------------------
    // Helper
    // -------------------------------------------------------------------------

    private boolean hasLetters(String text) {
        return LETTERS.matcher(text).find();
    }

    /**
     * True bila {@code name} masuk akal sebagai nama produk, bukan metadata.
     *
     * <p>Huruf pertama tidak wajib alfabet: OCR rutin membaca {@code S/ROTI}
     * sebagai {@code 5/ROTI}. Rasio huruf itulah yang menolak baris kasir
     * seperti {@code 2.0. 31 914115/ALIA MU/01}.
     *
     * <p>Ambangnya sengaja longgar (>= 2 huruf, >= 30% rasio huruf) karena
     * struk minimarket menyingkat agresif ({@code GG FLT 12},
     * {@code FF LW FAT 225}), sehingga nama produk sering memuat lebih banyak
     * angka dan simbol daripada huruf.
     */
    boolean looksLikeProductName(String name) {
        String t = name.trim();
        if (t.isEmpty()) {
            return false;
        }
        // Tolak potongan pengali atau satuan telanjang seperti `Ix`, `lx`, `1x`,
        // `pcs`, `pc`, `qty`.
        if (PRODUCT_FRAGMENT.matcher(t).matches()) {
            return false;
        }
        int letters = NON_LETTERS.matcher(t).replaceAll("").length();
        if (letters < 2) {
            return false;
        }
        return (double) letters / t.length() >= 0.3;
    }

    String cleanName(String s) {
        return s.replaceAll("[\\s.\\-:*]+$", "")
                .replaceAll("^\\s*\\d+[.)]\\s*", "")
                .replaceAll("\\s+", " ")
                .trim();
    }

    // -------------------------------------------------------------------------
    // Tanggal
    // -------------------------------------------------------------------------

    LocalDateTime extractDate(String fullText) {
        DateParts date = null;
        String dateLine = null;
        for (String line : fullText.split("\n")) {
            if (DATE_NOISE.matcher(line).find()) {
                continue;
            }
            date = parseDateCandidate(line);
            if (date != null) {
                dateLine = line;
                break;
            }
        }
        if (date == null) {
            date = parseDateCandidate(fullText);
        }
        if (date == null) {
            return null;
        }

        int hour = 0;
        int minute = 0;
        String timeSource = dateLine != null ? dateLine : fullText;
        Matcher time = TIME_COLON.matcher(timeSource);
        boolean found = time.find();
        if (!found) {
            time = TIME_PATTERN.matcher(timeSource);
            found = time.find();
        }
        if (found) {
            hour = parseIntOrZero(time.group(1));
            minute = parseIntOrZero(time.group(2));
            if (hour > 23 || minute > 59) {
                hour = 0;
                minute = 0;
            }
        }
        try {
            return LocalDateTime.of(date.year, date.month, date.day, hour, minute);
        } catch (RuntimeException e) {
            return null;
        }
    }

    private static int parseIntOrZero(String value) {
        try {
            return Integer.parseInt(value);
        } catch (NumberFormatException e) {
            return 0;
        }
    }

    DateParts parseDateCandidate(String text) {
        Matcher m = DATE_CANDIDATE.matcher(text);
        while (m.find()) {
            int a = Integer.parseInt(m.group(1));
            int c = Integer.parseInt(m.group(4));
            String sep = m.group(2);

            int day;
            int month;
            int year;

            if (a > 31) {
                if (a < 1900 || a > 2100) {
                    continue;
                }
                year = a;
                month = Integer.parseInt(m.group(3));
                day = c;
            } else {
                if (c < 100) {
                    year = 2000 + c;
                } else if (c >= 1900 && c <= 2100) {
                    year = c;
                } else {
                    continue;
                }
                day = a;
                month = Integer.parseInt(m.group(3));
            }

            // Tanggal bertitik lazim (`14.09.16`, `18.7.2024`), tetapi angka
            // bertitik juga cara menulis nominal (`10.000`), jadi tolak
            // kelompok tengah 3 digit yang terlihat seperti pemisah ribuan.
            if (".".equals(sep)) {
                boolean isDmy = m.group(1).length() <= 2
                        && m.group(3).length() <= 2
                        && (m.group(4).length() == 2 || m.group(4).length() == 4)
                        && !(m.group(3).length() == 3 || m.group(4).length() == 3);
                boolean isYmd = m.group(1).length() == 4
                        && m.group(3).length() <= 2
                        && m.group(4).length() <= 2;
                if (!isDmy && !isYmd) {
                    continue;
                }
            }

            if (month < 1 || month > 12 || day < 1 || day > 31) {
                continue;
            }
            return new DateParts(year, month, day);
        }
        return null;
    }

    // -------------------------------------------------------------------------
    // Nominal
    // -------------------------------------------------------------------------

    /**
     * Mengembalikan nilai bulat dari {@code raw} bila itu nominal tercetak,
     * selain itu {@code null}.
     *
     * <p>Baik {@code ,} maupun {@code .} diterima sebagai pemisah ribuan,
     * mengikuti cara struk Indonesia dicetak. Nilai dalam kurung atau dengan
     * minus di ujung dikembalikan negatif.
     */
    public Integer amountValue(String raw) {
        String t = raw.trim();
        if (t.isEmpty()) {
            return null;
        }
        // Abaikan nomor urut/antrean seperti `#281`.
        if (t.startsWith("#")) {
            return null;
        }
        // Buang tanda baca di ujung yang tertinggal dari OCR, misalnya "7.000,".
        t = PUNCTUATION_AT_END.matcher(t).replaceAll("");
        t = RP_PREFIX.matcher(t).replaceAll("").trim();

        boolean negative = false;
        if (t.startsWith("(") && t.endsWith(")")) {
            negative = true;
            t = t.substring(1, t.length() - 1).trim();
        }
        if (t.startsWith("-")) {
            negative = true;
            t = t.substring(1).trim();
        }
        if (t.endsWith("-")) {
            negative = true;
            t = t.substring(0, t.length() - 1).trim();
        }

        if (!AMOUNT_SHAPE.matcher(t).matches()) {
            return null;
        }
        String digits = NON_DIGITS.matcher(t).replaceAll("");
        if (digits.isEmpty()) {
            return null;
        }
        int value;
        try {
            value = Integer.parseInt(digits);
        } catch (NumberFormatException e) {
            return null;
        }
        return negative ? -value : value;
    }

    private static boolean isMultiplier(String token) {
        String t = token.toLowerCase(Locale.ROOT);
        return "x".equals(t) || "*".equals(t) || "@".equals(t);
    }

    /**
     * Membuang glyph pengali ({@code x}, {@code *}, {@code @}) dan token
     * pengali kuantitas menempel ({@code 1x}, {@code 2x}, {@code Ix},
     * {@code lx}) supaya baris seperti {@code 1x 2.000} dikenali sebagai murni
     * numerik.
     */
    private static String stripMultiplierTokens(String text) {
        return text
                .replaceAll("\\b(?:[0-9]{1,3}|[Il])[xX*]\\b", "")
                .replaceAll("\\b[xX*](?:[0-9]{1,3}|[Il])\\b", "")
                .replaceAll("[xX*@]", "");
    }

    // -------------------------------------------------------------------------
    // Tipe bantu
    // -------------------------------------------------------------------------

    /** Satu sel OCR beserta rentang horizontalnya. */
    static final class Cell {
        final String text;
        final double left;
        final double right;

        Cell(String text, double left, double right) {
            this.text = text;
            this.left = left;
            this.right = right;
        }
    }

    /** Satu baris visual struk. */
    static final class Row {
        final List<Cell> cells;

        Row(List<Cell> cells) {
            this.cells = cells;
        }

        String text() {
            List<String> parts = new ArrayList<>();
            for (Cell cell : cells) {
                String trimmed = cell.text.trim();
                if (!trimmed.isEmpty()) {
                    parts.add(trimmed);
                }
            }
            return String.join(" ", parts);
        }
    }

    /** Satu pembacaan masuk akal dari angka pada baris item. */
    static final class ItemCandidate {
        final int qty;
        final int unit;
        final int lineTotal;

        ItemCandidate(int qty, int unit, int lineTotal) {
            this.qty = qty;
            this.unit = unit;
            this.lineTotal = lineTotal;
        }

        int subtotal() {
            return lineTotal;
        }
    }

    /** Item hasil parsing plus semua pembacaan angkanya yang masuk akal. */
    static final class ItemDraft {
        final String name;
        final List<ItemCandidate> candidates;
        int index = 0;

        ItemDraft(String name, List<ItemCandidate> candidates) {
            this.name = name;
            this.candidates = candidates;
        }

        ItemCandidate selected() {
            return candidates.get(index);
        }
    }

    /** Baris yang sudah dipecah menjadi nama produk dan angka di ujungnya. */
    static final class RowParts {
        final String name;
        final List<Integer> numbers;
        final boolean hasMultiplier;

        RowParts(String name, List<Integer> numbers, boolean hasMultiplier) {
            this.name = name;
            this.numbers = numbers;
            this.hasMultiplier = hasMultiplier;
        }
    }

    /** Komponen tanggal sebelum digabung menjadi {@link LocalDateTime}. */
    static final class DateParts {
        final int year;
        final int month;
        final int day;

        DateParts(int year, int month, int day) {
            this.year = year;
            this.month = month;
            this.day = day;
        }
    }
}
