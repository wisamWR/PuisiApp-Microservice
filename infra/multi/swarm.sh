#!/usr/bin/env bash
# Jaringan overlay Docker Swarm untuk deploy terdistribusi (infra/multi/README.md).
#
#   bash infra/multi/swarm.sh init <BUCKET>   di instans data (manager): swarm init, buat overlay,
#                                             simpan perintah join ke s3://<BUCKET>/_config/
#   bash infra/multi/swarm.sh join <BUCKET>   di instans lain: ambil perintah join dari S3 lalu bergabung
#   bash infra/multi/swarm.sh status          daftar node (hanya di manager) dan overlay lokal
#
# Swarm hanya dipakai untuk jaringan overlay; container tetap dijalankan `docker compose`.
# Security group wajib mengizinkan semua trafik dari security group itu sendiri
# (TCP 2377, TCP/UDP 7946, UDP 4789).
set -euo pipefail

AKSI="${1:-}"; BUCKET="${2:-}"
JARINGAN=(puisiapp-app puisiapp-data)
KUNCI_JOIN="_config/swarm-join.sh"
export AWS_DEFAULT_REGION=us-east-1

ip_privat() {
  local token
  token="$(curl -fsS -m 3 -X PUT http://169.254.169.254/latest/api/token \
    -H 'X-aws-ec2-metadata-token-ttl-seconds: 60')"
  curl -fsS -m 3 -H "X-aws-ec2-metadata-token: ${token}" http://169.254.169.254/latest/meta-data/local-ipv4
}

# Overlay attachable baru terlihat di worker setelah ada container yang memakainya; tanpa
# itu `docker compose` gagal "network ... declared as external, but could not be found".
# Container jangkar kecil ini menahan kedua overlay tetap ada di setiap instans.
pasang_jangkar() {
  if docker ps -a --format '{{.Names}}' | grep -qx overlay-jangkar; then
    docker start overlay-jangkar >/dev/null
  else
    docker run -d --name overlay-jangkar --restart unless-stopped --memory 16m \
      --network "${JARINGAN[0]}" busybox:1.37 sleep 2147483647 >/dev/null
  fi
  for net in "${JARINGAN[@]:1}"; do
    docker network connect "$net" overlay-jangkar 2>/dev/null || true
  done
  echo "Overlay aktif di instans ini: $(docker network ls --filter driver=overlay --format '{{.Name}}' | grep puisiapp | tr '\n' ' ')"
}

case "$AKSI" in
  init)
    [ -n "$BUCKET" ] || { echo "Pemakaian: bash infra/multi/swarm.sh init <BUCKET>" >&2; exit 1; }
    IP="$(ip_privat)"
    if [ "$(docker info --format '{{.Swarm.LocalNodeState}}')" != active ]; then
      docker swarm init --advertise-addr "$IP" >/dev/null
      echo "Swarm dibuat, manager ${IP}"
    else
      echo "Swarm sudah aktif."
    fi
    for net in "${JARINGAN[@]}"; do
      if ! docker network inspect "$net" >/dev/null 2>&1; then
        # --internal: sama seperti jaringan app/data di compose induk (tanpa akses internet).
        docker network create -d overlay --attachable --internal "$net" >/dev/null
        echo "Overlay dibuat: $net"
      fi
    done
    TOKEN="$(docker swarm join-token -q worker)"
    printf 'docker swarm join --token %s %s:2377\n' "$TOKEN" "$IP" \
      | aws s3 cp - "s3://${BUCKET}/${KUNCI_JOIN}" --sse AES256 >/dev/null
    echo "Perintah join disimpan di s3://${BUCKET}/${KUNCI_JOIN} (privat)."
    pasang_jangkar
    ;;
  join)
    [ -n "$BUCKET" ] || { echo "Pemakaian: bash infra/multi/swarm.sh join <BUCKET>" >&2; exit 1; }
    if [ "$(docker info --format '{{.Swarm.LocalNodeState}}')" != active ]; then
      perintah="$(aws s3 cp "s3://${BUCKET}/${KUNCI_JOIN}" - 2>/dev/null)" || {
        echo "Galat: perintah join belum ada. Jalankan dulu 'swarm.sh init' di instans data." >&2; exit 1; }
      case "$perintah" in "docker swarm join --token "*) ;; *) echo "Galat: isi ${KUNCI_JOIN} tidak dikenali." >&2; exit 1 ;; esac
      # Advertise IP privat sendiri supaya VXLAN memakai jaringan VPC.
      eval "${perintah} --advertise-addr $(ip_privat)"
    else
      echo "Instans ini sudah bergabung ke swarm."
    fi
    pasang_jangkar
    ;;
  status)
    docker info --format 'Swarm: {{.Swarm.LocalNodeState}}  manager: {{.Swarm.ControlAvailable}}'
    if [ "$(docker info --format '{{.Swarm.ControlAvailable}}')" = true ]; then docker node ls; fi
    docker network ls --filter driver=overlay
    ;;
  *)
    sed -n '2,11p' "$0"; exit 1 ;;
esac
