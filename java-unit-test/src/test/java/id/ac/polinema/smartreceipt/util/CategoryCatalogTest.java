package id.ac.polinema.smartreceipt.util;

import id.ac.polinema.smartreceipt.model.AppCategory;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Nested;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;

import java.util.HashSet;
import java.util.List;
import java.util.Set;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * Unit test untuk {@link CategoryCatalog}, padanan
 * {@code lib/models/categories.dart}.
 *
 * <p>Kelas ini dulu menjadi sumber bug nyata di proyek: tiga taksonomi yang
 * berbeda diterjemahkan berdasarkan posisi, sehingga label model
 * {@code Transportasi} bisa mendarat di kategori UI {@code Minuman}. Test di
 * bawah mengunci sifat-sifat yang mencegah pengulangan: id unik, nama unik,
 * dan semua pencarian lewat satu daftar.
 */
@DisplayName("Katalog kategori")
class CategoryCatalogTest {

    @Nested
    @DisplayName("Bentuk daftar kanonik")
    class CanonicalList {

        @Test
        @DisplayName("berisi tepat sembilan kategori")
        void nineCategories() {
            assertEquals(9, CategoryCatalog.categories().size());
        }

        @Test
        @DisplayName("id berurutan 1 sampai 9 tanpa lompatan")
        void idsAreSequential() {
            List<AppCategory> categories = CategoryCatalog.categories();
            for (int i = 0; i < categories.size(); i++) {
                assertEquals(i + 1, categories.get(i).getId());
            }
        }

        @Test
        @DisplayName("id tidak duplikat")
        void idsAreUnique() {
            Set<Integer> ids = new HashSet<>();
            for (AppCategory category : CategoryCatalog.categories()) {
                assertTrue(ids.add(category.getId()), "id duplikat: " + category.getId());
            }
        }

        @Test
        @DisplayName("nama tidak duplikat")
        void namesAreUnique() {
            Set<String> names = new HashSet<>();
            for (AppCategory category : CategoryCatalog.categories()) {
                assertTrue(names.add(category.getName()), "nama duplikat: " + category.getName());
            }
        }

        @Test
        @DisplayName("setiap kategori punya ikon dan warna")
        void iconAndColorPresent() {
            for (AppCategory category : CategoryCatalog.categories()) {
                assertNotNull(category.getIcon());
                assertNotNull(category.getColor());
                assertTrue(category.getColor().startsWith("#"), "warna harus heks: " + category.getColor());
            }
        }

        @Test
        @DisplayName("kategori terakhir adalah Lainnya dan menjadi fallback")
        void lastIsFallback() {
            List<AppCategory> categories = CategoryCatalog.categories();
            assertEquals("Lainnya", categories.get(categories.size() - 1).getName());
            assertEquals(9, CategoryCatalog.FALLBACK_CATEGORY_ID);
        }
    }

    @Nested
    @DisplayName("Pemetaan id ke nama")
    class IdToName {

        @ParameterizedTest(name = "{0} -> {1}")
        @CsvSource({
                "1, Makanan",
                "2, Minuman",
                "3, Rumah Tangga",
                "4, Perawatan Diri",
                "5, Kesehatan",
                "6, Transportasi",
                "7, Elektronik",
                "8, Pakaian",
                "9, Lainnya"
        })
        @DisplayName("sembilan id memetakan ke nama yang benar")
        void knownIds(int id, String expected) {
            assertEquals(expected, CategoryCatalog.nameForId(id));
        }

        @Test
        @DisplayName("id tak dikenal jatuh ke Lainnya")
        void unknownIdFallsBack() {
            assertEquals("Lainnya", CategoryCatalog.nameForId(0));
            assertEquals("Lainnya", CategoryCatalog.nameForId(99));
            assertEquals("Lainnya", CategoryCatalog.nameForId(-1));
        }
    }

    @Nested
    @DisplayName("Pemetaan nama ke id")
    class NameToId {

        @Test
        @DisplayName("pencarian tidak peduli huruf besar/kecil")
        void caseInsensitive() {
            assertEquals(1, CategoryCatalog.idForName("makanan"));
            assertEquals(1, CategoryCatalog.idForName("MAKANAN"));
            assertEquals(1, CategoryCatalog.idForName("Makanan"));
        }

        @Test
        @DisplayName("spasi di awal dan akhir nama diabaikan")
        void trimsWhitespace() {
            assertEquals(2, CategoryCatalog.idForName("  Minuman  "));
            assertEquals(2, CategoryCatalog.idForName("\tMinuman\n"));
        }

        @Test
        @DisplayName("nama dengan spasi di tengah tetap dikenali")
        void multiWordName() {
            assertEquals(3, CategoryCatalog.idForName("Rumah Tangga"));
            assertEquals(4, CategoryCatalog.idForName("perawatan diri"));
        }

        @Test
        @DisplayName("nama tak dikenal jatuh ke Lainnya")
        void unknownNameFallsBack() {
            assertEquals(9, CategoryCatalog.idForName("Rokok & Tembakau"));
            assertEquals(9, CategoryCatalog.idForName(""));
            assertEquals(9, CategoryCatalog.idForName("   "));
        }

        @Test
        @DisplayName("nama Lainnya sendiri tetap memetakan ke id 9")
        void fallbackNameMapsToFallbackId() {
            assertEquals(9, CategoryCatalog.idForName("Lainnya"));
        }

        @ParameterizedTest(name = "id {0} bolak-balik lewat nama")
        @CsvSource({"1", "2", "3", "4", "5", "6", "7", "8", "9"})
        @DisplayName("nama hasil nameForId selalu kembali ke id yang sama")
        void roundTrip(int id) {
            assertEquals(id, CategoryCatalog.idForName(CategoryCatalog.nameForId(id)));
        }
    }
}
