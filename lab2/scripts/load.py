"""Нагрузка на чтение таблицы рекордов через nginx. Только localhost."""
import http.client
import json
import os
import sys
import time
from collections import Counter
from concurrent.futures import ThreadPoolExecutor

port = int(os.getenv("SNAKE_PORT", "8080"))
seconds = int(sys.argv[1]) if len(sys.argv) > 1 else 15
workers = 12
deadline = time.monotonic() + seconds


def reader(_):
    counts = Counter()
    conn = http.client.HTTPConnection("127.0.0.1", port, timeout=5)
    while time.monotonic() < deadline:
        try:
            conn.request("GET", "/api/scores")
            response = conn.getresponse()
            body = response.read()
            if response.status == 200 and isinstance(json.loads(body)["top"], list):
                counts["ok"] += 1
            else:
                counts[str(response.status)] += 1
                time.sleep(0.05)
        except (OSError, http.client.HTTPException, ValueError, KeyError) as err:
            counts[type(err).__name__] += 1
            conn.close()
            time.sleep(0.05)
    conn.close()
    return counts


with ThreadPoolExecutor(max_workers=workers) as pool:
    total = sum(pool.map(reader, range(workers)), Counter())
print(f"GET /api/scores | workers={workers} | {seconds}s | {dict(total)}")
sys.exit(0 if total["ok"] and len(total) == 1 else 1)
