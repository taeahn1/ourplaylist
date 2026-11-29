"""Wait for a build, attach it to the 1.0 version, then submit for App Review."""
import sys, time
from asc import call

APP = "6840489081"
VER = "fccd03fc-d6a6-41da-8392-1e53630b2569"
build = sys.argv[1]

for i in range(60):
    c, b = call("GET", f"/v1/builds?filter[app]={APP}&filter[version]={build}&fields[builds]=version,processingState")
    st = b["data"][0]["attributes"]["processingState"] if b.get("data") else "NOT_YET"
    if st in ("VALID", "INVALID", "FAILED"):
        break
    time.sleep(30)
print("build", build, st)
if st != "VALID":
    sys.exit(1)
bid = b["data"][0]["id"]

c, r = call("PATCH", f"/v1/appStoreVersions/{VER}/relationships/build", {"data": {"type": "builds", "id": bid}})
print("attach", c)

# Export compliance (no non-exempt encryption) on the build, in case it's asked
call("PATCH", f"/v1/builds/{bid}", {"data": {"type": "builds", "id": bid, "attributes": {"usesNonExemptEncryption": False}}})

# Create (or reuse) a review submission and add the version
c, subs = call("GET", f"/v1/reviewSubmissions?filter[app]={APP}&filter[state]=READY_FOR_REVIEW,WAITING_FOR_REVIEW,IN_REVIEW,UNRESOLVED_ISSUES")
existing = [s for s in subs.get("data", []) if s["attributes"].get("state") in ("READY_FOR_REVIEW",)]
if existing:
    sid = existing[0]["id"]
else:
    c, s = call("POST", "/v1/reviewSubmissions", {"data": {"type": "reviewSubmissions", "attributes": {"platform": "IOS"},
                "relationships": {"app": {"data": {"type": "apps", "id": APP}}}}})
    if c >= 300:
        print("FAIL create submission", s); sys.exit(1)
    sid = s["data"]["id"]
print("submission", sid)

c, it = call("POST", "/v1/reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems",
             "relationships": {"reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sid}},
                               "appStoreVersion": {"data": {"type": "appStoreVersions", "id": VER}}}}})
print("add item", c, "" if c < 300 else it.get("errors", [{}])[0].get("detail"))

c, r = call("PATCH", f"/v1/reviewSubmissions/{sid}", {"data": {"type": "reviewSubmissions", "id": sid, "attributes": {"submitted": True}}})
if c >= 300:
    for e in r.get("errors", []):
        print("SUBMIT ERROR:", e.get("code"), e.get("detail"))
    sys.exit(1)
print("SUBMITTED", r["data"]["attributes"].get("state"))
