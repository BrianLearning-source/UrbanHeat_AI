# Permintaan Konfirmasi untuk Kookie — 17 Desember 2026

Halo Kookie, verifikasi read-only sudah kujalankan; tidak ada data produksi yang diubah dan tidak ada `.env`/service key yang ditampilkan. Sebelum aku mengubah data atau melanjutkan keputusan, mohon konfirmasi beberapa hal di bawah ini.

## 1. Hasil verifikasi database (read-only)

- `exec_sql` RPC tidak ada di Supabase live (`PGRST202`), jadi SQL bagian 3 tidak bisa lewat RPC; kolom kucek lewat PostgREST OpenAPI.
- `urban_heat_ml_weekly_model1_v1_fixed`: **8.586 baris** — `train` 4.758, `holdout` 2.668, `forecast` 1.160.
- Forecast: 10 minggu Senin 2026-10-12 s.d. 2026-12-14; `lst_weekly_real` terisi **538/1.160**, cocok dengan daftar Kookie (116, 116, 0, 116, 115, 0, 0, 75, 0, 0).
- Kolom wajib tinggal 11: `point_id, kecamatan, week, latitude, longitude, ndvi, ndbi, aqua_share, doy_sin, doy_cos, split`. `lst_weekly_train`, `lst_weekly_real`, dan 9 kolom cuaca sudah nullable.
- Constraint `ck_uh_ml_model1_split`, `ck_uh_ml_model1_train_target`, `ck_uh_ml_model1_week` **belum bisa kuverifikasi lewat API** — perlu cek di SQL Editor.
- `public.tmp_lst_real` **masih ada**: 538 baris, 5 minggu, kolom `point_id, week, lst_weekly_real, n_days`.
- `weekly_lst_prediction`: 55 baris; `weekly_lst_prediction_point`: 1.276 baris; keduanya hanya v1, 12 Okt–21 Des.
- Minggu **2026-12-21 hanya ada di tabel weekly**, belum ada di `model1` (arsip berhenti 14 Des).

## 2. Hasil 2026-11-02 (dari fitur `model1` baru)

- NDVI/NDBI `_point` vs `model1`: hanya 2 Nov yang berbeda — **116/116 titik**, NDVI maks 0,63849, NDBI maks 0,29106. Sembilan minggu lain selisih ≤0,00005 (pembulatan).
- Prediksi titik (tersimpan → baru): mean 30,579 → **30,589**; MAE 0,484; max 1,858; 113/116 titik berubah >0,01. Minggu lain hanya pembulatan (≤0,015).
- Prediksi kecamatan (tersimpan → baru):
  - Blimbing 31,047 → **31,550** (n=16)
  - Kedungkandang 30,138 → **29,717** (n=40)
  - Klojen 31,528 → **31,696** (n=7)
  - Lowokwaru 30,800 → **31,040** (n=28)
  - Sukun 30,472 → **30,556** (n=25)
  - MAE 0,283; max 0,503.
- File review (di Mac Rizki, belum di-commit):
  - `scratchpad/recompute_2026-11-02/point_2026-11-02_recomputed.csv`
  - `scratchpad/recompute_2026-11-02/district_2026-11-02_recomputed.csv`

## 3. Uji maju v1 (538 baris, `lst_weekly_real` non-null)

| Minggu | n | MAE | RMSE | Bias | R² |
|---|---|---|---|---|---|
| 2026-10-12 | 116 | 1,860 | 1,960 | −1,860 | −2,012 |
| 2026-10-19 | 116 | 0,724 | 0,901 | −0,386 | 0,429 |
| 2026-11-02 | 116 | 1,487 | 1,623 | +1,484 | −0,925 |
| 2026-11-09 | 115 | 0,973 | 1,123 | −0,816 | 0,248 |
| 2026-11-30 | 75 | 2,117 | 2,226 | +2,117 | −3,386 |
| **Total** | **538** | **1,381** | **1,591** | **−0,044** | **0,510** |

- Prediksi lama tersimpan: total MAE 1,378; RMSE 1,601; bias −0,046; R² 0,504.
- Setelah menghilangkan pergeseran level kota per minggu: MAE **0,543**; RMSE 0,715; R² 0,901.
- Catatan: sampel kecil (5 minggu; sebagian 2–3 hari per titik), minggu berdata cenderung cerah (bias hangat), 2 Nov memakai komposit 16 Okt. Tidak ada penyetelan parameter.

## 4. Kode yang sudah diubah di branch `fix/weekly-v1-source-priority`

- `/heatmap` dan `/predict` sama-sama memakai tabel arsip `model1` sebagai sumber utama; `weekly_lst_prediction_point` hanya fallback bila arsip Model 1 tidak punya baris.
- Bug tambahan ditemukan dan diperbaiki: `/heatmap` crash `KeyError: 'point_id'` saat frame Model 2 kosong (minggu forecast); sekarang aman.
- Verifikasi read-only live point 45 2 Nov: `/heatmap` = `/predict` = **31,719560929874646**; `observed_lst_c` 30,155; Model 2 `no_source_row`.
- Branch belum di-commit dan belum di-push.

## 5. Mohon konfirmasi Kookie

1. **Update 2026-11-02:** boleh aku update `weekly_lst_prediction_point` (116 baris: `predicted_lst_c`, `ndvi`, `ndbi`) dan `weekly_lst_prediction` (5 baris: `predicted_lst_c`) dengan nilai baru di atas? Backup dulu sebelum update; atau Kookie mau menjalankannya sendiri?
2. **Drop `tmp_lst_real`:** 538 baris sudah terkonfirmasi masuk `model1`; boleh Kookie jalankan `drop table public.tmp_lst_real;`?
3. **Constraint check:** bisa Kookie cek `ck_uh_ml_model1_split`, `ck_uh_ml_model1_train_target`, `ck_uh_ml_model1_week` di SQL Editor (karena `exec_sql` tidak ada)?
4. **2026-12-21:** apakah ditambahkan ke `model1` (ubah `W_END`, buat folder keluaran baru, impor) atau tetap hanya di tabel weekly?
5. **Usulan keputusan:** apakah `weeks/available` memuat minggu Model 1 saja (tanpa menunggu Model 2), Model 2 forecast tetap `not_available`, `/weekly-lst` tetap membaca `weekly_lst_prediction`, dan desain final = arsip fitur + prediksi live FastAPI dengan `weekly_lst_prediction_point` tetap sebagai arsip?
6. **Git:** boleh aku commit branch `fix/weekly-v1-source-priority` (tanpa push)?
