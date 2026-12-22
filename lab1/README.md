# Лаба 1. nginx

nginx стоит перед змейкой из [лабы 0](../lab0/README.md): отдаёт страницу, раздаёт запросы двум бэкендам и держит сайт живым, когда один из них падает.

```
браузер ──▶ nginx :443 ──┬─ /        файлы из app/frontend
                         ├─ /docs/   файлы из lab1/sites/docs
                         ├─ /admin/  по паролю
                         └─ /api/ ──▶ backend-1 :5001 ─┐
                                  └─▶ backend-2 :5002 ─┴─▶ PostgreSQL
```

Весь конфиг: [`nginx/nginx.conf`](nginx/nginx.conf). Проверка всех пунктов: [`check.sh`](check.sh).

Делал в Ubuntu (WSL), база работает в Docker Desktop.

## 1. Фронт и бэк на одном хосте

Начал с самого простого: страницу nginx отдаёт сам, а всё, что начинается с `/api/`, передаёт бэкенду.

```nginx
root  app/frontend;
index index.html;

location /api/ {
    proxy_pass http://127.0.0.1:5001;
}
```

В лабе 0 страницу отдавал Flask. Здесь я это выключил (`SERVE_FRONTEND=0`), теперь он отвечает только на `/api`.

![Змейка через nginx](img/site.png)

В ответе видно обоих: `Server: nginx` принял запрос, `X-Backend-Instance: backend-1` на него ответил.

![Ответ прошёл через nginx](img/proxy.png)

## 2. Балансировка

Запустил вторую копию того же бэкенда на другом порту и объединил их в `upstream`:

```nginx
upstream app_backend {
    server 127.0.0.1:5001;
    server 127.0.0.1:5002;
}
```

В `proxy_pass` теперь стоит `http://app_backend`. По умолчанию nginx раздаёт запросы по кругу, поэтому имена чередуются. База у бэкендов общая, так что рекорды у них одинаковые.

![Бэкенды чередуются](img/balance.png)

## 3. HTTPS и редирект

Сертификат самоподписанный, выпустил его через `openssl` сразу на два имени: `snake.local` и `side.local`. Сами имена прописал в файле `hosts`.

```nginx
server {
    listen 80;
    server_name snake.local side.local;
    return 301 https://$host$request_uri;
}
```

Сервер на 80 порту только отправляет на https, вся работа идёт на 443. Во второй команде сертификат передан через `--cacert`, то есть проверка не отключена.

![301 на http и 200 на https](img/https.png)

Браузер всё равно пишет «Not secure»: он не знает, кто выдал сертификат.

**На чём споткнулся:** путь к сертификату nginx считает от папки конфига, а `root` и `alias` от папки проекта. Поэтому рядом стоят `../certs/snake.crt` и `app/frontend`.

## 4. alias

```nginx
location /docs/ {
    alias lab1/sites/docs/;
}
```

`root` приклеил бы к папке весь адрес и искал `lab1/sites/docs/docs/index.html`. `alias` заменяет `/docs/` на указанную папку.

Слеш нужен и в `location`, и в конце пути. С `location /docs` без слеша через `/docs../` можно было бы выйти на папку выше.

![Документация](img/docs.png)

## 5. Виртуальные хосты

nginx выбирает сайт по имени из запроса. `snake.local` это змейка, `side.local` второй сайт со своей папкой, и про `/api` в нём ничего нет.

Все остальные имена попадают в отдельный сервер, который ничего не отдаёт:

```nginx
server {
    listen 80 default_server;
    listen 443 ssl default_server;
    server_name _;
    ssl_reject_handshake on;
    return 444;
}
```

`444` закрывает соединение без ответа, `ssl_reject_handshake` делает то же для https. Без этого блока чужой домен получил бы первый сайт из конфига.

![Свои домены отвечают, чужой нет](img/vhosts.png)

![Второй сайт](img/side.png)

## 6. Ограничение запросов

```nginx
limit_req_zone $binary_remote_addr zone=api:10m rate=5r/s;
limit_req_status 429;

location /api/ {
    limit_req zone=api burst=10 nodelay;
    proxy_pass http://app_backend;
}
```

С одного IP можно 5 запросов в секунду, и ещё 10 сверху пропускаются как короткий всплеск. Остальным приходит `429`; по умолчанию был бы `503`, как будто сломался сервер.

Отправил 30 запросов одновременно. Прошли 11: один обычный и 10 из `burst`.

![11 прошли, 19 отбиты](img/limit.png)

## 7. Свои страницы ошибок

```nginx
error_page 404             /errors/404.html;
error_page 500 502 503 504 /errors/50x.html;
```

