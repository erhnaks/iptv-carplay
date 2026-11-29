#!/usr/bin/env python3
"""Check an app-container bridge report without screen capture or provider access."""
import argparse
import ipaddress
import json
import os
from pathlib import Path
import re
import urllib.parse
import urllib.request

parser = argparse.ArgumentParser()
parser.add_argument("report", type=Path)
parser.add_argument("--url-file", type=Path, help="Save the working session URL privately for fixture decoding")
args = parser.parse_args()
report = json.loads(args.report.read_text())
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
results = []
for index, url in enumerate(report.get("deliveryURLs", [])):
    parts = urllib.parse.urlsplit(url)
    try:
        host = ipaddress.ip_address(parts.hostname)
        if parts.scheme != "http" or not (host.is_private or host.is_link_local):
            raise ValueError("not a local delivery endpoint")
        base = url.rsplit("/", 1)[0]
        with opener.open(base + "/health", timeout=3) as response:
            if response.status != 200:
                raise ValueError("health check failed")
        with opener.open(url, timeout=5) as response:
            playlist = response.read(512 * 1024).decode("utf-8")
            mime = response.headers.get_content_type()
        if not playlist.startswith("#EXTM3U\n"):
            raise ValueError("not HLS")
        names = [line for line in playlist.splitlines() if line and not line.startswith("#")]
        if not names or not all(re.fullmatch(r"segment-[0-9]{6,10}\.ts", name) for name in names):
            raise ValueError("unexpected segment route")
        with opener.open(urllib.request.Request(base + "/" + names[0], method="HEAD"), timeout=5) as response:
            length = int(response.headers["Content-Length"])
        results.append({"candidate": index, "reachable": True, "playlistMIME": mime,
                        "playlistSegments": len(names), "segmentBytes": length})
        if args.url_file:
            descriptor = os.open(args.url_file, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
            with os.fdopen(descriptor, "w") as output:
                output.write(url)
        break
    except Exception as error:
        results.append({"candidate": index, "reachable": False, "failure": type(error).__name__})
print(json.dumps({"mode": report.get("mode"), "preparedSegments": report.get("preparedSegments"),
                  "deliveryChecks": results}, indent=2))
raise SystemExit(0 if any(row["reachable"] for row in results) else 1)
