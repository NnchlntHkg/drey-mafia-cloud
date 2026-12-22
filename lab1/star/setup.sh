#!/bin/bash
# Поднимает одноразовый дырявый сайт для звёздочки. Все "секреты" фейковые.
set -e
cd "$(dirname "$0")"
mkdir -p site/assets site/.git private/public run
echo "<h1>vuln demo</h1><p>Намеренно дырявый nginx (звёздочка лабы 1).</p>" > site/index.html
echo "body{font:14px sans-serif}" > site/assets/style.css
echo "logo placeholder" > private/public/logo.txt
echo "DB_PASSWORD=super_secret_demo   # фейк, лежит на уровень выше публичной папки" > private/secret.env
printf '[core]\n\trepositoryformatversion = 0\n[remote "origin"]\n\turl = https://github.com/example/internal-app.git\n' > site/.git/config
echo 'admin:$apr1$demo$FAKEHASHforshow' > site/.htpasswd
echo "Готово. Запусти: nginx -p \"\$PWD/\" -c nginx/vuln.conf"
