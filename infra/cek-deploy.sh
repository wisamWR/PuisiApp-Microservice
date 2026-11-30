#!/usr/bin/env bash
# Cek otomatis setelah deploy EC2 (T10.4). Jalankan dari root repositori di EC2:
#
#   bash infra/cek-deploy.sh
#
# Memeriksa:
#   1. container yang belum sehat;
#   2. tujuh endpoint lewat load balancer (HAProxy);
#   3. header X-Gateway-Instance bergantian antara dua gateway;
#   4. galat akses bucket di log image-render-worker;
#   5. pemakaian memori host.
# Keluar dengan kode 1 bila ada cek yang gagal.
set -uo pipefail
cd "$(dirname "$0")/.."

PORT="$(grep -E '^GATEWAY_HOST_PORT=' .env 2>/dev/null | cut -d= -f2 | tr -d '"' || true)"
BASE="http://127.0.0.1:${PORT:-80}"
gagal=0
ok()    { printf '  [OK]    %s\n' "$*"; }
salah() { printf '  [GAGAL] %s\n' "$*"; gagal=$((gagal + 1)); }
info()  { printf '  [INFO]  %s\n' "$*"; }

echo "1/5 Status container"
# rabbitmq-topologi sekali jalan (Exited 0 normal); authorship-query-service tidak punya healthcheck.
mapfile -t baris < <(docker compose ps -a --format '{{.Service}}|{{.State}}|{{.Health}}|{{.ExitCode}}' 2>/dev/null)
if [ "${#baris[@]}" -eq 0 ]; then
  salah "docker compose ps kosong. Sudah menjalankan 'docker compose up -d --no-build'?"
else
  bermasalah=0
  for b in "${baris[@]}"; do
    IFS='|' read -r svc state health kode <<< "$b"
    if [ "$svc" = rabbitmq-topologi ]; then
      [ "$state" = exited ] && [ "$kode" = 0 ] || { salah "$svc: $state (exit $kode), seharusnya Exited (0)"; bermasalah=1; }
      continue
    fi
    if [ "$state" != running ]; then
      salah "$svc: $state"; bermasalah=1
    elif [ -n "$health" ] && [ "$health" != healthy ]; then
      salah "$svc: $health"; bermasalah=1
    fi
  done
  [ "$bermasalah" = 0 ] && ok "${#baris[@]} container berjalan dan sehat"
  for svc in token-service status-stream-service; do
    n="$(docker compose ps --format '{{.Service}}' "$svc" 2>/dev/null | wc -l)"
    [ "$n" -ge 2 ] && ok "$svc: $n replika" || info "$svc: $n replika (diharapkan 2)"
  done
fi

echo "2/5 Endpoint lewat load balancer ($BASE)"
# cek <metode> <path> <kode yang diterima, dipisah spasi> <keterangan>
cek() {
  local metode="$1" path="$2" harap="$3" ket="$4" kode
  kode="$(curl -s -o /dev/null -m 10 -w '%{http_code}' -X "$metode" \
    -H 'Content-Type: application/json' ${5:+--data "$5"} "${BASE}${path}")"
  if [[ " $harap " == *" $kode "* ]]; then
    ok "$metode $path -> $kode ($ket)"
  else
    salah "$metode $path -> $kode, diharapkan $harap ($ket)"
  fi
}
cek GET    /health                 "200"         "gateway hidup"
cek GET    /                       "200"         "frontend"
cek GET    /api/poems              "401"         "jalur auth token-service; 500/503 = auth bermasalah"
cek DELETE /api/me                 "401"         "jalur auth register-service"
cek POST   /api/auth/login         "400 401 422" "login-service menjawab" '{}'
cek GET    /api/images/templates   "200"         "image-preview-service"
cek GET    /api/feed/mood/sedih    "200"         "mood-feed-service"

echo "3/5 Pembagian beban ke dua gateway"
declare -A gw=()
for _ in $(seq 1 10); do
  h="$(curl -s -m 5 -D - -o /dev/null "${BASE}/health" | tr -d '\r' | awk -F': ' 'tolower($1)=="x-gateway-instance"{print $2}')"
  [ -n "$h" ] && gw["$h"]=1
done
if [ "${#gw[@]}" -ge 2 ]; then
  ok "X-Gateway-Instance bergantian: ${!gw[*]}"
else
  salah "hanya ${#gw[@]} gateway menjawab (${!gw[*]}). Cek gateway-1, gateway-2, dan load-balancer"
fi

echo "4/5 Akses bucket S3 dari image-render-worker"
log="$(docker compose logs --no-color --tail 300 image-render-worker 2>&1 || true)"
if grep -qiE 'bucket S3 belum bisa diakses|AccessDenied|NoSuchBucket|CredentialsProviderError|Could not load credentials' <<< "$log"; then
  salah "log image-render-worker berisi galat akses bucket. Cek LabInstanceProfile dan hop limit 2"
  grep -iE 'bucket|AccessDenied|NoSuchBucket|Credentials' <<< "$log" | tail -3 | sed 's/^/          /'
else
  ok "tidak ada galat akses bucket di log"
fi

echo "5/5 Memori host"
read -r total used avail < <(free -m | awk '/^Mem:/ {print $2, $3, $7}')
read -r stotal sused < <(free -m | awk '/^Swap:/ {print $2, $3}')
info "RAM: terpakai ${used} MB dari ${total} MB, tersedia ${avail} MB; swap terpakai ${sused} MB dari ${stotal} MB"
if [ "${avail:-0}" -lt 300 ]; then
  salah "memori tersedia kurang dari 300 MB: risiko OOM kill"
else
  ok "memori tersedia cukup"
fi
[ "${stotal:-0}" -gt 0 ] || info "swap belum aktif (Langkah 2)"

echo
if [ "$gagal" -eq 0 ]; then
  echo "HASIL: semua cek lolos."
else
  echo "HASIL: ${gagal} cek gagal. Lihat bagian Masalah umum di panduan T10.4."
  exit 1
fi
