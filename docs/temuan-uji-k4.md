# Temuan uji k4 (Community) setelah merge #36

Diuji pada `origin/main` commit `ea38917` (29 Nov 2026), stack profil `lengkap`, **di-upgrade dari volume
lama** (database sudah berisi data sebelum merge), seperti yang akan terjadi di laptop anggota dan EC2.
Tes unit: comment-service 6/6, frontend 36/36, eslint bersih. Fitur lain (akun, tulis puisi 6/6 langkah,
mood, tema, cari, vote, simpan, notifikasi, admin) tidak mengalami regresi.

## Yang sudah benar

- Kotak komentar tampil di halaman puisi; kirim, paginasi (10 per halaman), dan tombol Hapus untuk
  pemilik komentar berjalan dari UI.
- Validasi: kosong/>1000 karakter/JSON rusak → 400; puisi tidak dikenal, DELETED, atau id bukan UUID → 404.
- Hapus: penulis komentar boleh, admin/moderator boleh, pemilik puisi dan pengguna lain 403.
- Rate limit kirim komentar 10/menit per pengguna; GET tidak ikut terhitung; pengguna lain tidak terdampak.
- Nama penulis untuk akun yang **dibuat setelah merge** benar dan ikut berubah saat profil diubah.

## Masalah

| # | Tingkat | Masalah | Bukti | Lokasi |
| --- | --- | --- | --- | --- |
| K1 | **Kritis** | Tabel `user_profiles` ditambahkan dengan mengubah migrasi `001` yang sudah pernah jalan. Runner mencatat migrasi per nama file, jadi di database yang sudah ada tabel itu tidak pernah dibuat | `GET /api/poems/{id}/comments` → 500 `relation "user_profiles" does not exist`; seluruh daftar komentar di UI gagal | ✅ Diperbaiki: tabel dipindah ke `migrations/002_user_profiles.sql` |
| K2 | **Tinggi** | Akibat K1, event `user.registered` dan `user.profile.updated` gagal 3x lalu masuk DLQ. Setelah tabel dibuat, event itu tidak diproses ulang | Log `percobaan habis, dipindah ke DLQ` untuk `user.profile.updated` | ✅ Alat `libs/node/bin/kirim-ulang-dlq.js` + runbook "Kirim ulang DLQ"; handler kini aman terhadap event lama (penjaga `profile_version`) |
| K3 | **Tinggi** | Tidak ada backfill nama: semua akun yang terdaftar sebelum merge (termasuk 5 akun seed) tampil sebagai UUID di komentar | UI: `169302a9-5abc-...` sebagai nama `penyair01` | ✅ comment-service mengisi nama yang hilang dari `GET /api/profiles/{id}` saat daftar/kirim komentar (`src/profil-penulis.js`), tanpa langkah manual |
| K4 | Sedang | Sanitasi HTML membuang teks biasa yang memakai `<` atau `>` | `"2 < 3 dan 5 > 4"` tersimpan sebagai `"2  4"`. React sudah meng-escape output, jadi stripping tidak perlu | ✅ `rapikanKomentar` (aturan.js) hanya membuang karakter kontrol |
| K5 | Sedang | Laporan komentar tanpa batas: bisa melapor komentar sendiri, dan pengguna yang sama bisa melapor komentar yang sama berkali-kali (tiap kali report_id baru) | 3 laporan dari akun yang sama → 3× 202 | ✅ Lapor komentar sendiri → 403, laporan ganda → 409 (tabel `comment_reports`, migrasi 003); tombol disembunyikan di komentar sendiri |
| K6 | Rendah | Penghitung "N komentar" hanya jumlah di halaman aktif, bukan total | Halaman 1: "10 komentar", halaman 2: "4 komentar" | ✅ API mengirim `total`; UI memakai total untuk penghitung dan tombol Berikutnya |
| K7 | Rendah | Respons POST tidak memuat `author_name`, sehingga bentuknya beda dengan item daftar | POST 201 tanpa `author_name` | ✅ ikut diperbaiki bersama K3 |
| K8 | Rendah | `?page=` sangat besar → 500 (OFFSET melebihi bigint) | `page=99999999999999999999` → 500 | ✅ `page` dibatasi 1–10000 (`nomorHalaman`) |
| K9 | Rendah | 429 dari gateway berupa HTML nginx, bukan JSON seperti galat API lain | `curl` POST ke-11 | ✅ `@too_many_requests` di gateway: JSON + `Retry-After: 60` |
| K10 | Info | Detail puisi dan daftar komentar wajib login; anonim 401. Pastikan sesuai rancangan | `GET` tanpa cookie → 401 | `infra/nginx/routes/comments.conf` |
| K11 | Info | `comment.reported` diterbitkan tetapi belum ada konsumen (k8 tidak dilanjutkan), jadi laporan tidak terlihat di mana pun | Tidak ada queue moderasi | - |

## Di luar k4 (ikut terlihat saat upgrade)

| # | Tingkat | Masalah | Lokasi |
| --- | --- | --- | --- |
| R1 | Tinggi | `postgres-replica` (PR #30) unhealthy pada volume lama: `no pg_hba.conf entry for replication connection ... user "replicator"`. Skrip init hanya jalan saat volume baru dibuat | ✅ Skrip `infra/postgres/migrasi/2026-11-27-replikasi.sh` sudah ada; kini tercantum di runbook "Upgrade dari volume lama". Teruji: replika `streaming` |
| R2 | Info | `.env.example` kini butuh `REPLICATION_DB_PASS`; `.env` lama tanpa variabel itu membuat init gagal | `.env.example` |

## Cara reproduksi singkat K1–K3

1. Jalankan stack dari main **sebelum** merge #36, daftarkan akun dan tulis komentar.
2. `git pull` lalu `docker compose --profile lengkap up -d --build` (tanpa `down -v`).
3. Buka halaman puisi: bagian komentar menampilkan galat; log comment-service berisi `relation "user_profiles" does not exist`.
4. Dengan `down -v` (volume baru) K1–K3 tidak muncul, karena `001` dijalankan utuh dan akun dibuat setelah consumer aktif.
