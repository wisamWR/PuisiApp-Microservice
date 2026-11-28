# Skenario uji manual PuisiApp

Hasil uji end-to-end branch `T0.11-perbaikan-gateway-tema` (commit 413f606) pada 27 Nov 2026,
profil `lengkap`, 49 container. k4 (komunitas) masih proses dan k8 (laporan/moderasi) tidak dilanjutkan.

## 0. Persiapan

> Penting: `.env` lokal saat ini berisi konfigurasi produksi lama (`COMPOSE_FILE=...prod.yml`,
> `AUTH_HOST=127.0.0.1:8099` = auth **stub**, tanpa `SEARCH_HOST`, `BOOKMARK_HOST`, `THEME_FEED_HOST`).
> Dengan `.env` itu semua endpoint yang butuh login gagal 500 (`invalid input syntax for type uuid: "stub-user"`).
> Simpan dulu, lalu buat ulang dari `.env.example`.

```powershell
Copy-Item .env .env.prod-lama
Copy-Item .env.example .env
Add-Content .env "POSTGRES_HOST_PORT=5433"
docker compose --profile lengkap up -d --build
docker compose ps
```

Semua `healthy` kecuali `rabbitmq-topologi` (Exited 0). `authorship-query-service` tidak punya healthcheck (status hanya `Up`).

Isi data seed (5 akun `penyair01`–`penyair05`, sandi `SeedPuisi2026_01`–`_05`, 50 puisi):

```powershell
docker run --rm --network puisiapp_app -v ${PWD}:/app -w /app node:22-alpine node tools/seed/index.js
```

Jadikan `penyair05` admin (untuk skenario H):

```powershell
docker compose exec register-service node scripts/seed-admin.js penyair05
```

Alamat: aplikasi http://localhost:8080 · Mailpit http://localhost:8025 · RabbitMQ http://localhost:15672 · MinIO http://localhost:9001

Siapkan dua jendela: **A** = jendela private untuk akun baru, **B** = jendela biasa sebagai `penyair01`.

## A. Akun (k1)

