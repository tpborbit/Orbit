"""Signs the build of the owner's own account for the App Store, on this Mac only.

Xcode's automatic signing first wants a development profile, and a new account has no device to make one for. So this
makes a distribution certificate and the App Store profiles itself, and sets both targets to use them. The private key
is made here and goes away with the machine. What the build before left at Apple (found by its profiles' name) is
removed first, because Apple allows only a few distribution certificates."""
import base64, json, os, pathlib, plistlib, re, subprocess, sys, time, urllib.error, urllib.request
import jwt

TMP = pathlib.Path(os.environ["RUNNER_TEMP"])
IDS = {"com.samutnotes.app": "app", "com.samutnotes.app.widgets": "widgets"}
NAME = "SamutNotes store "
key = (TMP / f"keys/AuthKey_{os.environ['KEY_ID']}.p8").read_text()
now = int(time.time())
token = jwt.encode({"iss": os.environ["ISSUER"], "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"}, key, algorithm="ES256",
                   headers={"kid": os.environ["KEY_ID"], "typ": "JWT"})


def asc(method, path, body=None, again=4):
    req = urllib.request.Request("https://api.appstoreconnect.apple.com" + path, method=method, data=json.dumps(body).encode() if body else None,
                                 headers={"Authorization": f"Bearer {token}", "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            raw = r.read()
            return json.loads(raw) if raw else None
    except urllib.error.HTTPError as e:
        if method == "DELETE" and e.code == 404:
            return None
        sys.exit(f"::error::Apple said {e.code} to {method} {path.split('?')[0]}: {e.read().decode()[:500]}")
    except (urllib.error.URLError, TimeoutError, ConnectionError) as e:
        # Apple didn't answer. Asking or deleting twice does no harm; making something twice would
        if method == "POST" or again == 0:
            raise
        print(f"Apple didn't answer ({e}); trying again")
        time.sleep(15)
        return asc(method, path, body, again - 1)


def run(*a, **k):
    r = subprocess.run(a, capture_output=True, text=True, **k)
    if r.returncode:
        sys.exit(f"::error::{a[0]} {a[1]} failed: {r.stderr[-400:]}")
    return r.stdout


# what the build before left
old = [p for p in asc("GET", "/v1/profiles?limit=200")["data"] if p["attributes"]["name"].startswith(NAME)]
certs = {c["id"] for p in old for c in asc("GET", f"/v1/profiles/{p['id']}/certificates?limit=50")["data"]}
for p in old:
    asc("DELETE", f"/v1/profiles/{p['id']}")
for c in certs:
    asc("DELETE", f"/v1/certificates/{c}")
print(f"Removed {len(old)} profiles and {len(certs)} certificates of the build before")

# a certificate
d = TMP / "signing"
d.mkdir(mode=0o700, exist_ok=True)
ssl = "/usr/bin/openssl"
run(ssl, "req", "-new", "-newkey", "rsa:2048", "-nodes", "-keyout", str(d / "k.pem"), "-out", str(d / "r.csr"), "-subj", "/CN=SamutNotes build/C=TH")
cert = asc("POST", "/v1/certificates", {"data": {"type": "certificates", "attributes": {"certificateType": "DISTRIBUTION", "csrContent": (d / "r.csr").read_text()}}})["data"]
(d / "c.cer").write_bytes(base64.b64decode(cert["attributes"]["certificateContent"]))
run(ssl, "x509", "-inform", "DER", "-in", str(d / "c.cer"), "-out", str(d / "c.pem"))
pw = base64.b16encode(os.urandom(16)).decode()
print("::add-mask::" + pw)
run(ssl, "pkcs12", "-export", "-inkey", str(d / "k.pem"), "-in", str(d / "c.pem"), "-out", str(d / "c.p12"), "-passout", "pass:" + pw)
chain = str(TMP / "samut.keychain-db")
run("security", "create-keychain", "-p", pw, chain)
run("security", "set-keychain-settings", "-lut", "7200", chain)
run("security", "unlock-keychain", "-p", pw, chain)
run("security", "import", str(d / "c.p12"), "-k", chain, "-P", pw, "-T", "/usr/bin/codesign", "-T", "/usr/bin/security")
urllib.request.urlretrieve("https://www.apple.com/certificateauthority/AppleWWDRCAG3.cer", d / "g3.cer")
subprocess.run(["security", "import", str(d / "g3.cer"), "-k", chain], capture_output=True)
run("security", "set-key-partition-list", "-S", "apple-tool:,apple:,codesign:", "-s", "-k", pw, chain)
others = [x.strip().strip('"') for x in run("security", "list-keychains", "-d", "user").splitlines() if x.strip()]
run("security", "list-keychains", "-d", "user", "-s", chain, *others)
found = run("security", "find-identity", "-v", "-p", "codesigning", chain)
if "Apple Distribution" not in found:
    sys.exit("::error::The certificate isn't usable on this Mac: " + found[-300:])

# the profiles
places = [pathlib.Path.home() / "Library/Developer/Xcode/UserData/Provisioning Profiles", pathlib.Path.home() / "Library/MobileDevice/Provisioning Profiles"]
for p in places:
    p.mkdir(parents=True, exist_ok=True)
have = {b["attributes"]["identifier"]: b["id"] for b in asc("GET", "/v1/bundleIds?limit=200")["data"]}
# what the app may do, before its profile is made
caps = {c["attributes"]["capabilityType"] for c in asc("GET", f"/v1/bundleIds/{have['com.samutnotes.app']}/bundleIdCapabilities")["data"]}
if "APPLE_ID_AUTH" not in caps:
    asc("POST", "/v1/bundleIdCapabilities", {"data": {"type": "bundleIdCapabilities", "attributes": {"capabilityType": "APPLE_ID_AUTH", "settings": [
        {"key": "APPLE_ID_AUTH_APP_CONSENT", "options": [{"key": "PRIMARY_APP_CONSENT"}]}]}, "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": have["com.samutnotes.app"]}}}}})
    print("Sign in with Apple: switched on for the app's id")
