"""KubeClaw — minimal Flask entrypoint.

DB(pgvector+PostGIS)와 Redis 연결을 헬스체크에 포함하여,
Helm `/` probe가 실제 의존성 가용성까지 확인하도록 한다.
"""
from __future__ import annotations

import os

import psycopg
import redis
from flask import Flask, jsonify

app = Flask(__name__)


def _db_url() -> str:
    return (
        f"host={os.environ['DB_HOST']} "
        f"port={os.environ.get('DB_PORT', '5432')} "
        f"dbname={os.environ['DB_NAME']} "
        f"user={os.environ['DB_USER']} "
        f"password={os.environ['DB_PASSWORD']}"
    )


@app.route("/")
def health():
    checks: dict[str, str] = {}
    try:
        with psycopg.connect(_db_url(), connect_timeout=2) as conn:
            with conn.cursor() as cur:
                cur.execute("SELECT 1")
                cur.fetchone()
        checks["db"] = "ok"
    except Exception as exc:  # noqa: BLE001 — health endpoint은 모든 예외 보고
        checks["db"] = f"error: {exc.__class__.__name__}"

    try:
        r = redis.Redis(
            host=os.environ["REDIS_HOST"],
            port=int(os.environ.get("REDIS_PORT", "6379")),
            socket_connect_timeout=2,
        )
        r.ping()
        checks["redis"] = "ok"
    except Exception as exc:  # noqa: BLE001
        checks["redis"] = f"error: {exc.__class__.__name__}"

    status = 200 if all(v == "ok" for v in checks.values()) else 503
    return jsonify({"service": "kubeclaw", "checks": checks}), status


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.environ.get("APP_PORT", "5000")))
