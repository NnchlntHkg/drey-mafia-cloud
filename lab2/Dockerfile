FROM python:3.13.7-slim-bookworm AS builder
WORKDIR /build
COPY requirements.txt .
RUN python -m venv /opt/venv && /opt/venv/bin/pip install --no-cache-dir -r requirements.txt

FROM python:3.13.7-slim-bookworm
ENV PATH="/opt/venv/bin:$PATH" PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 SERVE_FRONTEND=0
RUN useradd --system --uid 10001 --no-create-home --shell /usr/sbin/nologin snake
WORKDIR /srv
COPY --from=builder /opt/venv /opt/venv
COPY app.py .
USER snake
EXPOSE 5000
HEALTHCHECK --interval=5s --timeout=4s --start-period=10s --retries=3 \
    CMD ["python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:5000/api/health', timeout=3).close()"]
CMD ["python", "app.py"]
