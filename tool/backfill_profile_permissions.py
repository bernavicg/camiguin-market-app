#!/usr/bin/env python3
"""Grant signed-in users read access to every `profiles` document.

Older rows were created with only `read("label:admin")` / per-user permissions,
so they never appeared in Admin -> Users. This script adds `read("users")` to
any row that lacks it, keeping all existing permissions intact.

Usage (from the project root):

    python3 tool/backfill_profile_permissions.py [--dry-run]

Credentials are read from .env.local (APPWRITE_API_KEY, VITE_APPWRITE_ENDPOINT,
VITE_APPWRITE_PROJECT_ID, VITE_APPWRITE_DATABASE_ID) or the matching env vars.
"""

import json
import os
import sys
import urllib.parse
import urllib.request
import urllib.error


def _read_env_file(path):
    values = {}
    try:
        with open(path, encoding="utf-8") as fh:
            for line in fh:
                line = line.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                key, _, value = line.partition("=")
                values[key.strip()] = value.strip().strip("'\"")
    except FileNotFoundError:
        pass
    return values


def _value(name, env):
    if name in os.environ:
        return os.environ[name]
    return env.get(name)


def _request(url, key, project, method="GET", data=None):
    body = json.dumps(data).encode() if data is not None else None
    req = urllib.request.Request(
        url, data=body, method=method,
        headers={
            "X-Appwrite-Key": key,
            "X-Appwrite-Project": project,
            "content-type": "application/json",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            raw = resp.read()
            return resp.status, json.loads(raw) if raw else {}
    except urllib.error.HTTPError as exc:
        return exc.code, exc.read().decode()[:300]


def main():
    dry_run = "--dry-run" in sys.argv
    env = _read_env_file(".env.local")
    key = _value("APPWRITE_API_KEY", env)
    endpoint = _value("VITE_APPWRITE_ENDPOINT", env)
    project = _value("VITE_APPWRITE_PROJECT_ID", env)
    database = _value("VITE_APPWRITE_DATABASE_ID", env)
    if not all((key, endpoint, project, database)):
        print("Missing credentials: set APPWRITE_API_KEY, VITE_APPWRITE_ENDPOINT, "
              "VITE_APPWRITE_PROJECT_ID and VITE_APPWRITE_DATABASE_ID "
              "(in .env.local or the environment).", file=sys.stderr)
        return 1

    base = f"{endpoint}/databases/{database}/collections/profiles/documents"
    updated = skipped = failed = 0
    offset = 0
    while True:
        q = "&".join("queries[]=" + urllib.parse.quote(json.dumps(v)) for v in (
            {"method": "limit", "values": [100]},
            {"method": "offset", "values": [offset]},
        ))
        status, page = _request(f"{base}?{q}", key=key, project=project)
        if status != 200:
            print(f"Listing failed ({status}): {page}", file=sys.stderr)
            return 1
        docs = page.get("documents", [])
        for doc in docs:
            perms = list(doc.get("$permissions", []))
            if 'read("users")' in perms:
                skipped += 1
                continue
            new_perms = perms + ['read("users")']
            if dry_run:
                updated += 1
                continue
            payload = {"permissions": new_perms}
            if doc.get("displayName") is not None:
                payload["data"] = {"displayName": doc["displayName"]}
            status, body = _request(
                f"{base}/{doc['$id']}", key=key, project=project,
                method="PATCH", data=payload,
            )
            if status < 300:
                updated += 1
            else:
                failed += 1
                print(f"failed {doc['$id']}: {status} {body}", file=sys.stderr)
        if len(docs) < 100:
            break
        offset += 100

    mode = " (dry run)" if dry_run else ""
    print(f"updated={updated} skipped={skipped} failed={failed}{mode}")
    return 0 if failed == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
