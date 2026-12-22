"""
snake — бэкенд таблицы рекордов для браузерной змейки.

Маленький Flask-сервис: хранит результаты партий в PostgreSQL.
Каждый ответ помечен идентификатором инстанса (INSTANCE_ID) — в заголовке
X-Backend-Instance и в теле JSON. Это нужно для Лабы 1: видно, на какую
копию бэкенда nginx отправил запрос.
"""
import os
import re
import socket
import time

import psycopg
from psycopg.rows import dict_row
from flask import Flask, jsonify, request, send_from_directory

# 127.0.0.1, а не localhost: на Windows "localhost" сначала резолвится в IPv6 (::1),
# а Postgres в Docker слушает только IPv4 — каждое подключение ждало ~1 с таймаута.
DATABASE_URL = os.getenv(
    "DATABASE_URL", "postgresql://snake:snake@127.0.0.1:5432/snake"
)
INSTANCE_ID = os.getenv("INSTANCE_ID", socket.gethostname())
PORT = int(os.getenv("PORT", "5000"))
# В Лабе 0 бэкенд сам отдаёт фронт, чтобы всё открывалось одной ссылкой.
# В Лабе 1 статику отдаёт nginx, и эту опцию выключаем.
SERVE_FRONTEND = os.getenv("SERVE_FRONTEND", "1") == "1"
FRONTEND_DIR = os.getenv(
    "FRONTEND_DIR",
    os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "frontend"),
)

# --- Простая защита от накрутки ---
# Змейка на фронте делает шаг раз в TICK_MIN_MS (быстрее не бывает),
# а за одну еду нужно сделать хотя бы один шаг. Значит, за duration_ms
# нельзя честно набрать больше duration_ms / TICK_MIN_MS очков.
TICK_MIN_MS = 60
MAX_SCORE = 20 * 20 - 3              # поле 20x20 минус стартовая длина змейки: больше не съесть
NICK_RE = re.compile(r"^[\w\- .]{1,20}$", re.UNICODE)

app = Flask(__name__)
app.json.ensure_ascii = False  # кириллица в ответах без \uXXXX


def get_conn():
    return psycopg.connect(DATABASE_URL, row_factory=dict_row, connect_timeout=3)


def init_db(retries: int = 15, delay: float = 2.0) -> None:
    """Создаёт таблицу, если её нет. Ждёт, пока поднимется база."""
    for attempt in range(1, retries + 1):
        try:
            with get_conn() as conn:
                conn.execute(
                    """
                    CREATE TABLE IF NOT EXISTS scores (
                        id          SERIAL PRIMARY KEY,
                        nickname    VARCHAR(20) NOT NULL,
                        score       INTEGER     NOT NULL CHECK (score >= 0),
                        duration_ms INTEGER     NOT NULL CHECK (duration_ms >= 0),
                        created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
                    )
                    """
                )
                conn.execute(
                    "CREATE INDEX IF NOT EXISTS scores_score_idx ON scores (score DESC)"
                )
            print(f"[{INSTANCE_ID}] база готова", flush=True)
            return
        except psycopg.OperationalError as e:
            print(f"[{INSTANCE_ID}] база недоступна ({attempt}/{retries}): {e}", flush=True)
            time.sleep(delay)
    raise SystemExit("Не дождались базу данных")


@app.after_request
def tag_instance(resp):
    resp.headers["X-Backend-Instance"] = INSTANCE_ID
    return resp


@app.get("/api/health")
def health():
    try:
        with get_conn() as conn:
            conn.execute("SELECT 1")
        db = "ok"
    except psycopg.OperationalError:
        db = "down"
    code = 200 if db == "ok" else 503
    return jsonify(status="ok" if db == "ok" else "degraded", db=db, instance=INSTANCE_ID), code


@app.get("/api/whoami")
def whoami():
    return jsonify(instance=INSTANCE_ID)


@app.get("/api/scores")
def leaderboard():
    """Топ-10 (лучший результат каждого ника).

    Если передан ?nick=..., дополнительно возвращаем место этого игрока
    в общем рейтинге — чтобы показать «ты на N месте», даже если он не в топ-10.
    """
    nick = request.args.get("nick", "").strip()
    with get_conn() as conn:
        # Лучший результат каждого ника; при равенстве выше тот, кто набрал раньше
        ranked = conn.execute(
            """
            WITH best AS (
                SELECT DISTINCT ON (nickname) nickname, score, created_at
                FROM scores
                ORDER BY nickname, score DESC, created_at ASC
            )
            SELECT nickname, score, created_at,
                   ROW_NUMBER() OVER (ORDER BY score DESC, created_at ASC) AS place
            FROM best
            ORDER BY place
            """
        ).fetchall()

    def pub(r):
        return {"place": r["place"], "nickname": r["nickname"], "score": r["score"]}

    me = next((pub(r) for r in ranked if nick and r["nickname"] == nick), None)
    return jsonify(instance=INSTANCE_ID, top=[pub(r) for r in ranked[:10]], me=me)


@app.post("/api/scores")
def submit_score():
    data = request.get_json(silent=True) or {}
    nickname = str(data.get("nickname", "")).strip()
    try:
        score = int(data.get("score"))
        duration_ms = int(data.get("duration_ms"))
    except (TypeError, ValueError):
        return jsonify(error="score и duration_ms должны быть числами"), 400

    if not NICK_RE.match(nickname):
        return jsonify(error="ник: 1–20 символов, буквы, цифры, пробел, . _ -"), 400
    if score < 1 or duration_ms < 0:
        return jsonify(error="очки должны быть от 1, а время — не отрицательным"), 400
    if score > MAX_SCORE or score > duration_ms // TICK_MIN_MS:
        return jsonify(error="результат не похож на настоящий"), 422

    with get_conn() as conn:
        row = conn.execute(
            "INSERT INTO scores (nickname, score, duration_ms) VALUES (%s, %s, %s) "
            "RETURNING id, nickname, score, duration_ms, created_at",
            (nickname, score, duration_ms),
        ).fetchone()
    row["created_at"] = row["created_at"].isoformat()
    return jsonify(instance=INSTANCE_ID, saved=row), 201


if SERVE_FRONTEND:
    @app.get("/")
    def index():
        return send_from_directory(FRONTEND_DIR, "index.html")

    @app.get("/<path:path>")
    def static_files(path):
        return send_from_directory(FRONTEND_DIR, path)


if __name__ == "__main__":
    init_db()
    app.run(host="0.0.0.0", port=PORT)
