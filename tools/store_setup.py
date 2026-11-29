"""Fill App Store listing for Sharelist via App Store Connect API (idempotent-ish)."""
import json, os, sys
sys.path.insert(0, os.path.dirname(__file__))
from asc import call

APP = "6840489081"
META = json.load(open(os.path.join(os.environ["REPO"], "store", "metadata.json"), encoding="utf-8"))


def ok(code, data, what):
    if code >= 300:
        print("FAIL", what, code, json.dumps(data)[:600])
    else:
        print("ok  ", what)
    return data


# ---------- App info (name, subtitle, privacy URL, category)
code, d = call("GET", f"/v1/apps/{APP}/appInfos")
info = [x for x in d["data"] if x["attributes"].get("appStoreState") in (None, "PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED")] or d["data"]
info_id = info[0]["id"]
print("appInfo", info_id, info[0]["attributes"].get("appStoreState"))

ok(*call("PATCH", f"/v1/appInfos/{info_id}", {"data": {"type": "appInfos", "id": info_id, "relationships": {
    "primaryCategory": {"data": {"type": "appCategories", "id": "MUSIC"}},
    "secondaryCategory": {"data": {"type": "appCategories", "id": "LIFESTYLE"}}}}}), "categories")

code, d = call("GET", f"/v1/appInfos/{info_id}/appInfoLocalizations")
existing = {x["attributes"]["locale"]: x["id"] for x in d["data"]}
for loc, m in META.items():
    attrs = {"name": m["name"], "subtitle": m["subtitle"], "privacyPolicyUrl": m["privacyPolicyUrl"]}
    if loc in existing:
        ok(*call("PATCH", f"/v1/appInfoLocalizations/{existing[loc]}",
                 {"data": {"type": "appInfoLocalizations", "id": existing[loc], "attributes": attrs}}), f"appInfo {loc}")
    else:
        ok(*call("POST", "/v1/appInfoLocalizations", {"data": {"type": "appInfoLocalizations",
             "attributes": {"locale": loc, **attrs},
             "relationships": {"appInfo": {"data": {"type": "appInfos", "id": info_id}}}}}), f"appInfo {loc} (new)")

# ---------- Content rights (shows album art from Apple's catalog)
ok(*call("PATCH", f"/v1/apps/{APP}", {"data": {"type": "apps", "id": APP,
     "attributes": {"contentRightsDeclaration": "USES_THIRD_PARTY_CONTENT"}}}), "content rights")

# ---------- Age rating: nothing objectionable
code, d = call("GET", f"/v1/appInfos/{info_id}/ageRatingDeclaration")
if code < 300 and d.get("data"):
    ar = d["data"]["id"]
    cur = d["data"]["attributes"]
    attrs = {}
    for k, v in cur.items():
        if isinstance(v, bool) or v is None and k.startswith(("is", "has")):
            attrs[k] = False
        elif isinstance(v, str) or v is None:
            if k in ("kidsAgeBand", "ageRatingOverride", "ageRatingOverrideV2", "koreaAgeRatingOverride", "developerAgeRatingInfoUrl"):
                continue
            attrs[k] = "NONE"
    ok(*call("PATCH", f"/v1/ageRatingDeclarations/{ar}", {"data": {"type": "ageRatingDeclarations", "id": ar, "attributes": attrs}}), "age rating")

# ---------- Version 1.0 localizations
code, d = call("GET", f"/v1/apps/{APP}/appStoreVersions?filter[platform]=IOS")
ver = [x for x in d["data"] if x["attributes"]["appStoreState"] in ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED")]
ver_id = ver[0]["id"]
print("version", ver_id, ver[0]["attributes"]["versionString"])
ok(*call("PATCH", f"/v1/appStoreVersions/{ver_id}", {"data": {"type": "appStoreVersions", "id": ver_id,
     "attributes": {"copyright": "2026 Taehyun Ahn", "releaseType": "AFTER_APPROVAL"}}}), "version attrs")

code, d = call("GET", f"/v1/appStoreVersions/{ver_id}/appStoreVersionLocalizations")
existing = {x["attributes"]["locale"]: x["id"] for x in d["data"]}
for loc, m in META.items():
    attrs = {k: m[k] for k in ("description", "keywords", "promotionalText", "supportUrl", "marketingUrl")}
    if loc in existing:
        ok(*call("PATCH", f"/v1/appStoreVersionLocalizations/{existing[loc]}",
                 {"data": {"type": "appStoreVersionLocalizations", "id": existing[loc], "attributes": attrs}}), f"version {loc}")
    else:
        ok(*call("POST", "/v1/appStoreVersionLocalizations", {"data": {"type": "appStoreVersionLocalizations",
             "attributes": {"locale": loc, **attrs},
             "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": ver_id}}}}}), f"version {loc} (new)")

# ---------- Price: free
code, d = call("GET", f"/v1/apps/{APP}/appPricePoints?filter[territory]=USA&limit=200")
free = [x for x in d.get("data", []) if x["attributes"].get("customerPrice") in ("0.0", "0", "0.00")]
if free:
    pp = free[0]["id"]
    ok(*call("POST", "/v1/appPriceSchedules", {
        "data": {"type": "appPriceSchedules", "relationships": {
            "app": {"data": {"type": "apps", "id": APP}},
            "baseTerritory": {"data": {"type": "territories", "id": "USA"}},
            "manualPrices": {"data": [{"type": "appPrices", "id": "${p1}"}]}}},
        "included": [{"type": "appPrices", "id": "${p1}", "attributes": {"startDate": None},
                      "relationships": {"appPricePoint": {"data": {"type": "appPricePoints", "id": pp}}}}]}), "price free")
else:
    print("FAIL no free price point", code)

# ---------- Availability: all territories
code, d = call("GET", "/v1/territories?limit=200")
terrs = [t["id"] for t in d.get("data", [])]
ok(*call("POST", "/v2/appAvailabilities", {
    "data": {"type": "appAvailabilities", "attributes": {"availableInNewTerritories": True},
             "relationships": {"app": {"data": {"type": "apps", "id": APP}},
                               "territoryAvailabilities": {"data": [{"type": "territoryAvailabilities", "id": f"${{{t}}}"} for t in terrs]}}},
    "included": [{"type": "territoryAvailabilities", "id": f"${{{t}}}", "attributes": {"available": True},
                  "relationships": {"territory": {"data": {"type": "territories", "id": t}}}} for t in terrs]}),
   f"availability ({len(terrs)} territories)")
print("VERSION_ID", ver_id)
