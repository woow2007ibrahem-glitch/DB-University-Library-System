"""Database layer: one PyMySQL connection per request, parameterised queries only."""
import pymysql
import pymysql.cursors
from flask import g

import config


def get_db():
    """Open (once per request) and return the MySQL connection."""
    if "db" not in g:
        g.db = pymysql.connect(
            host=config.DB_HOST,
            port=config.DB_PORT,
            user=config.DB_USER,
            password=config.DB_PASSWORD,
            database=config.DB_NAME,
            charset="utf8mb4",
            cursorclass=pymysql.cursors.DictCursor,
            autocommit=False,
        )
    return g.db


def close_db(_exc=None):
    db = g.pop("db", None)
    if db is not None:
        db.close()


def query_all(sql, args=None):
    """SELECT many rows -> list of dicts."""
    with get_db().cursor() as cur:
        cur.execute(sql, args or ())
        return cur.fetchall()


def query_one(sql, args=None):
    """SELECT one row -> dict or None."""
    with get_db().cursor() as cur:
        cur.execute(sql, args or ())
        return cur.fetchone()


def execute(sql, args=None):
    """INSERT / UPDATE / DELETE. Commits on success, rolls back and re-raises on error.
    Returns (last_insert_id, affected_rows)."""
    db = get_db()
    try:
        with db.cursor() as cur:
            cur.execute(sql, args or ())
            result = (cur.lastrowid, cur.rowcount)
        db.commit()
        return result
    except Exception:
        db.rollback()
        raise
