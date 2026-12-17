# Hasil Verifikasi & Uji Maju v1 — 17 Desember 2026

- Branch: `fix/weekly-v1-source-priority` (dari `feat/weekly-v1-integration`)
- Sifat: read-only verification + perhitungan offline; **tidak ada data produksi yang diubah**
- Tidak membaca/menampilkan `.env` atau service key; Supabase diakses lewat klien backend yang sudah terkonfigurasi.

## 1. Verifikasi database (read-only)

- `exec_sql` RPC **tidak ada** di Supabase live: `PGRST202` (function public.exec_sql not found). Jadi query SQL bagian 3 tidak bisa dijalankan lewat RPC.
- Verifikasi kolom memakai PostgREST OpenAPI (read-only).
- `urban_heat_ml_weekly_model1_v1_fixed`: 8.586 baris; `train` 4.758, `holdout` 2.668, `forecast` 1.160.
- Forecast: 10 minggu Senin 2026-10-12 s.d. 2026-12-14, 116 titik/minggu.
- `lst_weekly_real` terisi 538/1.160; cocok dengan daftar Kookie:
  - 12 Okt 116 (rata-rata 33,08), 19 Okt 116 (31,28), 26 Okt 0, 2 Nov 116 (29,11), 9 Nov 115 (30,83), 16 Nov 0, 23 Nov 0, 30 Nov 75 (26,94), 7 Des 0, 14 Des 0.
- Kolom wajib menurut OpenAPI (11): `point_id, kecamatan, week, latitude, longitude, ndvi, ndbi, aqua_share, doy_sin, doy_cos, split`. Kolom `lst_weekly_train`, `lst_weekly_real`, dan 9 kolom cuaca **tidak lagi wajib** (nullable).
- Constraint `ck_uh_ml_model1_split`, `ck_uh_ml_model1_train_target`, `ck_uh_ml_model1_week` **belum bisa diverifikasi lewat API**; tetap perlu cek di SQL Editor.
- `public.tmp_lst_real` **masih ada**: 538 baris, 5 minggu, kolom `point_id, week, lst_weekly_real, n_days`. Karena 538 baris sudah ada di Model 1, Kookie bisa menjalankan `drop table public.tmp_lst_real;` setelah konfirmasi.
- `weekly_lst_prediction`: 55 baris, hanya `urbanheat_extratrees_lst_v1_fixed`, 12 Okt–21 Des.
- `weekly_lst_prediction_point`: 1.276 baris, hanya `urbanheat_extratrees_lst_v1_fixed`, 12 Okt–21 Des.
- Minggu 2026-12-21 **hanya ada di tabel weekly** (`weekly_lst_prediction*`), belum ada di `urban_heat_ml_weekly_model1_v1_fixed` (arsip berhenti 14 Des).

## 2. Perbandingan NDVI/NDBI dan prediksi 2026-11-02

- NDVI/NDBI `_point` vs `model1` untuk semua 10 minggu forecast:
  - 9 minggu selisih maksimal 0,00005 (pembulatan).
  - **2026-11-02: 116/116 titik berbeda**; NDVI maks 0,63849; NDBI maks 0,29106 (masih memakai komposit awan 2026-10-24).
- Prediksi titik tersimpan vs prediksi baru dari fitur `model1` (v1):
  - 2026-11-02: mean tersimpan 30,579 → baru 30,589; MAE 0,484; max 1,858; 113/116 titik berubah >0,01.
  - Minggu lain: MAE 0,000–0,001; max ≤0,015 (pembulatan).
- Prediksi kecamatan 2026-11-02 (tersimpan → baru):
  - Blimbing 31,047 → 31,550 (n=16)
  - Kedungkandang 30,138 → 29,717 (n=40)
  - Klojen 31,528 → 31,696 (n=7)
  - Lowokwaru 30,800 → 31,040 (n=28)
  - Sukun 30,472 → 30,556 (n=25)
  - Rata-rata 30,797 → 30,912; MAE 0,283; max 0,503.
- File review (belum di-commit):
  - `scratchpad/recompute_2026-11-02/point_2026-11-02_recomputed.csv`
  - `scratchpad/recompute_2026-11-02/district_2026-11-02_recomputed.csv`

## 3. Metrik uji maju v1 (538 baris, `lst_weekly_real` non-null)

Prediksi baru (fitur `model1` + v1, `offset = 0,5631954905374161`):

