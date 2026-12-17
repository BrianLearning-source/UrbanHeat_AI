# Catatan Flow Data & Prediksi untuk Kookie (revisi)

- Tanggal: 17 Desember 2026
- Status: catatan koordinasi, bukan perubahan data produksi
- Branch kerja: `fix/weekly-v1-source-priority`

## 1. Ringkasan

1. GEE/NASA POWER/CHIRPS menghasilkan **fitur observasi** (NDVI, NDBI, koordinat, cuaca, curah hujan, kalender). LST aktual (`lst_weekly_real`) juga observasi, bukan fitur input.
2. Model 1 v1 memakai 7 fitur (`latitude, longitude, ndvi, ndbi, aqua_share, doy_sin, doy_cos`), lalu `predicted_lst_c = model.predict(X) - offset_c` (`offset_c = 0.56319549`).
3. `lst_weekly_real` adalah target/evaluasi; kosong untuk forecast. Jangan dipakai sebagai fitur input.
4. Ada dua desain yang dibandingkan:
   - **Desain awal:** Colab memperbarui fitur di `urban_heat_ml_weekly_model1_v1_fixed`; FastAPI memprediksi live saat `/predict` dan `/heatmap` (tidak menyimpan hasil).
   - **Desain sekarang:** Colab menghitung `predicted_lst_c` lalu mengimpornya ke `weekly_lst_prediction_point` dan `weekly_lst_prediction`; FastAPI menghitung ulang dari `ndvi`/`ndbi` tersimpan untuk konsistensi + SHAP, nilai tersimpan jadi fallback.
5. `weekly_lst_prediction_point` tetap disimpan sebagai arsip hasil prediksi mingguan.

## 2. Peran tabel Supabase

| Tabel | Isi | Peran |
| --- | --- | --- |
| `urban_heat_ml_weekly_model1_v1_fixed` | Menurut Kookie, 22 kolom live termasuk `kecamatan, split, lst_weekly_train`, 9 kolom cuaca; repo migration hanya 10 kolom (`import_weekly_archive.py:26-41`) | Arsip fitur Model 1 + LST aktual; sumber utama `/predict` dan `/heatmap` |
| `urban_heat_ml_weekly_model2_v1_fixed` | 22 fitur Model 2 (cuaca, CHIRPS, lunar, flag) | Arsip fitur Model 2 untuk anomali spasial |
| `weekly_lst_prediction_point` | `point_id, kecamatan, week_start, latitude, longitude, predicted_lst_c, model_version, ndvi, ndbi` | Arsip hasil prediksi mingguan per titik |
| `weekly_lst_prediction` | `kecamatan, week_start, n_points, predicted_lst_c, model_version` | Ringkasan per kecamatan untuk `/weekly-lst` |
| `malang_climate_pilot` / `urban_heat_observations` | Observasi historis (`lst`, `ndvi`) | Konteks observasi, bukan output model |
| `urban_heat_grid_points` | `point_id, latitude, longitude` | Koordinat grid |

Catatan: skema live `urban_heat_ml_weekly_model1_v1_fixed` **berbeda dari migrasi repo** (menurut Kookie). Jangan impor lewat skrip sebelum verifikasi `information_schema.columns`; query read-only ada di `docs/sql_cek_skema_live_model1.txt`.

## 3. Koreksi CSV forecast (dari Kookie)

