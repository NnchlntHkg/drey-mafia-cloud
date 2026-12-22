#!/bin/bash
# Проверка лабы 1. Запуск из корня проекта: bash lab1/check.sh
C="curl -s --max-time 5 --cacert lab1/certs/snake.crt"
S=https://snake.local
CODE="-o /dev/null -w %{http_code}"
FAIL=0

read -rsp "Пароль от /admin: " ADMIN_PASS; echo

# check "что проверяем" "ожидаем" "получили"
check() {
  if [ "$2" = "$3" ]; then echo "[OK]   $1: $3"
  else echo "[FAIL] $1: ждали $2, получили $3"; FAIL=1; fi
}

echo "1. Редирект и HTTPS"
check "http отвечает"        301 "$($C $CODE http://snake.local/)"
check "перекидывает на"      "$S/" "$($C -o /dev/null -w '%{redirect_url}' http://snake.local/)"
check "https отвечает"       200 "$($C $CODE $S/)"

echo "2. Балансировка"
for i in 1 2 3 4 5 6; do
  $C $S/api/whoami
done | tee /tmp/whoami.txt
check "разных бэкендов"      2   "$(sort -u /tmp/whoami.txt | wc -l)"

echo "3. alias /docs/"
check "/docs/"               200 "$($C $CODE $S/docs/)"

echo "4. Виртуальные хосты"
check "side.local"           200 "$($C $CODE https://side.local/)"
check "side.local без /api"  404 "$($C $CODE https://side.local/api/whoami)"
check "чужой домен"          000 "$($C $CODE -H 'Host: evil.local' http://localhost/)"

echo "5. Своя 404"
check "код"                  404 "$($C $CODE $S/nope)"
check "страница наша"        1   "$($C $S/nope | grep -c CUSTOM_404)"

echo "6. /admin"
check "без пароля"           401 "$($C $CODE $S/admin/)"
check "с паролем"            200 "$($C $CODE -u "admin:$ADMIN_PASS" $S/admin/)"

echo "7. Лимит запросов: 30 сразу"
sleep 3
for i in $(seq 30); do $C $CODE'\n' $S/api/whoami & done | sort | uniq -c | tee /tmp/limit.txt
check "есть отказы 429"      1   "$(grep -c 429 /tmp/limit.txt)"

echo "8. Падение бэкенда"
read -rp "Останови backend-1 (Ctrl+C в его окне) и нажми Enter "
sleep 3
for i in 1 2 3 4 5 6; do
  $C -o /dev/null -w '%{http_code} %header{x-backend-instance}\n' $S/api/whoami
done | tee /tmp/failover.txt
check "ответов 200 из 6"     6   "$(grep -c '^200' /tmp/failover.txt)"
check "живых бэкендов"       1   "$(sort -u /tmp/failover.txt | wc -l)"

echo
[ $FAIL = 0 ] && echo "Всё работает" || echo "Есть ошибки"
exit $FAIL