Папка `/errors/` помечена `internal`: эти страницы показывает только сам nginx, открыть их по прямому адресу нельзя.

![Своя 404](img/404.png)

## 8. Пароль на /admin

```nginx
location /admin/ {
    auth_basic           "Admin only";
    auth_basic_user_file .htpasswd;
    alias lab1/sites/admin/;
}
```

В `.htpasswd` лежит логин и хеш пароля, хеш сделал через `openssl passwd -apr1`. Сам файл, как и ключ от сертификата, в репозиторий не попадает.

![Запрос пароля](img/admin-auth.png)

![После входа](img/admin-ok.png)

## 9. Падение бэкенда

Пока живы оба, они отвечают по очереди:

![До падения](img/failover-before.png)

Остановил `backend-1` и сразу повторил запросы. Все шесть вернули `200`, ни одной ошибки:

![Отвечает только backend-2](img/failover.png)

Если nginx не смог подключиться к одному бэкенду, он сам повторяет запрос на другом. После этого упавший бэкенд примерно 10 секунд не получает запросов, потом nginx пробует его снова.

Когда остановлены оба, отвечать некому, и видна страница `5xx`:

![Лежат оба](img/50x.png)

Запустил их обратно, и nginx вернул обоих в работу сам, без перезагрузки:

![Снова отвечают оба](img/recovery.png)

## Проверка

`check.sh` проверяет всё это через `curl`. На последнем шаге он просит остановить один бэкенд.

```
1. Редирект и HTTPS
[OK]   http отвечает: 301
[OK]   перекидывает на: https://snake.local/
[OK]   https отвечает: 200
2. Балансировка
{"instance":"backend-2"}
{"instance":"backend-1"}
{"instance":"backend-2"}
{"instance":"backend-1"}
{"instance":"backend-2"}
{"instance":"backend-1"}
[OK]   разных бэкендов: 2
3. alias /docs/
[OK]   /docs/: 200
4. Виртуальные хосты
[OK]   side.local: 200
[OK]   side.local без /api: 404
[OK]   чужой домен: 000
5. Своя 404
[OK]   код: 404
[OK]   страница наша: 1
6. /admin
[OK]   без пароля: 401
[OK]   с паролем: 200
7. Лимит запросов: 30 сразу
     11 200
     19 429
[OK]   есть отказы 429: 1
8. Падение бэкенда
Останови backend-1 (Ctrl+C в его окне) и нажми Enter
200 backend-2
200 backend-2
200 backend-2
200 backend-2
200 backend-2
200 backend-2
[OK]   ответов 200 из 6: 6
[OK]   живых бэкендов: 1

Всё работает
```

`000` у чужого домена означает, что сервер ничего не ответил.

![Вывод check.sh](img/check.png)

## Что пошло не так

**Ubuntu не могла скачать nginx.** `apt` писал `Temporary failure resolving`, хотя `ping 1.1.1.1` проходил. Не работал DNS внутри WSL, мешал VPN. Выключил его на время установки.

**Консоль попыталась запустить сертификат.** Длинная команда при вставке разорвалась на две строки, вторая начиналась с `lab1/certs/snake.crt`, и bash стал выполнять файл построчно. Вынес длинные куски в переменные.

## Как запустить

База поднимается так же, как в [лабе 0](../lab0/README.md). Остальное в Ubuntu, из корня проекта:

```bash
sudo apt install -y nginx python3-venv
sudo systemctl disable --now nginx
python3 -m venv ~/venv
~/venv/bin/pip install -r app/backend/requirements.txt
echo "127.0.0.1 snake.local side.local" | sudo tee -a /etc/hosts
```

Сертификат и пароль для `/admin`:

```bash
mkdir -p lab1/certs
openssl req -x509 -nodes -newkey rsa:2048 -days 365 \
  -keyout lab1/certs/snake.key -out lab1/certs/snake.crt \
  -subj "/CN=snake.local" -addext "subjectAltName=DNS:snake.local,DNS:side.local"
echo "admin:$(openssl passwd -apr1)" > lab1/nginx/.htpasswd
```

Бэкенды, каждый в своём окне:

```bash
INSTANCE_ID=backend-1 PORT=5001 SERVE_FRONTEND=0 ~/venv/bin/python app/backend/app.py
INSTANCE_ID=backend-2 PORT=5002 SERVE_FRONTEND=0 ~/venv/bin/python app/backend/app.py
```

nginx и проверка:

```bash
sudo nginx -p "$PWD/" -c lab1/nginx/nginx.conf
bash lab1/check.sh
```

Чтобы открыть сайт в браузере Windows, ту же строку с именами нужно добавить в `C:\Windows\System32\drivers\etc\hosts`.
