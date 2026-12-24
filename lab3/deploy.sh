#!/usr/bin/env bash
set -euo pipefail
export SNAKE_PASSWORD=${SNAKE_PASSWORD:-$(openssl rand -hex 24)}
echo "::add-mask::$SNAKE_PASSWORD"
cat > "$RUNNER_TEMP/override.yml" <<'YAML'
services:
  db:
    image: postgres:16.9-alpine
  backend:
    image: ${IMAGE:?}
    environment:
      INSTANCE_ID: ${GITHUB_SHA:?}
  frontend:
    image: nginx:1.28.0-alpine
YAML
stack=(docker compose -f lab2/docker-compose.yml -f "$RUNNER_TEMP/override.yml")
trap '"${stack[@]}" down -v' EXIT
docker pull "$IMAGE"
"${stack[@]}" up -d --no-build --wait --wait-timeout 120
"${stack[@]}" ps
curl -fsS http://127.0.0.1:8080/api/health | tee health.json
jq -e --arg sha "$GITHUB_SHA" '.status=="ok" and .db=="ok" and .instance==$sha' health.json

if [[ ${ROLLBACK_DEMO:-false} == true ]]; then
  bash lab3/rollback.sh "$RUNNER_TEMP/override.yml"
fi
