import json
import os
import sys
import time
import urllib.error
import urllib.request

import jwt

API = "https://api.appstoreconnect.apple.com"
BUNDLE_ID = "dev.kireyeu.akai"
GROUP_NAME = "Me"
KEY_ID = os.environ["ASC_KEY_ID"]
ISSUER_ID = os.environ["ASC_ISSUER_ID"]
with open(os.environ["ASC_KEY_PATH"]) as handle:
    PRIVATE_KEY = handle.read()


def token():
    now = int(time.time())
    payload = {"iss": ISSUER_ID, "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"}
    return jwt.encode(payload, PRIVATE_KEY, algorithm="ES256", headers={"kid": KEY_ID, "typ": "JWT"})


def call(method, path, body=None):
    data = json.dumps(body).encode() if body is not None else None
    request = urllib.request.Request(API + path, data=data, method=method, headers={
        "Authorization": "Bearer " + token(),
        "Content-Type": "application/json",
    })
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            raw = response.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as error:
        detail = error.read().decode(errors="replace")
        sys.exit(f"{method} {path.split('?')[0]} -> {error.code}: {detail[:600]}")


def ensure_group(app_id):
    groups = call("GET", f"/v1/apps/{app_id}/betaGroups?limit=50")["data"]
    internal = [g for g in groups if g["attributes"].get("isInternalGroup")]
    group = next((g for g in internal if g["attributes"].get("name") == GROUP_NAME), None) or (internal[0] if internal else None)
    if group is None:
        group = call("POST", "/v1/betaGroups", {"data": {
            "type": "betaGroups",
            "attributes": {"name": GROUP_NAME, "isInternalGroup": True, "hasAccessToAllBuilds": True},
            "relationships": {"app": {"data": {"type": "apps", "id": app_id}}},
        }})["data"]
        print(f"Created internal group “{GROUP_NAME}” with access to all builds")
    else:
        print(f"Internal group “{group['attributes'].get('name')}”, access to all builds: {group['attributes'].get('hasAccessToAllBuilds')}")
    return group


def ensure_tester(group):
    users = call("GET", "/v1/users?limit=100&fields[users]=username,firstName,lastName,roles")["data"]
    owners = [u for u in users if "ACCOUNT_HOLDER" in (u["attributes"].get("roles") or [])] or \
             [u for u in users if "ADMIN" in (u["attributes"].get("roles") or [])][:1]
    testers = call("GET", f"/v1/betaGroups/{group['id']}/betaTesters?limit=200&fields[betaTesters]=email")["data"]
    emails = {(t["attributes"].get("email") or "").lower() for t in testers}
    for user in owners:
        attributes = user["attributes"]
        email = attributes.get("username") or ""
        if email.lower() in emails:
            print(f"{attributes.get('firstName', '')} is already a tester in the group")
            continue
        call("POST", "/v1/betaTesters", {"data": {
            "type": "betaTesters",
            "attributes": {"email": email, "firstName": attributes.get("firstName") or "", "lastName": attributes.get("lastName") or ""},
            "relationships": {"betaGroups": {"data": [{"type": "betaGroups", "id": group["id"]}]}},
        }})
        print(f"Added {attributes.get('firstName', '')} to the group")


def latest_builds(app_id):
    result = call("GET", f"/v1/builds?filter[app]={app_id}&sort=-uploadedDate&limit=20"
                         "&include=preReleaseVersion&fields[builds]=version,processingState,uploadedDate,expired,usesNonExemptEncryption,preReleaseVersion"
                         "&fields[preReleaseVersions]=platform,version")
    platforms = {item["id"]: item["attributes"]["platform"] for item in result.get("included", []) if item["type"] == "preReleaseVersions"}
    latest = {}
    for build in result["data"]:
        version_id = ((build.get("relationships") or {}).get("preReleaseVersion") or {}).get("data", {}).get("id")
        platform = platforms.get(version_id, "?")
        latest.setdefault(platform, build)
    return latest


def rename(app_id, name):
    infos = call("GET", f"/v1/apps/{app_id}/appInfos?limit=10")["data"]
    for info in infos:
        state = info["attributes"].get("appStoreState") or info["attributes"].get("state") or "?"
        if state in ("READY_FOR_DISTRIBUTION", "READY_FOR_SALE", "REPLACED_WITH_NEW_INFO"):
            continue
        for item in call("GET", f"/v1/appInfos/{info['id']}/appInfoLocalizations?limit=50")["data"]:
            attributes = item["attributes"]
            if attributes.get("name") == name:
                print(f"App name ({attributes.get('locale')}, {state}) is already {name}")
                continue
            call("PATCH", f"/v1/appInfoLocalizations/{item['id']}", {"data": {
                "type": "appInfoLocalizations", "id": item["id"], "attributes": {"name": name},
            }})
            print(f"App name ({attributes.get('locale')}, {state}): {attributes.get('name')} -> {name}")


def main():
    apps = call("GET", f"/v1/apps?filter[bundleId]={BUNDLE_ID}")["data"]
    if not apps:
        sys.exit(f"No App Store Connect app with bundle id {BUNDLE_ID}")
    app_id = apps[0]["id"]
    if os.environ.get("APP_NAME", "").strip():
        rename(app_id, os.environ["APP_NAME"].strip())
    group = ensure_group(app_id)
    ensure_tester(group)

    deadline = time.time() + float(os.environ.get("WAIT_MINUTES", "25")) * 60
    while True:
        latest = latest_builds(app_id)
        pending = [p for p, b in latest.items() if b["attributes"]["processingState"] == "PROCESSING"]
        if not pending or time.time() > deadline:
            break
        print("Processing: " + ", ".join(f"{p} {latest[p]['attributes']['version']}" for p in pending), flush=True)
        time.sleep(60)

    for platform, build in latest.items():
        attributes = build["attributes"]
        state = attributes["processingState"]
        if state == "VALID" and attributes.get("usesNonExemptEncryption") is None:
            call("PATCH", f"/v1/builds/{build['id']}", {"data": {"type": "builds", "id": build["id"], "attributes": {"usesNonExemptEncryption": False}}})
        if state == "VALID" and not group["attributes"].get("hasAccessToAllBuilds"):
            call("POST", f"/v1/betaGroups/{group['id']}/relationships/builds", {"data": [{"type": "builds", "id": build["id"]}]})
        beta = call("GET", f"/v1/builds/{build['id']}/buildBetaDetail")["data"]["attributes"]
        print(f"{platform} build {attributes['version']}: {state}, internal testing: {beta.get('internalBuildState')}, external testing: {beta.get('externalBuildState')}")
    report_groups(app_id, latest)


def report_groups(app_id, latest):
    for group in call("GET", f"/v1/apps/{app_id}/betaGroups?limit=50")["data"]:
        attributes = group["attributes"]
        testers = call("GET", f"/v1/betaGroups/{group['id']}/betaTesters?limit=200&fields[betaTesters]=state")["data"]
        if attributes.get("hasAccessToAllBuilds"):
            builds = {build["id"] for build in latest.values()}
        else:
            builds = {item["id"] for item in call("GET", f"/v1/betaGroups/{group['id']}/builds?limit=200&fields[builds]=version")["data"]}
        has = ", ".join(f"{platform} {build['attributes']['version']}: {'yes' if build['id'] in builds else 'no'}" for platform, build in latest.items())
        kind = "internal" if attributes.get("isInternalGroup") else "external"
        print(f"Group “{attributes.get('name')}” ({kind}, {len(testers)} testers, all builds: {bool(attributes.get('hasAccessToAllBuilds'))}): {has}")


main()
