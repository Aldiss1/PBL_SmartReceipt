package id.ac.polinema.smartreceipt.model;

import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/**
 * Satu struk yang tersimpan, padanan dari {@code Receipt} di
 * {@code lib/models/receipt_model.dart}.
 *
 * <p>Field-nya sengaja dibiarkan sama dengan versi Dart supaya pemetaan antara
 * kode sumber dan kelas Java mudah ditelusuri di laporan.
 */
public final class Receipt {

    private final Integer id;
    private final String storeName;
    private final String storeAddress;
    private final LocalDateTime transactionDate;
    private final double totalAmount;
    private final double taxAmount;
    private final double subtotal;
    private final String paymentMethod;
    private final String receiptNumber;
    private final String imagePath;
    private final String ocrText;
    private final String status;
    private final String notes;
    private final LocalDateTime createdAt;
    private final List<TransactionItem> transactions;

    private Receipt(Builder b) {
        this.id = b.id;
        this.storeName = b.storeName;
        this.storeAddress = b.storeAddress;
        this.transactionDate = b.transactionDate;
        this.totalAmount = b.totalAmount;
        this.taxAmount = b.taxAmount;
        this.subtotal = b.subtotal;
        this.paymentMethod = b.paymentMethod;
        this.receiptNumber = b.receiptNumber;
        this.imagePath = b.imagePath;
        this.ocrText = b.ocrText;
        this.status = b.status;
        this.notes = b.notes;
        this.createdAt = b.createdAt;
        this.transactions = Collections.unmodifiableList(new ArrayList<>(b.transactions));
    }

    public Integer getId() {
        return id;
    }

    public String getStoreName() {
        return storeName;
    }

    public String getStoreAddress() {
        return storeAddress;
    }

    public LocalDateTime getTransactionDate() {
        return transactionDate;
    }

    public double getTotalAmount() {
        return totalAmount;
    }

    public double getTaxAmount() {
        return taxAmount;
    }

    public double getSubtotal() {
        return subtotal;
    }

    public String getPaymentMethod() {
        return paymentMethod;
    }

    public String getReceiptNumber() {
        return receiptNumber;
    }

    public String getImagePath() {
        return imagePath;
    }

    public String getOcrText() {
        return ocrText;
    }

    public String getStatus() {
        return status;
    }

    public String getNotes() {
        return notes;
    }

    public LocalDateTime getCreatedAt() {
        return createdAt;
    }

    public List<TransactionItem> getTransactions() {
        return transactions;
    }

    public static Builder builder() {
        return new Builder();
    }

    /** Builder agar konstruksi objek uji tidak penuh argumen posisional. */
    public static final class Builder {
        private Integer id;
        private String storeName = "";
        private String storeAddress;
        private LocalDateTime transactionDate;
        private double totalAmount;
        private double taxAmount;
        private double subtotal;
        private String paymentMethod;
        private String receiptNumber;
        private String imagePath;
        private String ocrText;
        private String status = "processed";
        private String notes;
        private LocalDateTime createdAt;
        private List<TransactionItem> transactions = new ArrayList<>();

        public Builder id(Integer value) {
            this.id = value;
            return this;
        }

        public Builder storeName(String value) {
            this.storeName = value;
            return this;
        }

        public Builder storeAddress(String value) {
            this.storeAddress = value;
            return this;
        }

        public Builder transactionDate(LocalDateTime value) {
            this.transactionDate = value;
            return this;
        }

        public Builder totalAmount(double value) {
            this.totalAmount = value;
            return this;
        }

        public Builder taxAmount(double value) {
            this.taxAmount = value;
            return this;
        }

        public Builder subtotal(double value) {
            this.subtotal = value;
            return this;
        }

        public Builder paymentMethod(String value) {
            this.paymentMethod = value;
            return this;
        }

        public Builder receiptNumber(String value) {
            this.receiptNumber = value;
            return this;
        }

        public Builder imagePath(String value) {
            this.imagePath = value;
            return this;
        }

        public Builder ocrText(String value) {
            this.ocrText = value;
            return this;
        }

        public Builder status(String value) {
            this.status = value;
            return this;
        }

        public Builder notes(String value) {
            this.notes = value;
            return this;
        }

        public Builder createdAt(LocalDateTime value) {
            this.createdAt = value;
            return this;
        }

        public Builder transactions(List<TransactionItem> value) {
            this.transactions = value;
            return this;
        }

        public Builder addTransaction(TransactionItem value) {
            this.transactions.add(value);
            return this;
        }

        public Receipt build() {
            return new Receipt(this);
        }
    }
}
