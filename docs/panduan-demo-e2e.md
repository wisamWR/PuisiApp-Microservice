# Panduan demo end-to-end PuisiApp (dari nol)

Panduan ini untuk anggota tim yang ingin mencoba seluruh alur PuisiApp sendiri di laptopnya, mulai
dari clone repositori sampai semua fitur k1–k9 dicoba. Setiap langkah ditulis lengkap: apa yang
diklik, apa yang diketik, dan hasil yang seharusnya muncul. Centang kotak `[ ]` sambil jalan.

Waktu yang dibutuhkan:

| Tahap | Waktu |
| --- | --- |
| Persiapan pertama kali (build image) | 20–40 menit, sekali saja |
| Isi data demo | ±3 menit |
| Seluruh skenario (bagian A–J) | ±45 menit bila dicoba pelan |

Versi singkat untuk presentasi (±20 menit) ada di [skenario-demo.md](skenario-demo.md).

---

## Bagian 0. Prasyarat laptop

- [ ] **Docker Desktop** terpasang dan menyala (ikon paus di taskbar berwarna, status "Engine running").
      Docker Compose versi 2.20 ke atas: cek dengan `docker compose version`.
- [ ] **Memori Docker minimal 8 GB.** Stack lengkap menjalankan ±49 container.
      Windows (WSL2): buat atau ubah `C:\Users\<nama>\.wslconfig` berisi
      ```
      [wsl2]
      memory=8GB
      ```
      lalu jalankan `wsl --shutdown` dan nyalakan ulang Docker Desktop.
- [ ] **Git** terpasang (`git --version`).
- [ ] **Ruang disk kosong ±15 GB** untuk image Docker.
- [ ] **Internet** untuk build pertama.
- [ ] Port berikut tidak dipakai aplikasi lain: `8080` (aplikasi), `8025` (Mailpit), `15672`
      (RabbitMQ), `9001` (MinIO), dan `5433` (PostgreSQL, lihat langkah 1.3).
- [ ] Browser Chrome/Edge/Firefox yang bisa membuka **jendela private/incognito**.

Semua perintah di bawah dijalankan di **PowerShell** dari folder repositori, kecuali disebut lain.

---

## Bagian 1. Menyiapkan dan menjalankan aplikasi

### 1.1 Ambil kode

Bila belum pernah clone:

```powershell
git clone https://github.com/wisamWR/PuisiApp-Microservice.git
```

```powershell
cd PuisiApp-Microservice
```

Bila sudah pernah clone, perbarui ke `main` terbaru:

```powershell
git switch main
```

```powershell
git pull
```

### 1.2 Buat `.env`

**Penting:** `.env` harus dibuat dari `.env.example` terbaru. `.env` lama (dari minggu-minggu awal)
sering masih berisi `AUTH_HOST=127.0.0.1:8099` (auth tiruan) dan tidak punya variabel baru, sehingga
semua fitur yang butuh login gagal dengan galat 500.

Bila sudah punya `.env` lama, simpan dulu cadangannya:

```powershell
Copy-Item .env .env.lama
```

Lalu buat yang baru:

```powershell
Copy-Item .env.example .env
```

### 1.3 Khusus Windows: pindahkan port PostgreSQL

Port 5432 sering bentrok dengan PostgreSQL lokal atau diblokir Windows.

```powershell
Add-Content .env "POSTGRES_HOST_PORT=5433"
```

### 1.4 (Disarankan) Kunci JWT tetap

Tanpa langkah ini, kunci JWT dibuat ulang setiap token-service di-restart dan semua pengguna harus
masuk ulang. Jalankan di **Git Bash**:

```bash
bash infra/jwt-keys.sh
```

### 1.5 Build dan jalankan

```powershell
docker compose --profile lengkap up -d --build
```

Build pertama memakan 20–40 menit. Bila berhenti dengan pesan `unhealthy` atau
`dependency failed to start`, itu biasanya karena PostgreSQL belum selesai inisialisasi:
jalankan perintah yang sama sekali lagi (tanpa `--build` pun boleh).

### 1.6 Cek semua container sehat

```powershell
docker compose ps
```

- [ ] Hampir semua baris berstatus `Up ... (healthy)`.
- [ ] `rabbitmq-topologi` berstatus `Exited (0)`. Ini **normal** (hanya jalan sekali).
- [ ] `authorship-query-service` cukup `Up` (tidak punya healthcheck).

Cara cepat mencari yang bermasalah:

