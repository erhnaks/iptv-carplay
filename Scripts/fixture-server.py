#!/usr/bin/env python3
"""Disposable simulator fixture. No credentials, provider data, or files are written."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs
import json
import time
import threading
import struct
import zlib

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

def shelf_api(query, case="default", long=False):
    action = query.get("action", [None])[0]
    if long and action in ("get_vod_categories", "get_series_categories"):
        return [{"category_id": str(i), "category_name": f"Category {10000-i}"} for i in range(10000)]
    if long and action in ("get_vod_streams", "get_series"):
        series = action == "get_series"
        return [{"series_id" if series else "stream_id": str(2000+i), "category_id": str(i),
                 "name": f"Category content {10000-i}", "container_extension": "m3u8", "direct_source": SAMPLE} for i in range(10000)]
    if action in ("get_vod_categories", "get_series_categories"):
        return [{"category_id": k, "category_name": n} for k, n in [("z", "Zeta"), ("a", "Alpha"), ("empty", "Empty"), ("d", "Delta"), ("b", "Beta"), ("q", "Quiet")]]
    if action in ("get_vod_streams", "get_series"):
        series = action == "get_series"
        result = []
        for group, count in [("z", 130), ("a", 25), ("d", 21), ("b", 1), ("q", 1)]:
            for number in range(count):
                ordinal = len(result)
                row = {"series_id" if series else "stream_id": str(3000 + ordinal if series else 2000 + ordinal),
                       "name": f'{"Series" if series else "Movie"} {group} {count - number:03}', "category_id": group,
                       "container_extension": "m3u8", "direct_source": SAMPLE}
                if ordinal % 4 != 3:
                    row["cover" if series else "stream_icon"] = f"http://127.0.0.1:18761/artwork/{case}/" + ["portrait", "wide", "broken"][ordinal % 4] + ".png"
                result.append(row)
        return result
    if action == "get_series_info":
        return {"episodes": {"2": [{"id": "402", "title": "Shelf episode", "container_extension": "m3u8", "direct_source": SAMPLE}]}}
    return api(query)



def detail_api(query, case):
    action = query.get("action", [None])[0]
    image = f"http://127.0.0.1:18761/artwork/{case}/"
    if action == "get_vod_info":
        return {"info": {"name": "Provider movie detail", "original_title": "Original provider title",
                         "plot": "Provider overview with meaningful supplied metadata.", "releasedate": "2024-02-03",
                         "duration": "01:34:00", "genre": ["Drama", "Mystery"], "cast": "Zeta Actor, Alpha Actor",
                         "director": "Provider Director", "country": "UK", "language": "English", "rating": 8.4,
                         "backdrop_path": [image + "broken.png", image + "wide.png"], "cover_big": image + "portrait.png",
                         "video": {"codec_name": "h264", "width": 1920, "height": 1080},
                         "audio": {"codec_name": "aac", "channels": 2}, "password": "never-render-secret"},
                "movie_data": {"stream_id": query.get("vod_id", [""])[0], "container_extension": "avi", "direct_source": "https://example.com/must-not-replace.MKV"}}
    if action == "get_series_info":
        episodes = [{"id": str(8000+i), "title": f"Detail episode {205-i:03}", "season": "010" if i < 150 else "2",
                     "episode_num": str(205-i), "container_extension": "m3u8", "direct_source": SAMPLE,
                     "info": {"duration": "00:45:00", "plot": f"Supplied episode plot {i}",
                              "movie_image": image + ("broken.png" if i % 3 == 2 else "wide.png")}}
                    for i in range(205)]
        return {"info": {"name": "Provider series detail", "plot": "Ordered episodes from provider.",
                         "backdrop_path": [image + "wide.png"], "cover": image + "portrait.png"},
                "seasons": [{"season_number": "010", "name": "Tenth supplied season"}, {"season_number": "2", "name": "Second supplied season"}, {"season_number": "0", "name": "Empty specials"}],
                "episodes": {"2": episodes[150:], "010": episodes[:150], "0": []}}
    return shelf_api(query, case)

def artwork_png(width, height):
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    rows = b"".join(b"\x00" + bytes((35 + y % 180, 80, 145)) * width for y in range(height))
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b"")

class Fixture(BaseHTTPRequestHandler):
    video_fixture = None
    epg_cases = {}
    integrity_counts = {}
    integrity_lock = threading.Lock()
    cache_cases = {}
    artwork_requests = {}
    detail_cases = {}
    def do_GET(self):
        parsed = urlparse(self.path)
        parts = parsed.path.split("/")
        if parsed.path == "/seek/playlist.m3u" and self.video_fixture:
            payload = (f'#EXTM3U\n#EXTINF:-1,Synthetic seek video\nhttp://127.0.0.1:{self.server.server_port}/seek/video.mp4\n').encode()
            self.send_response(200); self.send_header("Content-Length", str(len(payload)))
            self.end_headers(); self.wfile.write(payload); return
        if parsed.path == "/seek/video.mp4" and self.video_fixture:
            from pathlib import Path
            path = Path(self.video_fixture)
            size = path.stat().st_size
            start, end = 0, size - 1
            requested = self.headers.get("Range", "")
            if requested:
                import re
                match = re.fullmatch(r"bytes=(\d+)-(\d*)", requested)
                if not match:
                    self.send_response(416); self.end_headers(); return
                start = int(match[1]); end = min(int(match[2]) if match[2] else end, end)
                if start > end:
                    self.send_response(416); self.send_header("Content-Range", f"bytes */{size}")
                    self.end_headers(); return
            self.send_response(206 if requested else 200)
            self.send_header("Content-Type", "video/mp4")
            self.send_header("Accept-Ranges", "bytes")
            self.send_header("Content-Length", str(end - start + 1))
            if requested: self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
            self.end_headers()
            try:
                with path.open("rb") as source:
                    source.seek(start)
                    remaining = end - start + 1
                    while remaining:
                        chunk = source.read(min(64 * 1024, remaining))
                        if not chunk: break
                        self.wfile.write(chunk); remaining -= len(chunk)
            except (BrokenPipeError, ConnectionResetError): pass
            return
        if len(parts) == 4 and parts[1] == "watch" and parts[3] == "player_api.php" and self.video_fixture:
            query = parse_qs(parsed.query)
            action = query.get("action", [None])[0]
            base = f"http://127.0.0.1:{self.server.server_port}"
            source = lambda id: base + "/seek/video.mp4?item=" + id
            art = base + "/artwork/" + parts[2] + "/portrait.png"
            if not action:
                result = {"user_info": {"auth": 1, "status": "Active"}}
            elif action.endswith("categories"):
                result = [{"category_id": "1", "category_name": "Watch fixture"}]
            elif action == "get_live_streams":
                result = [{"stream_id": "1", "name": "Live fixture", "category_id": "1", "direct_source": source("live")}]
            elif action == "get_vod_streams":
                result = [{"stream_id": str(i), "name": "Watch movie " + str(i), "category_id": "1", "direct_source": source("movie" + str(i)), "stream_icon": art} for i in [1, 2]]
            elif action == "get_vod_info":
                result = {"info": {"name": "Watch movie " + query.get("vod_id", ["1"])[0], "cover_big": art}}
            elif action == "get_series":
                result = [{"series_id": "900", "name": "Watch series", "category_id": "1", "cover": art}]
            elif action == "get_series_info":
                result = {"info": {"name": "Watch series", "cover": art},
                          "episodes": {"1": [{"id": str(i), "title": "Watch episode " + str(i), "episode_num": str(i), "direct_source": source("episode" + str(i)), "info": {"movie_image": art}} for i in range(1, 102)]}}
            else:
                result = []
            payload = json.dumps(result).encode()
            self.send_response(200); self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(payload))); self.end_headers(); self.wfile.write(payload)
            return
        if len(parts) == 4 and parts[1] == "epg":
            case, endpoint = parts[2], parts[3]
            with self.integrity_lock:
                state = self.epg_cases.setdefault(case, {"playlist": 0, "guide": 0, "fail": False})
                if endpoint == "control":
                    if parse_qs(parsed.query).get("fail") == ["1"]:
                        state["fail"] = True
                    payload = json.dumps(state).encode()
                elif endpoint == "playlist.m3u":
                    state["playlist"] += 1
                    guide = f"http://127.0.0.1:{self.server.server_port}/epg/{case}/guide.xml"
                    payload = (f'#EXTM3U url-tvg="{guide}"\n'
                               f'#EXTINF:-1 tvg-id="exact.uk" group-title="Fixture",EPG channel one\n{SAMPLE}\n'
                               f'#EXTINF:-1 tvg-name="Alias TV" group-title="Fixture",EPG channel two\n{SAMPLE}\n').encode()
                elif endpoint == "guide.xml":
                    state["guide"] += 1
                    if state["fail"]:
                        payload = b"<tv><channel"
                    else:
                        from datetime import datetime, timedelta, timezone
                        now = datetime.now(timezone.utc)
                        stamp = lambda delta: (now + timedelta(seconds=delta)).strftime("%Y%m%d%H%M%S +0000")
                        payload = ('<tv><channel id="exact.uk"><display-name>Exact TV</display-name></channel>'
                                   '<channel id="alias.uk"><display-name>Alias TV</display-name></channel>' +
                                   ''.join(f'<programme channel="{id}" start="{stamp(a)}" stop="{stamp(b)}"><title>{title}</title></programme>'
                                           for id in ["exact.uk", "alias.uk"]
                                           for a,b,title in [(-600, 600, "Current EPG fixture"), (600, 1200, "Next EPG fixture")]) + '</tv>').encode()
                else:
                    self.send_response(404); self.end_headers(); return
            self.send_response(200)
            self.send_header("Content-Length", str(len(payload)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers(); self.wfile.write(payload)
            return
        if len(parts) == 4 and parts[1] == "artwork-scope" and parts[3] == "player_api.php":
            query = parse_qs(parsed.query)
            action = query.get("action", [None])[0]
            if not action:
                result = {"user_info": {"auth": "1", "status": "Active", "allowed_output_formats": ["m3u8"]}}
            elif action == "get_live_categories":
                result = [{"category_id": "1", "category_name": "Shared logos"}]
            elif action == "get_live_streams":
                result = [{"stream_id": "1", "name": "Scoped logo", "category_id": "1", "direct_source": SAMPLE,
                           "stream_icon": f"http://127.0.0.1:18761/artwork/{parts[2]}/portrait.png"}]
            else: result = []
            payload = json.dumps(result).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers(); self.wfile.write(payload)
            return
        if parsed.path == "/detail-control":
            query = parse_qs(parsed.query)
            case = query.get("case", [""])[0]
            with self.integrity_lock:
                state = self.detail_cases.setdefault(case, {"offline": False, "requests": {}})
                if query.get("offline") == ["1"]: state["offline"] = True
                payload = json.dumps(state).encode()
            self.send_response(200)
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers(); self.wfile.write(payload)
            return
        if parsed.path == "/artwork-counts":
            case = parse_qs(parsed.query).get("case", ["default"])[0]
            with self.integrity_lock:
                payload = json.dumps(self.artwork_requests.get(case, {})).encode()
            self.send_response(200)
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)
            return
        if parsed.path.startswith("/artwork/"):
            parts = parsed.path.split("/")
            case = parts[2] if len(parts) == 4 else "default"
            with self.integrity_lock:
                counts = self.artwork_requests.setdefault(case, {})
                counts[parts[-1]] = counts.get(parts[-1], 0) + 1
            if parsed.path.endswith("broken.png"):
                self.send_error(404)
                return
            payload = artwork_png(120, 180) if parsed.path.endswith("portrait.png") else artwork_png(240, 90)
            self.send_response(200)
            self.send_header("Content-Type", "image/png")
            self.send_header("Cache-Control", "public, max-age=3600")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)
            return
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
        is_detail = len(cache_parts) == 4 and cache_parts[1] == "details" and cache_parts[3] == "player_api.php"
        if is_detail:
            query = parse_qs(parsed.query)
            action = query.get("action", ["auth"])[0]
            with self.integrity_lock:
                state = self.detail_cases.setdefault(cache_parts[2], {"offline": False, "requests": {}})
                state["requests"][action] = state["requests"].get(action, 0) + 1
                offline = state["offline"]
            if offline:
                self.send_response(503); self.end_headers(); return
            payload = json.dumps(detail_api(query, cache_parts[2])).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers(); self.wfile.write(payload)
            return
        is_cache = len(cache_parts) == 4 and cache_parts[1] == "cache-panel"
        is_shelf = len(cache_parts) == 4 and cache_parts[1] in ("shelves", "shelves-long") and cache_parts[3] == "player_api.php"
        if is_cache:
            with self.integrity_lock:
                state = self.cache_cases.setdefault(cache_parts[2], {"offline": False, "requests": 0})
                state["requests"] += 1
                # Guide refresh is independent of catalogue/episode cache reuse.
                if cache_parts[3] == "xmltv.php":
                    state["guide_requests"] = state.get("guide_requests", 0) + 1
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
        elif parsed.path in ("/panel/player_api.php", "/integrity-refresh/player_api.php", "/vod-only/player_api.php", "/shelves/player_api.php") or (is_cache and cache_parts[3] == "player_api.php") or is_shelf:
            query = parse_qs(parsed.query)
            result = shelf_api(query, cache_parts[2] if is_shelf else "default", long=is_shelf and cache_parts[1] == "shelves-long") if is_shelf or parsed.path == "/shelves/player_api.php" else api(query)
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
    parser.add_argument("--video-fixture")
    args = parser.parse_args()
    Fixture.video_fixture = args.video_fixture
    ThreadingHTTPServer(("127.0.0.1", args.port), Fixture).serve_forever()
