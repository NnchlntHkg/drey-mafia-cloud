# Лаба 0 — свой сервис

## Что за сервис

**snake** — браузерная змейка с общей таблицей рекордов. Играешь, после game over вписываешь ник, и результат уходит в PostgreSQL. Рядом с полем висит общий топ-10. Твой ник в нём подсвечен, а если ты ниже десятого места, под таблицей отдельной строкой показано твоё место.

Дизайн минималистичный: монохром, один акцентный цвет (еда), светлая и тёмная тема подстраиваются под настройку системы.

Код сервиса лежит в [`app/`](../app), а не в `lab0/`, потому что его же будем использовать в лабах 1–3.

```
app/
├── backend/              # Flask (Python): API таблицы рекордов
│   ├── app.py
│   └── requirements.txt
├── frontend/             # статика: сама игра на canvas + таблица рекордов
│   ├── index.html
│   ├── app.js
│   └── style.css
├── docker-compose.db.yml # PostgreSQL отдельным сервисом
└── .env.example
```

## Из чего состоит и как части общаются

```
 браузер ──HTTP──▶ бэкенд (Flask, :5000) ──TCP 5432──▶ PostgreSQL (контейнер snake-db)
   │                  ▲
   └── fetch('/api/scores')
```

| Часть | Что делает |
|---|---|
| **Фронтенд** (`app/frontend`) | Вся игра работает в браузере на `<canvas>`, сервер в игровом процессе не участвует. После game over JS делает `POST /api/scores` с ником, очками и длительностью партии, а таблицу рекордов берёт через `GET /api/scores` (и обновляет каждые 10 с). Ник браузер запоминает в localStorage и передаёт как `?nick=`, чтобы подсветить тебя в таблице. Путь `/api` относительный, поэтому без правок работает и через Flask (лаба 0), и через nginx (лаба 1). |
| **Бэкенд** (`app/backend/app.py`) | Flask. На старте ждёт базу (до 15 попыток) и создаёт таблицу. Эндпоинты: `POST /api/scores` пишет партию в БД, `GET /api/scores?nick=...` читает топ-10 и место конкретного игрока, `GET /api/health` проверяет живость вместе с базой, `GET /api/whoami` отдаёт имя инстанса. В лабе 0 он же отдаёт статику фронта, чтобы всё открывалось одной ссылкой. |
| **База** | PostgreSQL 16 в отдельном контейнере, данные в именованном томе `snake-pgdata`. Не SQLite-файл, а настоящий сетевой сервис: бэкенд подключается к нему по `DATABASE_URL`. |

Каждый ответ бэкенда помечен заголовком `X-Backend-Instance` и полем `instance` в JSON, а внизу страницы видно, какой бэкенд отдал таблицу. В лабе 0 это просто красиво, в лабе 1 по этому видно балансировку.

### Что лежит в базе

Одна таблица, одна строка на каждую сохранённую партию:

```sql
CREATE TABLE scores (
    id          SERIAL PRIMARY KEY,
    nickname    VARCHAR(20) NOT NULL,
    score       INTEGER     NOT NULL CHECK (score >= 0),
    duration_ms INTEGER     NOT NULL CHECK (duration_ms >= 0),
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
```

Рейтинг собирается запросом с `DISTINCT ON (nickname)` (лучший результат каждого игрока, без повторов одного ника) и оконной функцией `ROW_NUMBER()`, которая проставляет места. При равных очках выше тот, кто набрал их раньше.

### Простая защита от накрутки

Раз очки отправляет браузер, рекорд можно подделать обычным curl'ом. Поэтому бэкенд делает базовые проверки:
- ник от 1 до 20 символов, только буквы, цифры, пробел и `._-` (никаких `<script>`);
- очков минимум 1 и максимум 397: на поле 400 клеток, 3 из них змейка занимает на старте;
- очков не больше, чем `duration_ms / 60`. Змейка не ходит быстрее одного шага в 60 мс, а на одну еду нужен хотя бы один шаг. Так 500 очков за 3 секунды получают `422`.

Это не настоящий античит: честнее было бы гонять игру на сервере. Для лабы такого достаточно, и это хорошая иллюстрация того, что клиенту доверять нельзя.

## Как запустить

Нужны Python 3.10+ и Docker (только для базы).

**Windows (cmd):**
```
git clone https://github.com/NnchlntHkg/drey-mafia-cloud
cd drey-mafia-cloud
copy app\.env.example app\.env
docker compose -f app\docker-compose.db.yml up -d
python -m venv .venv
.venv\Scripts\activate
pip install -r app\backend\requirements.txt
python app\backend\app.py
```

**Linux / macOS / WSL:**
```bash
git clone https://github.com/NnchlntHkg/drey-mafia-cloud
cd drey-mafia-cloud
cp app/.env.example app/.env
docker compose -f app/docker-compose.db.yml up -d
python3 -m venv .venv && source .venv/bin/activate
pip install -r app/backend/requirements.txt
python app/backend/app.py
```

Перед `docker compose` должен быть запущен Docker Desktop: на этом мы и споткнулись в первый раз. Порядок важен: сначала база, потом бэкенд, иначе бэкенд подождёт ~30 с и выйдет с ошибкой «Не дождались базу данных».

Открыть http://localhost:5000.

## Проверка работоспособности

1. Открыть http://localhost:5000, сыграть пару партий и сохранить результаты под ником.
2. Перезагрузить страницу (F5): рекорды на месте в топ-10.
3. Посмотреть прямо в базе:

```
docker exec -it snake-db psql -U snake -c "SELECT * FROM scores;"
```

И через curl (на Windows кавычки в JSON нужно экранировать, проще проверить из WSL или Git Bash):

```bash
curl -s localhost:5000/api/health
# {"db":"ok","instance":"...","status":"ok"}

curl -s -X POST localhost:5000/api/scores \
     -H 'Content-Type: application/json' \
     -d '{"nickname":"тест","score":12,"duration_ms":40000}'

curl -s localhost:5000/api/scores

# попытка накрутки -> 422
curl -s -X POST localhost:5000/api/scores \
     -H 'Content-Type: application/json' \
     -d '{"nickname":"читер","score":500,"duration_ms":3000}'
```

Время в `created_at` база хранит в UTC, поэтому в выводе `psql` оно на 3 часа меньше московского.

## Скриншоты

Игра в процессе:
![](img/game.jpg)

Game over и сохранение рекорда:
![](img/saved.jpg)

После перезагрузки страницы рекорды на месте:
![](img/after-reload.jpg)

Записи в базе. У Миши две партии, а в топе он один, со своим лучшим результатом:
![](img/db.jpg)