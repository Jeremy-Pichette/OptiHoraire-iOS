#!/usr/bin/env python3
"""Revoke the Apple Development certificates that CI runs created.

Every release job archives with automatic signing on a fresh runner, so
Xcode creates a new development certificate through the App Store Connect
API key each time. Those pile up until Apple refuses to create more
("Your account has reached the maximum number of certificates").

This revokes only development certificates created through an API key
(their name contains "Created via API"). Certificates made in Xcode or on
the developer website are left alone, and distribution certificates are
never touched. Development certificates do not sign anything shipped to
TestFlight or the App Store, so revoking them affects no build.

Environment: ASC_KEY_ID, ASC_ISSUER_ID, ASC_PRIVATE_KEY (the .p8 text).
Pass --dry-run to list without revoking.
"""

import json
import os
import sys
import time
import urllib.error
import urllib.request

import jwt

API = "https://api.appstoreconnect.apple.com/v1"
DEVELOPMENT_TYPES = {"DEVELOPMENT", "IOS_DEVELOPMENT", "MAC_APP_DEVELOPMENT"}
MARKER = "Created via API"


def token() -> str:
    now = int(time.time())
    return jwt.encode(
        {"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"},
        os.environ["ASC_PRIVATE_KEY"],
        algorithm="ES256",
        headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"},
    )


def call(method: str, url: str, bearer: str) -> dict:
    request = urllib.request.Request(url, method=method, headers={"Authorization": f"Bearer {bearer}"})
    with urllib.request.urlopen(request, timeout=30) as response:
        body = response.read()
    return json.loads(body) if body else {}


def main() -> int:
    dry_run = "--dry-run" in sys.argv
    bearer = token()
    certificates = []
    url = f"{API}/certificates?limit=200"
    while url:
        page = call("GET", url, bearer)
        certificates += page.get("data", [])
        url = page.get("links", {}).get("next")

    stale = [
        c for c in certificates
        if c["attributes"].get("certificateType") in DEVELOPMENT_TYPES
        and MARKER in (c["attributes"].get("name") or "") + (c["attributes"].get("displayName") or "")
    ]
    for c in certificates:
        a = c["attributes"]
        if a.get("certificateType") in DEVELOPMENT_TYPES:
            print(f"  développement : {a.get('displayName')} / {a.get('name')}")
    print(f"{len(certificates)} certificats, {len(stale)} certificats de développement créés par la CI.")
    failures = 0
    for c in stale:
        a = c["attributes"]
        label = f"{a.get('displayName') or a.get('name')} ({a.get('certificateType')}, expire {a.get('expirationDate', '?')[:10]})"
        if dry_run:
            print(f"  à révoquer : {label}")
            continue
        try:
            call("DELETE", f"{API}/certificates/{c['id']}", bearer)
            print(f"  révoqué : {label}")
        except urllib.error.HTTPError as error:
            failures += 1
            print(f"  échec ({error.code}) : {label}", file=sys.stderr)
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
