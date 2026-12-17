# Audit Integrasi `weekly_lst_prediction` — UrbanHeat AI

- Tanggal audit: 17 Desember 2026
- Repo: `/Users/rizki/Developer/UrbanHeat_AI`, branch `refactor/lib-structure`, HEAD `00de75b`
- Sifat: **read-only** — tidak ada kode, database, atau file proyek yang diubah; isi `.env`, service key, password, dan token tidak dibaca.
- Cakupan: Flutter (`Frontend/lib`), FastAPI aktif (`Backend/api`), FastAPI starter (`Backend/urbanheat-api`), migrasi Supabase (`supabase/migrations`).

## Ringkasan temuan

1. `weekly_lst_prediction` **belum dirujuk sama sekali** di kode Flutter, backend, maupun migrasi (pencarian `weekly_lst` hanya menemukan nama target di test).
2. Aplikasi masih memakai prediksi **v1 per grid point** (116 titik): dua tabel arsip `urban_heat_ml_weekly_model1_v1_fixed` dan `..._model2_v1_fixed`, dan model joblib dihitung **live saat request**.
3. Tidak ada endpoint maupun UI yang berbasis **kecamatan**.
4. App tidak pernah menghitung "minggu ini/minggu depan"; selalu memakai minggu terakhir dari irisan minggu dua tabel lama, sehingga `week_start = 2026-12-21` tidak akan tampil.
5. Nama 5 kecamatan yang diminta sudah ada persis di `Model1_Weekly_Source.csv` (`Blimbing`, `Kedungkandang`, `Klojen`, `Lowokwaru`, `Sukun`), tetapi tidak dipakai UI live dan CSV model2 tidak punya kolom `kecamatan`.
6. Prediksi tidak disimpan: `/predict` mengembalikan `prediction_persisted=False`, repository Supabase backend SELECT-only.

---

## 1. Tabel dan endpoint yang dibaca untuk suhu/prediksi

### 1.1 Flutter — akses Supabase langsung

| Tabel | Kolom / filter | File:baris | Keterangan |
|---|---|---|---|
| `malang_climate_pilot` | select `id,date,latitude,longitude,lst,ndvi`; order `date desc`, `id desc` | `Frontend/lib/features/urban_heat/data/repositories/supabase_heatmap_repository.dart:32-36` | Observasi historis titik untuk konteks peta (`Frontend/lib/shared/widgets/urban_heat_map.dart:311-314, 337-345`); di mode tanpa backend juga jadi heatmap utama (`Frontend/lib/features/urban_heat/presentation/pages/heatmap_page.dart:150-165`) |
| `notifications` | select/insert/update | `Frontend/lib/data/repositories/notification_repository.dart:68,78,91` | Notifikasi user (bukan suhu) |
| `user_notification_preferences` | select/upsert | `Frontend/lib/data/repositories/notification_repository.dart:100,113` | Preferensi notifikasi |
| `user_plannings` | select/insert/update/delete | `Frontend/lib/data/repositories/planning_repository.dart:56,69,82,94,111` | Planning user |
| `user_device_tokens` | upsert/select/update | `Frontend/lib/core/notifications/push_notification_service.dart:347,363` | Token FCM |
| Storage avatars | bucket avatar | `Frontend/lib/features/profile/data/repositories/supabase_profile_repository.dart:118,127` | Foto profil |

### 1.2 Flutter — HTTP ke Backend API

Base URL dari `URBANHEAT_API_BASE_URL` / default `127.0.0.1:8000` atau `10.0.2.2:8000` (`Frontend/lib/core/config/api_config.dart`).

