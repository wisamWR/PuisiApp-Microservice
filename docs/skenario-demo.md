# Skenario demo PuisiApp

Demo lengkap sekitar 20 menit, ditambah 5 menit opsional untuk keandalan sistem. Mencakup semua fitur
yang sudah masuk `main`: akun (k1), penulisan (k2), pencarian (k3), komentar (k4), mood (k5),
tema (k6), keaslian dan authorship (k7), serta suara (k9). Moderasi (k8) tidak dilanjutkan.

Semua langkah di bawah sudah dicoba end-to-end di stack lokal (profil `lengkap`) pada 29 November 2026.

## 1. Persiapan (sekitar 30 menit sebelum demo)

### 1.1 Jalankan stack

`.env` harus dibuat dari `.env.example` (lihat [jalankan-lokal.md](jalankan-lokal.md)). `.env` lama
yang masih memakai `AUTH_HOST=127.0.0.1:8099` (auth stub) membuat semua endpoint login gagal 500.

```powershell
git pull
```

```powershell
docker compose --profile lengkap up -d --build
```

```powershell
docker compose ps
```

Semua container `healthy`, kecuali `rabbitmq-topologi` yang `Exited (0)`. `authorship-query-service`
tidak punya healthcheck (cukup `Up`). Bila volume lama dipakai (tanpa `down -v`), jalankan dulu
langkah "Upgrade dari volume lama" di [runbook.md](runbook.md).

### 1.2 Data demo

5 akun `penyair01`–`penyair05` (sandi `SeedPuisi2026_01`–`_05`) dan 50 puisi. Jaringan
`<COMPOSE_PROJECT_NAME>_app`, bawaan `puisiapp_app`:

```powershell
docker run --rm --network puisiapp_app -v ${PWD}:/app -w /app node:22-alpine node tools/seed/index.js
```

Jadikan `penyair05` admin (untuk bagian H):

```powershell
docker compose exec register-service node scripts/seed-admin.js penyair05
```

Tunggu sekitar 1 menit sampai semua puisi seed terbit. Cek cepat: Beranda → Sedih → Mulai Membaca
menampilkan feed.

### 1.3 Jendela yang disiapkan

| Jendela | Isi |
| --- | --- |
| **A** (private/incognito) | http://localhost:8080, belum masuk. Dipakai untuk akun baru |
| **B** (biasa) | http://localhost:8080, masuk sebagai `penyair01` |
| **C** (biasa, tab lain) | Mailpit http://localhost:8025 |
| **D** (opsional) | RabbitMQ http://localhost:15672, tab **Queues** |

Siapkan juga teks puisi di bagian 4 untuk ditempel.

## 2. Pembagian penyaji (saran)

| Bagian | Kelompok | Penyaji |
| --- | --- | --- |
| A. Akun | k1 | Azka |
| B. Mood dan suara | k5, k9 | Sabila, Raffa |
| C. Menulis sampai terbit | k2, k5, k6, k7 | Wisam |
| D. Keaslian dan jiplakan | k7 | Raffa |
| E. Komunitas | k4, k9 | Zoya |
| F. Jelajah tema, cari, simpan | k6, k3 | Sabila, Azka |
| G. Revisi | k2, k7 | Wisam |
| H. Admin | k1 | Azka |
| I. Keandalan (opsional) | infra | Wisam |

## 3. Skenario

### A. Akun (k1), ±3 menit

| No | Jendela | Langkah | Yang ditunjukkan |
| --- | --- | --- | --- |
| A1 | A | **Daftar** dengan data salah (username `a`, email `salah`, sandi `123`) | Validasi per kolom |
| A2 | A | Daftar dengan benar, mis. `pembaca_demo` / `pembaca_demo@contoh.id` / nama tampil `Pembaca Demo` / `RahasiaDemo123` | 201, diarahkan ke Masuk |
| A3 | C | Buka email **Verifikasi Alamat Email**, klik tautannya | Email terverifikasi (email-worker lewat event `user.registered`) |
| A4 | A | **Masuk**, lalu reload halaman | Sesi tetap ada (JWT di cookie httpOnly, refresh token) |
| A5 | A | Buka **Profil** | Nama tampil "Pembaca Demo"; bisa ubah bio |

Poin arsitektur: register-service menulis akun dan event ke outbox dalam satu transaksi; profile-service,
email-worker, dan layanan lain membangun datanya sendiri dari event `user.registered`.

### B. Mood dan suara (k5, k9), ±2 menit

