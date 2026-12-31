"""Has Apple put the new team name on the owner's account yet? Apple writes the team's name into every profile it makes, so
this makes one, reads the name and removes it again. The name itself is never printed: these logs are public."""
import base64, json, os, plistlib, re, sys, time, urllib.error, urllib.request
import jwt

now = int(time.time())
token = jwt.encode({"iss": os.environ["ISSUER"], "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"}, os.environ["KEY_P8"], algorithm="ES256",
                   headers={"kid": os.environ["KEY_ID"], "typ": "JWT"})
NAME = "SamutNotes name check"


def asc(method, path, body=None):
    req = urllib.request.Request("https://api.appstoreconnect.apple.com" + path, method=method, data=json.dumps(body).encode() if body else None,
                                 headers={"Authorization": f"Bearer {token}", "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            raw = r.read()
            return json.loads(raw) if raw else None
    except urllib.error.HTTPError as e:
        errors = json.loads(e.read() or b"{}").get("errors", [])
        sys.exit(f"::error::Apple said {e.code} to {method} {path.split('?')[0]}: {[x.get('code') for x in errors]}")


profiles = asc("GET", "/v1/profiles?limit=200")["data"]
for p in profiles:
    if p["attributes"]["name"].startswith(NAME):
        asc("DELETE", f"/v1/profiles/{p['id']}")
store = next(p for p in profiles if p["attributes"]["name"].startswith("SamutNotes store app"))
cert = asc("GET", f"/v1/profiles/{store['id']}/certificates")["data"][0]["id"]
app = next(b["id"] for b in asc("GET", "/v1/bundleIds?limit=200")["data"] if b["attributes"]["identifier"] == "com.samutnotes.app")
made = asc("POST", "/v1/profiles", {"data": {"type": "profiles", "attributes": {"name": f"{NAME} {now}", "profileType": "IOS_APP_STORE"}, "relationships": {
    "bundleId": {"data": {"type": "bundleIds", "id": app}}, "certificates": {"data": [{"type": "certificates", "id": cert}]}}}})["data"]
asc("DELETE", f"/v1/profiles/{made['id']}")
raw = base64.b64decode(made["attributes"]["profileContent"])
team = plistlib.loads(re.search(rb"<\?xml.*?</plist>", raw, re.S).group(0))["TeamName"]
print("TEAM NAME: still the old one" if team.strip().lower() == "tatch boon" else "TEAM NAME: changed")