| Endpoint | Body / query | File:baris | Dipakai untuk |
|---|---|---|---|
| `GET /heatmap` | `week=YYYY-MM-DD&model=both` | `Frontend/lib/features/urban_heat/data/repositories/urban_heat_api_repository.dart:114-116` | Peta LST/anomali, outlook Home, dasar heat intensity |
| `POST /predict` | `{point_id, week_start}` | `.../urban_heat_api_repository.dart:141-144` | Prediction Result, Area Detail, Contributing Factors, Mitigation, PDF |
| `GET /points/{point_id}` | — | `.../urban_heat_api_repository.dart:149` | Detail titik grid |
| `GET /observations` | `source=malang_climate_pilot&limit=200[&point_id]` | `.../urban_heat_api_repository.dart:153-160` | Observasi historis per area |
| `GET /weeks/available` | `model=both` | `.../urban_heat_api_repository.dart:175` | Daftar minggu bersama kedua model |
| `GET /hotspots` | `week=...&limit=5&model=both` | `.../urban_heat_api_repository.dart:208-210` | Ranking hotspot |

Catatan Flutter:
- Heat intensity dihitung **di klien** dari `/weeks/available` + `/heatmap` (`Frontend/lib/features/urban_heat/data/repositories/urban_heat_api_heat_intensity_repository.dart:21-27`), dengan `modelVersion` hardcode `urbanheat_extratrees_lst_v1_fixed` (`:58`).
- `getShapFactors` dan `getShapDimensions` selalu mengembalikan list kosong (`urban_heat_api_repository.dart:320-330`); `getMitigations` mengembalikan 3 item statis (`:334-369`) — bukan dari backend.
- Cache hasil prediksi hanya di memori per sesi: `_predictionCache` per `pointId|week` (`urban_heat_api_repository.dart:108, 120-135`).
- `ApiPredictionRepository` (`/v1/predict`, `Frontend/lib/features/urban_heat/data/repositories/api_prediction_repository.dart:22`) dan `ApiHeatIntensityRepository` (`/v1/heat-intensity/summary`, `api_heat_intensity_repository.dart:19`) mengarah ke backend starter dummy dan **tidak dipasang di router**; hanya dipakai `Frontend/tool/check_prediction_api.dart:12` dan test. Router memakai `UrbanHeatApiHeatIntensityRepository` (`Frontend/lib/app/router.dart:82-84`).

### 1.3 FastAPI aktif (`Backend/api`)

Router dipasang di `Backend/api/app.py:28-35`.

| Endpoint | File:baris | Sumber data / operasi |
|---|---|---|
| `GET /health` | `Backend/api/routes/health.py:12-41` | Cek koneksi Supabase (`check_connectivity`) dan status model (`model_status`) |
| `GET /weeks/available` | `Backend/api/routes/weeks.py:13-38` | SELECT `urban_heat_ml_weekly_model1_v1_fixed.week` dan `model2.week_start` via `list_weeks` (`Backend/api/repositories/supabase.py:78-102`); shared weeks = irisan (`weeks.py:33-38`) |
| `GET /heatmap` | `Backend/api/routes/heatmap.py:70-222` | Grid dari `urban_heat_grid_points`, fallback koordinat dari model tables (`heatmap.py:82-96`); baris fitur dari model1/model2 (`heatmap.py:112-122`); prediksi dihitung live (`heatmap.py:165-176`) |
| `POST /predict` | `Backend/api/routes/predict.py:39-174` | `fetch_point` dari `urban_heat_grid_points` (`predict.py:58`), baris fitur dari model1/model2 (`predict.py:63-66`), prediksi live (`predict.py:120-124`), `prediction_persisted=False` (`predict.py:173`) |
| `GET /points/{point_id}` | `Backend/api/routes/points.py:23-46` | SELECT `urban_heat_grid_points` via `fetch_point` (`supabase.py:167-171`) |
| `GET /observations` | `Backend/api/routes/observations.py:45-123` | SELECT `urban_heat_observations` (default) atau `malang_climate_pilot` (`observations.py:47`; `supabase.py:17, 173-217`); koordinat di-enrich dari `urban_heat_grid_points` (`observations.py:56-74, 118-122`) |
| `GET /hotspots` | `Backend/api/routes/hotspots.py:14-66` | Turunan `get_heatmap` (`hotspots.py:26-34`), ranking `predicted_lst_c` vs city mean |
| `POST /notifications/dispatch` | `Backend/api/routes/notifications.py:89-126` | Writes ke `notifications`, `user_device_tokens`, `user_notification_preferences`, RPC claim/finalize (`notifications.py:243-267, 324, 471, 561, 591`); dilindungi header `X-Notification-Dispatch-Secret` (`:90-105`) |

