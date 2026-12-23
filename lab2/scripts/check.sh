#!/usr/bin/env bash
# Только отдельный тестовый проект, без доступа к томам других стеков.
set -euo pipefail
cd "$(dirname "$0")/.."
dc() { docker compose -p snake-lab2-test "$@"; }
url="http://127.0.0.1:${SNAKE_PORT:-8080}"
dc up -d --wait --wait-timeout 120
dc ps --format 'table {{.Service}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}'
docker exec "$(dc ps -q backend)" whoami
curl -fsS "$url/api/health"
curl -fsS "$url/" | grep -i '<title>'
echo '--- Isolation ---'
ip=$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$(dc ps -q db)")
dc exec -T backend python -c "import socket; socket.create_connection(('$ip',5432),2).close(); print('backend -> $ip:5432 OK')"
echo "frontend -> $ip:5432"
dc exec -T frontend nc -w 2 backend 5000 </dev/null
echo "frontend -> backend:5000 OK"
if dc exec -T frontend nc -w 2 "$ip" 5432 </dev/null; then
  echo 'Unexpected direct route'; exit 1
else
  echo "TCP connection failed (exit $?)"
fi
echo '--- Persistence ---'
nick="lab2-$(date +%s)"
curl -fsS -H 'Content-Type: application/json' -d "{\"nickname\":\"$nick\",\"score\":9,\"duration_ms\":1800}" "$url/api/scores"
before=$(dc ps -q db)
docker inspect -f '{{range .Mounts}}{{.Name}}{{end}}' "$before"
dc stop db
docker rm "$before"
dc up -d --wait --wait-timeout 90
after=$(dc ps -q db)
echo "DB before=${before:0:12} after=${after:0:12}"
test "$before" != "$after"
curl -fsS "$url/api/scores?nick=$nick" | python3 -c '
import json,sys
row=json.load(sys.stdin)["me"]
assert row["nickname"] == sys.argv[1] and row["score"] == 9
print("After docker rm:", row)' "$nick"
