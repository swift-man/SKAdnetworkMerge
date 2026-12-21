"""Collect candidate IDs. Never promote unreviewed data to catalog.json."""
import argparse
import datetime
import fcntl
import html
import hashlib
import json
from pathlib import Path
import re
import shutil
import sys
import tempfile
import urllib.request
from urllib.parse import urlsplit

ID = re.compile(r"[a-z0-9]{10}\.skadnetwork", re.I | re.ASCII)
ROOT = Path(__file__).resolve().parents[1]
URL_TAIL = r"(?:[a-zA-Z0-9._~!$&'()*+,;=:@/?-]|%[0-9a-fA-F]{2})*"
SOURCE_URL = re.compile(rf"https://[a-zA-Z0-9.-]+(?::[0-9]+)?(?:[/?]{URL_TAIL})?(?:#{URL_TAIL})?")


def extract_ids(payload, source_format):
    if source_format == "json":
        value = json.loads(payload)

        def strings(node):
            if isinstance(node, str):
                yield node
            elif isinstance(node, dict):
                for child in node.values():
                    yield from strings(child)
            elif isinstance(node, list):
                for child in node:
                    yield from strings(child)

        values = strings(value)
    elif source_format == "html":
        # Only inspect code examples that explicitly contain the SKAdNetwork array.
        blocks = re.findall(r"<pre\b[^>]*>(.*?)</pre>", payload, re.S | re.I)
        decoded = [html.unescape(re.sub(r"<[^>]+>", "", block)) for block in blocks]
        values = []
        for block in decoded:
            block = re.sub(r"<!--.*?(?:-->|\Z)", " ", block, flags=re.S)
            if "SKAdNetworkItems" not in block:
                continue
            elements = re.findall(r"<string\b[^>]*>(.*?)</string\s*>", block, re.S | re.I)
            if elements:
                values.extend(elements)
            elif "<string" not in block.lower():
                values.extend(re.split(r"[\s,;<>]+", block))
    else:
        raise ValueError("Unsupported collection format")
    ids = sorted({value.strip().lower() for value in values if ID.fullmatch(value.strip())})
    if not ids:
        raise ValueError("No IDs found; retaining prior data")
    return ids


def fetch(source):
    request = urllib.request.Request(source["downloadURL"], headers={"User-Agent": "SKANMerge/1.0"})
    with urllib.request.urlopen(request, timeout=30) as response:
        data = response.read(5_000_001)
    if len(data) > 5_000_000:
        raise ValueError("Source exceeds 5MB")
    return extract_ids(data.decode("utf-8"), source["format"])


def candidate_batch(paths):
    rows = []
    for path in sorted(paths):
        row = json.loads(path.read_text(encoding="utf-8"))
        row.pop("collectedAt", None)
        rows.append(row)
    return hashlib.sha256(json.dumps(rows, sort_keys=True).encode()).hexdigest()[:20]


def write_candidate(path, candidate):
    replace_files({path: json.dumps(candidate, ensure_ascii=False, indent=2) + "\n"})


def replace_files(files):
    # Stage on the same filesystem. Publish the catalog last, restoring earlier
    # replacements on a write error. A process crash still requires git recovery.
    parent = next(iter(files)).parent
    directory = Path(tempfile.mkdtemp(dir=parent, prefix=".skan-stage-")).resolve()
    preserve = False
    try:
        staged = []
        for index, (path, text) in enumerate(files.items()):
            temporary = directory / str(index)
            temporary.write_text(text, encoding="utf-8")
            backup = None
            if path.exists():
                backup = temporary.with_suffix(".old")
                backup.write_bytes(path.read_bytes())
            staged.append((path, temporary, backup))
        published = []
        try:
            for path, temporary, backup in staged:
                temporary.replace(path)
                published.append((path, backup))
        except OSError:
            preserve = True
            failures = []
            for path, backup in reversed(published):
                try:
                    if backup is None:
                        path.unlink()
                    else:
                        backup.replace(path)
                except OSError as error:
                    failures.append(f"{path} (backup={backup}): {error}")
            if failures:
                raise RuntimeError(f"Rollback failed. Recovery directory: {directory}\n" + "\n".join(failures))
            preserve = False
            raise
    finally:
        if not preserve:
            shutil.rmtree(directory)