```powershell
docker compose ps --format "{{.Service}} {{.Status}}" | Select-String -NotMatch "healthy|Exited \(0\)"
```

Bila daftar itu berisi layanan selain `authorship-query-service`, lihat bagian 4 (Masalah umum).

### 1.7 Isi data demo

Membuat 5 akun penyair dan 50 puisi (10 per emosi). Nama jaringan `puisiapp_app` berasal dari
`COMPOSE_PROJECT_NAME=puisiapp` di `.env`.

```powershell
docker run --rm --network puisiapp_app -v ${PWD}:/app -w /app node:22-alpine node tools/seed/index.js
```

- [ ] Perintah selesai tanpa galat.
- [ ] Tunggu **±1 menit** setelahnya agar semua puisi selesai dianalisis dan terbit.

Akun yang tersedia:

| Username | Kata sandi | Peran |
| --- | --- | --- |
| `penyair01` | `SeedPuisi2026_01` | penulis |
| `penyair02` | `SeedPuisi2026_02` | penulis |
| `penyair03` | `SeedPuisi2026_03` | penulis |
| `penyair04` | `SeedPuisi2026_04` | penulis |
| `penyair05` | `SeedPuisi2026_05` | admin (setelah langkah 1.8) |

### 1.8 Jadikan `penyair05` admin

```powershell
docker compose exec register-service node scripts/seed-admin.js penyair05
```

### 1.9 Siapkan jendela browser

| Nama di panduan | Cara membuka | Isi |
| --- | --- | --- |
| **Jendela A** | Jendela private/incognito | http://localhost:8080, akun baru (pembaca) |
| **Jendela B** | Jendela biasa | http://localhost:8080, masuk sebagai `penyair01` |
| **Tab Mailpit** | Tab baru di jendela B | http://localhost:8025 (kotak masuk email lokal) |
| **Tab RabbitMQ** (opsional) | Tab baru di jendela B | http://localhost:15672, user `puisiApp`, sandi `puisiApp_dev_only` |

Di **Jendela B**: klik **Masuk** (kanan atas), isi Username `penyair01`, Kata sandi
`SeedPuisi2026_01`, klik **Masuk**.

- [ ] Kanan atas berubah menjadi "Halo, penyair01" dan ikon lonceng notifikasi.

---

## Bagian 2. Skenario end-to-end

Kolom **Hasil** adalah yang seharusnya terlihat. Bila berbeda, catat nomor langkahnya.

### A. Akun (k1)

| No | Jendela | Langkah | Hasil |
| --- | --- | --- | --- |
| A1 | A | Buka http://localhost:8080, klik **Daftar** (kanan atas) | Formulir: Username, Email, Nama tampil, Kata sandi, Ulangi kata sandi |
| A2 | A | Isi Username `a`, Email `salah`, Kata sandi `123`, kosongkan Nama tampil, klik **Daftar** | Pesan galat di bawah tiap kolom (username 3–30 karakter, email tidak valid, sandi min. 8, nama tampil wajib) |
| A3 | A | Isi dengan benar: Username `pembaca_demo`, Email `pembaca_demo@contoh.id`, Nama tampil `Pembaca Demo`, Kata sandi dan ulangi `RahasiaDemo123`, klik **Daftar** | "Akun berhasil dibuat. Silakan masuk." dan pindah ke halaman Masuk |
| A4 | A | Klik **Daftar** lagi dan isi username/email yang sama persis | Ditolak: username atau email sudah dipakai |
| A5 | Mailpit | Refresh kotak masuk, buka email **Verifikasi Alamat Email** untuk `pembaca_demo@contoh.id`, klik tautannya | Tab baru halaman **Verifikasi Email**: berhasil |
| A6 | Mailpit | Klik tautan yang sama sekali lagi | Ditolak: token tidak valid, sudah dipakai, atau kedaluwarsa |
| A7 | A | Halaman Masuk: isi `pembaca_demo` dengan sandi **salah**, klik **Masuk** | "username atau password salah" |
| A8 | A | Masuk dengan sandi benar `RahasiaDemo123` | Kanan atas "Halo, pembaca_demo" dan ikon lonceng notifikasi |
| A9 | A | Tekan **F5** (reload) | Tetap masuk (sesi disimpan di cookie httpOnly) |
| A10 | A | Klik "Halo, pembaca_demo" (ke **Profil Saya**) | Nama tampil berisi `Pembaca Demo` |
| A11 | A | Isi Bio `Pembaca puisi senja`, klik **Simpan** | Tersimpan; reload, bio tetap ada |

