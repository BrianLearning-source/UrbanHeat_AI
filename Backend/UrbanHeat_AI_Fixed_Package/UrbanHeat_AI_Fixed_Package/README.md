# UrbanHeat AI — Fixed ML Package

Paket ini menyelaraskan dua model agar dipakai dalam satu aplikasi dengan peran yang tidak tumpang tindih.

## Keputusan final

1. **Model 1 — ExtraTreesRegressor** menjadi model utama untuk memprediksi LST mingguan absolut (°C) per titik grid.
2. **Model 2 — HistGradientBoostingRegressor** digunakan sebagai layer analisis anomali spasial (°C), yaitu selisih suhu titik terhadap rata-rata kota pada minggu yang sama.
3. Output kedua model **tidak dirata-ratakan**. Uji hybrid pada holdout justru lebih buruk daripada Model 1 sendiri, sehingga tidak dipakai sebagai nilai suhu utama.
4. Komponen Ridge dari notebook Model 2 disimpan sebagai pendekatan diagnostik, tetapi tidak dipilih untuk produksi karena evaluasi baseline kota pada holdout belum memadai.

## Data dan penyelarasan

Sumber:
- `UrbanHeat_AI_dataset_weekly_final-2.csv` untuk target dan fitur Model 1.
- `UrbanHeat_AI_v4_CHIRPS_Lunisolar.csv` dari ZIP untuk membangun ulang fitur Model 2.
- Data mingguan dibakukan ke minggu **Senin–Minggu**.
- Kunci spasial-temporal: `point_id + week_start`.
- Fitur hujan dihitung per titik; `chirps_precip` dijumlahkan dalam minggu, sedangkan `precip_lag_3d` dan `precip_lag_7d` dirata-ratakan dari nilai harian.
- Fitur lunisolar dipertahankan: `days_from_cny`, `cny_sin`, `cny_cos`, `lunar_day`.
- Flag imputasi dipertahankan. Label Model 2 hanya memakai LST non-imputed minimal 2 hari dalam satu minggu penuh.

## Evaluasi yang dilakukan

Pembagian waktu yang sama untuk kedua model:
- Training: 2025-03-03 sampai 2026-04-27.
- Holdout: 2026-05-04 sampai 2026-09-28 (22 minggu penuh).
- Holdout dikecualikan dari training.
- Tidak menggunakan random split per baris.

### Hasil

Model 1 ExtraTrees:
- MAE: 0.846 °C
- RMSE: 1.065 °C
- R²: 0.692
- n: 2518

Model 2 HGB anomaly:
- MAE: 0.650 °C
- RMSE: 0.842 °C
- R²: 0.607
- n: 2518

Model 2 zero-anomaly baseline MAE: 1.077 °C.
Model 2 anomaly HGB improves over this baseline for anomaly estimation.

Eksperimen hybrid (rata-rata kota dari Model 1 + anomali Model 2 yang dipusatkan) menghasilkan MAE 0.915 °C, lebih buruk daripada Model 1 (0.846 °C). Karena itu hybrid tidak dipakai.

## Struktur

- `models/urbanheat_extratrees_lst_v1_fixed.joblib`: model utama LST.
- `models/urbanheat_spatial_anomaly_hgb_v1_fixed.joblib`: model anomali spasial.
- `datasets/UrbanHeat_AI_Weekly_Aligned_Lunisolar_CHIRPS.csv`: dataset mingguan hasil rekonstruksi, lengkap dengan ID, tanggal, kualitas observasi, CHIRPS, dan fitur lunisolar.
- `evaluation/evaluation_metrics.json`: metrik dan protokol evaluasi.
- `evaluation/model_comparison.csv`: ringkasan perbandingan.
- `evaluation/holdout_predictions_both_models.csv`: prediksi holdout per titik/minggu.

## Batasan penting sebelum prediksi minggu mendatang

- Evaluasi holdout ini merupakan **hindcast**: fitur cuaca/CHIRPS pada minggu target diketahui dari arsip. Ini bukan bukti bahwa model dapat memprediksi minggu mendatang tanpa prakiraan cuaca.
- Untuk Model 2, prediksi anomali mendatang membutuhkan fitur cuaca dan CHIRPS untuk minggu target. Sediakan prakiraan cuaca/curah hujan atau definisikan skenario input; jangan diam-diam memakai nilai aktual masa depan.
- Model 1 dapat menghasilkan LST jika NDVI/NDBI komposit terbaru, `aqua_share`, dan tanggal target tersedia. Tandai tanggal komposit dan umur komposit pada aplikasi.
- Jangan tampilkan holdout sebagai prediksi masa depan. Tanggal holdout sudah berlalu.
- Model 2 anomali bukan penjelasan kausal. Jangan menyebut NDVI, NDBI, hujan, atau lunar sebagai penyebab hanya berdasarkan prediksi model.
- Hotspot threshold belum ditetapkan oleh paket ini; definisikan kebijakan hotspot terpisah dan gunakan konsisten pada LST aktual/prediksi.

## Runtime

Model disimpan dengan scikit-learn 1.8.0. Gunakan versi yang sama di environment backend untuk menghindari incompatibility pada joblib.
