"""Temporary: makes project.yml build the app alone for the Mac itself (Catalyst), for measuring frames without a simulator."""
import re, pathlib
p = pathlib.Path("ios/DossierTap/project.yml"); t = p.read_text()
for n in ("DossierTapLive", "DossierShare", "DossierWatch"):
    t = re.sub(rf"^      - target: {n}.*\n", "", t, flags=re.M)
t = t.replace('        PRODUCT_NAME: Dossier\n', '        PRODUCT_NAME: Dossier\n        SUPPORTS_MACCATALYST: YES\n        CODE_SIGN_ENTITLEMENTS: ""\n', 1)
t = t.replace('TARGETED_DEVICE_FAMILY: "1" # 1.0', 'TARGETED_DEVICE_FAMILY: "1,2" # 1.0', 1)
p.write_text(t)