Opsional, lupa kata sandi (±3 menit):

| No | Jendela | Langkah | Hasil |
| --- | --- | --- | --- |
| A12 | A | **Keluar**, lalu di halaman Masuk klik **Lupa kata sandi?**, isi `pembaca_demo@contoh.id` | Pesan netral "Jika email terdaftar, ..." (pesan sama untuk email yang tidak terdaftar) |
| A13 | Mailpit | Buka email **Atur Ulang Kata Sandi**, klik tautannya, isi sandi baru `RahasiaDemo456` | Reset berhasil |
| A14 | A | Masuk dengan sandi lama `RahasiaDemo123` lalu dengan sandi baru `RahasiaDemo456` | Sandi lama ditolak, sandi baru diterima |

Bila A12–A14 dilakukan, pakai sandi `RahasiaDemo456` untuk `pembaca_demo` di langkah berikutnya.

### B. Suasana hati dan feed (k5)

| No | Jendela | Langkah | Hasil |
| --- | --- | --- | --- |
| B1 | A | Halaman "Bagaimana perasaanmu hari ini?" (atau menu **Mood Entry**): pilih **Sedih**, pilih **Mode Senada**, klik **Mulai Membaca** | Halaman Mood Feed berisi puisi bernuansa sedih, masing-masing dengan judul, nama penulis, dan label emosi |
| B2 | A | Klik **Ubah suasana hati** (bilah atas), tetap **Sedih**, pilih **Mode Menghibur**, **Mulai Membaca** | Feed berganti ke puisi senang/cinta |
| B3 | A | Reload halaman | Pilihan suasana hati tetap tersimpan |

### C. Suara/vote (k9)

| No | Jendela | Langkah | Hasil |
| --- | --- | --- | --- |
| C1 | A | Dari feed, klik salah satu puisi milik penyair lain | Halaman detail puisi dengan tombol vote |
| C2 | A | Klik tombol **naik** (▲) | Skor naik 1, tombol menyala |
| C3 | A | Klik tombol **turun** (▼) | Skor jadi -1 dari nilai awal |
| C4 | A | Klik **turun** lagi | Suara dibatalkan, skor kembali ke nilai awal |

### D. Menulis puisi sampai terbit (k2, k5, k6, k7)

| No | Jendela | Langkah | Hasil |
| --- | --- | --- | --- |
| D1 | B | Klik menu **Tulis Puisi** | Formulir: Judul, Isi puisi, Bait kutipan untuk gambar, Template gambar, dan panel **Pratinjau Gambar Kutipan** |
| D2 | B | Judul: `Payung Merah Jambu`. Isi puisi: tempel **Teks 1** (bagian 3) | Penghitung karakter bergerak; di bawah "Bait kutipan untuk gambar" muncul 2 bait |
| D3 | B | Pilih bait kedua sebagai kutipan | Pratinjau gambar menampilkan bait itu |
| D4 | B | Ganti template **Malam Hujan** → **Kertas Senja** → **Daun Pagi** | Pratinjau berubah warna/gaya |
| D5 | B | Tekan **F5** | Judul dan isi masih ada (draf tersimpan otomatis) |
| D6 | B | Klik **Kirim puisi** | Langsung pindah ke halaman puisi dengan kartu status pemrosesan |
| D7 | B | Perhatikan kartu status tanpa reload | Langkah menyala satu per satu: Analisis emosi, Tema, Kata kunci, Gambar, Keaslian, Jejak keaslian → **Terbit** (biasanya 2–10 detik) |
| D8 | B | Gulir ke bawah | Isi puisi per bait, gambar kutipan, tema dan kata kunci, **Alur Emosi per Larik** (tiap kartu berisi teks lariknya, mis. "Di bawah langit kota yang kelabu"), nuansa utama |
| D9 | B | Bagian **Riwayat & Bukti Waktu Authorship** | Versi 1 dengan Content Hash, Previous Hash, Chain Hash (SHA-256) |
| D10 | B | Klik **Unduh Sertifikat PDF** | File `authorship-<id>.pdf` terunduh; buka dan cek judul serta hash |
| D11 | B | Klik ikon lonceng / menu **Notifikasi** | "Analisis puisimu selesai" dan "Puisimu sudah terbit" |
| D12 | B | Menu **Puisi Saya**, klik filter **Terbit** | `Payung Merah Jambu` di paling atas, label **Terbit** dan **Orisinal** |
| D13 | B | Salin alamat halaman puisi (URL `/poems/<id>`) dari address bar | Disimpan untuk langkah E dan F |

