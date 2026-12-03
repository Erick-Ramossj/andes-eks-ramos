"""API de productos de Andes Market (AP7).

Endpoints de negocio : GET /api/products , POST /api/products
Endpoints operativos : /api/health (liveness), /api/ready (readiness),
                       /api/burn (consumo de CPU acotado, solo para la prueba del HPA)
"""
import math
import os
import time

import psycopg2
from flask import Flask, jsonify, request

APP_VERSION = os.getenv("APP_VERSION", "dev")

DB_CONFIG = {
    "host": os.getenv("DB_HOST", "db"),
    "port": int(os.getenv("DB_PORT", "5432")),
    "dbname": os.getenv("DB_NAME", "andes"),
    "user": os.getenv("DB_USER", "andes"),
    "password": os.getenv("DB_PASSWORD", ""),
    "connect_timeout": 3,
}

SCHEMA = """
CREATE TABLE IF NOT EXISTS products (
    id         SERIAL PRIMARY KEY,
    name       VARCHAR(120) NOT NULL,
    price      NUMERIC(10, 2) NOT NULL CHECK (price >= 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
"""

app = Flask(__name__)
_schema_ready = False


def get_conn():
    """Abre una conexión y garantiza que la tabla exista (idempotente)."""
    global _schema_ready
    conn = psycopg2.connect(**DB_CONFIG)
    if not _schema_ready:
        with conn, conn.cursor() as cur:
            cur.execute(SCHEMA)
        _schema_ready = True
    return conn


@app.after_request
def add_version_header(resp):
    resp.headers["X-Api-Version"] = APP_VERSION
    return resp


@app.get("/api/health")
def health():
    # Liveness: el proceso responde. NO consulta la base de datos a propósito:
    # si la BD cae, reiniciar la API no la arregla.
    return jsonify(status="ok", version=APP_VERSION)


@app.get("/api/ready")
def ready():
    # Readiness: solo recibe tráfico si puede hablar con la base de datos.
    try:
        conn = get_conn()
        with conn, conn.cursor() as cur:
            cur.execute("SELECT 1")
        conn.close()
        return jsonify(status="ready", version=APP_VERSION)
    except Exception as exc:  # noqa: BLE001
        return jsonify(status="not-ready", error=str(exc)), 503


@app.get("/api/products")
def list_products():
    conn = get_conn()
    try:
        with conn, conn.cursor() as cur:
            cur.execute(
                "SELECT id, name, price, created_at FROM products ORDER BY id DESC LIMIT 100"
            )
            rows = cur.fetchall()
    finally:
        conn.close()
    items = [
        {"id": r[0], "name": r[1], "price": float(r[2]), "created_at": r[3].isoformat()}
        for r in rows
    ]
    return jsonify(version=APP_VERSION, count=len(items), items=items)


@app.post("/api/products")
def create_product():
    data = request.get_json(silent=True) or {}
    name = str(data.get("name", "")).strip()
    try:
        price = float(data.get("price"))
    except (TypeError, ValueError):
        return jsonify(error="price debe ser numérico"), 400
    if not name or len(name) > 120:
        return jsonify(error="name es obligatorio (máx. 120 caracteres)"), 400
    if price < 0 or math.isnan(price):
        return jsonify(error="price debe ser >= 0"), 400

    conn = get_conn()
    try:
        with conn, conn.cursor() as cur:
            cur.execute(
                "INSERT INTO products (name, price) VALUES (%s, %s) "
                "RETURNING id, name, price, created_at",
                (name, price),
            )
            r = cur.fetchone()
    finally:
        conn.close()
    return (
        jsonify(
            version=APP_VERSION,
            id=r[0],
            name=r[1],
            price=float(r[2]),
            created_at=r[3].isoformat(),
        ),
        201,
    )


@app.get("/api/burn")
def burn():
    """Consume CPU unos milisegundos (máx. 200) para generar carga medible en el HPA."""
    try:
        ms = min(max(int(request.args.get("ms", "30")), 1), 200)
    except ValueError:
        ms = 30
    end = time.perf_counter() + ms / 1000
    n = 0
    while time.perf_counter() < end:
        n += math.sqrt(n + 1)
    return jsonify(version=APP_VERSION, burned_ms=ms)


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=8000)
# demo 1796266294
