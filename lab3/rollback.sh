#!/usr/bin/env bash
# Только для одноразового стенда CI. БД и nginx продолжают работать.
set -euo pipefail
stack=(docker compose -f lab2/docker-compose.yml -f "$1")
url=http://127.0.0.1:8080/api/health
previous=$IMAGE
broken="$IMAGE-broken"
docker build -t "$broken" - <<DOCKER
FROM $previous
CMD ["python", "-c", "import app; app.DATABASE_URL='host=127.0.0.1 port=1'; app.app.run(host='0.0.0.0',port=5000)"]
DOCKER
IMAGE="$broken" "${stack[@]}" up -d --no-deps --no-build backend
for i in {1..20}; do
  code=$(curl -sS -o broken.json -w '%{http_code}' "$url" || true)
  [[ $code == 503 ]] && break
  sleep 1
done
echo "Broken release: HTTP $code" | tee -a "$GITHUB_STEP_SUMMARY"
cat broken.json | tee -a "$GITHUB_STEP_SUMMARY"
[[ $code == 503 ]]
jq -e '.db=="down" and .status=="degraded"' broken.json

rollback() {
  IMAGE="$previous" "${stack[@]}" up -d --no-deps --no-build --wait --wait-timeout 60 backend
  curl -fsS --retry 5 --retry-connrefused "$url" | tee restored.json
  cat restored.json >> "$GITHUB_STEP_SUMMARY"
  jq -e --arg sha "$GITHUB_SHA" '.db=="ok" and .status=="ok" and .instance==$sha' restored.json
}
start=$(date +%s%3N)
rollback
echo "Rollback: $(( $(date +%s%3N) - start )) ms" | tee -a "$GITHUB_STEP_SUMMARY"
