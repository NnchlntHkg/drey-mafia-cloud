#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
dc() { docker compose -p snake-lab2-test "$@"; }
url="http://127.0.0.1:${SNAKE_PORT:-8080}"
db=$(dc ps -q db)
api=$(dc ps -q backend)
count() { docker inspect -f '{{.RestartCount}}' "$1"; }
initial=$(count "$db")
echo "DB=${db:0:12} restarts=$initial backend=${api:0:12}"
curl -fsS "$url/api/health"
echo 'Stopping PostgreSQL inside db: pg_ctl stop -m immediate'
dc exec -T -u postgres db sh -c 'pg_ctl -D "$PGDATA" stop -m immediate -W'
for i in {1..40}; do
  status=$(curl --max-time 4 -s -o /dev/null -w '%{http_code}' "$url/api/health" || true)
  echo "t=${SECONDS}s HTTP $status"
  if [[ $status == 200 ]] && (( $(count "$db") > initial )); then
    test "$api" = "$(dc ps -q backend)"
    echo "DB=${db:0:12} restarts=$(count "$db") backend=${api:0:12}"
    curl -fsS "$url/api/health"
    exit 0
  fi
  sleep 1
done
exit 1