def collect(root=ROOT):
    sources = json.loads((root / "sources.json").read_text(encoding="utf-8"))
    catalog = json.loads((root / "catalog.json").read_text(encoding="utf-8"))
    baseline = {entry["id"]: entry for entry in catalog["entries"]}
    failures = []
    for source in sources:
        if source["format"] == "manual":
            print(f"{source['id']}: manual review required")
            continue
        try:
            ids = fetch(source)
            path = root / "candidates" / f"{source['id']}.json"
            old_candidate = json.loads(path.read_text(encoding="utf-8")) if path.exists() else None
            candidate = {"id": source["id"], "sourceURL": source["sourceURL"], "identifiers": ids}
            old_ids = set(baseline.get(source["id"], {}).get("identifiers", []))
            print(f"{source['id']}: {len(ids)} IDs, +{len(set(ids) - old_ids)} / -{len(old_ids - set(ids))}")
            if old_candidate and all(old_candidate.get(key) == value for key, value in candidate.items()):
                continue
            if old_ids == set(ids) and not old_candidate:
                continue
            candidate["collectedAt"] = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
            path.parent.mkdir(parents=True, exist_ok=True)
            write_candidate(path, candidate)
        except Exception as error:
            failures.append(source["id"])
            print(f"{source['id']}: {error}", file=sys.stderr)
    return 1 if failures else 0


def review_snapshot(source_id, root):
    if not re.fullmatch(r"[a-z0-9-]+", source_id):
        raise ValueError("Invalid source ID")
    data = (root / "candidates" / f"{source_id}.json").read_bytes()
    catalog = json.loads((root / "catalog.json").read_text(encoding="utf-8"))
    matches = [entry for entry in catalog["entries"] if entry["id"] == source_id]
    if len(matches) > 1:
        raise ValueError("Duplicate catalog source")
    previous = matches[0] if matches else None
    # Bind only this source's baseline, so independent approvals can proceed.
    baseline = json.dumps(previous, sort_keys=True, separators=(",", ":")).encode("utf-8")
    digest = hashlib.sha256(data + b"\0" + baseline).hexdigest()
    return data, catalog, previous, digest


def review(source_id, root=ROOT):
    data, _, previous, digest = review_snapshot(source_id, root)
    candidate = json.loads(data.decode("utf-8"))
    if candidate["id"] != source_id:
        raise ValueError("Candidate source mismatch")
    before = {value.lower() for value in previous["identifiers"]} if previous else set()
    after = {value.lower() for value in candidate["identifiers"]}
    print(data.decode("utf-8"))
    for label, values in (("추가", after - before), ("삭제", before - after)):
        print(f"{label} ({len(values)}):", ", ".join(sorted(values)))
    print("SHA256:", digest)


def approve(source_id, reviewed_sha256, root=ROOT):
    # Lock a stable inode: the catalog itself is replaced during publication.
    with (root / ".skan-approval.lock").open("a", encoding="utf-8") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        _approve_locked(source_id, reviewed_sha256, root)


def _approve_locked(source_id, reviewed_sha256, root):
    sources = json.loads((root / "sources.json").read_text(encoding="utf-8"))
    source = next((item for item in sources if item["id"] == source_id), None)
    if source is None:
        raise ValueError("Unknown source")
    data, catalog, _, digest = review_snapshot(source_id, root)
    if digest != reviewed_sha256:
        raise ValueError("Candidate or catalog entry changed (digest mismatch); review again")
    candidate = json.loads(data.decode("utf-8"))
    # urlsplit silently drops tabs/newlines and accepts unescaped path characters.
    raw = candidate["sourceURL"]
    if not isinstance(raw, str) or not SOURCE_URL.fullmatch(raw):
        raise ValueError("Invalid HTTPS source URL")
    location = urlsplit(raw)
    if location.scheme != "https" or not location.hostname:
        raise ValueError("Expected HTTPS source")
    if location.hostname != urlsplit(source["sourceURL"]).hostname:
        raise ValueError("Unexpected source host")
    ids = candidate["identifiers"]
    if candidate["id"] != source_id or not ids or not all(ID.fullmatch(value) for value in ids):
        raise ValueError("Invalid candidate")
    now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    entry = {"id": source_id, "sourceURL": candidate["sourceURL"], "verifiedAt": now, "identifiers": sorted({value.lower() for value in ids})}
    catalog["entries"] = [item for item in catalog["entries"] if item["id"] != source_id] + [entry]
    catalog["entries"].sort(key=lambda item: item["id"])
    catalog["version"] = now
    docs = root / "vendors"
    docs.mkdir(exist_ok=True)
    document = (
        f"# {source['name']}\n\n출처: {entry['sourceURL']}\n\n검증일: {now}\n\n"
        + "```text\n" + "\n".join(entry["identifiers"]) + "\n```\n"
    )
    replace_files({
        docs / f"{source['name']}.md": document,
        root / "catalog.json": json.dumps(catalog, ensure_ascii=False, indent=2) + "\n",
    })


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument("--review", metavar="SOURCE_ID", help="Show candidate and SHA256 together")
    modes.add_argument("--approve", nargs=2, metavar=("SOURCE_ID", "SHA256"), help="Confirm a reviewed candidate")
    args = parser.parse_args()
    if args.review is not None:
        review(args.review)
    elif args.approve:
        approve(*args.approve)
    else:
        sys.exit(collect())