Yang terjadi di belakang layar (untuk dijelaskan):
1. poem-create-service menyimpan puisi dan event `poem.submitted` ke outbox dalam satu transaksi, lalu membalas 202.
2. Debezium membaca outbox dan menerbitkan event ke RabbitMQ.
3. Worker Python bekerja paralel: emotion, theme, keyword, image-render, fingerprint, similarity.
4. publication-service menunggu skor kemiripan, lalu menerbitkan `poem.published`.
5. Status di layar dikirim lewat SSE (Server-Sent Events) dari processing-tracker, tanpa polling.

Di **Tab RabbitMQ** → **Queues**: tiap layanan punya antrean `q.<layanan>` dan `q.<layanan>.dlq`.

### E. Keaslian dan jiplakan (k7)

| No | Jendela | Langkah | Hasil |
| --- | --- | --- | --- |
| E1 | A | **Tulis Puisi**, Judul `Hujan Kota`, Isi: tempel **Teks 1** persis sama, **Kirim puisi** | Status berhenti di **Ditahan**, tidak terbit |
| E2 | A | **Notifikasi** | "Puisimu ditahan sementara" dengan alasan skor kemiripan 1 |
| E3 | A | **Puisi Saya** → filter **Ditahan** | `Hujan Kota` berlabel Ditahan |
| E4 | B | Buka URL puisi `Hujan Kota` (salin dari address bar jendela A) | Tidak bisa dibuka akun lain |
| E5 | A | **Puisi Saya** → pada `Hujan Kota` klik **Hapus**, konfirmasi | Hilang dari daftar |

Catatan: puisi pendek (kira-kira 4 larik atau kurang, < 15 shingle) sengaja tidak pernah ditahan
otomatis, paling tinggi dinilai **Mirip** (aturan rancangan k7 untuk menghindari salah tahan). Karena
itu jangan memakai puisi seed untuk E1; hampir semuanya pendek.

### F. Komentar dan komunitas (k4)

| No | Jendela | Langkah | Hasil |
| --- | --- | --- | --- |
| F1 | A | Buka URL `Payung Merah Jambu` (langkah D13), gulir ke **Komentar Pembaca** | Penghitung "0 komentar", kotak komentar |
| F2 | A | Tulis `Larik keenam paling menyentuh.`, klik **Kirim komentar** | "Komentar berhasil dikirim"; komentar tampil dengan nama **Pembaca Demo**; penghitung "1 komentar" |
| F3 | A | Tulis `aku <3 puisi ini, 2 < 3`, kirim | Teks tampil persis seperti diketik |
| F4 | A | Pada komentar sendiri | Ada tombol **Hapus**, tidak ada **Laporkan** |
| F5 | B | Reload halaman puisi yang sama | Dua komentar Pembaca Demo terlihat, masing-masing dengan tombol **Laporkan** |
| F6 | B | Klik **Laporkan** pada komentar pertama, isi alasan `uji laporan`, OK | "Laporan komentar berhasil dikirim untuk ditinjau." |
| F7 | B | Klik **Laporkan** lagi pada komentar yang sama | "Komentar ini sudah kamu laporkan" |
| F8 | B | Cek tombol pada komentar Pembaca Demo | Tidak ada tombol **Hapus** (bukan pemilik) |
| F9 | A | Klik **Hapus** pada komentar kedua, konfirmasi | Komentar hilang, penghitung berkurang |
| F10 | B | Pada puisi `Payung Merah Jambu` (milik sendiri), klik tombol **naik** | Ditolak: penulis tidak dapat memberi suara pada puisinya sendiri |

Catatan: tiap pengguna maksimal 10 komentar per menit; komentar ke-11 dalam semenit ditolak
"Terlalu banyak permintaan". Paginasi 10 komentar per halaman.

### G. Jelajah tema, pencarian, simpanan, bagikan (k6, k3)

