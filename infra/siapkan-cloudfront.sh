#!/usr/bin/env bash
# Pasang CloudFront (HTTPS) di depan EC2 (T10.4, opsional). Dijalankan di EC2 dari root repositori,
# SETELAH Elastic IP dipasang ke instans (origin CloudFront = Public IPv4 DNS yang tidak boleh berubah).
#
#   bash infra/siapkan-cloudfront.sh
#
# Distribusi: origin HTTP port 80, viewer "Redirect HTTP to HTTPS", semua metode HTTP,
# cache policy CachingDisabled, origin request policy AllViewer (cookie, header, query diteruskan).
# Setelah distribusi Deployed, .env diperbarui: APP_BASE_URL=https://<id>.cloudfront.net dan
# COOKIE_SECURE=true, lalu container yang memakainya dibuat ulang.
# Aman dijalankan ulang: distribusi dengan komentar yang sama dipakai lagi.
set -euo pipefail
cd "$(dirname "$0")/.."

export AWS_DEFAULT_REGION=us-east-1
KOMENTAR="puisiapp-prod T10.4"
CACHING_DISABLED="4135ea2d-6df8-44a3-9df3-4b5a84be39ad"   # managed policy AWS
ALL_VIEWER="216adef6-5c7f-47e4-b989-5492eafa07d3"          # managed origin request policy AWS

[ -f .env ] || { echo "Galat: .env belum ada. Jalankan dulu infra/siapkan-env-ec2.sh <BUCKET>." >&2; exit 1; }
command -v aws >/dev/null || { echo "Galat: AWS CLI tidak ada." >&2; exit 1; }

set_env() {
  KUNCI="$1" NILAI="$2" awk '
    BEGIN { k = ENVIRON["KUNCI"]; v = ENVIRON["NILAI"]; ada = 0 }
    index($0, k "=") == 1 { print k "=" v; ada = 1; next }
    { print }
    END { if (!ada) print k "=" v }
  ' .env > .env.tmp && mv .env.tmp .env && chmod 600 .env
}

metadata() {
  local token
  token="$(curl -fsS -m 3 -X PUT http://169.254.169.254/latest/api/token \
    -H 'X-aws-ec2-metadata-token-ttl-seconds: 60')"
  curl -fsS -m 3 -H "X-aws-ec2-metadata-token: ${token}" "http://169.254.169.254/latest/meta-data/$1"
}

echo "[cf] 1/4 Origin"
INSTANCE_ID="$(metadata instance-id)"
EIP="$(aws ec2 describe-addresses --filters "Name=instance-id,Values=${INSTANCE_ID}" \
  --query 'Addresses[0].PublicIp' --output text 2>/dev/null || echo None)"
if [ "$EIP" = None ] || [ -z "$EIP" ]; then
  echo "Galat: instans ${INSTANCE_ID} belum punya Elastic IP. Pasang dulu (EC2 -> Elastic IPs -> Allocate -> Associate)," >&2
  echo "lalu SSH ulang dengan IP baru dan jalankan skrip ini lagi." >&2
  exit 1
fi
ORIGIN="$(aws ec2 describe-instances --instance-ids "$INSTANCE_ID" \
  --query 'Reservations[0].Instances[0].PublicDnsName' --output text)"
[ -n "$ORIGIN" ] && [ "$ORIGIN" != None ] || { echo "Galat: Public IPv4 DNS instans kosong." >&2; exit 1; }
echo "Instans ${INSTANCE_ID}, Elastic IP ${EIP}, origin ${ORIGIN}"

echo "[cf] 2/4 Distribusi CloudFront"
DIST_ID="$(aws cloudfront list-distributions \
  --query "DistributionList.Items[?Comment=='${KOMENTAR}'].Id | [0]" --output text 2>/dev/null || echo None)"