Konstanta tabel di backend: `supabase.py:14-17` → `urban_heat_ml_weekly_model1_v1_fixed`, `urban_heat_ml_weekly_model2_v1_fixed`, `urban_heat_grid_points`, dan `OBSERVATION_TABLES = ("urban_heat_observations", "malang_climate_pilot")`.

### 1.4 Backend starter (`Backend/urbanheat-api`) — dummy

- `/health`, `/v1/predict`, `/v1/heat-intensity/summary`, `/v1/hotspots`, `/v1/areas/{grid_id}` (`Backend/urbanheat-api/app/main.py:39,45,67,103,108`).
- Memakai `DummyPredictor` (`app/main.py:23`) dengan `model_version = "dummy-0.2"` (`app/services/predictor.py:41-42`) dan data dummy (`app/services/dummy_data.py`). Tidak ada akses Supabase.
- Tidak dipakai aplikasi live; hanya `Frontend/tool/check_prediction_api.dart` dan test.

### 1.5 Tidak ditemukan

- Endpoint atau tabel yang menyediakan `weekly_lst_prediction` — **tidak ditemukan**.
- Endpoint/field `kecamatan` di Flutter atau `Backend/api` — **tidak ditemukan**.
- Endpoint `/heat-intensity/summary` di backend aktif — **tidak ditemukan** (hanya di starter dummy).
- Pemanggilan REST `/rest/v1/...` eksplisit — tidak ada; akses lewat Supabase client (`from('...')`) dan HTTP client ke backend.

---

## 2. Pemuatan model ML di backend

Ya, backend aktif memuat dan menjalankan model ML:

- `Backend/api/models_loader.py:11-12` — nama file model: `urbanheat_extratrees_lst_v1_fixed.joblib` dan `urbanheat_spatial_anomaly_hgb_v1_fixed.joblib`.
- `Backend/api/models_loader.py:16-42` — memuat `inference.py` lalu memanggil `module.load_models(settings.model_dir)`.
- `Backend/UrbanHeat_AI_Fixed_Package/UrbanHeat_AI_Fixed_Package/inference.py:8-11` — `joblib.load(...)` untuk kedua model.
- Inferensi live: `Backend/api/models_loader.py:127-145` (`predict_layer`), dipanggil `routes/predict.py:120-124` dan `routes/heatmap.py:168-174`; `routes/hotspots.py:26-34` menurunkan hasil dari heatmap.
- Versi model (dari metadata bundle di dalam joblib): `urbanheat_extratrees_lst_v1_fixed` (Model 1, ExtraTreesRegressor Lst absolut) dan `urbanheat_spatial_anomaly_hgb_v1_fixed` (Model 2, HGB anomali spasial). Nilainya diteruskan lewat `bundle.get("model_version")` (`routes/predict.py:77,111,136,149`).

Lain-lain:
- `Backend/ml/` hanya kode training/evaluasi dengan sklearn (`Backend/ml/runner.py:17`, `models.py:9-14`) dan **tidak diimpor** oleh `Backend/api`.
- `Backend/urbanheat-api` memakai `DummyPredictor`, bukan joblib (`app/main.py:23`; `services/predictor.py:37-42`).
- Tidak ada kode yang memuat model v2 atau membaca `weekly_lst_prediction`.

---

## 3. `model_version` dan tulisan "V1"

