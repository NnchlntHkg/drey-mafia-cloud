#!/usr/bin/env bash
# Меняем строку в копии контекста, исходники не трогаем.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp ../app/backend/{app.py,requirements.txt,.dockerignore} "$work/"
build() {
  local file=Dockerfile
  if [[ $1 == bad ]]; then file=Dockerfile.bad; fi
  docker build --progress=plain -t "snake-$1:lab2" -f "$file" "$work" >"$work/$1.log" 2>&1 || {
    tail -30 "$work/$1.log"; return 1
  }
}
for variant in bad good; do
  echo "Warm up: $variant"
  build "$variant"
done
printf '\n# benchmark %s\n' "$(date +%s)" >> "$work/app.py"
for variant in bad good; do
  echo "Rebuild: $variant"
  { time -p build "$variant"; } 2>&1
  grep -E 'RUN .*pip|CACHED' "$work/$variant.log" | cut -c1-90 || true
  docker image inspect "snake-$variant:lab2" --format 'size={{.Size}} bytes'
  docker run --rm "snake-$variant:lab2" whoami
done
