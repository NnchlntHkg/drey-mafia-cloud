#!/usr/bin/env bash
# Все временные ограничения применяются только к backend тестового стека.
set -euo pipefail
cd "$(dirname "$0")/.."
dc() { docker compose -p snake-lab2-test "$@"; }
dc up -d --wait --wait-timeout 90
backend=$(dc ps -q backend)
stats() {
  docker stats --no-stream --format 'table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}' \
    "$(dc ps -q frontend)" "$backend" "$(dc ps -q db)"
}
throttled() { docker exec "$backend" awk '$1=="nr_throttled" {print $2}' /sys/fs/cgroup/cpu.stat; }
restore() {
  dc up -d --force-recreate --no-deps --wait --wait-timeout 90 backend
}
trap restore EXIT
echo '=== CPU 0.10, RAM 192 MiB ==='
docker update --cpus 0.1 "$backend" >/dev/null
before=$(throttled)
python3 scripts/load.py 15 &
load=$!
sleep 4
stats
wait "$load" || echo 'Request errors under tight CPU limit'
after=$(throttled)
echo "nr_throttled: $before -> $after"
(( after > before ))
echo '=== RAM 20 MiB, swap disabled ==='
start=$(date +%s)
python3 scripts/load.py 10 &
load=$!
sleep 1
docker update --cpus 1 --memory 20m --memory-swap 20m "$backend" >/dev/null
sleep 3
docker inspect --format 'state={{.State.Status}} restarts={{.RestartCount}} exit={{.State.ExitCode}} OOMKilled={{.State.OOMKilled}}' "$backend"
wait "$load" || echo 'Request errors under tight RAM limit'
docker events --since "$start" --until "$(date +%s)" --filter "container=$backend" --filter event=oom \
  --format '{{.Time}} {{.Action}} {{.Actor.Attributes.name}}' | awk 'NR<=4; END {print "OOM events:", NR; exit (NR==0)}'
echo '=== Compose limits restored ==='
restore
trap - EXIT
backend=$(dc ps -q backend)
sleep 4
python3 scripts/load.py 15 &
load=$!
sleep 5
stats
wait "$load"
docker inspect --format 'health={{.State.Health.Status}} restarts={{.RestartCount}} OOMKilled={{.State.OOMKilled}}' "$backend"
curl -fsS "http://127.0.0.1:${SNAKE_PORT:-8080}/api/health"