- Tidak ada literal `V1` di kode Dart/Python/MD di repo (grep case-sensitive kata `V1` kosong), dan tidak ada filter `model_version` di mana pun. Query model hanya memfilter `week`/`week_start` + `point_id` (`supabase.py:104-128`).
- Nilai yang tampil berasal dari respons backend: `predict.py` mengirim `bundle["model_version"]` (`predict.py:77,111,136,149`), yaitu string metadata joblib yang mengandung `_v1_fixed`.
- Ditampilkan mentah oleh app: `prediction_result_page.dart:587-588, 618-619`; `area_detail_page.dart:290`; PDF `urban_heat_pdf_report_service.dart:142-147, 223-227`.
- Di Home, `summary.modelVersion` **hardcode** `'urbanheat_extratrees_lst_v1_fixed'` di `Frontend/lib/features/urban_heat/data/repositories/urban_heat_api_heat_intensity_repository.dart:58`, lalu ditampilkan di `home_page.dart:778`. Ini bukan dari field backend.
- Model 1 dan Model 2 adalah dua layar terpisah; app tidak merata-ratakan keduanya (`heatmap_page.dart:143, 314-319`; `prediction.dart` tidak terkait langsung).
- `weekly_lst_prediction.model_version` ("v2") belum dibaca/ditampilkan di mana pun.

---

## 4. Penentuan "minggu ini/minggu depan" dan format tanggal

- **Tidak ada** logika "minggu ini/minggu depan" atau penambahan 7 hari di Flutter maupun backend (grep `Duration(days: 7)`, "next week", "minggu depan" kosong).
- App selalu memilih minggu terakhir dari daftar `/weeks/available?model=both` (`weeks.last`):
  - `home_page.dart:58-63`
  - `heatmap_page.dart:82-89`
  - `prediction_result_page.dart:63-65`
  - `area_detail_page.dart:84-86`
  - `contributing_factors_page.dart:64-71`
  - `mitigation_page.dart:103-110`
- `/weeks/available` di backend hanya membaca minggu dari dua tabel lama (`weeks.py:13-38`; `supabase.py:78-102`) dan shared weeks = irisan (`weeks.py:33-38`). Tabel `weekly_lst_prediction` tidak terlibat, jadi `week_start = 2026-12-21` tidak akan pernah muncul di daftar.
- Format tanggal:
  - Request: `YYYY-MM-DD` disusun manual dari komponen lokal `year/month/day` tanpa konversi zona waktu (`urban_heat_api_repository.dart:371-374`).
  - Tampilan: `dd Mmm yyyy` (`heatmap_page.dart:666-684`).
  - Dropdown berlabel "Target week (Monday)" (`heatmap_page.dart:285-303`).
- Backend mewajibkan Senin (Monday-based): `heatmap.py:29-40` dan validator `schemas.py:61-70` (`week_start.weekday() != 0` → 422). Konvensi Senin cocok dengan `week_start` date-only di skema baru, tetapi app belum membacanya.
- `DateTime.now()` di `heatmap_page.dart:234` hanya fallback label lokal (`_selectedWeek ?? data.week ?? DateTime.now()`), bukan tanggal Senin; `DateTime.now()` di `home_page.dart:282` hanya untuk salam waktu.

---

## 5. Nama kecamatan

- Data yang diminta: `Blimbing`, `Kedungkandang`, `Klojen`, `Lowokwaru`, `Sukun`.
- `Backend/UrbanHeat_AI_Fixed_Package/UrbanHeat_AI_Fixed_Package/datasets/Model1_Weekly_Source.csv` punya kolom `kecamatan` dan berisi tepat lima nama itu (116 `point_id`).
- `Backend/UrbanHeat_AI_Fixed_Package/UrbanHeat_AI_Fixed_Package/datasets/UrbanHeat_AI_Weekly_Aligned_Lunisolar_CHIRPS.csv` **tidak punya kolom `kecamatan`** (hanya `point_id`, tanggal, fitur).
- UI live tidak menampilkan nama kecamatan: `Hotspot.district` diisi `''` di `urban_heat_api_repository.dart:229, 275`; map dan hotspot memakai `Grid #<point_id>`.
- Mock data (bukan live): hanya 3 nama, berprefiks "Kecamatan": `'Kecamatan Klojen'`, `'Kecamatan Blimbing'`, `'Kecamatan Lowokwaru'` (`Frontend/lib/features/urban_heat/data/mock_urban_heat_data.dart:16,26,36`); `Kedungkandang` dan `Sukun` tidak ada.
- Teks onboarding: `'Kecamatan Lowokwaru'` (`Frontend/lib/features/onboarding/presentation/pages/onboarding_pages.dart:35`).

