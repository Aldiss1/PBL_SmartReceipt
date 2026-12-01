package id.ac.polinema.smartreceipt.model;

import java.time.LocalDateTime;

/**
 * Satu baris item pada struk, padanan dari {@code Transaction} di
 * {@code lib/models/receipt_model.dart}.
 *
 * <p>{@link #getTotalPrice()} adalah nilai yang dipakai analitik per kategori,
 * bukan {@code totalAmount} milik struk, supaya rincian kategori tetap
 * konsisten walau struk punya pajak atau pembulatan.
 */
public final class TransactionItem {

    private final Integer id;
    private final int receiptId;
    private final int categoryId;
    private final String itemName;
    private final int quantity;
    private final double unitPrice;
    private final double totalPrice;
    private final double discount;
    private final String notes;
    private final LocalDateTime createdAt;

    public TransactionItem(
            Integer id,
            int receiptId,
            int categoryId,
            String itemName,
            int quantity,
            double unitPrice,
            double totalPrice,
            double discount,
            String notes,
            LocalDateTime createdAt) {
        this.id = id;
        this.receiptId = receiptId;
        this.categoryId = categoryId;
        this.itemName = itemName;
        this.quantity = quantity;
        this.unitPrice = unitPrice;
        this.totalPrice = totalPrice;
        this.discount = discount;
        this.notes = notes;
        this.createdAt = createdAt;
    }

    /** Item sederhana tanpa diskon, dipakai sebagian besar data uji. */
    public static TransactionItem simple(
            int receiptId,
            int categoryId,
            String itemName,
            int quantity,
            double unitPrice,
            LocalDateTime createdAt) {
        return new TransactionItem(
                null,
                receiptId,
                categoryId,
                itemName,
                quantity,
                unitPrice,
                quantity * unitPrice,
                0,
                null,
                createdAt);
    }

    public Integer getId() {
        return id;
    }

    public int getReceiptId() {
        return receiptId;
    }

    public int getCategoryId() {
        return categoryId;
    }

    public String getItemName() {
        return itemName;
    }

    public int getQuantity() {
        return quantity;
    }

    public double getUnitPrice() {
        return unitPrice;
    }

    public double getTotalPrice() {
        return totalPrice;
    }

    public double getDiscount() {
        return discount;
    }

    public String getNotes() {
        return notes;
    }

    public LocalDateTime getCreatedAt() {
        return createdAt;
    }
}