| No | Jendela | Langkah | Hasil |
| --- | --- | --- | --- |
| G1 | A | Menu **Jelajah Tema** | Daftar tema dengan jumlah puisi: Rindu, Kesepian, Alam, Perjuangan, Keluarga, Religius, Lainnya |
| G2 | A | Klik **Rindu** | Kartu puisi bertema rindu dengan skor, cuplikan, dan "Karya <nama penulis>" (nama asli, bukan "Penyair PuisiApp") |
| G3 | A | Klik **Baca puisi** pada salah satu kartu | Halaman detail puisi |
| G4 | A | Menu **Pencarian**, ketik `hujan`, klik **Cari**, tab **Puisi** | Puisi yang judul/isinya memuat "hujan" |
| G5 | A | Tab **Penulis**, cari `penyair` | Daftar akun penyair; klik salah satu → halaman penulis |
| G6 | A | Buka sebuah puisi, klik **☆ Simpan** | Berubah menjadi **★ Tersimpan** |
| G7 | A | Menu **Simpanan** | Puisi tadi ada di daftar |
| G8 | A | Buka puisinya lagi, klik **★ Tersimpan** | Batal simpan; hilang dari Simpanan |
| G9 | A | Pada sebuah puisi klik **Bagikan** | Tautan `http://localhost:8080/p/<id>` disalin ke clipboard |
| G10 | jendela private baru (belum masuk) | Buka tautan `/p/<id>` | Halaman bagikan publik tampil tanpa login |

### H. Revisi dan riwayat authorship (k2, k7)

| No | Jendela | Langkah | Hasil |
| --- | --- | --- | --- |
| H1 | B | **Puisi Saya** → `Payung Merah Jambu` → **Edit** | Formulir terisi judul dan isi lama |
| H2 | B | Ubah judul menjadi `Payung Merah Jambu (revisi)`, **Kirim puisi** | Status "Revisi diproses" lalu **Terbit** lagi |
| H3 | B | Bagian Authorship | Dua versi; **Previous Hash** versi 2 sama dengan **Chain Hash** versi 1 |
| H4 | A | Buka `http://localhost:8080/poems/<id>/edit` (id puisi `penyair01`) | Ditolak: "Hanya pemilik yang dapat merevisi puisi ini" |
| H5 | A | Buka halaman puisi `penyair01` | Bagian Authorship tidak tampil (hanya untuk pemilik) |

### I. Admin dan peran (k1)

| No | Jendela | Langkah | Hasil |
| --- | --- | --- | --- |
| I1 | B | **Keluar**, masuk sebagai `penyair05` / `SeedPuisi2026_05` | "Halo, penyair05" |
| I2 | B | Buka http://localhost:8080/admin/users | Halaman **Kelola pengguna** |
| I3 | B | Cari `pembaca` | Akun `pembaca_demo` dengan peran `writer` (pilihan peran: reader, writer, moderator, admin) |
| I4 | B | Ubah peran menjadi `moderator`, klik **Simpan** | Berhasil disimpan |
| I5 | A | **Keluar** lalu **Masuk** lagi sebagai `pembaca_demo` | Peran baru berlaku (peran hanya diperbarui saat masuk ulang) |
| I6 | A | Buka puisi yang punya komentar dari akun lain | Tombol **Hapus** kini muncul juga di komentar orang lain |
| I7 | A | Buka http://localhost:8080/admin/users | Ditolak (403): moderator bukan admin |
| I8 | B | Kembalikan peran `pembaca_demo` ke `writer` | Berhasil |

### J. Hapus akun (k1, opsional, lakukan paling akhir)

| No | Jendela | Langkah | Hasil |
| --- | --- | --- | --- |
| J1 | A | **Profil Saya** → bagian **Hapus akun**, isi sandi **salah**, centang "Saya mengerti...", klik **Hapus akun saya** | Ditolak: kata sandi salah |
| J2 | A | Ulangi dengan sandi benar | Akun terhapus dan keluar otomatis |
| J3 | A | Coba masuk lagi sebagai `pembaca_demo` | "username atau password salah" |

### K. Keandalan (opsional, untuk penjelasan arsitektur)

| No | Langkah | Hasil |
| --- | --- | --- |
| K1 | PowerShell: `docker compose stop emotion-worker` | Container berhenti |
| K2 | Jendela B: tulis dan kirim puisi baru (isi bebas, mis. **Teks 2**) | Status tertahan di **Analisis emosi** |
| K3 | Tab RabbitMQ → Queues → `q.emotion-worker` | Kolom *Ready* = 1 (event menunggu, tidak hilang) |
| K4 | PowerShell: `docker compose start emotion-worker` | Dalam beberapa detik antrean kembali 0 dan puisi lanjut sampai **Terbit** |

