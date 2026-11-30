#!/usr/bin/env bash
# Jalankan bagian stack milik satu instans pada deploy terdistribusi (infra/multi/README.md).
#
#   bash infra/multi/jalankan.sh <peran>          tarik image lalu jalankan service peran ini
#   bash infra/multi/jalankan.sh <peran> --daftar  hanya cetak daftar service
#   bash infra/multi/jalankan.sh semua --daftar    cek bahwa 51 service terbagi tepat sekali
#
# Peran dan urutan menyalakan (tunggu tiap peran sehat sebelum peran berikutnya):
#   1. data    PostgreSQL + replika, MongoDB, Redis
#   2. broker  RabbitMQ, topologi, Mailpit, 4 relay outbox (identity, komentar)
#   3. app1    load balancer + 2 gateway, frontend, identity (k1), penulisan (k2)   <- Elastic IP
#   4. app2    gambar, analisis (k5-k7), komunitas (k3-k4), suara (k9)
#   5. relay   5 relay outbox domain puisi
set -euo pipefail
cd "$(dirname "$0")/../.."

PERAN="${1:-}"; OPSI="${2:-}"

declare -A LAYANAN=(
  [data]="postgres postgres-replica mongodb redis"
  [broker]="rabbitmq rabbitmq-topologi mailpit outbox-relay-account outbox-relay-recovery outbox-relay-profile outbox-relay-comment"
  [app1]="load-balancer gateway-1 gateway-2 frontend register-service login-service token-service account-recovery-service email-worker profile-service poem-create-service poem-edit-service poem-delete-service publication-service poem-query-service notification-service processing-tracker status-stream-service"
  [app2]="image-preview-service image-render-worker emotion-worker keyword-worker mood-feed theme-worker theme-feed fingerprint-worker similarity-worker authorship-worker authorship-query-service comment-service search-service bookmark-service vote-service vote-persist-worker ranking-worker"
  [relay]="outbox-relay-submission outbox-relay-revision outbox-relay-deletion outbox-relay-publication outbox-relay-similarity"
)
URUTAN=(data broker app1 app2 relay)
# Service lain (di instans lain) yang harus sudah bisa dihubungi sebelum peran ini naik.
declare -A PRASYARAT=(
  [data]=""
  [broker]="postgres:5432"
  [app1]="postgres:5432 redis:6379 rabbitmq:5672 mailpit:1025"
  [app2]="postgres:5432 postgres-replica:5432 mongodb:27017 redis:6379 rabbitmq:5672"
  [relay]="postgres:5432 rabbitmq:5672"
)
# Dijalankan lebih dulu dan ditunggu sehat di dalam peran yang sama.
declare -A TAHAP_AWAL=(
  [broker]="rabbitmq"
)

if [ "$PERAN" = semua ] && [ "$OPSI" = --daftar ]; then
  semua=""; for p in "${URUTAN[@]}"; do semua+=" ${LAYANAN[$p]}"; echo "$p: $(wc -w <<< "${LAYANAN[$p]}") service"; done
  dobel="$(tr ' ' '\n' <<< "$semua" | grep . | sort | uniq -d)"
  [ -z "$dobel" ] || { echo "Galat: service ganda: $dobel" >&2; exit 1; }
  echo "Total: $(wc -w <<< "$semua") service"
  if [ -f .env ]; then
    model="$(docker compose config --services | sort)"
    kurang="$(comm -23 <(echo "$model") <(tr ' ' '\n' <<< "$semua" | grep . | sort))"
    lebih="$(comm -13 <(echo "$model") <(tr ' ' '\n' <<< "$semua" | grep . | sort))"
    [ -z "$kurang" ] || { echo "Galat: service compose belum punya peran: $kurang" >&2; exit 1; }
    [ -z "$lebih" ] || { echo "Galat: service tidak ada di compose: $lebih" >&2; exit 1; }
    echo "Cocok dengan docker compose config."
  fi
  exit 0
fi

if [ -z "$PERAN" ] || [ -z "${LAYANAN[$PERAN]+x}" ]; then
  sed -n '2,14p' "$0"; exit 1
fi
read -r -a DAFTAR <<< "${LAYANAN[$PERAN]}"
if [ "$OPSI" = --daftar ]; then printf '%s\n' "${DAFTAR[@]}"; exit 0; fi