names = {}
for ident, short in IDS.items():
    names[ident] = NAME + short + " " + os.environ.get("GITHUB_RUN_ID", str(now))
    a = asc("POST", "/v1/profiles", {"data": {"type": "profiles", "attributes": {"name": names[ident], "profileType": "IOS_APP_STORE"}, "relationships": {
        "bundleId": {"data": {"type": "bundleIds", "id": have[ident]}}, "certificates": {"data": [{"type": "certificates", "id": cert["id"]}]}}}})["data"]["attributes"]
    for p in places:
        (p / f"{a['uuid']}.mobileprovision").write_bytes(base64.b64decode(a["profileContent"]))

# both targets use them
proj = pathlib.Path("ios/App/App.xcodeproj/project.pbxproj")
s, n = proj.read_text(), 0


def manual(m):
    global n
    block = m.group(0)
    ident = re.search(r"PRODUCT_BUNDLE_IDENTIFIER = ([\w.]+);", block)
    if not ident or ident.group(1) not in names:
        return block
    n += 1
    block = re.sub(r"\n\s*(?:CODE_SIGN_STYLE|\"?CODE_SIGN_IDENTITY[^=\n]*|PROVISIONING_PROFILE_SPECIFIER) = [^;]*;", "", block)
    return block.replace("buildSettings = {", "buildSettings = {\n\t\t\t\tCODE_SIGN_STYLE = Manual;\n\t\t\t\tCODE_SIGN_IDENTITY = \"Apple Distribution\";\n"
                         "\t\t\t\t\"CODE_SIGN_IDENTITY[sdk=iphoneos*]\" = \"Apple Distribution\";\n"
                         f"\t\t\t\tPROVISIONING_PROFILE_SPECIFIER = \"{names[ident.group(1)]}\";", 1)


s = re.sub(r"buildSettings = \{.*?\n\t\t\t\};", manual, s, flags=re.S)
if n != 4:
    sys.exit(f"::error::{n} build settings changed, not 4")
proj.write_text(s)
(TMP / "ExportOptions.plist").write_bytes(plistlib.dumps({
    "method": "app-store-connect", "destination": "upload", "teamID": os.environ["TEAM"], "signingStyle": "manual", "signingCertificate": "Apple Distribution",
    "provisioningProfiles": names, "manageAppVersionAndBuildNumber": False, "testFlightInternalTestingOnly": False}))
print("Ready to sign for the App Store")
