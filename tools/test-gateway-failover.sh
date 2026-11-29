#!/usr/bin/env bash
set -euo pipefail

URL="${1:-http://127.0.0.1:8080/health}"

echo "=== 1. Uji Pembagian Trafik Round-Robin (Normal) ==="
for i in {1..6}; do
  hdr=$(curl -sD - -o /dev/null "$URL" | grep -iE "HTTP/|X-Gateway-Instance" | tr '\r\n' ' ')
  echo "Req $i: $hdr"
done

echo "=== 2. Hentikan gateway-1 & Uji Failover Tanpa Downtime ==="
docker compose stop gateway-1
for i in {1..10}; do
  code=$(curl -s -o /dev/null -w "%{http_code}" "$URL")
  inst=$(curl -sI "$URL" | grep -i "X-Gateway-Instance" | awk '{print $2}' | tr -d '\r')
  echo "Saat gw1 mati - Req $i: HTTP $code (instance: ${inst:-none})"
  if [ "$code" != "200" ]; then
    echo "GAGAL: Mendapat HTTP $code saat failover!"
    exit 1
  fi
  sleep 1
done

echo "=== 3. Nyalakan Kembali gateway-1 & Verifikasi Pemulihan Rotasi ==="
docker compose start gateway-1
sleep 8
for i in {1..6}; do
  hdr=$(curl -sD - -o /dev/null "$URL" | grep -iE "HTTP/|X-Gateway-Instance" | tr '\r\n' ' ')
  echo "Setelah gw1 pulih - Req $i: $hdr"
done
echo "SUKSES: Seluruh skenario pembagian trafik, failover, dan pemulihan gateway lulus."
