package id.ac.polinema.smartreceipt.ocr;

import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/**
 * Data terstruktur hasil pembacaan teks OCR struk Indonesia, padanan dari
 * {@code ParsedReceipt} di {@code lib/ocr/receipt_parser.dart}.
 */
public final class ParsedReceipt {

    private final String store;
    private final LocalDateTime date;
    private final List<ParsedItem> items;
    private final int total;
    private final String paymentMethod;
    private final int itemsTotal;
    private final int discountTotal;
    private final boolean totalFromReceipt;
    private final String source;
    private final List<String> rowDump;
    private final List<String> warnings;

    public ParsedReceipt(
            String store,
            LocalDateTime date,
            List<ParsedItem> items,
            int total,
            String paymentMethod,
            Integer itemsTotal,
            int discountTotal,
            boolean totalFromReceipt,
            String source,
            List<String> rowDump,
            List<String> warnings) {
        this.store = store;
        this.date = date;
        this.items = Collections.unmodifiableList(new ArrayList<>(items));
        this.total = total;
        this.paymentMethod = paymentMethod;
        if (itemsTotal != null) {
            this.itemsTotal = itemsTotal;
        } else {
            int sum = 0;
            for (ParsedItem item : items) {
                sum += item.getSubtotal();
            }
            this.itemsTotal = sum;
        }
        this.discountTotal = discountTotal;
        this.totalFromReceipt = totalFromReceipt;
        this.source = source;
        this.rowDump = Collections.unmodifiableList(new ArrayList<>(rowDump));
        this.warnings = Collections.unmodifiableList(new ArrayList<>(warnings));
    }

    /** Nama merchant. */
    public String getStore() {
        return store;
    }

    /** Tanggal transaksi, bila berhasil dibaca. */
    public LocalDateTime getDate() {
        return date;
    }

    public List<ParsedItem> getItems() {
        return items;
    }

    /** Total tercetak di struk, atau jumlah item bila baris TOTAL tidak terbaca. */
    public int getTotal() {
        return total;
    }

    /** Metode bayar, contoh {@code Tunai}, {@code QRIS}. */
    public String getPaymentMethod() {
        return paymentMethod;
    }

    /** Jumlah baris item hasil parsing. */
    public int getItemsTotal() {
        return itemsTotal;
    }

    /** Jumlah diskon tingkat struk (selalu positif). */
    public int getDiscountTotal() {
        return discountTotal;
    }

    /** True bila {@code total} berasal dari baris TOTAL, bukan dihitung. */
    public boolean isTotalFromReceipt() {
        return totalFromReceipt;
    }

    /** Rekonstruksi mana yang menghasilkan hasil ini: {@code geometri}, {@code kolom}, atau {@code teks}. */
    public String getSource() {
        return source;
    }

    /** Baris hasil rekonstruksi, untuk diagnostik di UI. */
    public List<String> getRowDump() {
        return rowDump;
    }

    /** Masalah non-fatal yang layak ditampilkan ke pengguna. */
    public List<String> getWarnings() {
        return warnings;
    }

    /**
     * {@code total - itemsTotal}. Nol bila item berjumlah sama dengan total
     * tercetak; negatif untuk diskon, positif bila parser melewatkan sesuatu.
     */
    public int difference() {
        return total - itemsTotal;
    }

    public boolean isEmpty() {
        return items.isEmpty() && total == 0;
    }

    @Override
    public String toString() {
        return "ParsedReceipt{store=" + store + ", total=" + total + ", items=" + items + '}';
    }
}