| Minggu | n | MAE | RMSE | Bias | R² |
|---|---|---|---|---|---|
| 2026-10-12 | 116 | 1,860 | 1,960 | -1,860 | -2,012 |
| 2026-10-19 | 116 | 0,724 | 0,901 | -0,386 | 0,429 |
| 2026-11-02 | 116 | 1,487 | 1,623 | +1,484 | -0,925 |
| 2026-11-09 | 115 | 0,973 | 1,123 | -0,816 | 0,248 |
| 2026-11-30 | 75 | 2,117 | 2,226 | +2,117 | -3,386 |
| **Total** | **538** | **1,381** | **1,591** | **-0,044** | **0,510** |

- Prediksi lama tersimpan (pembanding): total MAE 1,378; RMSE 1,601; bias -0,046; R² 0,504.
- Setelah menghilangkan pergeseran level kota per minggu: MAE **0,543**; RMSE 0,715; bias 0; R² 0,901.
  - Per minggu: 12 Okt MAE 0,486; 19 Okt 0,687; 2 Nov 0,423; 9 Nov 0,592; 30 Nov 0,518.
- Interpretasi wajib: sampel kecil (5 minggu; 12 Okt 6,0 hari; 19 Okt 2,1; 2 Nov 4,5; 9 Nov 2,7; 30 Nov 2,5); minggu yang punya data cenderung cerah → bias hangat; 2 Nov memakai komposit 16 Okt hasil saringan awan; jangan menyetel apa pun demi metrik.

## 4. Konsistensi backend (setelah perbaikan prioritas)

- `/heatmap?week=2026-11-02&model=both` dan `/predict {point_id: 45, week_start: 2026-11-02}` sama-sama memakai `urban_heat_ml_weekly_model1_v1_fixed`.
- Hasil point 45: `/heatmap` 31,719560929874646; `/predict` 31,719560929874646 (identik); `observed_lst_c` 30,155 dari `lst_weekly_real`; Model 2 `no_source_row`.
- Ditemukan bug saat `model2` frame kosong (kolom `point_id` tidak ada) di `heatmap.py`; sudah diperbaiki (`combined[...]= False` bila kolom tidak ada).
- Tidak ada kode v1 yang membaca `lst_weekly_train` atau 9 kolom cuaca Model 1; tidak ada filter `split`.

## 5. Tindak lanjut setelah persetujuan Kookie

1. **Update 2026-11-02 selesai** (backup dulu, lalu update hanya minggu itu):
   - Backup sebelum update: `scratchpad/backup_2026-11-02/weekly_lst_prediction_point_2026-11-02_before.csv` dan `weekly_lst_prediction_2026-11-02_before.csv` (116 titik, 5 kecamatan).
   - `weekly_lst_prediction_point`: 116 baris diupdate (`predicted_lst_c`, `ndvi`, `ndbi`); total tetap 1.276; selisih vs prediksi v1 maks 5e-5 karena kolom `numeric(6,4)`.
   - `weekly_lst_prediction`: 5 baris diupdate (`predicted_lst_c`): Blimbing 31,550; Kedungkandang 29,717; Klojen 31,696; Lowokwaru 31,040; Sukun 30,556; total tetap 55.
   - `/weekly-lst?week=2026-11-02` sudah mengembalikan nilai baru; `/heatmap` dan `/predict` point 45 sama-sama 31,719560929874646 (Model 2 `no_source_row`; `observed_lst_c` 30,155).
2. **`public.tmp_lst_real` belum di-drop**: `exec_sql` tidak ada (`PGRST202`) dan PostgREST tidak bisa DDL; tidak ada `psql`/DB URL. Jalankan di SQL Editor: `drop table public.tmp_lst_real;` (538 baris sudah terkonfirmasi di Model 1).
3. **Constraint check** belum dijalankan; perlu SQL Editor (query ada di `docs/sql_cek_skema_live_model1.txt`).
4. **2026-12-21** dibiarkan di tabel weekly (disetujui); fallback backend sudah bekerja; masuk `model1` saat rutinitas mingguan berikutnya (prediksi 28 Des); tidak diimpor hari ini.
5. **Desain disetujui**: satu model (v1), satu sumber utama (`model1` archive; `_point` fallback), `/weekly-lst` tetap membaca `weekly_lst_prediction`; `weeks/available` sudah diubah mengikuti minggu Model 1 archive + weekly point (tanpa menunggu Model 2); terverifikasi 77 minggu, termasuk 2026-12-21.
6. **Commit** branch `fix/weekly-v1-source-priority` dilakukan tanpa push (lihat commit terakhir di branch).
