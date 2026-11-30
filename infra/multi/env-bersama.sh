#!/usr/bin/env bash
# Bagikan .env yang SAMA ke semua instans deploy terdistribusi lewat objek privat S3.
#
#   bash infra/multi/env-bersama.sh unggah <BUCKET>   di app1, sesudah siapkan-env-ec2.sh --multi
#   bash infra/multi/env-bersama.sh unduh  <BUCKET>   di instans lain (data, broker, relay, app2)
#
# Objek disimpan di s3://<BUCKET>/_config/env (di luar poems/, jadi TIDAK publik; dienkripsi SSE).
# Semua instans wajib memakai .env yang sama: password database, kunci JWT, dan APP_BASE_URL.
set -euo pipefail
cd "$(dirname "$0")/../.."

AKSI="${1:-}"; BUCKET="${2:-}"
KUNCI="_config/env"
export AWS_DEFAULT_REGION=us-east-1
[ -n "$BUCKET" ] || { sed -n '2,8p' "$0"; exit 1; }

case "$AKSI" in
  unggah)
    [ -f .env ] || { echo "Galat: .env belum ada. Jalankan dulu: bash infra/siapkan-env-ec2.sh --multi <BUCKET>" >&2; exit 1; }
    grep -q '^COMPOSE_FILE=.*docker-compose.multi.yml' .env \
      || { echo "Galat: .env bukan mode terdistribusi (buat dengan --multi)." >&2; exit 1; }
    aws s3 cp .env "s3://${BUCKET}/${KUNCI}" --sse AES256 >/dev/null
    echo "OK: .env diunggah ke s3://${BUCKET}/${KUNCI} (privat)."
    ;;
  unduh)
    if [ -f .env ]; then cp .env ".env.cadangan-$(date +%s)"; fi
    aws s3 cp "s3://${BUCKET}/${KUNCI}" .env >/dev/null \
      || { echo "Galat: s3://${BUCKET}/${KUNCI} belum ada. Unggah dulu dari app1." >&2; exit 1; }
    chmod 600 .env
    echo "OK: .env diunduh. $(grep -E '^APP_BASE_URL=' .env)"
    ;;
  *) sed -n '2,8p' "$0"; exit 1 ;;
esac
