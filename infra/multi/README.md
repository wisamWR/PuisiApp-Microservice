# Deploy terdistribusi ke 5 × t3.small (T10.4 / T10.7)

AWS Academy Learner Lab akun ini hanya mengizinkan `t2.micro`, `t3.nano`, `t3.micro`, dan
`t3.small` (diuji dengan `run-instances --dry-run`; `t3.medium` ke atas ditolak *explicit deny*).
PuisiApp butuh sekitar 6 sampai 7 GB RAM, jadi stack dibagi ke lima instans `t3.small` (2 GB).

Container di instans berbeda tersambung lewat **overlay Docker Swarm** (`puisiapp-app`,
`puisiapp-data`). Nama service tetap sama (`postgres`, `rabbitmq`, `token-service`, ...), jadi
kode dan `.env` tidak berubah. Swarm hanya dipakai untuk jaringan; container tetap dijalankan
`docker compose`.

| Peran | Isi | Service |
|---|---|---|
| `data` | PostgreSQL + replika, MongoDB, Redis; manager swarm | 4 |
| `broker` | RabbitMQ, topologi, Mailpit, relay account/recovery/profile/comment | 7 |
| `app1` | HAProxy + gateway-1/2, frontend, identity (k1), penulisan (k2). **Elastic IP + CloudFront** | 18 |
| `app2` | gambar, analisis (k5-k7), komunitas (k3-k4), suara (k9) | 17 |
| `relay` | relay submission/revision/deletion/publication/similarity | 5 |

Port publik hanya di `app1`: 80 (HTTP) dan 22 (SSH). Instans lain hanya SSH dari IP tim.

## 1. Buat instans (konsol AWS, us-east-1)

1. **EC2 → Launch instances**, sekali untuk lima instans:
   - Name `puisiapp`, AMI Amazon Linux 2023, tipe **`t3.small`**, key pair `vockey`
   - Security group baru `puisiapp-sg`: SSH 22 dari **My IP**, HTTP 80 dari **Anywhere**
   - Storage **20 GiB** gp3
   - Advanced: IAM instance profile **LabInstanceProfile**, metadata hop limit **2**
   - Summary → **Number of instances: 5**
2. Beri nama instans: `puisiapp-data`, `puisiapp-broker`, `puisiapp-app1`, `puisiapp-app2`, `puisiapp-relay`.
3. **Security group `puisiapp-sg` → Edit inbound rules → Add rule**: Type **All traffic**,
   Source **Custom → `puisiapp-sg`** (pilih security group itu sendiri). Rule ini membuka
   port swarm (TCP 2377, TCP/UDP 7946, UDP 4789) hanya antar-instans.
4. **Elastic IPs → Allocate → Associate** ke `puisiapp-app1`.
5. Learner Lab → AWS Details → **Download PEM** → simpan `labsuser.pem` di Downloads.

## 2. Di SETIAP instans: Docker, swap, repo

SSH (laptop, PowerShell), ganti IP sesuai instans:

```powershell
ssh -i $HOME\Downloads\labsuser.pem ec2-user@<IP-PUBLIK>
```

```bash
curl -fsSL https://raw.githubusercontent.com/wisamWR/PuisiApp-Microservice/main/infra/setup.sh | bash
sudo fallocate -l 2G /swapfile && sudo chmod 600 /swapfile && sudo mkswap /swapfile && sudo swapon /swapfile
echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab
git clone --depth 1 https://github.com/wisamWR/PuisiApp-Microservice.git puisiapp
exit
```

SSH ulang (grup docker aktif), lalu `cd ~/puisiapp`.

## 3. app1: bucket S3 dan .env bersama

```bash
bash infra/siapkan-s3.sh <BUCKET>
bash infra/siapkan-env-ec2.sh --multi <BUCKET>
bash infra/multi/env-bersama.sh unggah <BUCKET>
```

`.env` disimpan di `s3://<BUCKET>/_config/env` (privat, di luar `poems/`).

## 4. Nyalakan per peran, BERURUTAN

Tunggu tiap perintah selesai dengan `Selesai` sebelum pindah ke instans berikutnya.

| Urutan | Instans | Perintah |
|---|---|---|
| 1 | data | `bash infra/multi/env-bersama.sh unduh <BUCKET> && bash infra/multi/swarm.sh init <BUCKET> && bash infra/multi/jalankan.sh data` |
| 2 | broker | `bash infra/multi/env-bersama.sh unduh <BUCKET> && bash infra/multi/swarm.sh join <BUCKET> && bash infra/multi/jalankan.sh broker` |
| 3 | app1 | `bash infra/multi/swarm.sh join <BUCKET> && bash infra/multi/jalankan.sh app1` |
| 4 | app2 | `bash infra/multi/env-bersama.sh unduh <BUCKET> && bash infra/multi/swarm.sh join <BUCKET> && bash infra/multi/jalankan.sh app2` |
| 5 | relay | `bash infra/multi/env-bersama.sh unduh <BUCKET> && bash infra/multi/swarm.sh join <BUCKET> && bash infra/multi/jalankan.sh relay` |

`jalankan.sh` mengecek dulu bahwa service di instans sebelumnya bisa dihubungi, menarik image
peran itu saja, menyalakannya, lalu menunggu sampai sehat. Cek node swarm di instans data:
`bash infra/multi/swarm.sh status` (harus 5 node Ready).

## 5. app1: data demo, uji, HTTPS

```bash
docker run --rm --network puisiapp-app -v "$PWD":/app -w /app node:22-alpine node tools/seed/index.js
docker compose exec register-service node scripts/seed-admin.js penyair05
bash infra/cek-deploy.sh
bash infra/siapkan-cloudfront.sh
```

Seed memakai overlay `puisiapp-app` (bukan `puisiapp_app` seperti di deploy satu instans).
`cek-deploy.sh` mengecek container di instans tempat ia dijalankan, plus endpoint seluruh stack.
`siapkan-cloudfront.sh` membuat distribusi HTTPS, mengisi `APP_BASE_URL=https://...` dan
`COOKIE_SECURE=true`, mengunggah `.env` baru, dan membuat ulang service app1. Sesudahnya di
**app2**: `bash infra/multi/env-bersama.sh unduh <BUCKET> && bash infra/multi/jalankan.sh app2`.

## Operasional

- **Lab hidup lagi:** Elastic IP tetap. Instans, swarm, dan container menyala sendiri saat boot.
  Bila ada yang tidak sehat, jalankan ulang `jalankan.sh <peran>` sesuai urutan.
- **Update versi:** di setiap instans `git pull`, lalu `jalankan.sh <peran>` sesuai urutan
  (image `:main` ditarik ulang).
- **UI RabbitMQ / Mailpit:** ada di instans broker. Tunnel lewat app1 sebagai jump host:
  `ssh -i $HOME\Downloads\labsuser.pem -J ec2-user@<ELASTIC-IP> -N -L 15672:127.0.0.1:15672 -L 8025:127.0.0.1:8025 ec2-user@<IP-PRIVAT-BROKER>`
  (butuh agent atau kunci yang sama untuk kedua lompatan).
- **Memori:** `free -h` dan `docker stats --no-stream` di tiap instans; catat di Lampiran D panduan.
- **Mematikan:** `docker compose down` di tiap instans (data tetap), lalu End Lab.
