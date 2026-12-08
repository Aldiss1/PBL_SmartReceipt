package id.ac.polinema.smartreceipt.util;

import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Nested;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;

import java.time.LocalDate;
import java.time.LocalDateTime;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * Unit test untuk {@link DateFormatter}, padanan {@code formatDate()},
 * {@code formatMonth()}, dan {@code formatDateTime()} di
 * {@code lib/models/models.dart}.
 *
 * <p>Fokus utamanya dua hal yang mudah salah: singkatan bulan bahasa Indonesia
 * dan aturan padding yang berbeda antara hari (tanpa nol) dan jam (dengan nol).
 */
@DisplayName("Format tanggal dan waktu")
class DateFormatterTest {

    @Nested
    @DisplayName("Nama bulan Indonesia")
    class IndonesianMonthNames {

        @ParameterizedTest(name = "bulan {0} -> {1}")
        @CsvSource({
                "1,  Jan",
                "2,  Feb",
                "3,  Mar",
                "4,  Apr",
                "5,  Mei",
                "6,  Jun",
                "7,  Jul",
                "8,  Agu",
                "9,  Sep",
                "10, Okt",
                "11, Nov",
                "12, Des"
        })
        @DisplayName("dua belas singkatan bulan sesuai bahasa Indonesia")
        void monthAbbreviations(int month, String expected) {
            assertEquals(expected, DateFormatter.MONTHS.get(month - 1));
            assertEquals(expected + " 2026", DateFormatter.formatMonth(LocalDate.of(2026, month, 1)));
        }

        @Test
        @DisplayName("Agustus ditulis Agu, bukan Aug")
        void augustIsNotEnglish() {
            String formatted = DateFormatter.formatMonth(LocalDate.of(2026, 8, 1));
            assertEquals("Agu 2026", formatted);
            assertFalse(formatted.contains("Aug"));
        }

        @Test
        @DisplayName("Oktober ditulis Okt, bukan Oct")
        void octoberIsNotEnglish() {
            assertEquals("Okt 2026", DateFormatter.formatMonth(LocalDate.of(2026, 10, 1)));
        }
    }

    @Nested
    @DisplayName("Aturan padding")
    class PaddingRules {

        @Test
        @DisplayName("hari satu digit tidak diberi nol di depan")
        void dayHasNoLeadingZero() {
            assertEquals("1 Sep 2026", DateFormatter.formatDate(LocalDate.of(2026, 9, 1)));
        }

        @Test
        @DisplayName("hari dua digit ditulis apa adanya")
        void dayWithTwoDigits() {
            assertEquals("13 Sep 2026", DateFormatter.formatDate(LocalDate.of(2026, 9, 13)));
        }

        @Test
        @DisplayName("batas hari 9 dan 10 tetap benar")
        void dayBoundary() {
            assertEquals("9 Sep 2026", DateFormatter.formatDate(LocalDate.of(2026, 9, 9)));
            assertEquals("10 Sep 2026", DateFormatter.formatDate(LocalDate.of(2026, 9, 10)));
        }

        @Test
        @DisplayName("jam dan menit selalu dua digit")
        void timeIsZeroPadded() {
            assertEquals("1 Sep 2026 • 09:05", DateFormatter.formatDateTime(LocalDateTime.of(2026, 9, 1, 9, 5)));
        }

        @Test
        @DisplayName("tengah malam ditulis 00:00")
        void midnight() {
            assertEquals("1 Sep 2026 • 00:00", DateFormatter.formatDateTime(LocalDateTime.of(2026, 9, 1, 0, 0)));
        }

        @Test
        @DisplayName("akhir hari ditulis 23:59")
        void endOfDay() {
            assertEquals("31 Des 2026 • 23:59", DateFormatter.formatDateTime(LocalDateTime.of(2026, 12, 31, 23, 59)));
        }
    }

    @Nested
    @DisplayName("Perbandingan per hari kalender")
    class DayComparison {

        @Test
        @DisplayName("dayOnly membuang jam dan menit")
        void dayOnlyDropsTime() {
            assertEquals(LocalDate.of(2026, 10, 19), DateFormatter.dayOnly(LocalDateTime.of(2026, 10, 19, 19, 14)));
        }

        @Test
        @DisplayName("dua stempel di hari yang sama dianggap sama walau jam berbeda")
        void sameDayIgnoresTime() {
            assertTrue(DateFormatter.sameDay(
                    LocalDateTime.of(2026, 10, 19, 0, 0),
                    LocalDateTime.of(2026, 10, 19, 23, 59)));
        }

        @Test
        @DisplayName("satu menit melewati tengah malam sudah beda hari")
        void differentDay() {
            assertFalse(DateFormatter.sameDay(
                    LocalDateTime.of(2026, 10, 19, 23, 59),
                    LocalDateTime.of(2026, 10, 20, 0, 0)));
        }
    }
}
