# svm_rbf_sv.npz — catatan konversi

Bukan model TFLite. Ini **representasi sparse** dari SVM RBF:
17.784 support vector, masing-masing ~40 fitur non-nol dari 30.000 dimensi
(nnz 715.509 dari 533,5 juta sel = 0,13%).

**TFLite tidak bisa menjalankannya.** Kernel RBF + voting one-vs-one 105
classifier butuh operator sparse yang tidak ada di TFLite builtins. Menyimpan
dense-nya = 2,0 GB.

Oleh karena itu di aplikasi hanya LR union yang dieksekusi
(`lr_union.tflite`, paritas terbukti sempurna: selisih probabilitas maksimum
3,56e-07, argmax agreement 100%). SVM RBF tetap varian laporan di
`hasil_perbandingan_model.csv` — bukan aset aplikasi.
