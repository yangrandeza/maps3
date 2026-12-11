"""SQLite disk cache for tiles and JSON responses. Author: yangrandeza. MIT License."""

from __future__ import annotations

import json
import os
import sqlite3
import threading
import time


class DiskCache:
    def __init__(self, path: str, max_bytes: int) -> None:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        self.max_bytes = max(1, int(max_bytes))
        self._tick = 0
        self._lock = threading.Lock()
        self._closed = False
        self._conn = sqlite3.connect(path, check_same_thread=False)
        self._conn.execute("PRAGMA journal_mode=WAL")
        self._conn.execute("PRAGMA synchronous=NORMAL")
        self._conn.executescript(
            """
            CREATE TABLE IF NOT EXISTS tiles (
                theme TEXT NOT NULL,
                z INTEGER NOT NULL,
                x INTEGER NOT NULL,
                y INTEGER NOT NULL,
                data BLOB NOT NULL,
                size INTEGER NOT NULL,
                last_access INTEGER NOT NULL,
                PRIMARY KEY (theme, z, x, y)
            );
            CREATE TABLE IF NOT EXISTS http_cache (
                key TEXT PRIMARY KEY,
                body TEXT NOT NULL,
                stored_at INTEGER NOT NULL,
                ttl INTEGER NOT NULL
            );
            """
        )
        # Drop pre-v2 rows so watermarked upstream tiles cannot be served again.
        self._conn.execute("DELETE FROM tiles WHERE theme NOT LIKE 'v4:%'")
        self._conn.commit()

    def close(self) -> None:
        with self._lock:
            if self._closed:
                return
            self._closed = True
            self._conn.close()

    def _next_tick(self) -> int:
        self._tick += 1
        return self._tick

    def get_tile(self, theme: str, z: int, x: int, y: int) -> bytes | None:
        with self._lock:
            row = self._conn.execute(
                "SELECT data FROM tiles WHERE theme=? AND z=? AND x=? AND y=?",
                (theme, z, x, y),
            ).fetchone()
            if row is None:
                return None
            self._conn.execute(
                "UPDATE tiles SET last_access=? WHERE theme=? AND z=? AND x=? AND y=?",
                (self._next_tick(), theme, z, x, y),
            )
            self._conn.commit()
            blob = row[0]
            return bytes(blob) if blob is not None else None

    def has_tile(self, theme: str, z: int, x: int, y: int) -> bool:
        with self._lock:
            row = self._conn.execute(
                "SELECT 1 FROM tiles WHERE theme=? AND z=? AND x=? AND y=?",
                (theme, z, x, y),
            ).fetchone()
            return row is not None

    def put_tile(self, theme: str, z: int, x: int, y: int, data: bytes) -> None:
        with self._lock:
            self._conn.execute(
                """
                INSERT OR REPLACE INTO tiles(theme, z, x, y, data, size, last_access)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
                (theme, z, x, y, data, len(data), self._next_tick()),
            )
            self._evict()
            self._conn.commit()

    def _evict(self) -> None:
        total = self._conn.execute("SELECT COALESCE(SUM(size), 0) FROM tiles").fetchone()[0]
        guard = 0
        while total > self.max_bytes and guard < 10000:
            row = self._conn.execute(
                "SELECT theme, z, x, y, size FROM tiles ORDER BY last_access ASC, rowid ASC LIMIT 1"
            ).fetchone()
            if row is None:
                break
            self._conn.execute(
                "DELETE FROM tiles WHERE theme=? AND z=? AND x=? AND y=?",
                (row[0], row[1], row[2], row[3]),
            )
            total -= row[4]
            guard += 1

    def get_json(self, key: str):
        with self._lock:
            row = self._conn.execute(
                "SELECT body, stored_at, ttl FROM http_cache WHERE key=?",
                (key,),
            ).fetchone()
            if row is None:
                return None
            now = int(time.time())
            if row[2] >= 0 and now - int(row[1]) > int(row[2]):
                self._conn.execute("DELETE FROM http_cache WHERE key=?", (key,))
                self._conn.commit()
                return None
            return json.loads(row[0])

    def put_json(self, key: str, value, ttl: int) -> None:
        body = json.dumps(value, separators=(",", ":"), ensure_ascii=False)
        with self._lock:
            self._conn.execute(
                "INSERT OR REPLACE INTO http_cache(key, body, stored_at, ttl) VALUES (?, ?, ?, ?)",
                (key, body, int(time.time()), int(ttl)),
            )
            count = self._conn.execute("SELECT COUNT(*) FROM http_cache").fetchone()[0]
            if count > 400:
                self._conn.execute(
                    """
                    DELETE FROM http_cache WHERE key IN (
                        SELECT key FROM http_cache ORDER BY stored_at ASC LIMIT ?
                    )
                    """,
                    (count - 300,),
                )
            self._conn.commit()
