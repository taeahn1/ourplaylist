"""Generate an image with Gemini. Usage: python gen.py out.png "prompt" [ref1.png ref2.png ...]"""
import base64, json, os, sys, urllib.request, pathlib

key = os.environ["GEMINI_API_KEY"]
out, prompt, refs = sys.argv[1], sys.argv[2], sys.argv[3:]
model = "gemini-3-pro-image"

parts = [{"text": prompt}]
for r in refs:
    parts.append({"inline_data": {"mime_type": "image/png", "data": base64.b64encode(open(r, "rb").read()).decode()}})

body = {
    "contents": [{"parts": parts}],
    "generationConfig": {"responseModalities": ["IMAGE"], "imageConfig": {"aspectRatio": "1:1", "imageSize": "2K"}},
}
req = urllib.request.Request(
    f"https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent",
    data=json.dumps(body).encode(), headers={"Content-Type": "application/json", "x-goog-api-key": key})
try:
    resp = json.load(urllib.request.urlopen(req, timeout=300))
except urllib.error.HTTPError as e:
    print(e.read().decode()[:800]); sys.exit(1)
for c in resp.get("candidates", []):
    for p in c.get("content", {}).get("parts", []):
        if "inlineData" in p:
            open(out, "wb").write(base64.b64decode(p["inlineData"]["data"]))
            print("saved", out); sys.exit(0)
print(json.dumps(resp)[:800]); sys.exit(1)