Kesimpulan: jika nanti ditampilkan, pakai nilai `kecamatan` apa adanya dari tabel baru (tanpa prefiks "Kecamatan"); nama sudah cocok dengan lima kecamatan. Pemetaan `point_id` → `kecamatan` hanya tersedia di CSV model1 saat ini.

---

## 6. Kasus data minggu tertentu belum ada

Tidak crash. Error ditangkap `FutureBuilder` dan ditampilkan sebagai pesan error/empty state; tidak ada fallback ke data prediksi lain (kecuali Home mencoba minggu sebelumnya):

| Layar | Perilaku | Bukti |
|---|---|---|
| Home | `StateError('No week with data for both models is available.')` → "City-wide outlook unavailable. Please check the backend connection and try again." + Retry | `home_page.dart:59-60`, `:438-447` |
| Home (fallback) | Coba minggu lebih lama bila nilai LST valid kosong; jika tetap kosong tampil "No valid finite Model 1 LST values · data week …" | `home_page.dart:68-79`, `:500-502` |
| Heatmap | `_apiWeeks` kosong / error → `_apiError` → `_buildApiError` (error state + Retry); data tanpa prediksi → "No grid point has a model output for … Missing values are not filled with estimates." | `heatmap_page.dart:86-96`, `:177-180`, `:218-231` |
| Heatmap (sebagian) | Titik tanpa output tidak dimasukkan ke `predictedPoints`; tampil "Data status: X of Y grid points have a value…" | `urban_heat_api_models.dart:73,114-115`; `heatmap_page.dart:426-430` |
| Prediction Result | `StateError` → "Live prediction unavailable: …"; nilai null → `Unavailable (status)` / `N/A` | `prediction_result_page.dart:66-68`, `:169-176`, `:217,244,249` |
| Area Detail | `StateError` → "Unable to load area details right now. Please check your connection and try again." | `area_detail_page.dart:87-88`, `:178-185` |
| Contributing Factors | `StateError` → "Live feature values unavailable." + Retry | `contributing_factors_page.dart:67-81`, `:189-210` |
| Mitigation | `StateError` → "Unable to load mitigation recommendations." | `mitigation_page.dart:107-121`, `:291-296` |
| Observasi Supabase (`malang_climate_pilot`) | List kosong → "No rows with a valid date, coordinate, and numeric lst value are available from malang_climate_pilot."; error → error state + Retry | `heatmap_page.dart:158-165, 473-487` |

Di backend, titik/minggu yang tidak punya baris sumber tidak error: `/predict` mengembalikan `status: no_source_row` atau `missing_features` dengan `value_c: null` (`predict.py:71-84, 105-116`); `/heatmap` menandai `lst_status`/`anomaly_status` → `no_source_row`/`missing_features` (`heatmap.py:150-175`).

---

## 7. Kolom tabel lama dan apakah bisa digantikan `weekly_lst_prediction`

