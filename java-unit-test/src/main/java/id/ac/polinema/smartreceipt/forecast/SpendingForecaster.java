package id.ac.polinema.smartreceipt.forecast;

import id.ac.polinema.smartreceipt.model.MonthlyTotal;
import id.ac.polinema.smartreceipt.util.DateFormatter;

import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;

/**
 * Mencocokkan pengeluaran bulanan dengan ordinary least squares, padanan dari
 * {@code SpendingForecaster} di {@code lib/services/spending_forecaster.dart}.
 */
public final class SpendingForecaster {

    /**
     * Jumlah minimal bulan yang punya pengeluaran agar prediksi ditampilkan.
     *
     * <p>Di bawah ambang ini garis hanya ditentukan oleh terlalu sedikit titik
     * untuk bermakna, sehingga UI menampilkan "data belum cukup" alih-alih
     * mengarang angka (business rule BR-08).
     */
    public static final int MIN_MONTHS = 3;

    private SpendingForecaster() {
    }

    /** {@code series} harus urut dari paling lama ke paling baru, satu entri per bulan. */
    public static ForecastResult forecast(List<MonthlyTotal> series) {
        if (series.size() < MIN_MONTHS) {
            List<Double> actual = new ArrayList<>();
            List<String> labels = new ArrayList<>();
            for (MonthlyTotal month : series) {
                actual.add(month.getTotal());
                labels.add(label(month.getMonth()));
            }
            return new ForecastResult(
                    false, series.size(), 0, 0, 0, 0, 0,
                    actual, List.of(), labels);
        }

        int n = series.size();
        double[] y = new double[n];
        double[] x = new double[n];
        for (int i = 0; i < n; i++) {
            y[i] = series.get(i).getTotal();
            x[i] = i;
        }

        double meanX = 0;
        double meanY = 0;
        for (int i = 0; i < n; i++) {
            meanX += x[i];
            meanY += y[i];
        }
        meanX /= n;
        meanY /= n;

        double covariance = 0;
        double varianceX = 0;
        for (int i = 0; i < n; i++) {
            covariance += (x[i] - meanX) * (y[i] - meanY);
            varianceX += (x[i] - meanX) * (x[i] - meanX);
        }

        // Sumbu-x rata (semua titik di bulan yang sama) tidak mungkin terjadi
        // pada deret bulanan yang berurutan, tetapi tetap dijaga.
        double slope = varianceX == 0 ? 0 : covariance / varianceX;
        double intercept = meanY - slope * meanX;

        double[] fitted = new double[n];
        for (int i = 0; i < n; i++) {
            fitted[i] = intercept + slope * x[i];
        }

        double absoluteError = 0;
        double squaredError = 0;
        for (int i = 0; i < n; i++) {
            double error = y[i] - fitted[i];
            absoluteError += Math.abs(error);
            squaredError += error * error;
        }

        double totalVariance = 0;
        for (int i = 0; i < n; i++) {
            totalVariance += (y[i] - meanY) * (y[i] - meanY);
        }

        double mae = absoluteError / n;
        double rmse = Math.sqrt(squaredError / n);
        double rSquared;
        if (totalVariance == 0) {
            // Setiap bulan pengeluarannya sama: cocok sempurna bila garisnya datar.
            rSquared = squaredError == 0 ? 1 : 0;
        } else {
            rSquared = 1 - squaredError / totalVariance;
        }

        double predicted = Math.max(0, intercept + slope * n);

        List<Double> actual = new ArrayList<>();
        List<Double> fittedList = new ArrayList<>();
        List<String> labels = new ArrayList<>();
        for (int i = 0; i < n; i++) {
            actual.add(y[i]);
            fittedList.add(fitted[i]);
            labels.add(label(series.get(i).getMonth()));
        }

        return new ForecastResult(
                true, n, predicted, mae, rmse, rSquared, slope,
                actual, fittedList, labels);
    }

    /** Label bulan singkat bahasa Indonesia, contoh {@code Sep}. */
    public static String label(LocalDate month) {
        return DateFormatter.MONTHS.get(month.getMonthValue() - 1);
    }

    /** Label singkat untuk bulan setelah {@code month}. */
    public static String nextLabel(LocalDate month) {
        return DateFormatter.MONTHS.get(month.withDayOfMonth(1).plusMonths(1).getMonthValue() - 1);
    }
}
