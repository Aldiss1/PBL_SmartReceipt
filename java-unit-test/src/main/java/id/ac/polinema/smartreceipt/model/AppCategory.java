package id.ac.polinema.smartreceipt.model;

/**
 * Satu kategori aplikasi, padanan dari {@code AppCategory} di
 * {@code lib/models/categories.dart}.
 *
 * <p>{@code id} adalah primary key tabel {@code categories} sekaligus nilai yang
 * disimpan di {@code transactions.category_id}. Jangan pernah menomori ulang id
 * yang sudah ada tanpa migrasi.
 */
public final class AppCategory {

    private final int id;
    private final String name;
    private final String icon;
    private final String color;

    public AppCategory(int id, String name, String icon, String color) {
        this.id = id;
        this.name = name;
        this.icon = icon;
        this.color = color;
    }

    public int getId() {
        return id;
    }

    public String getName() {
        return name;
    }

    public String getIcon() {
        return icon;
    }

    public String getColor() {
        return color;
    }

    @Override
    public String toString() {
        return id + ":" + name;
    }
}
