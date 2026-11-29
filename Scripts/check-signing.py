#!/usr/bin/env python3
"""Check the built app's actual signed entitlements against its embedded profile."""
import argparse
import datetime
import json
import pathlib
import plistlib
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument("app", type=pathlib.Path)
parser.add_argument("--require-carplay", action="store_true")
args = parser.parse_args()
info = plistlib.loads((args.app / "Info.plist").read_bytes())
result = subprocess.run(["security", "cms", "-D", "-i", str(args.app / "embedded.mobileprovision")], capture_output=True, check=True)
profile = plistlib.loads(result.stdout)
signed = subprocess.run(["codesign", "-d", "--entitlements", ":-", str(args.app)], capture_output=True, check=True)
entitlements = plistlib.loads(signed.stdout)
allowed = profile.get("Entitlements", {})
bundle = info["CFBundleIdentifier"]
app_id = entitlements.get("application-identifier", "")
profile_id = allowed.get("application-identifier", "")
identity_matches = app_id.endswith("." + bundle) and (app_id == profile_id or (profile_id.endswith(".*") and app_id.startswith(profile_id[:-1])))
expiry = profile["ExpirationDate"].replace(tzinfo=datetime.timezone.utc)
valid = expiry > datetime.datetime.now(datetime.timezone.utc)
video = entitlements.get("com.apple.developer.carplay-video") is True and allowed.get("com.apple.developer.carplay-video") is True
print(json.dumps({"bundleID": bundle, "identityMatchesProfile": identity_matches,
                  "profileUnexpired": valid, "signedAndProvisionedCarPlayVideo": video}, indent=2))
raise SystemExit(0 if identity_matches and valid and (not args.require_carplay or video) else 1)