| No | Jendela | Langkah | Yang ditunjukkan |
| --- | --- | --- | --- |
| B1 | A | Beranda: pilih **Sedih**, mode **Senada**, **Mulai Membaca** | Feed puisi sedih urut skor emosi, dengan nama penulis (dibaca dari Redis) |
| B2 | A | Ganti mode ke **Menghibur** | Puisi senang/cinta muncul |
| B3 | A | Buka satu puisi, tekan **naik**, lalu **turun**, lalu tekan lagi | Skor 1 → -1 → 0; satu suara per pengguna |

### C. Menulis sampai terbit (k2, k5, k6, k7), ±4 menit

| No | Jendela | Langkah | Yang ditunjukkan |
| --- | --- | --- | --- |
| C1 | B | **Tulis Puisi**, judul `Payung Merah Jambu`, tempel **Teks 1** | Draf tersimpan otomatis (reload, isi tetap ada) |
| C2 | B | Pilih bait kutipan dan template, ganti template | Pratinjau gambar kutipan berubah |
| C3 | B | **Kirim** | 202 lalu langsung ke halaman puisi. Status bergerak sendiri lewat SSE: Analisis emosi, Tema, Kata kunci, Gambar, Keaslian, Jejak keaslian → **Terbit** (±2–5 detik) |
| C4 | B | Gulir halaman puisi | Gambar kutipan, tema, kata kunci, nuansa utama, kartu emosi per larik berisi teks lariknya |
| C5 | B | Bagian **Riwayat & Bukti Waktu Authorship** → **Unduh Sertifikat PDF** | Rantai hash SHA-256 versi 1, PDF terunduh (hanya tampil untuk pemilik) |
| C6 | B | **Notifikasi** (lonceng) lalu **Puisi Saya** | "Analisis puisimu selesai", "Puisimu sudah terbit"; label Terbit + tingkat keaslian Orisinal |

Poin arsitektur, diucapkan sambil menunggu C3:
- Pengajuan hanya menulis ke database dan outbox dalam satu transaksi, lalu membalas 202. Debezium
  membaca outbox dan menerbitkan event ke RabbitMQ (transactional outbox).
- Worker Python berjalan paralel: emotion, theme, keyword, image-render, fingerprint, similarity.
  publication-service menunggu skor kemiripan sebelum menerbitkan.
- Status di layar dikirim lewat SSE dari processing-tracker (Redis pub/sub), tanpa polling.
- Jendela D: antrean per layanan (`q.publication`, `q.similarity-worker`, ...), masing-masing
  dengan retry dan DLQ sendiri.

### D. Keaslian dan jiplakan (k7), ±2 menit

| No | Jendela | Langkah | Yang ditunjukkan |
| --- | --- | --- | --- |
| D1 | A | **Tulis Puisi**, judul lain (mis. `Hujan Kota`), tempel **Teks 1** persis, **Kirim** | Status berhenti di **Ditahan**, tidak terbit |
| D2 | A | **Notifikasi**, lalu **Puisi Saya** filter **Ditahan** | "Puisimu ditahan sementara" dengan alasan skor kemiripan 1 |
| D3 | B | Buka tautan puisi D1 (salin dari jendela A) | Tidak bisa dibuka akun lain |
| D4 | A | **Hapus** puisi yang ditahan | Hilang dari daftar |

Catatan: jangan memakai puisi seed untuk D1. Hampir semuanya pendek (< 15 shingle), dan sesuai
rancangan k7 puisi sependek itu paling tinggi dinilai MIRIP dan tidak pernah ditahan otomatis.
Jelaskan aturan ini bila ditanya: mencegah salah tahan pada puisi sangat pendek.

### E. Komunitas (k4, k9), ±3 menit

| No | Jendela | Langkah | Yang ditunjukkan |
| --- | --- | --- | --- |
| E1 | A | Buka puisi `Payung Merah Jambu` milik `penyair01`, tulis komentar, **Kirim komentar** | Komentar muncul dengan nama "Pembaca Demo"; penghitung total bertambah |
| E2 | A | Tulis komentar berisi `aku <3 puisi ini` | Teks tampil apa adanya (tidak dibuang, tetap aman) |
| E3 | B | Pada komentar Pembaca Demo, **Laporkan**, isi alasan | "Laporan berhasil dikirim"; melapor lagi → "sudah kamu laporkan"; tombol tidak ada di komentar sendiri |
| E4 | A | **Hapus** komentar sendiri | Komentar hilang; komentar orang lain tidak punya tombol Hapus |
| E5 | B | Coba vote puisi sendiri | Ditolak: penulis tidak dapat memberi suara pada puisinya sendiri |

