"""Minimal App Store Connect API client. Usage: python asc.py GET /v1/apps?filter[bundleId]=...  [json-body]"""
import json, os, sys, time, jwt, requests, pathlib

KEY_ID = os.environ["ASC_KEY_ID"]
ISSUER = os.environ["ASC_ISSUER_ID"]
KEY = pathlib.Path(os.environ.get("ASC_KEY_PATH", str(pathlib.Path.home() / "Downloads" / f"AuthKey_{KEY_ID}.p8"))).read_text()
BASE = "https://api.appstoreconnect.apple.com"


def token():
    now = int(time.time())
    return jwt.encode({"iss": ISSUER, "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"},
                      KEY, algorithm="ES256", headers={"kid": KEY_ID, "typ": "JWT"})


def call(method, path, body=None, raw=None, headers=None):
    h = {"Authorization": f"Bearer {token()}"}
    if headers: h.update(headers)
    url = path if path.startswith("http") else BASE + path
    if raw is not None:
        r = requests.request(method, url, data=raw, headers=h, timeout=300)
    else:
        r = requests.request(method, url, json=body, headers=h, timeout=120)
    try:
        return r.status_code, r.json()
    except Exception:
        return r.status_code, r.text


if __name__ == "__main__":
    m, p = sys.argv[1], sys.argv[2]
    b = json.loads(sys.argv[3]) if len(sys.argv) > 3 else None
    code, data = call(m, p, b)
    print(code)
    print(json.dumps(data, indent=1, ensure_ascii=False)[:6000])
