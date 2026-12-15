#!/usr/bin/env python3
"""Read-only Roblox Cloud Instance API extractor."""

import os
import json
import time
import random
import hashlib
import re
import shutil
import urllib.request
import urllib.error
from pathlib import Path
from urllib.parse import urlencode

KEY = os.environ.get("ROBLOX_API_KEY")
UNIVERSE = "10787454922"
PLACE = "116503290877139"
BASE = f"universes/{UNIVERSE}/places/{PLACE}"

OUT = Path("backups/roblox_inspection")
RAW = OUT / "raw_instances"
SOURCES = OUT / "scripts"
CHECKPOINT = OUT / "checkpoint.json"
REQUIRED = {"ReplicatedStorage", "ServerScriptService"}

MAX_RETRIES = 6
TIMEOUT = 45
MAX_POLLS = 60


class NotFoundError(Exception):
    pass


def atomic_json(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    temp = path.with_suffix(path.suffix + ".tmp")
    temp.write_text(json.dumps(data, indent=2), encoding="utf-8")
    os.replace(temp, path)


def atomic_text(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    temp = path.with_suffix(path.suffix + ".tmp")
    temp.write_text(data, encoding="utf-8")
    os.replace(temp, path)


def api(path, params=None):
    url = "https://apis.roblox.com/cloud/v2/" + path
    if params:
        url += "?" + urlencode(params)

    for attempt in range(MAX_RETRIES):
        req = urllib.request.Request(
            url, headers={"x-api-key": KEY}
        )
        try:
            with urllib.request.urlopen(req, timeout=TIMEOUT) as response:
                return json.loads(response.read())

        except urllib.error.HTTPError as error:
            body = error.read().decode("utf-8", errors="replace")
            if error.code == 404:
                raise NotFoundError(body[:1000])

            if error.code != 429 and not 500 <= error.code <= 599:
                raise RuntimeError(f"HTTP {error.code}: {body[:1000]}")

            if attempt == MAX_RETRIES - 1:
                raise RuntimeError(f"HTTP {error.code}: {body[:1000]}")

            retry = error.headers.get("Retry-After")
            try:
                delay = float(retry) if retry else min(2 ** attempt + random.random(), 60)
            except ValueError:
                delay = min(2 ** attempt + random.random(), 60)

            print(f"Retrying HTTP {error.code} in {delay:.1f}s")
            time.sleep(delay)

        except (urllib.error.URLError, TimeoutError, OSError) as error:
            if attempt == MAX_RETRIES - 1:
                raise RuntimeError(f"Network failure: {error}") from error
            delay = min(2 ** attempt + random.random(), 60)
            print(f"Network retry in {delay:.1f}s")
            time.sleep(delay)


def raise_operation_error(error):
    if isinstance(error, dict):
        code = error.get("code")
        message = json.dumps(error)
        if str(code) == "404":
            raise NotFoundError(message)
        raise RuntimeError(message)
    raise RuntimeError(str(error))


def operation(path, params=None):
    result = api(path, params)

    if result.get("done"):
        if result.get("error"):
            raise_operation_error(result["error"])
        return result

    op_path = result.get("path")
    if not op_path:
        raise RuntimeError("Missing operation path: " + json.dumps(result)[:1000])

    for attempt in range(MAX_POLLS):
        result = api(op_path)
        if result.get("done"):
            if result.get("error"):
                raise_operation_error(result["error"])
            return result
        time.sleep(min(2 + attempt, 10))

    raise TimeoutError(f"Operation timed out: {op_path}")


def unwrap(result):
    value = result.get("response", result)
    return value if isinstance(value, dict) else result


def list_children(instance_id, token=None):
    params = {"page_token": token} if token else None
    return unwrap(operation(
        f"{BASE}/instances/{instance_id}:listChildren", params
    ))


def get_instance(instance_id):
    return unwrap(operation(f"{BASE}/instances/{instance_id}"))


def find_source(value):
    if isinstance(value, dict):
        for key, child in value.items():
            if key.lower() == "source" and isinstance(child, str):
                return child
        for child in value.values():
            found = find_source(child)
            if found is not None:
                return found
    elif isinstance(value, list):
        for child in value:
            found = find_source(child)
            if found is not None:
                return found
    return None


def script_class(details):
    if not isinstance(details, dict):
        return None
    for name in ("Script", "LocalScript", "ModuleScript"):
        if name in details:
            return name
    return None


def safe_name(name):
    return re.sub(r"[^a-zA-Z0-9_.-]+", "_", name)[:80] or "unnamed"


def digest(value, length=16):
    return hashlib.sha256(value.encode()).hexdigest()[:length]


def fresh_state():
    return {
        "queue": [{"id": "root", "path": ""}],
        "queued": ["root"],
        "inventory": {},
        "errors": [],
        "completed": [],
        "processed": [],
        "script_objects_seen": 0,
        "sources_extracted": 0,
        "unavailable_instances": [],
        "unavailable_parents": [],
        "started_at": time.time(),
    }


def save(state):
    atomic_json(CHECKPOINT, state)


def backup_old_metadata():
    files = [
        CHECKPOINT,
        OUT / "inventory.json",
        OUT / "errors.json",
        OUT / "report.json",
        OUT / "unavailable_instances.json",
    ]
    existing = [p for p in files if p.exists()]
    if not existing:
        return

    folder = OUT / f"previous_scan_{int(time.time())}"
    folder.mkdir(parents=True, exist_ok=True)
    for path in existing:
        shutil.copy2(path, folder / path.name)
    print(f"Previous scan metadata backed up: {folder}")


def enqueue(state, instance_id, path):
    if instance_id in state["queued"]:
        return
    if instance_id in state["completed"]:
        return
    state["queue"].append({"id": instance_id, "path": path})
    state["queued"].append(instance_id)


def process_instance(item, parent_path, state):
    engine = item.get("engineInstance", {})
    instance_id = engine.get("Id")
    name = engine.get("Name", "Unknown")
    details = engine.get("Details", {})
    path = f"{parent_path}/{name}" if parent_path else f"/{name}"

    if not instance_id:
        state["errors"].append({
            "category": "missing_id",
            "path": path,
        })
        return

    entry = {
        "id": instance_id,
        "name": name,
        "path": path,
        "details": details,
        "hasChildren": bool(item.get("hasChildren", False)),
    }
    state["inventory"][instance_id] = entry

    if item.get("hasChildren"):
        enqueue(state, instance_id, path)

    if instance_id in state["processed"]:
        return

    try:
        full = get_instance(instance_id)
        entry["fullInstance"] = full

        raw_path = RAW / (digest(instance_id) + ".json")
        atomic_json(raw_path, full)

        full_engine = full.get("engineInstance", {})
        full_details = full_engine.get("Details", details)
        entry["details"] = full_details

        kind = script_class(full_details)
        if kind:
            state["script_objects_seen"] += 1
            source = find_source(full_details)

            if source is not None:
                filename = (
                    safe_name(name) + "_" + digest(instance_id, 12) + ".luau"
                )
                source_path = SOURCES / filename
                atomic_text(source_path, source)

                entry["sourceFile"] = str(source_path)
                entry["scriptClass"] = kind
                entry["sourceBytes"] = len(source.encode("utf-8"))
                state["sources_extracted"] += 1
                print(f"EXTRACTED {kind}: {path}")
            else:
                entry["sourceStatus"] = "source_not_returned"
                print(f"NO SOURCE: {path}")

        state["processed"].append(instance_id)

    except NotFoundError as error:
        entry["fetchStatus"] = "unavailable_404"
        state["unavailable_instances"].append({
            "id": instance_id,
            "name": name,
            "path": path,
            "reason": str(error),
        })
        state["processed"].append(instance_id)
        print(f"UNAVAILABLE INSTANCE: {path}")

    except Exception as error:
        state["errors"].append({
            "category": "get_instance",
            "path": path,
            "error": str(error),
        })
        print(f"FETCH ERROR: {path}: {error}")

    save(state)


def main():
    if not KEY:
        raise SystemExit(
            "ROBLOX_API_KEY is missing. Do not paste your key into chat."
        )

    OUT.mkdir(parents=True, exist_ok=True)
    RAW.mkdir(parents=True, exist_ok=True)
    SOURCES.mkdir(parents=True, exist_ok=True)

    flag = OUT / "fresh_scan_started.flag"

    # Back up old metadata and start a fresh traversal exactly once.
    if not flag.exists():
        backup_old_metadata()
        state = fresh_state()
        atomic_text(flag, str(time.time()))
        save(state)
        print("Starting a fresh hierarchy scan.")
    elif CHECKPOINT.exists():
        state = json.loads(CHECKPOINT.read_text(encoding="utf-8"))
        print("Resuming the current scan.")
    else:
        state = fresh_state()
        save(state)

    # Backward-compatible defaults.
    defaults = fresh_state()
    for key, value in defaults.items():
        state.setdefault(key, value)

    print("=" * 60)
    print("ROBLOX READ-ONLY PLACE EXTRACTOR")
    print("Universe:", UNIVERSE)
    print("Place:", PLACE)
    print("No Roblox instances will be modified.")
    print("=" * 60)

    while state["queue"]:
        parent = state["queue"].pop(0)
        parent_id = parent["id"]
        parent_path = parent["path"]

        if parent_id in state["completed"]:
            save(state)
            continue

        print(f"\nSCANNING: {parent_path or '/'}")
        token = None
        page = 0

        try:
            while True:
                result = list_children(parent_id, token)
                children = result.get("instances", [])
                page += 1
                print(f"  Page {page}: {len(children)} instances")

                for child in children:
                    process_instance(child, parent_path, state)

                token = (
                    result.get("nextPageToken")
                    or result.get("next_page_token")
                )
                save(state)

                if not token:
                    break

            state["completed"].append(parent_id)
            save(state)

        except NotFoundError as error:
            state["unavailable_parents"].append({
                "id": parent_id,
                "path": parent_path or "/",
                "reason": str(error),
            })
            save(state)
            print(f"UNAVAILABLE PARENT: {parent_path or '/'}")

        except Exception as error:
            state["queue"].append(parent)
            state["errors"].append({
                "category": "list_children",
                "path": parent_path or "/",
                "error": str(error),
            })
            save(state)
            print("Scan paused. Run again to resume.")
            break

    inventory = sorted(
        state["inventory"].values(),
        key=lambda item: item.get("path", "")
    )

    found = {
        item["name"] for item in inventory
        if item.get("name") in REQUIRED
    }
    missing = sorted(REQUIRED - found)
    pending = len(state["queue"])

    list_errors = [
        e for e in state["errors"]
        if e.get("category") == "list_children"
    ]

    complete = (
        pending == 0
        and not list_errors
        and not missing
    )

    report = {
        "universe_id": UNIVERSE,
        "place_id": PLACE,
        "read_only": True,
        "instances_found": len(inventory),
        "script_objects_seen": state["script_objects_seen"],
        "scripts_with_source": sum(
            1 for item in inventory if item.get("sourceFile")
        ),
        "errors": len(state["errors"]),
        "unavailable_instances": len(state["unavailable_instances"]),
        "unavailable_parents": len(state["unavailable_parents"]),
        "required_services_found": sorted(found),
        "required_services_missing": missing,
        "completed_parents": len(state["completed"]),
        "pending_parents": pending,
        "complete": complete,
        "started_at": state["started_at"],
        "finished_at": time.time(),
    }

    atomic_json(OUT / "inventory.json", inventory)
    atomic_json(OUT / "errors.json", state["errors"])
    atomic_json(
        OUT / "unavailable_instances.json",
        state["unavailable_instances"],
    )
    atomic_json(
        OUT / "unavailable_parents.json",
        state["unavailable_parents"],
    )
    atomic_json(OUT / "report.json", report)
    save(state)

    print("\n" + "=" * 60)
    print("EXTRACTION REPORT")
    print(json.dumps(report, indent=2))
    print("=" * 60)

    if complete:
        print("HIERARCHY SCAN COMPLETE.")
    else:
        print("HIERARCHY SCAN INCOMPLETE.")
        print("Checkpoint preserved; no need to start over.")
        if missing:
            print("Missing services:", ", ".join(missing))
        if pending:
            print("Pending parents:", pending)


if __name__ == "__main__":
    main()
