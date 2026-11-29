#!/usr/bin/env python3
"""Disposable simulator fixture. No credentials, provider data, or files are written."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs
import json
import time
import threading

SAMPLE = "https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_4x3/bipbop_4x3_variant.m3u8"
PLAYLIST = f'\ufeff#EXTM3U\n#EXTINF:-1 group-title="Test, channels",Harbor test channel\n{SAMPLE}\n#EXTINF:-1 group-title="Test, channels",Second test channel\n{SAMPLE}\n#EXTINF:-1 group-title="Sports",Sports test channel\n{SAMPLE}\n#EXTINF:-1,No group test channel\n{SAMPLE}\n#EXTINF:-1 tvg-type="movie" group-title="Movies",M3U test movie\n{SAMPLE}\n#EXTINF:-1 tvg-type="series" group-title="Series",M3U test episode\n{SAMPLE}\n'.encode()

def api(query):
    if query.get("username") != ["demo"] or query.get("password") != ["demo"]:
        return {"user_info": {"auth": 0, "status": "Disabled"}}
    action = query.get("action", [None])[0]
    if not action:
        return {"user_info": {"auth": "1", "status": "Active", "allowed_output_formats": ["m3u8"]}}
    if action == "get_live_categories":
        return [{"category_id": 2, "category_name": "Sports"}, {"category_id": "1", "category_name": "News"}]
    if action == "get_live_streams":
        return [{"stream_id": 101, "name": "Xtream news", "category_id": "1"},
                {"stream_id": "102", "name": "Xtream sports", "category_id": 2},
                {"stream_id": 103, "name": "Xtream uncategorized"}]
    if action == "get_vod_categories":
        return [{"category_id": "1", "category_name": "Cinema"}]
    if action == "get_vod_streams":
        return [{"stream_id": "201", "name": "Xtream movie", "category_id": 1, "container_extension": "m3u8"}]
    if action == "get_series_categories":
        return [{"category_id": 1, "category_name": "Drama"}]
    if action == "get_series":
        return [{"series_id": "301", "name": "Xtream series", "category_id": "1"}]
    if action == "get_series_info" and query.get("series_id") == ["301"]:
        return {"episodes": {"2": [{"id": 402, "title": "Second season", "episode_num": 1, "container_extension": "m3u8"}],
                             "1": [{"id": "401", "title": "Pilot", "episode_num": "1", "container_extension": "m3u8"}]}}
    return []

class Fixture(BaseHTTPRequestHandler):
    integrity_counts = {}
    integrity_lock = threading.Lock()
    cache_cases = {}
    def do_GET(self):
        parsed = urlparse(self.path)
        if parsed.path == "/cache-control":
            query = parse_qs(parsed.query)
            case = query.get("case", [""])[0]
            with self.integrity_lock:
                state = self.cache_cases.setdefault(case, {"offline": False, "requests": 0})
                if query.get("offline") == ["1"]:
                    state["offline"] = True
                payload = json.dumps(state).encode()
            self.send_response(200)
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)
            return
        cache_parts = parsed.path.split("/")
        is_cache = len(cache_parts) == 4 and cache_parts[1] == "cache-panel"
        if is_cache:
            with self.integrity_lock:
                state = self.cache_cases.setdefault(cache_parts[2], {"offline": False, "requests": 0})
                state["requests"] += 1
                offline = state["offline"]
            if offline:
                self.send_response(503)
                self.end_headers()
                return
        if parsed.path in ("/playlist.m3u", "/panel/get.php", "/large.m3u", "/categories.m3u", "/slow.m3u") or (is_cache and cache_parts[3] == "get.php"):
            payload = PLAYLIST
            if parsed.path == "/large.m3u":
                payload = ("#EXTM3U\n" + "".join(f'#EXTINF:-1 group-title="Group {i % 100}",Large channel {i}\n{SAMPLE}\n' for i in range(20_000))).encode()
            if parsed.path == "/categories.m3u":
                payload = ("#EXTM3U\n" + "".join(f'#EXTINF:-1 group-title="Group {10000 - i}",Category channel {i}\n{SAMPLE}\n' for i in range(10000))).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/x-mpegURL; charset=utf-8")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            if parsed.path == "/slow.m3u":
                try:
                    for offset in range(0, len(payload), 128):
                        self.wfile.write(payload[offset:offset + 128])
                        self.wfile.flush()
                        time.sleep(0.5)
                except (BrokenPipeError, ConnectionResetError):
                    pass
            else:
                self.wfile.write(payload)
        elif parsed.path in ("/panel/player_api.php", "/integrity-refresh/player_api.php", "/vod-only/player_api.php") or (is_cache and cache_parts[3] == "player_api.php"):
            query = parse_qs(parsed.query)
            result = api(query)
            if parsed.path == "/vod-only/player_api.php" and query.get("action", [None])[0] in ("get_live_categories", "get_live_streams"):
                result = []
            if parsed.path == "/integrity-refresh/player_api.php":
                action = query.get("action", ["auth"])[0]
                with self.integrity_lock:
                    count = self.integrity_counts.get(action, 0) + 1
                    self.integrity_counts[action] = count
                if action == "get_live_streams":
                    if count == 2:
                        result = [result[0], None]
                    elif count == 3:
                        result = []
                elif action == "get_live_categories" and count == 4:
                    self.send_response(503)
                    self.end_headers()
                    return
            payload = json.dumps(result).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)
        elif any(parsed.path.startswith(f"/panel/{kind}/demo/demo/") for kind in ("live", "movie", "series")):
            self.send_response(302)
            self.send_header("Location", SAMPLE)
            self.end_headers()
        else:
            self.send_error(404)

    def log_message(self, *args):
        pass

if __name__ == "__main__":
    import argparse
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, default=18761)
    args = parser.parse_args()
    ThreadingHTTPServer(("127.0.0.1", args.port), Fixture).serve_forever()
