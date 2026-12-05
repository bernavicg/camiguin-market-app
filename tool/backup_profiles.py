#!/usr/bin/env python3
"""Export (and optionally restore) the `profiles` documents in Appwrite.

Usage:
  APPWRITE_API_KEY=... python3 tool/backup_profiles.py export backup/profiles.json
  APPWRITE_API_KEY=... python3 tool/backup_profiles.py restore backup/profiles.json

The export is a plain JSON file with every document, so the rows can be
recreated exactly (same document id, permissions and fields) if a cleanup was
a mistake. Nothing is deleted by this script.
"""

import json
import os
import sys
import urllib.parse
import urllib.request

ENDPOINT = "https://sgp.cloud.appwrite.io/v1"
PROJECT = "6b1155dc0036000f2be2"
DATABASE = "market"
COLLECTION = "profiles"
PAGE = 100


def _request(method, path, key, params=None, as_json=False):
    url = f"{ENDPOINT}{path}"
    body = None
    headers = {"X-Appwrite-Project": PROJECT, "X-Appwrite-Key": key}
    if params and method == "GET":
        # Appwrite here accepts JSON query objects, e.g. {"method":"limit"}.
        pairs = [(name, json.dumps(value) if not isinstance(value, str) else value)
                 for name, value in params]
        url += "?" + urllib.parse.urlencode(pairs)
    elif params:
        body = urllib.parse.urlencode(params).encode()
        headers["Content-Type"] = "application/x-www-form-urlencoded"
    request = urllib.request.Request(url, data=body, headers=headers, method=method)
    with urllib.request.urlopen(request) as response:
        payload = response.read()
    if not payload:
        return {}
    return json.loads(payload) if as_json else json.loads(payload)


def export(key, destination):
    documents = []
    offset = 0
    while True:
        page = _request(
            "GET",
            f"/databases/{DATABASE}/collections/{COLLECTION}/documents",
            key,
            params=[
                ("queries[]", {"method": "limit", "values": [PAGE]}),
                ("queries[]", {"method": "offset", "values": [offset]}),
            ],
        )
        batch = page.get("documents", [])
        documents.extend(batch)
        offset += len(batch)
        if not batch or offset >= page.get("total", 0):
            break

    os.makedirs(os.path.dirname(os.path.abspath(destination)), exist_ok=True)
    with open(destination, "w", encoding="utf-8") as handle:
        json.dump(
            {
                "endpoint": ENDPOINT,
                "project": PROJECT,
                "database": DATABASE,
                "collection": COLLECTION,
                "total": len(documents),
                "documents": documents,
            },
            handle,
            indent=1,
        )
    print(f"exported {len(documents)} documents to {destination}")


def restore(key, source):
    with open(source, encoding="utf-8") as handle:
        payload = json.load(handle)

    restored = 0
    for document in payload["documents"]:
        data = {
            key_name: value
            for key_name, value in document.items()
            if not key_name.startswith("$")
        }
        params = [
            ("documentId", document["$id"]),
            ("data", json.dumps(data)),
        ]
        for permission in document.get("$permissions", []):
            params.append(("permissions[]", permission))
        try:
            _request(
                "POST",
                f"/databases/{DATABASE}/collections/{COLLECTION}/documents",
                key,
                params=params,
            )
            restored += 1
        except urllib.error.HTTPError as error:
            if error.code == 409:  # already exists
                continue
            print(f"failed {document['$id']}: {error.code} {error.reason}")
    print(f"restored {restored} of {payload['documents']} documents")


def main():
    if len(sys.argv) != 3 or sys.argv[1] not in {"export", "restore"}:
        print(__doc__)
        return 1
    key = os.environ.get("APPWRITE_API_KEY", "").strip()
    if not key:
        print("APPWRITE_API_KEY is not set")
        return 1
    if sys.argv[1] == "export":
        export(key, sys.argv[2])
    else:
        restore(key, sys.argv[2])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
