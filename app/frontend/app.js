// snake — игра целиком на фронте, бэкенд только хранит рекорды.
// В бэкенд ходим по относительному пути /api: в Лабе 0 его обслуживает Flask,
// в Лабе 1 — nginx проксирует на upstream из двух бэкендов.
const API = "/api";

// ---------- Настройки игры ----------
const GRID = 20;            // поле 20x20 клеток
const CELL = 20;            // рисуем в координатах 400x400, а масштаб подгоняем под экран
const START_SPEED = 140;    // мс на шаг в начале
const MIN_SPEED = 60;       // быстрее не ускоряемся (бэкенд знает это число)
const SPEED_STEP = 4;       // ускорение за каждую еду

const canvas = document.getElementById("canvas");
const ctx = canvas.getContext("2d");
const $ = (id) => document.getElementById(id);

let snake, dir, nextDir, food, score, speed, timer, startedAt, state = "idle";
let best = 0;
let lastDuration = 0;
let myNick = "";

// Цвета берём из CSS-переменных, чтобы canvas следовал светлой/тёмной теме
let colors = {};
function readColors() {
  const css = getComputedStyle(document.documentElement);
  for (const k of ["bg", "fg", "cell", "accent", "muted"])
    colors[k] = css.getPropertyValue(`--${k}`).trim();
}
readColors();

// Канвас растягивается CSS'ом; чтобы картинка не мылилась, подгоняем
// его реальное разрешение под размер на экране и плотность пикселей.
function resize() {
  const size = canvas.getBoundingClientRect().width;
  const dpr = window.devicePixelRatio || 1;
  canvas.width = canvas.height = Math.round(size * dpr);
  const k = canvas.width / (GRID * CELL);
  ctx.setTransform(k, 0, 0, k, 0, 0);
  if (snake) draw();
}
window.addEventListener("resize", resize);
resize();

matchMedia("(prefers-color-scheme: dark)").addEventListener("change", () => { readColors(); draw(); });

// Ник и личный рекорд помним в браузере (если хранилище доступно)
try {
  myNick = localStorage.getItem("snake-nick") || "";
  $("nickname").value = myNick;
  best = Number(localStorage.getItem("snake-best")) || 0;
} catch (_) {}
$("best").textContent = best;

// ---------- Игровая логика ----------
function reset() {
  snake = [{ x: 9, y: 10 }, { x: 8, y: 10 }, { x: 7, y: 10 }];
  dir = { x: 1, y: 0 };
  nextDir = dir;
  score = 0;
  speed = START_SPEED;
  placeFood();
  $("score").textContent = 0;
}

function placeFood() {
  const free = [];
  for (let x = 0; x < GRID; x++)
    for (let y = 0; y < GRID; y++)
      if (!snake.some((s) => s.x === x && s.y === y)) free.push({ x, y });
  food = free[Math.floor(Math.random() * free.length)];
}

function step() {
  dir = nextDir;
  const head = { x: snake[0].x + dir.x, y: snake[0].y + dir.y };

  const hitWall = head.x < 0 || head.y < 0 || head.x >= GRID || head.y >= GRID;
  const hitSelf = snake.some((s) => s.x === head.x && s.y === head.y);
  if (hitWall || hitSelf) return gameOver();

  snake.unshift(head);
  if (head.x === food.x && head.y === food.y) {
    score++;
    $("score").textContent = score;
    speed = Math.max(MIN_SPEED, speed - SPEED_STEP);
    placeFood();
  } else {
    snake.pop();
  }
  draw();
  timer = setTimeout(step, speed);
}

function roundRect(x, y, w, h, r) {
  ctx.beginPath();
  ctx.moveTo(x + r, y);
  ctx.arcTo(x + w, y, x + w, y + h, r);
  ctx.arcTo(x + w, y + h, x, y + h, r);
  ctx.arcTo(x, y + h, x, y, r);
  ctx.arcTo(x, y, x + w, y, r);
  ctx.fill();
}

function draw() {
  ctx.fillStyle = colors.bg;
  ctx.fillRect(0, 0, GRID * CELL, GRID * CELL);

  // едва заметная точечная сетка
  ctx.fillStyle = colors.cell;
  for (let x = 0; x < GRID; x++)
    for (let y = 0; y < GRID; y++)
      ctx.fillRect(x * CELL + CELL / 2 - 1, y * CELL + CELL / 2 - 1, 2, 2);

  if (food) {
    ctx.fillStyle = colors.accent;
    ctx.beginPath();
    ctx.arc(food.x * CELL + CELL / 2, food.y * CELL + CELL / 2, CELL / 2 - 4, 0, Math.PI * 2);
    ctx.fill();
  }

  if (snake) {
    snake.forEach((s, i) => {
      ctx.globalAlpha = i === 0 ? 1 : 1 - (i / snake.length) * 0.5;
      ctx.fillStyle = colors.fg;
      roundRect(s.x * CELL + 2, s.y * CELL + 2, CELL - 4, CELL - 4, 4);
    });
    ctx.globalAlpha = 1;
  }
}

