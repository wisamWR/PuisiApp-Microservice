#!/usr/bin/env bash
# Buat .env produksi untuk EC2 (T10.4) dari .env.example.
#
#   bash infra/siapkan-env-ec2.sh <BUCKET>          .env baru (password acak, S3, IP publik, kunci JWT)
#   bash infra/siapkan-env-ec2.sh --perbarui-ip     hanya perbarui APP_BASE_URL setelah IP publik berubah
#
# Opsi tambahan:
#   --ip <IP>   pakai IP ini, bukan IP dari metadata EC2 (mis. bila memakai Elastic IP/CloudFront)
#   --multi     deploy terdistribusi ke beberapa t3.small (infra/multi/README.md): COMPOSE_FILE
#               ikut memuat infra/docker-compose.multi.yml. Jalankan di instans app1 (Elastic IP).
#   --timpa     timpa .env yang sudah ada. HATI-HATI: password baru tidak cocok dengan volume
#               database lama, jadi pakai hanya bersama `docker compose down -v`.
#
# .env berisi semua password: jangan di-commit dan jangan dibagikan di grup chat.
set -euo pipefail
cd "$(dirname "$0")/.."

BUCKET=""; IP=""; MODE=baru; TIMPA=false; MULTI=false
while [ $# -gt 0 ]; do
  case "$1" in
    --perbarui-ip) MODE=ip ;;
    --ip) IP="${2:?--ip butuh nilai}"; shift ;;
    --timpa) TIMPA=true ;;
    --multi) MULTI=true ;;
    -h|--help) sed -n '2,16p' "$0"; exit 0 ;;
    -*) echo "Opsi tidak dikenal: $1" >&2; exit 1 ;;
    *) BUCKET="$1" ;;
  esac
  shift
done

# Ganti atau tambahkan KUNCI=nilai di .env. Nilai dibaca lewat ENVIRON agar karakter / & \ aman.
set_env() {
  KUNCI="$1" NILAI="$2" awk '
    BEGIN { k = ENVIRON["KUNCI"]; v = ENVIRON["NILAI"]; ada = 0 }
    index($0, k "=") == 1 { print k "=" v; ada = 1; next }
    { print }
    END { if (!ada) print k "=" v }
  ' .env > .env.tmp && mv .env.tmp .env
}

ip_publik() {
  if [ -n "$IP" ]; then echo "$IP"; return; fi
  local token
  token="$(curl -fsS -m 3 -X PUT http://169.254.169.254/latest/api/token \
    -H 'X-aws-ec2-metadata-token-ttl-seconds: 60' 2>/dev/null || true)"
  curl -fsS -m 3 -H "X-aws-ec2-metadata-token: ${token}" \
    http://169.254.169.254/latest/meta-data/public-ipv4 2>/dev/null || true
}

IP="$(ip_publik)"
if [ -z "$IP" ]; then
  echo "Galat: IP publik tidak terbaca dari metadata EC2. Jalankan ulang dengan --ip <IP-PUBLIK>." >&2
  exit 1
fi

if [ "$MODE" = ip ]; then
  [ -f .env ] || { echo "Galat: .env belum ada. Jalankan dulu: bash infra/siapkan-env-ec2.sh <BUCKET>" >&2; exit 1; }
  if grep -qE '^APP_BASE_URL=https://' .env; then
    echo "APP_BASE_URL memakai HTTPS (CloudFront): $(grep -E '^APP_BASE_URL=' .env | cut -d= -f2-). Tidak diubah."
    echo "Dengan Elastic IP, IP tidak berubah; cukup: docker compose up -d --no-build"
    exit 0
  fi
  set_env APP_BASE_URL "http://${IP}"
  echo "APP_BASE_URL diperbarui: http://${IP}"
  echo "Lanjutkan: docker compose up -d --no-build"
  exit 0
fi

if [ -z "$BUCKET" ]; then
  echo "Pemakaian: bash infra/siapkan-env-ec2.sh <BUCKET>" >&2
  exit 1
