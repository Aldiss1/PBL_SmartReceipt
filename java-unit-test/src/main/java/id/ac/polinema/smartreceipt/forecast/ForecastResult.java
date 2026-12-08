package id.ac.polinema.smartreceipt.forecast;

import java.util.Collections;
import java.util.List;

/**
 * Hasil pencocokan regresi linear sederhana ({@code y = a + b·x}) atas riwayat
 * pengeluaran bulanan, padanan dari {@code ForecastResult} di
 * {@code lib/services/spending_forecaster.dart}.
 *
 * <p>{@code actual} dan {@code fitted} sejajar per indeks; {@code predicted}
 * adalah nilai garis untuk bulan setelah observasi terakhir. Metrik dihitung
 * in-sample, yaitu model dinilai pada bulan-bulan yang sama dengan data
 * latihnya. Dengan sedikit titik data itu pilihan yang jujur, dan UI
 * menandainya sebagai estimasi.
 */
public final class ForecastResult {

    /** Hasil kosong ketika riwayat sama sekali tidak bisa dipakai. */
    public static final ForecastResult INSUFFICIENT = new ForecastResult(
            false, 0, 0, 0, 0, 0, 0,
            List.of(), List.of(), List.of());

    private final boolean hasEnoughData;
    private final int sampleCount;
    private final double predicted;
    private final double mae;
    private final double rmse;
    private final double rSquared;
    private final double slope;
    private final List<Double> actual;
    private final List<Double> fitted;
    private final List<String> labels;

    public ForecastResult(
            boolean hasEnoughData,
            int sampleCount,
            double predicted,
            double mae,
            double rmse,
            double rSquared,
            double slope,
            List<Double> actual,
            List<Double> fitted,
            List<String> labels) {
        this.hasEnoughData = hasEnoughData;
        this.sampleCount = sampleCount;
        this.predicted = predicted;
        this.mae = mae;
        this.rmse = rmse;
        this.rSquared = rSquared;
        this.slope = slope;
        this.actual = Collections.unmodifiableList(actual);
        this.fitted = Collections.unmodifiableList(fitted);
        this.labels = Collections.unmodifiableList(labels);
    }

    /** False bila bulan yang punya data kurang dari {@code SpendingForecaster.MIN_MONTHS}. */
    public boolean hasEnoughData() {
        return hasEnoughData;
    }

    public int getSampleCount() {
        return sampleCount;
    }

    /** Estimasi pengeluaran bulan setelah observasi terakhir. */
    public double getPredicted() {
        return predicted;
    }

    public double getMae() {
        return mae;
    }

    public double getRmse() {
        return rmse;
    }

    public double getRSquared() {
        return rSquared;
    }

    /** Perubahan bulanan dalam rupiah (positif berarti tren naik). */
    public double getSlope() {
        return slope;
    }

    public List<Double> getActual() {
        return actual;
    }

    public List<Double> getFitted() {
        return fitted;
    }

    public List<String> getLabels() {
        return labels;
    }

    /**
     * Perubahan prediksi terhadap bulan aktual terakhir, sebagai pecahan.
     *
     * <p>Null bila bulan terakhir tidak ada pengeluaran, karena persentase
     * terhadap nol tidak bermakna.
     */
    public Double changeFromLastMonth() {
        if (actual.isEmpty() || actual.get(actual.size() - 1) == 0) {
            return null;
        }
        double last = actual.get(actual.size() - 1);
        return (predicted - last) / last;
    }
}
