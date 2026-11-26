# -*- coding: utf-8 -*-
"""数据库连接：统一从这里取连接，避免每个路由各写一份配置。"""
import os
import pymysql
from pymysql.cursors import DictCursor

DB_CONF = dict(
    host=os.environ.get("HERBRX_HOST", "127.0.0.1"),
    port=int(os.environ.get("HERBRX_PORT", 3306)),
    user=os.environ.get("HERBRX_USER", "root"),
    password=os.environ.get("HERBRX_PASSWORD", "123456"),
    database=os.environ.get("HERBRX_DB", "herb_rx"),
    charset="utf8mb4",
    cursorclass=DictCursor,
    autocommit=True,
)


def get_conn():
    return pymysql.connect(**DB_CONF)


def query(sql, args=None):
    with get_conn() as conn, conn.cursor() as cur:
        cur.execute(sql, args or ())
        return cur.fetchall()


def query_one(sql, args=None):
    rows = query(sql, args)
    return rows[0] if rows else None


def execute(sql, args=None):
    """写操作用它；触发器 SIGNAL 出来的 45000 错误会带中文原文抛上来。"""
    with get_conn() as conn, conn.cursor() as cur:
        cur.execute(sql, args or ())
        return cur.lastrowid


def call(sql, args=None):
    with get_conn() as conn, conn.cursor() as cur:
        cur.callproc(sql, args or ())
        return True