function setDir(x, y) {
  if (dir.x === -x && dir.y === -y) return;   // нельзя развернуться в себя
  nextDir = { x, y };
}

// ---------- Экраны ----------
function show(screen) {
  $("overlay").hidden = screen === null;
  for (const id of ["start-screen", "over-screen", "pause-screen"])
    $(id).hidden = id !== screen;
}

function start() {
  reset();
  draw();
  show(null);
  state = "playing";
  startedAt = performance.now();
  timer = setTimeout(step, speed);
}

function togglePause() {
  if (state === "playing") {
    clearTimeout(timer);
    state = "paused";
    show("pause-screen");
  } else if (state === "paused") {
    state = "playing";
    show(null);
    timer = setTimeout(step, speed);
  }
}

function gameOver() {
  clearTimeout(timer);
  state = "over";
  lastDuration = Math.round(performance.now() - startedAt);
  if (score > best) {
    best = score;
    $("best").textContent = best;
    try { localStorage.setItem("snake-best", best); } catch (_) {}
  }
  $("final-score").textContent = score;
  $("save-form").hidden = score === 0;
  $("save-msg").textContent = score === 0 ? "ноль не сохраняем" : "";
  show("over-screen");
  if (score > 0) $("nickname").focus();
}

// ---------- Управление ----------
const KEYS = {
  ArrowUp: [0, -1], KeyW: [0, -1],
  ArrowDown: [0, 1], KeyS: [0, 1],
  ArrowLeft: [-1, 0], KeyA: [-1, 0],
  ArrowRight: [1, 0], KeyD: [1, 0],
};

document.addEventListener("keydown", (e) => {
  if (e.target.tagName === "INPUT") return;
  if (e.code === "Space") {
    e.preventDefault();
    if (state === "idle" || state === "over") start();
    else togglePause();
    return;
  }
  if (KEYS[e.code] && state === "playing") {
    e.preventDefault();
    setDir(...KEYS[e.code]);
  }
});

document.querySelectorAll(".touch button").forEach((b) => {
  const d = { up: [0, -1], down: [0, 1], left: [-1, 0], right: [1, 0] }[b.dataset.dir];
  b.addEventListener("click", () => state === "playing" && setDir(...d));
});

$("start-btn").addEventListener("click", start);
$("again-btn").addEventListener("click", start);

// ---------- Работа с бэкендом ----------
function showError(msg) {
  $("error").textContent = msg;
  $("error").hidden = !msg;
}

function row(r, isMe) {
  const li = document.createElement("li");
  if (isMe) li.className = "me";
  const place = document.createElement("i");
  place.textContent = r.place;
  const nick = document.createElement("span");
  nick.textContent = r.nickname;
  const val = document.createElement("strong");
  val.textContent = r.score;
  li.append(place, nick, val);
  return li;
}

async function loadBoard() {
  try {
    const q = myNick ? `?nick=${encodeURIComponent(myNick)}` : "";
    const res = await fetch(`${API}/scores${q}`);
    if (!res.ok) throw new Error(`HTTP ${res.status}`);
    const data = await res.json();
    $("instance").textContent = data.instance;

    const list = $("top");
    list.innerHTML = "";
    if (!data.top.length) list.innerHTML = '<li class="muted">пока пусто — будь первым</li>';
    for (const r of data.top) list.append(row(r, r.nickname === myNick));

    // Не попал в топ-10 — показываем своё место отдельной строкой
    const me = $("me");
    me.innerHTML = "";
    me.hidden = !(data.me && data.me.place > 10);
    if (!me.hidden) {
      const ol = document.createElement("ol");
      ol.append(row(data.me, true));
      me.append(ol);
    }
    showError("");
  } catch (e) {
    showError(`таблица недоступна: ${e.message}`);
  }
}

$("save-form").addEventListener("submit", async (e) => {
  e.preventDefault();
  const nickname = $("nickname").value.trim();
  myNick = nickname;
  try { localStorage.setItem("snake-nick", nickname); } catch (_) {}
  try {
    const res = await fetch(`${API}/scores`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ nickname, score, duration_ms: lastDuration }),
    });
    const data = await res.json().catch(() => ({}));
    if (!res.ok) throw new Error(data.error || `HTTP ${res.status}`);
    $("save-msg").textContent = "сохранено";
    $("save-form").hidden = true;
    loadBoard();
  } catch (err) {
    $("save-msg").textContent = err.message;
  }
});

// ---------- Старт ----------
reset();
draw();
show("start-screen");
loadBoard();
setInterval(() => state !== "playing" && loadBoard(), 10000);  // обновляем таблицу, пока не играем
