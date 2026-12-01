package id.ac.polinema.smartreceipt.ocr;

/**
 * Satu item yang dibeli, padanan dari {@code ParsedItem} di
 * {@code lib/ocr/receipt_parser.dart}.
 */
public final class ParsedItem {

    private final String name;
    private final int qty;
    private final int price;
    private final int lineTotal;

    public ParsedItem(String name, int qty, int price) {
        this(name, qty, price, qty * price);
    }

    public ParsedItem(String name, int qty, int price, int lineTotal) {
        this.name = name;
        this.qty = qty;
        this.price = price;
        this.lineTotal = lineTotal;
    }

    public String getName() {
        return name;
    }

    /** Quantity yang tercetak di struk. */
    public int getQty() {
        return qty;
    }

    /** Harga satuan. */
    public int getPrice() {
        return price;
    }

    /**
     * Total baris seperti tercetak. Dipisahkan dari {@code qty * price} karena
     * struk kadang memberi diskon per baris, dan karena kuantitas yang tidak
     * membagi total dengan rata akan kehilangan satu rupiah.
     */
    public int getLineTotal() {
        return lineTotal;
    }

    public int getSubtotal() {
        return lineTotal;
    }

    @Override
    public String toString() {
        return name + " qty=" + qty + " price=" + price + " lineTotal=" + lineTotal;
    }
}