| Tabel | Kolom yang dipakai | File:baris | Bisa diganti? |
|---|---|---|---|
| `malang_climate_pilot` | `id,date,latitude,longitude,lst,ndvi` | `supabase_heatmap_repository.dart:33-34`; parser `heatmap_observation.dart:23-49` | Tidak — ini observasi historis harian per titik, `weekly_lst_prediction` adalah prediksi mingguan per kecamatan |
| `urban_heat_observations` | nilai: `lst`, `lst_celsius`, `lst_weekly_real`, `LST_Celsius`, `value`; tanggal: `date`, `observation_date`, `week_start`; sumber: `source`, `satellite`, `satellites`, `provider`, `sensor`; `point_id`, lat/lon; di-enrich dari `urban_heat_grid_points` | `observations.py:15-17, 46-122`; `supabase.py:173-217` | Tidak — observasi, bukan prediksi; app juga memanggil `/observations` dengan `source=malang_climate_pilot` default (`urban_heat_api_repository.dart:154`) sehingga tabel ini praktis tidak dipakai alur app |
| `urban_heat_grid_points` | `point_id`, `latitude`, `longitude` (DB: `dataset_version_id`, `geom`) | `points.py:23-46`; `heatmap.py:82-96`; `supabase.py:140-171`; `remote_schema_baseline.sql:55-70` | Tidak — `weekly_lst_prediction` tidak punya koordinat/`point_id`. Catatan: backend tidak memfilter `dataset_version_id` (tidak ada rujukan di kode), jadi bisa duplikat jika ada >1 versi dataset |
| `urban_heat_ml_weekly_model1_v1_fixed` | `week`, `point_id`, fitur model1 (latitude, longitude, ndvi, ndbi, aqua_share, doy_sin, doy_cos), `lst_weekly_real` | `supabase.py:14,104-133`; `heatmap.py:112-122` | Tidak untuk map/hotspot/detail: butuh fitur, grid, dan `lst_weekly_real`; tabel baru hanya 5 kecamatan + `predicted_lst_c` |
| `urban_heat_ml_weekly_model2_v1_fixed` | `week_start`, `point_id`, 22 fitur model2, `label_valid`, `is_full_week` | `supabase.py:15,104-133` | Tidak — `weekly_lst_prediction` tidak punya anomali spasial/fitur model2 |
| `urban_heat_data`, `urban_heat_dataset_versions`, `urban_heat_training_staging_v3` | — | — | Tidak ditemukan pembaca di Flutter/`Backend/api`; hanya ada di migrasi (`remote_schema_baseline.sql`; `20261123224547_create_training_v3_staging_table.sql`) — dorman |

Catatan: `weekly_lst_prediction` bisa **menambah** tampilan ringkasan 5 kecamatan, bukan menggantikan peta, hotspot, detail titik, atau observasi.

---

## 8. RLS, policy, dan peran kunci

- **Flutter** memakai `SUPABASE_PUBLISHABLE_KEY` (`Frontend/lib/core/config/supabase_config.dart:8-9`) → peran `anon`/publishable. Navigasi dilindungi login (`Frontend/lib/app/router.dart:107-114`).
- `malang_climate_pilot`: `REVOKE ALL` dari `anon, authenticated`, lalu `GRANT SELECT ... TO authenticated` dan policy SELECT untuk `authenticated` (`supabase/migrations/20261122142944_configure_initial_rls_policies.sql:8-20`) → app bisa membacanya setelah login.
- Tabel internal (`urban_heat_data`, `urban_heat_dataset_versions`, `urban_heat_grid_points`, `urban_heat_observations`) dicabut akses `anon`/`authenticated` (`migrations/20261122142944...:25-30`).
- Tabel `notifications`, `user_notification_preferences`, `user_device_tokens` punya policy per-user dan `GRANT ALL ... TO service_role` (`supabase/migrations/20261210153000_create_notifications_table.sql:22-30`; `...20261210183500...sql:24-52`); `notification_dispatch_events` juga RLS + service_role (`...20261210210000...sql:51-55, 295`).
- **Backend** memakai `settings.database_key` = `SUPABASE_SERVICE_ROLE_KEY` bila ada, lalu `SUPABASE_KEY`, lalu `SUPABASE_PUBLISHABLE_KEY` (`Backend/api/config.py:44-50`) → peran service_role (bypass RLS) bila key itu diisi. Route baca tidak memverifikasi JWT pengguna (`routes/*.py`; dependensi hanya repository dan model bundle).
- Satu-satunya endpoint tulis, `POST /notifications/dispatch`, mewajibkan header `X-Notification-Dispatch-Secret` dan mengembalikan 503 bila `NOTIFICATION_DISPATCH_SECRET` belum diset (`Backend/api/routes/notifications.py:89-105`).
- CORS: origin dari `CORS_ALLOW_ORIGINS` + regex localhost (`Backend/api/app.py:13-20`; `config.py:57-63`).

