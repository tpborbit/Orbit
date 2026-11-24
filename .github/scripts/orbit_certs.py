"""Remove signing certificates that Orbit's own GitHub builds created — nothing else.

Each build on a fresh GitHub Mac makes a new development certificate ("Created via API"), and Apple
allows only a few per account. A certificate is removed only when BOTH hold:
  * Apple's name for it says it was made through the API ("Created via API"), not in Xcode on a Mac;
  * it was made while an Orbit "iPad app → TestFlight" run was going (its start = expiry − 1 year).
Certificates for other apps (e.g. made in Xcode for Pico) and API keys are never touched.

  python orbit_certs.py old            # those made by any earlier Orbit build
  python orbit_certs.py new            # those made by this build (not there when "old" ran)
"""
import json, os, sys, time, urllib.request, datetime as dt
import jwt

KEY = open(f"{os.environ['RUNNER_TEMP']}/keys/AuthKey_{os.environ['KEY_ID']}.p8").read()
now = int(time.time())
TOKEN = jwt.encode({"iss": os.environ["ISSUER"], "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"},
                   KEY, algorithm="ES256", headers={"kid": os.environ["KEY_ID"], "typ": "JWT"})


def asc(method, path):
    req = urllib.request.Request("https://api.appstoreconnect.apple.com" + path, method=method, headers={"Authorization": f"Bearer {TOKEN}"})
    with urllib.request.urlopen(req) as r:
        body = r.read()
        return json.loads(body) if body else None


def when(s):
    return dt.datetime.fromisoformat(s.replace("Z", "+00:00"))


def orbit_runs():
    """start/end of every run of this workflow (GitHub API)."""
    out, page = [], 1
    while True:
        url = f"https://api.github.com/repos/{os.environ['GITHUB_REPOSITORY']}/actions/workflows/ios.yml/runs?per_page=100&page={page}"
        req = urllib.request.Request(url, headers={"Authorization": f"Bearer {os.environ['GH_TOKEN']}", "Accept": "application/vnd.github+json"})
        runs = json.load(urllib.request.urlopen(req))["workflow_runs"]
        out += [(when(r["run_started_at"] or r["created_at"]), when(r["updated_at"])) for r in runs if r["event"] == "workflow_dispatch"]
        if len(runs) < 100:
            return out
        page += 1


certs = asc("GET", "/v1/certificates?limit=200")["data"]
mode = sys.argv[1]
SEEN = os.path.join(os.environ["RUNNER_TEMP"], "certs-before.json")
before = set(json.load(open(SEEN))) if mode == "new" and os.path.exists(SEEN) else None
runs = orbit_runs() if mode == "old" else []
slack = dt.timedelta(minutes=30)  # Apple dates a certificate a few minutes off its real creation
removed = kept = 0
for c in certs:
    a = c["attributes"]
    label = f"{a.get('certificateType')} '{a.get('name')}' / '{a.get('displayName')}' expires {a.get('expirationDate')}"
    made_by_api = "created via api" in f"{a.get('name', '')} {a.get('displayName', '')}".lower()
    exp = a.get("expirationDate")
    made = when(exp) - dt.timedelta(days=365) if exp else None
    mine = (before is not None and c["id"] not in before) if mode == "new" else bool(made and any(s - slack <= made <= e + slack for s, e in runs))
    if made_by_api and mine:
        asc("DELETE", f"/v1/certificates/{c['id']}")
        removed += 1
        print(f"removed  {label}")
    else:
        kept += 1
        print(f"kept     {label}")
if mode == "old":  # what exists before this build signs anything
    json.dump([c["id"] for c in asc("GET", "/v1/certificates?limit=200")["data"]], open(SEEN, "w"))
print(f"{removed} removed, {kept} kept")
