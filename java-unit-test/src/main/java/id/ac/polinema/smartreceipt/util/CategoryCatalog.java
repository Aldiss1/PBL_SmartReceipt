package id.ac.polinema.smartreceipt.util;

import id.ac.polinema.smartreceipt.model.AppCategory;

import java.util.Collections;
import java.util.List;
import java.util.Locale;

/**
 * Satu-satunya sumber kebenaran kategori, padanan dari
 * {@code lib/models/categories.dart}.
 *
 * <p>Sebelum file ini ada, proyek membawa tiga taksonomi yang saling
 * bertentangan: tabel seed SQLite (8 baris), daftar UI (9 baris), dan label
 * model ML (15 label). Id kategori lalu diterjemahkan berdasarkan posisi, yang
 * diam-diam memetakan misalnya {@code Transportasi} milik model ke
 * {@code Minuman} milik UI. Semua pencarian sekarang lewat daftar ini.
 */
public final class CategoryCatalog {

    /** Id kategori cadangan (Lainnya). */
    public static final int FALLBACK_CATEGORY_ID = 9;

    private static final List<AppCategory> CATEGORIES = List.of(
            new AppCategory(1, "Makanan", "\uD83C\uDF54", "#FF6B6B"),
            new AppCategory(2, "Minuman", "\uD83E\uDD64", "#4ECDC4"),
            new AppCategory(3, "Rumah Tangga", "\uD83D\uDED2", "#45B7D1"),
            new AppCategory(4, "Perawatan Diri", "\uD83E\uDDF4", "#B45BCB"),
            new AppCategory(5, "Kesehatan", "\u2695\uFE0F", "#FF7675"),
            new AppCategory(6, "Transportasi", "\uD83D\uDE97", "#FFA502"),
            new AppCategory(7, "Elektronik", "\uD83D\uDCBB", "#74B9FF"),
            new AppCategory(8, "Pakaian", "\uD83D\uDC55", "#DB6B8C"),
            new AppCategory(9, "Lainnya", "\uD83D\uDCCC", "#6C5CE7"));

    private CategoryCatalog() {
    }

    /** Daftar kategori kanonik, urut berdasarkan id. */
    public static List<AppCategory> categories() {
        return Collections.unmodifiableList(CATEGORIES);
    }

    /** Nama tampilan untuk {@code id}; id tak dikenal jatuh ke {@code Lainnya}. */
    public static String nameForId(int id) {
        for (AppCategory category : CATEGORIES) {
            if (category.getId() == id) {
                return category.getName();
            }
        }
        return CATEGORIES.get(CATEGORIES.size() - 1).getName();
    }

    /** Id kanonik untuk {@code name} (tanpa peduli huruf besar/kecil). */
    public static int idForName(String name) {
        String needle = name.trim().toLowerCase(Locale.ROOT);
        for (AppCategory category : CATEGORIES) {
            if (category.getName().toLowerCase(Locale.ROOT).equals(needle)) {
                return category.getId();
            }
        }
        return FALLBACK_CATEGORY_ID;
    }
}
