package id.ac.polinema.smartreceipt.util;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.List;

/**
 * Format tanggal dan waktu berbahasa Indonesia, padanan dari
 * {@code formatDate()}, {@code formatMonth()}, {@code formatDateTime()},
 * {@code dayOnly()}, dan {@code sameDay()} di {@code lib/models/models.dart}.
 *
 * <p>Nama bulan memakai singkatan Indonesia, jadi Agustus ditulis {@code Agu}
 * dan Oktober {@code Okt}, bukan {@code Aug} dan {@code Oct}.
 */
public final class DateFormatter {

    public static final List<String> MONTHS = List.of(
            "Jan", "Feb", "Mar", "Apr", "Mei", "Jun",
            "Jul", "Agu", "Sep", "Okt", "Nov", "Des");

    private DateFormatter() {
    }

    private static String two(int value) {
        return value < 10 ? "0" + value : Integer.toString(value);
    }

    /** Contoh: {@code 13 Sep 2026}. Hari tidak diberi nol di depan. */
    public static String formatDate(LocalDate date) {
        return date.getDayOfMonth() + " " + MONTHS.get(date.getMonthValue() - 1) + " " + date.getYear();
    }

    /** Contoh: {@code Sep 2026}. */
    public static String formatMonth(LocalDate date) {
        return MONTHS.get(date.getMonthValue() - 1) + " " + date.getYear();
    }

    /** Contoh: {@code 13 Sep 2026 • 19:14}. Jam dan menit selalu dua digit. */
    public static String formatDateTime(LocalDateTime dateTime) {
        return formatDate(dateTime.toLocalDate()) + " • " + two(dateTime.getHour()) + ":" + two(dateTime.getMinute());
    }

    /** Membuang jam, supaya dua stempel bisa dibandingkan per hari kalender. */
    public static LocalDate dayOnly(LocalDateTime dateTime) {
        return dateTime.toLocalDate();
    }

    /** True bila kedua stempel jatuh pada hari kalender yang sama. */
    public static boolean sameDay(LocalDateTime a, LocalDateTime b) {
        return dayOnly(a).equals(dayOnly(b));
    }
}