Failover database cukup dijelaskan (jangan dijalankan saat presentasi bila belum dilatih):
`bash infra/postgres/failover.sh` mempromosikan replika menjadi primary dalam ±23 detik; detail di
[runbook.md](runbook.md) dan `docs/reliability/hasil-uji-database.md`.

---

## Bagian 3. Teks puisi siap tempel

**Teks 1** (D2 dan E1). Harus 8 larik agar jiplakan bisa ditahan:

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

**Teks 2** (K2, bebas):

```
Pagi datang membawa cahaya
Burung bernyanyi di dahan cemara
Aku tersenyum menyambut hari
Dengan harapan yang tumbuh lagi
```

---

## Bagian 4. Masalah umum

| Gejala | Penyebab | Solusi |
| --- | --- | --- |
| Hampir semua fitur galat 500 setelah masuk, log berisi `invalid input syntax for type uuid: "stub-user"` | `.env` lama (auth tiruan) | Ulangi langkah 1.2, lalu `docker compose --profile lengkap up -d` |
| `ports are not available ... 5432` | Port bentrok | Langkah 1.3 |
| Port 8080 dipakai | Aplikasi lain | `Add-Content .env "GATEWAY_HOST_PORT=8081"`, buka http://localhost:8081 |
| Docker Desktop crash / sangat lambat | Memori kurang | Bagian 0: naikkan memori WSL ke 8 GB, tutup aplikasi berat |
| `unhealthy` saat start pertama | PostgreSQL belum selesai init | Jalankan `docker compose --profile lengkap up -d` sekali lagi |
| `lookup registry-1.docker.io: no such host` | Internet/DNS | Perbaiki koneksi, ulangi |
| Seed gagal `network puisiapp_app not found` | Nama proyek berbeda | Lihat nama jaringan dengan `docker network ls`, pakai `<nama>_app` |
| Status puisi berhenti di satu langkah lama sekali | Worker mati | `docker compose ps`, lalu `docker compose up -d <layanan>`; event menunggu di antrean dan lanjut sendiri |
| Feed mood kosong | Seed belum selesai diproses | Tunggu 1 menit, reload |
| Setelah restart, semua pengguna harus masuk ulang | Kunci JWT sementara | Langkah 1.4 |
| `postgres-replica` unhealthy pada volume lama | Izin replikasi belum ada | Runbook bagian "Upgrade dari volume lama" |
| Komentar galat 500 setelah `git pull` pada volume lama | Comment-service versi lama | `git pull` terbaru (migrasi 002), lalu `docker compose up -d --build comment-service` |
| Email tidak muncul di Mailpit | email-worker belum siap | Tunggu 10 detik, refresh Mailpit; cek `docker compose logs email-worker` |

Melihat log satu layanan:

```powershell
docker compose logs --tail 50 <nama-layanan>
```

---

## Bagian 5. Batasan yang diketahui (bukan bug)

- Detail puisi, komentar, dan pencarian wajib login; hanya halaman bagikan `/p/<id>` yang publik.
- Menu **Moderasi** masih halaman sementara (k8 tidak dilanjutkan): puisi Ditahan dan laporan
  komentar belum bisa diputuskan dari UI.
- Perubahan peran berlaku setelah pengguna masuk ulang.
- Puisi pendek (< 15 shingle) tidak pernah ditahan otomatis (bagian E).
- Bila skor dua emosi seri, emosi dominan di kartu feed bisa berbeda dengan di halaman puisi.

---

## Bagian 6. Mengulang dari awal / mematikan

Mematikan tanpa menghapus data:

```powershell
docker compose --profile lengkap down
```

Menghapus semua data dan mulai dari nol:

```powershell
docker compose --profile lengkap down -v
```

```powershell
Remove-Item tools/seed-data/state.json -ErrorAction SilentlyContinue
```

```powershell
docker compose --profile lengkap up -d
```

Lalu ulangi langkah 1.7 dan 1.8.

---

## Lembar hasil uji

Salin tabel ini ke catatan dan isi ✅ / ❌ beserta keterangan.

| Bagian | Hasil | Keterangan |
| --- | --- | --- |
| 1. Persiapan | | |
| A. Akun | | |
| B. Mood | | |
| C. Vote | | |
| D. Menulis sampai terbit | | |
| E. Jiplakan | | |
| F. Komentar | | |
| G. Tema, cari, simpan, bagikan | | |
| H. Revisi | | |
| I. Admin | | |
| J. Hapus akun | | |
| K. Keandalan | | |