Poin: kirim komentar dibatasi 10 per menit per pengguna di gateway (balasan 429 JSON). Nama penulis
komentar adalah proyeksi lokal dari event `user.*`, bukan panggilan ke layanan profil.

### F. Jelajah tema, cari, simpan (k6, k3), ±2 menit

| No | Jendela | Langkah | Yang ditunjukkan |
| --- | --- | --- | --- |
| F1 | A | **Jelajah Tema**, pilih **Rindu** | Jumlah puisi per tema, daftar puisi bertema rindu dengan nama penulis |
| F2 | A | **Pencarian** `hujan`, tab **Puisi** lalu **Penulis** | Hasil relevan dari judul/isi; penulis berdasarkan nama |
| F3 | A | Pada satu puisi, **☆ Simpan**, buka **Simpanan**, lalu batalkan | Muncul lalu hilang dari Simpanan |
| F4 | A | **Bagikan**, buka tautan `/p/<id>` di jendela private baru | Halaman bagikan publik tanpa login |

### G. Revisi (k2, k7), ±1 menit

| No | Jendela | Langkah | Yang ditunjukkan |
| --- | --- | --- | --- |
| G1 | B | Puisi `Payung Merah Jambu` → **Edit**, ubah judul, kirim | Diproses ulang dan terbit lagi sebagai versi 2 |
| G2 | B | Bagian Authorship | Riwayat 2 versi; previous hash versi 2 = chain hash versi 1 |
| G3 | A | Buka `/poems/<id>/edit` puisi milik `penyair01` | Ditolak: hanya pemilik yang dapat merevisi |

### H. Admin (k1), ±1 menit

| No | Jendela | Langkah | Yang ditunjukkan |
| --- | --- | --- | --- |
| H1 | B | Keluar, masuk sebagai `penyair05` → **/admin/users**, cari `pembaca` | Daftar akun |
| H2 | B | Ubah peran `pembaca_demo` menjadi **moderator** | Berhasil |
| H3 | A | Keluar lalu masuk lagi | Peran moderator: bisa menghapus komentar orang lain |

Peran baru berlaku setelah masuk ulang (token lama menyimpan peran lama). Ucapkan ini sebagai
perilaku yang disengaja di H3, jangan reload saja.

### I. Keandalan (opsional, ±5 menit)

| No | Langkah | Yang ditunjukkan |
| --- | --- | --- |
| I1 | `docker compose stop emotion-worker`, lalu kirim puisi baru dari jendela B | Puisi tertahan di langkah Analisis emosi; di jendela D `q.emotion-worker` menumpuk |
| I2 | `docker compose start emotion-worker` | Antrean terkuras, puisi lanjut sampai terbit; tidak ada event yang hilang |
| I3 | Jelaskan failover PostgreSQL (`bash infra/postgres/failover.sh`, hasil uji 23 detik, `docs/reliability/hasil-uji-database.md`) | Jangan dijalankan saat demo kecuali sudah dilatih |

## 4. Teks puisi

**Teks 1** (C1 dan D1, 8 larik):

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

## 5. Hal yang perlu diketahui saat demo

- Detail puisi dan daftar komentar wajib login; hanya halaman bagikan `/p/<id>` yang publik.
- Halaman **Moderasi** masih sementara (k8 tidak dilanjutkan): puisi Ditahan dan laporan komentar
  belum bisa diputuskan dari UI. Jangan dibuka.
- Dalam satu menit, tiap pengguna maksimal 10 komentar; jangan menguji batas ini saat demo.
- Bila emosi dominan di kartu feed dan di halaman puisi berbeda, itu karena skor seri; lewati saja.
- Bila ada layanan yang mati di tengah demo: `docker compose up -d <layanan>`; event yang tertunda
  diproses setelah layanan hidup lagi.

## 6. Mengulang demo dari awal

```powershell
docker compose --profile lengkap down -v
```

```powershell
docker compose --profile lengkap up -d
```

```powershell
docker run --rm --network puisiapp_app -v ${PWD}:/app -w /app node:22-alpine node tools/seed/index.js
```

```powershell
docker compose exec register-service node scripts/seed-admin.js penyair05
```

`tools/seed-data/state.json` boleh dihapus setelah `down -v` karena isinya ID puisi lama.