- CSV forecast 12 Okt–14 Des yang lama **salah di minggu 2026-11-02**: memakai komposit 2026-10-24 dengan NDVI rata-rata kota 0.082, padahal minggu sekitar 0.35–0.36 dan data latih tidak pernah di bawah 0.263. Itu hampir pasti awan; jangan dianggap "konsisten".
- Versi baru ada di folder **`model1_tambahan_20261214_v2`**; aturan baru membuang komposit dengan NDVI rata-rata kota < 0.25; minggu 2026-11-02 jatuh ke komposit 2026-10-16.
- Tindak lanjut yang belum selesai di mesin ini:
  1. Folder `model1_tambahan_20261214_v2` belum ada di Mac ini, jadi belum bisa hitung ulang prediksi 2026-11-02.
  2. Setelah folder tersedia: hitung ulang `predicted_lst_c` minggu 2026-11-02 untuk `weekly_lst_prediction_point` (116 titik) dan `weekly_lst_prediction` (5 kecamatan), lalu cek minggu lain yang kompositnya berubah.
  3. Laporkan angka sebelum/sesudah; jangan tulis ke produksi tanpa konfirmasi.

## 4. Importer dan skema live

- `import_weekly_archive.py` versi repo mengambil 10 kolom Model 1 dan membuang `kecamatan`, `split`, `lst_weekly_train`, serta 9 kolom cuaca.
- Menurut Kookie, di Supabase live kolom-kolom itu NOT NULL; importer berpotensi gagal.
- Rencana Kookie (belum dijalankan dari sini): SQL `drop not null` untuk `lst_weekly_train` dan 9 kolom cuaca, plus constraint `split = 'forecast' or lst_weekly_train is not null`; lalu impor lewat Table Editor dengan CSV 22 kolom.
- **Jangan jalankan importer skrip ke tabel live** sebelum skema live diverifikasi dan importer disesuaikan. `lst_weekly_real` boleh NULL.

## 5. Prioritas sumber (sudah diperbaiki di branch)

- `/predict` dan `/heatmap` sekarang sama-sama memakai **tabel arsip Model 1 sebagai sumber utama**; `weekly_lst_prediction_point` hanya fallback saat arsip Model 1 tidak punya baris.
- `/heatmap`: fallback weekly hanya jika `source_frames["model1"].empty` (`Backend/api/routes/heatmap.py:357-365`).
- `/predict`: fallback weekly hanya jika status Model 1 arsip `no_source_row` (`Backend/api/routes/predict.py:179-181`).
- Kasus tepi yang belum yakin: baris arsip parsial (hanya sebagian dari 116 titik untuk satu minggu). Normalnya satu minggu berisi 116 baris.

## 6. Keputusan yang diusulkan (belum final, tunggu persetujuan)

- Desain utama: Colab hanya memperbarui fitur (`ndvi`, `ndbi`) di Model 1; FastAPI memprediksi v1 live; `weekly_lst_prediction_point` tetap sebagai arsip.
- `weeks/available`: minggu Model 1 saja (tanpa menunggu tabel Model 2).
- Model 2 untuk minggu forecast: tetap `not_available`.
- `/weekly-lst`: tetap membaca `weekly_lst_prediction` (5 baris per minggu, hasil v1).
- `lst_weekly_real`: tetap diisi dari notebook validasi Kookie (rata-rata hari non-imputasi, minimal 2 hari per titik-minggu) untuk 12 Okt–7 Des; 14 Des diisi setelah 20 Des (minggu selesai); 21 Des tetap kosong. Data aktual tervalidasi terakhir di paket 2026-10-05; isian ini dipakai untuk perbandingan/validasi prediksi vs aktual, bukan sebagai fitur input.

## 7. Referensi

- `Backend/api/routes/heatmap.py:79-202` — jalur weekly fallback; `:206-376` — jalur arsip dan urutan prioritas.
- `Backend/api/routes/predict.py:45-279` — `/predict`, SHAP, fallback weekly.
- `Backend/scripts/import_weekly_archive.py:26-41` — kolom Model 1 di repo.
- `Backend/scripts/import_weekly_lst_outputs.py:26-50` — importer weekly point/kecamatan.
- `Backend/UrbanHeat_AI_Fixed_Package/UrbanHeat_AI_Fixed_Package/build_weekly_dataset.py:32-40` — aturan `lst_weekly_real`.
- `docs/sql_cek_skema_live_model1.txt` — query read-only cek skema live.
