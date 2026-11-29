"""Upload composed screenshots to the 1.0 version. Usage: python upload_shots.py <store/out dir>"""
import glob, hashlib, os, sys, time
sys.path.insert(0, os.path.dirname(__file__))
from asc import call
import requests

OUT = sys.argv[1]
VER = "fccd03fc-d6a6-41da-8392-1e53630b2569"
TYPES = {"iPhone16ProMax": "APP_IPHONE_67", "iPadPro13inchM4": "APP_IPAD_PRO_3GEN_129"}

code, d = call("GET", f"/v1/appStoreVersions/{VER}/appStoreVersionLocalizations")
locs = {x["attributes"]["locale"]: x["id"] for x in d["data"]}

for lang, loc_id in locs.items():
    folder_lang = "ko" if lang.startswith("ko") else "en-US"
    code, d = call("GET", f"/v1/appStoreVersionLocalizations/{loc_id}/appScreenshotSets")
    sets = {x["attributes"]["screenshotDisplayType"]: x["id"] for x in d["data"]}
    for dev, dtype in [(k, v) for k, v in TYPES.items() if os.environ.get("ONLY_DEV", k) == k]:
        files = sorted(glob.glob(os.path.join(OUT, folder_lang, dev, "*.png")))
        if not files:
            print("no files", lang, dev); continue
        if dtype in sets:  # clear old screenshots
            set_id = sets[dtype]
            c, old = call("GET", f"/v1/appScreenshotSets/{set_id}/appScreenshots")
            for s in old.get("data", []):
                call("DELETE", f"/v1/appScreenshots/{s['id']}")
        else:
            c, r = call("POST", "/v1/appScreenshotSets", {"data": {"type": "appScreenshotSets",
                "attributes": {"screenshotDisplayType": dtype},
                "relationships": {"appStoreVersionLocalization": {"data": {"type": "appStoreVersionLocalizations", "id": loc_id}}}}})
            if c >= 300: print("FAIL set", lang, dev, r); continue
            set_id = r["data"]["id"]
        for f in files:
            data = open(f, "rb").read()
            c, r = call("POST", "/v1/appScreenshots", {"data": {"type": "appScreenshots",
                "attributes": {"fileName": os.path.basename(f), "fileSize": len(data)},
                "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": set_id}}}}})
            if c >= 300: print("FAIL reserve", f, r); continue
            sid = r["data"]["id"]
            for op in r["data"]["attributes"]["uploadOperations"]:
                chunk = data[op["offset"]: op["offset"] + op["length"]]
                h = {x["name"]: x["value"] for x in op.get("requestHeaders", [])}
                requests.request(op["method"], op["url"], data=chunk, headers=h, timeout=300).raise_for_status()
            c, r = call("PATCH", f"/v1/appScreenshots/{sid}", {"data": {"type": "appScreenshots", "id": sid,
                "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}})
            print("ok" if c < 300 else f"FAIL commit {r}", lang, dev, os.path.basename(f))
