#!/usr/bin/env bash
# Siapkan bucket S3 gambar puisi untuk EC2 (T10.4). Dijalankan di instans EC2.
#
#   bash infra/siapkan-s3.sh <BUCKET>
#
# Langkah:
#   1. cek identitas AWS harus LabRole (instance profile LabInstanceProfile);
#   2. buat bucket di us-east-1 (dilewati bila sudah ada di akun ini);
#   3. izinkan baca publik HANYA untuk poems/* (ACL tetap diblokir);
#   4. uji tulis ke poems/ lalu baca lewat URL publik (harus HTTP 200).
# Aman dijalankan ulang.
set -euo pipefail

BUCKET="${1:-}"
REGION="us-east-1"
if [ -z "$BUCKET" ]; then
  echo "Pemakaian: bash infra/siapkan-s3.sh <BUCKET>" >&2
  exit 1
fi
if ! [[ "$BUCKET" =~ ^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$ ]]; then
  echo "Galat: nama bucket '$BUCKET' tidak valid (huruf kecil, angka, titik, strip; 3-63 karakter)." >&2
  exit 1
fi
command -v aws >/dev/null || { echo "Galat: AWS CLI tidak ada (Amazon Linux 2023 seharusnya sudah membawanya)." >&2; exit 1; }
export AWS_DEFAULT_REGION="$REGION"
langkah() { printf '\n[s3] %s\n' "$*"; }

langkah "1/4 Cek identitas"
if ! arn="$(aws sts get-caller-identity --query Arn --output text 2>&1)"; then
  echo "Galat: kredensial AWS tidak terbaca: $arn" >&2
  echo "Pasang IAM instance profile LabInstanceProfile pada instans (Langkah 1)." >&2
  exit 1
fi
echo "Identitas: $arn"
case "$arn" in
  *assumed-role/LabRole/*) ;;
  *) echo "Galat: identitas bukan LabRole. Pasang LabInstanceProfile pada instans." >&2; exit 1 ;;
esac

langkah "2/4 Bucket s3://$BUCKET"
if aws s3api head-bucket --bucket "$BUCKET" 2>/dev/null; then
  echo "Bucket sudah ada di akun ini, pembuatan dilewati."
else
  # us-east-1 tidak memakai LocationConstraint.
  if ! keluaran="$(aws s3api create-bucket --bucket "$BUCKET" 2>&1)"; then
    echo "Galat membuat bucket: $keluaran" >&2
    case "$keluaran" in
      *BucketAlreadyExists*) echo "Nama sudah dipakai akun AWS lain. Pilih nama lain yang unik." >&2 ;;
    esac
    exit 1
  fi
  aws s3api wait bucket-exists --bucket "$BUCKET"
  echo "Bucket dibuat."
fi

langkah "3/4 Baca publik hanya untuk poems/*"
# Bucket policy publik harus diizinkan; ACL publik tetap diblokir.
aws s3api put-public-access-block --bucket "$BUCKET" --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=false,RestrictPublicBuckets=false
kebijakan="$(cat <<JSON
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "BacaPublikGambarPuisi",
      "Effect": "Allow",
      "Principal": "*",
      "Action": "s3:GetObject",
      "Resource": "arn:aws:s3:::${BUCKET}/poems/*"
    }
  ]
}
JSON
)"
aws s3api put-bucket-policy --bucket "$BUCKET" --policy "$kebijakan"
echo "Bucket policy terpasang."

langkah "4/4 Uji tulis dan baca publik"
kunci="poems/_uji-deploy/$(date +%s).txt"
echo "uji deploy T10.4 $(date -u +%FT%TZ)" | aws s3 cp - "s3://${BUCKET}/${kunci}" --content-type text/plain >/dev/null
url="https://${BUCKET}.s3.${REGION}.amazonaws.com/${kunci}"
kode="000"
for _ in 1 2 3 4 5; do
  kode="$(curl -s -o /dev/null -w '%{http_code}' "$url" || true)"
  [ "$kode" = 200 ] && break
  sleep 2
done
aws s3 rm "s3://${BUCKET}/${kunci}" >/dev/null || true

# Objek di luar poems/ harus tetap privat.
luar="_uji-privat-$(date +%s).txt"
echo privat | aws s3 cp - "s3://${BUCKET}/${luar}" >/dev/null
kode_luar="$(curl -s -o /dev/null -w '%{http_code}' "https://${BUCKET}.s3.${REGION}.amazonaws.com/${luar}" || true)"
aws s3 rm "s3://${BUCKET}/${luar}" >/dev/null || true

if [ "$kode" != 200 ]; then
  echo "GAGAL: objek di poems/ tidak bisa dibaca publik (HTTP $kode). Cek Block Public Access akun dan bucket policy." >&2
  exit 1
fi
if [ "$kode_luar" = 200 ]; then
  echo "PERINGATAN: objek di luar poems/ ikut terbaca publik. Periksa bucket policy." >&2
fi
echo "OK: objek di poems/ bisa dibaca publik (HTTP 200)"