[ -f .env ] || { echo "Galat: .env belum ada (app1: siapkan-env-ec2.sh --multi; lainnya: env-bersama.sh unduh)." >&2; exit 1; }
grep -q '^COMPOSE_FILE=.*docker-compose.multi.yml' .env \
  || { echo "Galat: .env bukan mode terdistribusi." >&2; exit 1; }
for net in puisiapp-app puisiapp-data; do
  docker network inspect "$net" >/dev/null 2>&1 \
    || { echo "Galat: overlay $net tidak terlihat. Jalankan infra/multi/swarm.sh (init/join) dulu." >&2; exit 1; }
done

log() { printf '\n[%s %ss] %s\n' "$PERAN" "$SECONDS" "$*"; }

# Tunggu sampai semua container service yang disebut healthy (running bila tanpa healthcheck;
# rabbitmq-topologi harus Exited 0 karena sekali jalan).
tunggu_sehat() {
  local batas=$((SECONDS + ${BATAS_TUNGGU:-300})) belum svc state health kode baris
  while :; do
    belum=""
    for svc in "$@"; do
      baris="$(docker compose ps -a --format '{{.State}}|{{.Health}}|{{.ExitCode}}' "$svc" 2>/dev/null || true)"
      if [ -z "$baris" ]; then belum+=" $svc(belum-ada)"; continue; fi
      while IFS='|' read -r state health kode; do
        if [ "$svc" = rabbitmq-topologi ]; then
          { [ "$state" = exited ] && [ "$kode" = 0 ]; } || belum+=" $svc($state)"
        elif [ "$state" != running ] || { [ -n "$health" ] && [ "$health" != healthy ]; }; then
          belum+=" $svc(${health:-$state})"
        fi
      done <<< "$baris"
    done
    [ -z "$belum" ] && return 0
    if [ "$SECONDS" -ge "$batas" ]; then
      echo "Waktu habis. Belum sehat:$belum" >&2
      echo "Lihat log: docker compose logs --tail 50 <service>" >&2
      return 1
    fi
    echo "  menunggu:$belum"
    sleep 10
  done
}

if [ -n "${PRASYARAT[$PERAN]}" ]; then
  log "Cek service di instans lain"
  gagal=""
  for tujuan in ${PRASYARAT[$PERAN]}; do
    h="${tujuan%%:*}"; p="${tujuan##*:}"
    if docker run --rm --network puisiapp-data --network-alias "cek-$$" busybox:1.37 \
        sh -c "nc -z -w 3 $h $p" >/dev/null 2>&1 \
      || docker run --rm --network puisiapp-app busybox:1.37 sh -c "nc -z -w 3 $h $p" >/dev/null 2>&1; then
      echo "  [OK]    $h:$p"
    else
      echo "  [BELUM] $h:$p"; gagal+=" $h:$p"
    fi
  done
  if [ -n "$gagal" ]; then
    echo "Galat: belum bisa dihubungi:$gagal" >&2
    echo "Nyalakan dulu peran sebelumnya sesuai urutan: ${URUTAN[*]}" >&2
    exit 1
  fi
fi

log "Tarik image (${#DAFTAR[@]} service)"
docker compose pull --quiet "${DAFTAR[@]}"

if [ -n "${TAHAP_AWAL[$PERAN]:-}" ]; then
  read -r -a AWAL <<< "${TAHAP_AWAL[$PERAN]}"
  log "Nyalakan lebih dulu: ${AWAL[*]}"
  docker compose up -d --no-build --no-deps "${AWAL[@]}"
  tunggu_sehat "${AWAL[@]}"
fi

# --no-deps: dependensi di instans lain tidak ikut dinyalakan di sini.
log "Nyalakan ${#DAFTAR[@]} service"
docker compose up -d --no-build --no-deps "${DAFTAR[@]}"

log "Tunggu sehat"
tunggu_sehat "${DAFTAR[@]}"

log "Selesai"
docker compose ps -a --format 'table {{.Service}}\t{{.Status}}' "${DAFTAR[@]}"
free -h | sed -n '1,3p'
i=-1; for idx in "${!URUTAN[@]}"; do [ "${URUTAN[$idx]}" = "$PERAN" ] && i=$idx; done
if [ $((i + 1)) -lt ${#URUTAN[@]} ]; then
  echo "Peran berikutnya: ${URUTAN[$((i + 1))]}"
else
  echo "Semua peran menyala. Di app1: seed data (Langkah 5) lalu bash infra/cek-deploy.sh"
fi