fi
if ! [[ "$BUCKET" =~ ^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$ ]]; then
  echo "Galat: nama bucket '$BUCKET' tidak valid (huruf kecil, angka, titik, strip; 3-63 karakter)." >&2
  exit 1
fi
if [ -f .env ] && [ "$TIMPA" != true ]; then
  echo "Galat: .env sudah ada. Untuk IP baru pakai --perbarui-ip." >&2
  echo "Untuk membuat ulang (password baru, data lama tidak terbaca) pakai --timpa setelah 'docker compose down -v'." >&2
  exit 1
fi
command -v openssl >/dev/null || { echo "Galat: openssl belum terpasang." >&2; exit 1; }

cp .env.example .env
chmod 600 .env

# ---------------------------------------------------------------- password acak
# 32 karakter alfanumerik: aman di URL koneksi (postgres://user:pass@...) tanpa escape.
acak() { openssl rand -base64 48 | tr -dc 'A-Za-z0-9' | head -c 32; }
jumlah=0
while IFS= read -r kunci; do
  set_env "$kunci" "$(acak)"
  jumlah=$((jumlah + 1))
done < <(grep -oE '^[A-Z0-9_]*_(PASS|PASSWORD)=' .env | tr -d '=' | sort -u)

# ---------------------------------------------------------------- compose dan jaringan
if [ "$MULTI" = true ]; then
  set_env COMPOSE_FILE "infra/docker-compose.yml:infra/docker-compose.ec2.yml:infra/docker-compose.multi.yml"
else
  set_env COMPOSE_FILE "infra/docker-compose.yml:infra/docker-compose.ec2.yml"
fi
set_env COMPOSE_PROFILES "lengkap"
set_env GATEWAY_BIND "0.0.0.0"
set_env GATEWAY_HOST_PORT "80"
# example-consumer tidak berjalan di EC2: rute /api/contoh dimatikan.
set_env CONTOH_HOST ""
set_env REGISTRY "ghcr.io/wisamwr"
set_env IMAGE_TAG "main"
set_env TOKEN_REPLIKA "2"
set_env STATUS_STREAM_REPLIKA "2"

# ---------------------------------------------------------------- S3 asli (kredensial dari LabRole)
set_env S3_ENDPOINT ""
set_env S3_FORCE_PATH_STYLE "false"
set_env S3_REGION "us-east-1"
set_env S3_BUCKET "$BUCKET"
set_env S3_ACCESS_KEY ""
set_env S3_SECRET_KEY ""
set_env S3_PUBLIC_BASE_URL "https://${BUCKET}.s3.us-east-1.amazonaws.com"
# MinIO tidak berjalan di EC2; nilai ini hanya supaya compose induk lolos validasi.
set_env MINIO_ROOT_USER "tidak-dipakai-di-ec2"
set_env MINIO_ROOT_PASSWORD "tidak-dipakai-di-ec2"

# ---------------------------------------------------------------- akses lewat HTTP
set_env APP_BASE_URL "http://${IP}"
# Tanpa TLS, browser menolak cookie Secure. Lihat panduan T10.4 bagian P2.
set_env COOKIE_SECURE "false"
set_env LOG_LEVEL "info"

# ---------------------------------------------------------------- kunci JWT RS256
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
openssl genrsa -out "$tmp/priv.pem" 2048 2>/dev/null
openssl rsa -in "$tmp/priv.pem" -pubout -out "$tmp/pub.pem" 2>/dev/null
satu_baris() { awk 'NF {printf "%s\\n", $0}' "$1"; }
set_env JWT_PRIVATE_KEY_PEM "\"$(satu_baris "$tmp/priv.pem")\""
set_env JWT_PUBLIC_KEY_PEM "\"$(satu_baris "$tmp/pub.pem")\""

echo "Selesai: .env dibuat."
echo "  password acak  : ${jumlah} variabel"
echo "  S3_BUCKET      : ${BUCKET}"
echo "  APP_BASE_URL   : http://${IP}"
echo "  COOKIE_SECURE  : false"
[ "$MULTI" = true ] && echo "  mode           : terdistribusi (docker-compose.multi.yml)"
echo "Lanjutkan ke Langkah 4: docker compose config --quiet && docker compose pull"