if [ "$DIST_ID" = None ] || [ -z "$DIST_ID" ]; then
  konfig="$(mktemp)"
  trap 'rm -f "$konfig"' EXIT
  cat > "$konfig" <<JSON
{
  "CallerReference": "puisiapp-$(date +%s)",
  "Comment": "${KOMENTAR}",
  "Enabled": true,
  "PriceClass": "PriceClass_100",
  "HttpVersion": "http2",
  "IsIPV6Enabled": true,
  "Origins": {
    "Quantity": 1,
    "Items": [{
      "Id": "puisiapp-ec2",
      "DomainName": "${ORIGIN}",
      "CustomOriginConfig": {
        "HTTPPort": 80,
        "HTTPSPort": 443,
        "OriginProtocolPolicy": "http-only",
        "OriginReadTimeout": 60,
        "OriginKeepaliveTimeout": 60,
        "OriginSslProtocols": { "Quantity": 1, "Items": ["TLSv1.2"] }
      }
    }]
  },
  "DefaultCacheBehavior": {
    "TargetOriginId": "puisiapp-ec2",
    "ViewerProtocolPolicy": "redirect-to-https",
    "AllowedMethods": {
      "Quantity": 7,
      "Items": ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"],
      "CachedMethods": { "Quantity": 2, "Items": ["GET", "HEAD"] }
    },
    "Compress": true,
    "CachePolicyId": "${CACHING_DISABLED}",
    "OriginRequestPolicyId": "${ALL_VIEWER}"
  }
}
JSON
  DIST_ID="$(aws cloudfront create-distribution --distribution-config "file://${konfig}" \
    --query 'Distribution.Id' --output text)"
  echo "Distribusi dibuat: ${DIST_ID}"
else
  echo "Distribusi sudah ada: ${DIST_ID}"
  asal="$(aws cloudfront get-distribution --id "$DIST_ID" \
    --query 'Distribution.DistributionConfig.Origins.Items[0].DomainName' --output text)"
  [ "$asal" = "$ORIGIN" ] || echo "PERINGATAN: origin distribusi ${asal} berbeda dengan instans ini (${ORIGIN}). Ubah di konsol CloudFront." >&2
fi
DOMAIN="$(aws cloudfront get-distribution --id "$DIST_ID" --query 'Distribution.DomainName' --output text)"

echo "[cf] 3/4 Menunggu status Deployed (5-10 menit)"
aws cloudfront wait distribution-deployed --id "$DIST_ID"
kode="000"
for _ in $(seq 1 12); do
  kode="$(curl -s -o /dev/null -m 10 -w '%{http_code}' "https://${DOMAIN}/health" || true)"
  [ "$kode" = 200 ] && break
  sleep 10
done
[ "$kode" = 200 ] || echo "PERINGATAN: https://${DOMAIN}/health menjawab ${kode}. Pastikan stack sudah up dan port 80 terbuka untuk Anywhere." >&2

echo "[cf] 4/4 Perbarui .env dan container"
set_env APP_BASE_URL "https://${DOMAIN}"
set_env COOKIE_SECURE "true"
set_env CLOUDFRONT_DIST_ID "$DIST_ID"
if grep -q '^COMPOSE_FILE=.*docker-compose.multi.yml' .env; then
  # Terdistribusi: hanya service app1 yang dibuat ulang di sini; .env baru dibagikan lewat S3.
  BUCKET="$(grep -E '^S3_BUCKET=' .env | cut -d= -f2-)"
  bash infra/multi/env-bersama.sh unggah "$BUCKET"
  bash infra/multi/jalankan.sh app1
  echo "PENTING: di instans app2 jalankan juga:"
  echo "  bash infra/multi/env-bersama.sh unduh ${BUCKET} && bash infra/multi/jalankan.sh app2"
elif [ -n "$(docker compose ps -q 2>/dev/null)" ]; then
  docker compose up -d --no-build
fi

echo
echo "Selesai: aplikasi dibuka lewat https://${DOMAIN}"
echo "  APP_BASE_URL  : https://${DOMAIN}"
echo "  COOKIE_SECURE : true"
echo "  Elastic IP    : ${EIP} (akses langsung http://${EIP} tetap jalan, tetapi login hanya bertahan lewat HTTPS)"
