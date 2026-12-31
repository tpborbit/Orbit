"""Turns this checkout into the app of the owner's own Apple account: SamutNotes, com.samutnotes.app.

Run in the build only (nothing is committed): the app in the first account, com.ponpaul.orbit, can still be built
until every tester has moved. Both can be on one iPad, so everything that must not be shared gets the new name: the
app's id, its widgets, its sign-in link, its keychain group and its iCloud place. The file types keep their names, so
both open the same files.
"""
import pathlib, re, sys

OLD, NEW, NAME = "com.ponpaul.orbit", "com.samutnotes.app", "SamutNotes"
FILE_TYPES = r"(?!\.(?:file|goodnotes|notability-note|anki-apkg|anki-colpkg)\b)"
root = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".")
files = [root / "capacitor.config.ts", root / "src/native/index.ts", root / "ios/App/App.xcodeproj/project.pbxproj"]
for d in ["ios/App/App", "ios/App/OrbitWidgets", "native/orbit-native/ios/Sources"]:
    files += [p for p in sorted((root / d).rglob("*")) if p.suffix in (".swift", ".plist", ".entitlements")]
n = 0
for p in files:
    s = p.read_text()
    t, k = re.subn(re.escape(OLD) + FILE_TYPES, NEW, s)
    if k:
        p.write_text(t)
        n += k
        print(f"{p.relative_to(root)}: {k}")
info = root / "ios/App/App/Info.plist"
s = info.read_text()
t, k = re.subn(r"(<key>CFBundleDisplayName</key>\s*<string>)[^<]*", r"\g<1>" + NAME, s)
info.write_text(t)
# Sign in with Apple (the app's id is given it in store_signing.py)
ent = root / "ios/App/App/App.entitlements"
e = ent.read_text()
if "com.apple.developer.applesignin" not in e:
    ent.write_text(e.replace("<dict>", "<dict>\n\t<key>com.apple.developer.applesignin</key>\n\t<array>\n\t\t<string>Default</string>\n\t</array>", 1))
if n < 15 or k != 1:
    sys.exit(f"something moved: {n} names and {k} display names changed")
print(f"This build is {NAME} ({NEW})")