---

## 9. Risiko keamanan yang terlihat

1. **Endpoint baca tanpa autentikasi dengan service_role** — `Backend/api/app.py:28-34` memasang `/health`, `/weeks/available`, `/heatmap`, `/predict`, `/points/{id}`, `/observations`, `/hotspots`, semuanya tanpa dependency auth, sementara backend memakai service_role (`config.py:44-50`). Jika server di-host publik, siapa pun bisa membaca seluruh data Supabase melewati RLS. Saran: verifikasi JWT/secret untuk route baca, batasi jaringan, atau pakai kunci publishable + RLS.
2. **RPC `exec_sql`** — `Backend/supabase_audit.py:13` dan `Backend/supabase_verification.py:18` memanggil `supabase.rpc('exec_sql', {'sql': ...})` (SQL mentah). Fungsi `exec_sql` tidak didefinisikan di migrasi repo; tidak bisa dipastikan apakah ada di Supabase live dan siapa yang boleh EXECUTE. Jika ada dengan grant ke anon/authenticated, itu risiko SQL injection/eskalasi. Perlu dicek dan di-drop/restrict ke service_role.
3. **`Frontend/android/app/google-services.json:18`** — berisi API key Google/Firebase yang ter-commit di repo. Ini konfigurasi klien Firebase (bukan service key Supabase), tetapi key-nya memang ada di repo; jangan menambah secret server di file sejenis.
4. **Tidak ada service key di kode Flutter** — pencarian `service_role` di `Frontend/lib` kosong; peringatan ada di `Frontend/README.md:12`. `Frontend/.env` ada lokal dan ter-ignore (`Frontend/.gitignore:53`); `Backend/.env` tidak ada dan ter-ignore (`Backend/.gitignore:2`); `Backend/secrets/` ter-ignore.
5. **Kunci yang ter-commit** — hasil scan file ter-track hanya menemukan `Frontend/android/app/google-services.json:18` (API key klien Firebase) dan referensi nama variabel/`service_role` di migrasi/`config.py`/dokumen (bukan nilai secret). Tidak ada nilai Supabase service key di file ter-track.

---

## Ketidakcocokan dengan skema `weekly_lst_prediction` + saran minimal (belum diterapkan)