| No | Langkah | Hasil yang diharapkan | Hasil uji |
| --- | --- | --- | --- |
| A1 | Jendela A: **Daftar** dengan username `a` , email `salah`, sandi `123` | Pesan galat per kolom (username 3–30, email, sandi min 8, nama tampil) | ✅ |
| A2 | Daftar dengan data benar, contoh `uji_saya` / `uji_saya@contoh.id` / nama tampil `Penguji Saya` / sandi `RahasiaUji123` | Berhasil (201), diarahkan ke Masuk | ✅ |
| A3 | Daftar ulang dengan username/email yang sama | "username atau email sudah dipakai" (409) | ✅ |
| A4 | Masuk dengan sandi salah | "username atau password salah" | ✅ |
| A5 | Masuk dengan sandi benar (tunggu ±5 detik setelah daftar), lalu reload | Tetap masuk (cookie httpOnly `access_token` + `refresh_token`) | ✅ |
| A6 | Buka **Profil** | Data profil tampil | ⚠️ nama tampil = username, bukan "Penguji Saya" (temuan #4) |
| A7 | Ubah nama tampil dan bio, simpan | Tersimpan; nama baru muncul di kartu puisi | ✅ |
| A8 | Buka Mailpit, buka email "Verifikasi Alamat Email", klik tautan | Status email terverifikasi; tautan yang sama dipakai lagi → "tidak valid, sudah dipakai, atau kedaluwarsa" | ✅ |
| A9 | Keluar → **Lupa kata sandi**, isi email akun | Pesan netral "Jika email terdaftar..." (juga untuk email yang tidak terdaftar) | ✅ |
| A10 | Mailpit: email "Atur Ulang Kata Sandi", klik tautan, isi sandi baru | Reset berhasil; sandi lama ditolak, sandi baru diterima; sesi lama di perangkat lain ikut keluar | ✅ |
| A11 | **Keluar** | Halaman butuh login kembali menolak (401 → ke Masuk) | ✅ |

## B. Mood (k5)

| No | Langkah | Hasil yang diharapkan | Hasil uji |
| --- | --- | --- | --- |
| B1 | Beranda: pilih **Sedih**, mode **Senada**, **Mulai Membaca** | Feed puisi sedih, urut skor emosi, ada nama penulis | ✅ |
| B2 | Ganti mode ke **Menghibur** | Puisi senang/cinta muncul | ✅ |

## C. Menulis, status, dan terbit (k2 + k5 + k6 + k7)

| No | Langkah | Hasil yang diharapkan | Hasil uji |
| --- | --- | --- | --- |
| C1 | Jendela A: **Tulis Puisi**, isi judul, isi 2 bait, pilih bait kutipan dan template; ganti template | Pratinjau gambar kutipan berubah; draf tersimpan otomatis (reload, isi tetap ada) | ✅ API preview/template |
| C2 | **Kirim** | Langsung pindah ke halaman puisi; status SSE bergerak: Analisis emosi, Tema, Kata kunci, Gambar, Keaslian, Jejak keaslian → Terbit (±2 detik) | ✅ 6/6 langkah |
| C3 | Gulir halaman puisi | Gambar kutipan, kategori, tag, kata kunci, tema, alur emosi per larik | ⚠️ kartu larik menampilkan "Larik ke-1", bukan teks lariknya (temuan #7) |
| C4 | Bagian **Riwayat & Bukti Waktu Authorship** (sebagai pemilik), unduh sertifikat | Rantai hash SHA-256 v1, PDF terunduh | ✅ (non-pemilik melihat "Gagal memuat", temuan #8) |
| C5 | **Notifikasi** | "Analisis puisimu selesai" dan "Puisimu sudah terbit" | ✅ |
| C6 | **Puisi Saya**, filter per status | Puisi tampil dengan label Terbit + tingkat keaslian | ✅ |
| C7 | **Edit** puisi, ubah judul, kirim | Versi naik ke 2, terbit ulang, riwayat authorship 2 versi | ✅ |
| C8 | Jendela B (`penyair01`): coba buka `/poems/<id>/edit` puisi milik A | Ditolak "Hanya pemilik yang dapat merevisi puisi ini" | ✅ |

## D. Keaslian / jiplakan (k7)

| No | Langkah | Hasil yang diharapkan | Hasil uji |
| --- | --- | --- | --- |
| D1 | Jendela A: tulis puisi **8 larik** (teks di bawah), kirim, tunggu terbit | Terbit, keaslian "Orisinal" | ✅ |
| D2 | Jendela B: salin persis teks D1, judul lain, kirim | Status **Ditahan**, notifikasi "Puisimu ditahan sementara" + alasan skor kemiripan 1; puisi tidak bisa dibuka akun lain | ✅ |
| D3 | Jendela B: salin puisi seed pendek "Langkah yang Gemilang" (4 larik, lihat skenario-demo.md) | Menurut rancangan: Ditahan | ❌ **terbit** dengan level "Mirip" (temuan #1) |
| D4 | Jendela B: **Hapus** puisi yang ditahan | Status DELETED, hilang dari daftar | ✅ |

Teks untuk D1/D2:

```
Di bawah langit kota yang kelabu
Aku berjalan menyusuri trotoar basah
Lampu jalan berkedip menahan kantuk
Dan angin membawa aroma tanah

Kau pernah berdiri di sudut itu
Menungguku dengan payung merah jambu
Kini hanya bayang yang tertinggal
Di antara deru kendaraan yang berlalu
```

## E. Suara (k9) dan Simpanan

| No | Langkah | Hasil yang diharapkan | Hasil uji |
| --- | --- | --- | --- |
| E1 | Jendela B: buka puisi milik A, tekan **naik**, lalu **turun**, lalu tekan lagi untuk batal | Skor 1 → -1 → 0; satu suara per orang | ✅ |
| E2 | Jendela A: vote puisi sendiri | Ditolak "Penulis tidak dapat memberi suara pada puisinya sendiri" | ✅ |
| E3 | Jendela B: **☆ Simpan** puisi, buka **Simpanan**, lalu batalkan simpan | Muncul lalu hilang dari Simpanan | ✅ |

## F. Tema, pencarian (k3, k6)

| No | Langkah | Hasil yang diharapkan | Hasil uji |
| --- | --- | --- | --- |
| F1 | **Jelajah Tema**, pilih Rindu | Jumlah per tema dan daftar puisi bertema rindu | ⚠️ semua kartu bertuliskan "Karya Penyair PuisiApp" (temuan #5) |
| F2 | **Pencarian** `hujan` (wajib login), tab Puisi dan Penulis | Hasil relevan dengan judul/isi | ✅ |

## G. Komentar (k4, masih proses)

API sudah jalan (kirim, daftar, lapor, hapus milik sendiri, tolak hapus milik orang lain), tetapi
`CommentSection` belum dipasang di halaman mana pun, jadi **belum bisa dicoba dari UI**. Daftar komentar
belum memuat nama penulis.

## H. Admin dan hapus akun (k1)

| No | Langkah | Hasil yang diharapkan | Hasil uji |
| --- | --- | --- | --- |
| H1 | Masuk sebagai `penyair05` (admin) → `/admin/users`, cari `uji` | Daftar akun | ✅ |
| H2 | Ubah peran akun A menjadi moderator | Berhasil; writer biasa yang membuka `/admin/users` mendapat 403 | ✅ |
| H3 | Jendela A: reload tanpa keluar | Peran baru moderator | ❌ tetap writer sampai login ulang (temuan #3) |
| H4 | Akun baru: **Profil → Hapus akun** dengan sandi salah, lalu sandi benar | Sandi salah ditolak; setelah dihapus tidak bisa masuk lagi | ✅ |

## Halaman yang belum jadi

- `/moderation` masih placeholder (k8 tidak dilanjutkan). Puisi Ditahan tidak bisa diputuskan dari UI.

## Temuan

| # | Tingkat | Temuan | Lokasi |
| --- | --- | --- | --- |
| 1 | Tinggi | Puisi pendek (< 15 shingle, kira-kira ≤ 4 larik) tidak pernah bisa "suspected_plagiarism": salinan 100% puisi seed tetap terbit sebagai "Mirip". Langkah 9 di `skenario-demo.md` pasti gagal. Perlu ambang yang lebih kecil, atau demo memakai puisi panjang | ✅ Sesuai rancangan k7 (< 15 shingle tidak ditahan otomatis); `skenario-demo.md` langkah 9 kini memakai puisi 8 larik |
| 2 | Tinggi (lokal) | `.env` lokal usang: auth stub, prod compose, variabel host baru tidak ada → semua endpoint login 500 | `.env` |
| 3 | Sedang | `POST /api/auth/refresh` memakai peran lama yang disimpan di Redis; perubahan peran (termasuk penurunan admin) baru berlaku setelah login ulang | `services/token-service/src/refresh.js:20` |
| 4 | Rendah | Profil awal memakai username sebagai nama tampil padahal `user.registered` sudah membawa `display_name` | ✅ Profil awal memakai `display_name` dari `user.registered` |
| 5 | Rendah | Feed tema menampilkan "Penyair PuisiApp" (nilai cadangan) untuk semua penulis | ✅ theme-feed memproyeksikan nama dari event `user.*`, akun lama diambil dari profile-service |
| 6 | Rendah | Emosi dominan beda antara detail puisi (`cinta`) dan `/api/emotions` (`sedih`) bila skor seri | poem-query vs emotion |
| 7 | Rendah | Kartu emosi per larik menampilkan "Larik ke-N", bukan teks larik | ✅ Kartu larik memakai teks isi puisi |
| 8 | Rendah | Non-pemilik mendapat 404 untuk authorship; UI menampilkan "Gagal memuat riwayat authorship" | ✅ Panel authorship hanya tampil untuk pemilik |
| 9 | Info | Detail puisi `/api/poems/{id}` wajib login (anonim 401); halaman bagikan `/p/{id}` publik. Pastikan memang sesuai rancangan | `infra/nginx/routes/poem.conf:25` |
| 10 | Info | k4: `CommentSection` belum dipasang; komentar tanpa nama penulis | `frontend/src/components/comments` |
