"""Checks the key of the owner's own Apple account and gets it ready: registers the app's id and its widgets' id
(needed before the app can be made in App Store Connect). Prints no secrets. Safe to run again."""
import json, os, sys, time, urllib.error, urllib.request
import jwt

key_id, issuer, key = (os.environ.get(k, "").strip() for k in ("KEY_ID", "ISSUER", "KEY_P8"))
for name, v in (("NEW_ASC_KEY_ID", key_id), ("NEW_ASC_ISSUER_ID", issuer), ("NEW_ASC_KEY_P8", key)):
    if not v:
        sys.exit(f"::error::The secret {name} is missing in GitHub")
if "BEGIN PRIVATE KEY" not in key or "END PRIVATE KEY" not in key:
    sys.exit("::error::NEW_ASC_KEY_P8 must be the whole text of the .p8 file, with its BEGIN and END lines")
now = int(time.time())
try:
    token = jwt.encode({"iss": issuer, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"}, key, algorithm="ES256", headers={"kid": key_id, "typ": "JWT"})
except Exception:
    sys.exit("::error::NEW_ASC_KEY_P8 can't be read: paste the whole .p8 file again")


def asc(path, body=None):
    req = urllib.request.Request("https://api.appstoreconnect.apple.com" + path, data=json.dumps(body).encode() if body else None,
                                 headers={"Authorization": f"Bearer {token}", "Content-Type": "application/json"})
    return json.load(urllib.request.urlopen(req))["data"]


def why(e):
    try:
        return "; ".join(x.get("detail") or x.get("title", "") for x in json.loads(e.read().decode())["errors"])[:400]
    except Exception:
        return ""


try:
    apps = asc("/v1/apps?limit=50")
    ids = asc("/v1/bundleIds?limit=200")
except urllib.error.HTTPError as e:
    hint = {401: "the Key ID, Issuer ID or key text doesn't match", 403: "the key needs the Admin role, or an agreement is waiting in App Store Connect"}.get(e.code, "")
    sys.exit(f"::error::Apple said {e.code}: {hint} {why(e)}")
have = [i["attributes"]["identifier"] for i in ids]
if "com.ponpaul.orbit" in have:
    sys.exit("::error::This key belongs to the first account, not to the new one")
print("The key works. Apps in this account:", ", ".join(f"{a['attributes']['name']} ({a['attributes']['bundleId']})" for a in apps) or "none yet")
for ident, name in (("com.samutnotes.app", "SamutNotes"), ("com.samutnotes.app.widgets", "SamutNotes Widgets")):
    if ident in have:
        print(f"{ident}: already registered")
        continue
    try:
        asc("/v1/bundleIds", {"data": {"type": "bundleIds", "attributes": {"identifier": ident, "name": name, "platform": "IOS"}}})
        print(f"{ident}: registered")
    except urllib.error.HTTPError as e:
        sys.exit(f"::error::{ident} couldn't be registered: {e.code} {why(e)}")
print("Ready. The app itself is made by hand in App Store Connect." if not any(a["attributes"]["bundleId"] == "com.samutnotes.app" for a in apps) else "Ready to upload.")