| Ketidakcocokan | Saran perubahan minimal |
|---|---|
| Tabel tidak dibaca/dirujuk sama sekali (grep `weekly_lst` kosong) | Tambah method di `UrbanHeatApiRepository` (mis. `weeklyLstByDistrict(week)`) atau endpoint `GET /weekly-lst?week=` yang SELECT dari `weekly_lst_prediction`; tambah DTO (mis. `ApiWeeklyLst`) dan tampilkan di Home/Prediction Result |
| Tabel per kecamatan tanpa koordinat; app per grid point + lat/lon (`heatmap_page`, `hotspots`, `/heatmap`, `/predict`) | Jangan ganti peta/hotspot; tampilkan 5 kecamatan sebagai kartu terpisah. Untuk peta dibutuhkan centroid/polygon kecamatan (tidak ada di repo/tabel) |
| `/weeks/available` hanya dari dua tabel lama; `2026-12-21` tidak muncul | Sumber minggu dari `SELECT max(week_start)` di `weekly_lst_prediction` (atau endpoint baru) sebelum fallback ke `weeks.last`; jangan andalkan `DateTime.now()` |
| `model_version` "v2" vs `urbanheat_extratrees_lst_v1_fixed` / `urbanheat_spatial_anomaly_hgb_v1_fixed` | Tampilkan `model_version` dari baris tabel baru; hapus/parameterisasi hardcode di `urban_heat_api_heat_intensity_repository.dart:58`; jangan filter versi di backend |
| Tabel baru tidak punya Model 2/anomali, fitur, SHAP, mitigasi, `lst_weekly_real` | Pertahankan `/heatmap` & `/predict` lama untuk detail; `weekly_lst_prediction` hanya untuk ringkasan LST per kecamatan. `getShapFactors` memang sudah kosong (`urban_heat_api_repository.dart:320-330`) |
| Nama kecamatan: data exact 5 nama; mock prefiks "Kecamatan" hanya 3; CSV model2 tanpa `kecamatan` | Tampilkan `kecamatan` apa adanya; jangan tambah prefiks. Pemetaan `point_id` → `kecamatan` pakai `Model1_Weekly_Source.csv` atau tambah kolom di tabel grid |
| `predicted_lst_c` per kecamatan, `n_points` tidak dipakai app; tipe `ApiHeatmapPoint` mewajibkan `point_id`, lat/lon | Buat DTO baru `kecamatan, week_start, n_points, predicted_lst_c, model_version`; jangan dipetakan ke `ApiHeatmapPoint` |
| Empty state khusus belum ada; halaman sekarang melempar `StateError` saat shared weeks kosong | Tambah empty state "Prediksi kecamatan belum tersedia" tanpa `StateError`; pastikan tidak crash saat tabel kosong/minggu belum ada |
| RLS "select publik" untuk `weekly_lst_prediction`; app membatasi tampilan lewat login | Baca langsung via Supabase publishable key (anon) atau lewat backend; jika lewat backend, tambah endpoint baca yang aman dan tidak membuka service_role |

---

## Pertanyaan untuk Kookie

1. Bagaimana `weekly_lst_prediction` diisi: dari model v2 baru atau agregasi prediksi grid v1? Apakah `predicted_lst_c` rata-rata 116 titik per kecamatan, dan apa definisi `n_points`?
2. Dari mana pemetaan `point_id` → `kecamatan` dibuat (CSV model2 tidak punya kolom `kecamatan`; hanya `Model1_Weekly_Source.csv`)?
3. Apakah `model_version = "v2"` menggantikan atau mendampingi "v1" yang tampil sekarang? Di mana model v2 disimpan dan apakah kodenya ada di repo?
4. Apakah tabel hanya berisi 1 minggu ke depan (`2026-12-21`) atau ada backfill minggu lama? Kapan jadwal update mingguan dan zona waktunya (WIB)?
5. Apakah tabel akan punya anomali/Model 2, fitur penjelas/SHAP, atau ketidakpastian? Jika tidak, apakah `/predict` v1 boleh tetap dipakai untuk halaman detail?
6. Apakah RLS "select publik" berlaku untuk anon key tanpa login? Apakah backend harus memakai service role atau publishable key?
7. Apakah RPC `exec_sql` ada di Supabase live (dipakai `supabase_audit.py`/`supabase_verification.py:18`)? Jika ada, siapa yang boleh EXECUTE?
8. Apakah `dataset_version_id` perlu difilter di `/heatmap` dan `/points` (saat ini backend tidak memfilternya)?

---

## Yang tidak bisa dipastikan dari repo

- Isi sebenarnya tabel `weekly_lst_prediction` di Supabase live (row, nilai `model_version`, RLS aktual) — tidak diverifikasi.
- Isi `.env` (tidak dibaca), nilai key, dan konfigurasi Supabase live.
- Keberadaan RPC `exec_sql` di Supabase live dan grant-nya.
- Apakah tabel `notifications`, `user_plannings` sudah ada di Supabase live (tidak ada di migrasi repo).
- Apakah ada polygon/centroid kecamatan untuk memetakan prediksi per kecamatan.
