#!/usr/bin/env python3
"""Disposable simulator fixture. No credentials, provider data, or files are written."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs
import json
import time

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
    def do_GET(self):
        parsed = urlparse(self.path)
        if parsed.path in ("/playlist.m3u", "/panel/get.php", "/large.m3u", "/slow.m3u"):
            payload = PLAYLIST
            if parsed.path == "/large.m3u":
                payload = ("#EXTM3U\n" + "".join(f'#EXTINF:-1 group-title="Group {i % 100}",Large channel {i}\n{SAMPLE}\n' for i in range(20_000))).encode()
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
        elif parsed.path == "/panel/player_api.php":
            payload = json.dumps(api(parse_qs(parsed.query))).encode()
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
    ThreadingHTTPServer(("127.0.0.1", 18761), Fixture).serve_forever()
