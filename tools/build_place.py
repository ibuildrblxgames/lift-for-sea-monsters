#!/usr/bin/env python3
"""Rebuild a Studio export by overlaying the live Luau tree onto its original binary.

Run from the repository root with Python 3.10+ and the exporter dependencies:
    python -m pip install lz4 zstandard
    python tools/build_place.py --out build/LiftForSeaMonsters-Tidebound.rbxl

The input place stays intact. Missing files never delete instances. New folders and
scripts are supported under the three live services. ServerStorage stays frozen.
Use --metadata-dir build/index to regenerate scripts.json and TREE.txt for this build.
"""
from __future__ import annotations

import argparse
from collections import defaultdict
import hashlib
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import uuid

import zstandard
from rbxl_export import Reader, SCRIPT_CLASSES, parse, read_chunks, safe

LIVE = ("ReplicatedStorage", "ServerScriptService", "StarterPlayer")
U32 = struct.Struct("<I")
WIDTHS = {
    0x02: 1,    # Bool
    0x0C: 12,   # IconTint (three all-zero float planes)
    0x12: 4,    # Enum
    0x1B: 8,    # Int64
    0x1C: 4,    # SharedString indices
    0x1F: 16,   # UniqueId
    0x21: 8,    # Capabilities
}


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def pack_string(b):
    return U32.pack(len(b)) + b


def pack_refs(refs):
    prev = 0
    packed = bytearray()
    for ref in refs:
        diff = ref - prev
        packed += struct.pack(">I", (diff << 1) ^ (diff >> 31))
        prev = ref
    return b"".join(packed[i::4] for i in range(4))


def join_planes(existing, count, width, values):
    require(len(existing) == count * width, "Unexpected property width")
    require(all(len(v) == width for v in values), "Incorrect default property size")
    return b"".join(existing[i * count:(i + 1) * count] + bytes(v[i] for v in values)
                    for i in range(width))


def chunks(data):
    """Preserve original compressed bytes for every untouched chunk."""
    offset = 32
    for tag, body in read_chunks(data):
        clen, ulen, reserved = struct.unpack_from("<III", data, offset + 4)
        size = 16 + (clen or ulen)
        require(len(body) == ulen and reserved == 0, "Bad chunk header")
        yield tag, body, data[offset:offset + size]
        offset += size
    require(offset == len(data), "Unexpected bytes beyond END")


def encode_chunk(tag, body):
    packed = zstandard.ZstdCompressor(level=9).compress(body)
    return tag.encode("ascii") + struct.pack("<III", len(packed), len(body), 0) + packed


def script_kind(file):
    # The longer suffixes must win over the plain .luau suffix.
    for kind, suffix in sorted(SCRIPT_CLASSES.items(), key=lambda kv: -len(kv[1])):
        if file.endswith(suffix):
            return kind, file[:-len(suffix)]
    raise ValueError(f"Unrecognized source name: {file}")


def tree_paths(inst):
    paths = {}
    def key(ref):
        if ref not in paths:
            obj = inst[ref]
            parent = obj["parent"]
            paths[ref] = (() if parent is None else key(parent)) + (obj["name"],)
        return paths[ref]
    for ref in inst:
        key(ref)
    return paths


def overlay(inst, source):
    """Resolve actual Explorer paths, including init.luau and collision suffixes."""
    paths = tree_paths(inst)
    by_path = defaultdict(list)
    src_by_path = {}
    parents = {obj["parent"] for obj in inst.values()}
    for ref, obj in inst.items():
        where = paths[ref]
        if where[0] not in LIVE:
            continue
        by_path[where].append(ref)
        suffix = SCRIPT_CLASSES.get(obj["class"])
        if suffix:
            stem = "/".join(map(safe, where)) + ("/init" if ref in parents else "")
            path = stem + suffix
            n = 2
            while path.lower() in src_by_path:
                path = f"{stem}~{n}{suffix}"
                n += 1
            src_by_path[path.lower()] = ref

    edits = {}
    new = defaultdict(list)
    cursor = max(inst) + 1
    def create(where, kind, parent, text=None):
        nonlocal cursor
        require(where not in by_path, f"Duplicate/ambiguous path {where}")
        ref = cursor
        cursor += 1
        by_path[where].append(ref)
        obj = dict(name=where[-1], parent=parent, **{"class": kind})
        if text is not None:
            obj["source"] = text
        inst[ref] = obj
        paths[ref] = where
        new[kind].append(ref)
        return ref

    additions = []
    for service in LIVE:
        for file in sorted((source / service).rglob("*.luau")):
            relative = file.relative_to(source)
            text = file.read_bytes().decode("utf-8")
            ref = src_by_path.get(relative.as_posix().lower())
            if ref is not None:
                if inst[ref].get("source", "") != text:
                    inst[ref]["source"] = text
                    edits[ref] = text.encode("utf-8")
                continue
            kind, stem = script_kind(file.name)
            where = relative.parts[:-1] + (() if stem == "init" else (stem,))
            require(len(where) >= 2 and all(safe(p) == p for p in where),
                    f"Invalid path for new script {relative}")
            additions.append((where, kind, text))

    for where, kind, text in sorted(additions, key=lambda a: (len(a[0]), a[0])):
        parent = None
        for length in range(1, len(where)):
            prefix = where[:length]
            if prefix not in by_path:
                require(length > 1, f"Base place has no service {prefix[0]}")
                create(prefix, "Folder", parent)
            require(len(by_path[prefix]) == 1, f"Ambiguous parent {prefix}")
            parent = by_path[prefix][0]
        create(where, kind, parent, text)

    return new, edits, paths


def property_body(body, r, pname, ptype, refs, extra, edits, objects, paths):
    count = len(refs)
    head = body[:r.p]
    tail = body[r.p:]
    if ptype == 0x01:
        defaults = {"Name", "Source", "ScriptGuid", "LinkedSource",
                    "AttributesSerialize", "SerializedOverrides"}
        require(not extra or pname in defaults, f"Unsupported string property {pname}")
        if pname == "Source":
            tail = bytearray()
            for ref in refs:
                original = r.string()
                tail.extend(pack_string(edits.get(ref, original)))
            require(r.p == len(body), "Unexpected Source data")
        parts = [head, tail]
        for ref in extra:
            obj = objects[ref]
            guid = uuid.uuid5(uuid.NAMESPACE_URL, "lfsm/" + "/".join(paths[ref]))
            value = {"Name": obj["name"], "Source": obj.get("source", ""),
                     "ScriptGuid": "{" + str(guid).upper() + "}"}.get(pname, "")
            parts.append(pack_string(value.encode("utf-8")))
        return b"".join(parts)
    if ptype == 0x22 and pname == "ExplorerIconContent":
        # Folder content is all None, followed by three zero-length tables.
        require(len(tail) == 4 * count + 12 and not any(tail), "Custom folder icons unsupported")
        return body + bytes(4 * len(extra))
    require(ptype in WIDTHS, f"Unsupported {pname} encoding 0x{ptype:02x}")
    width = WIDTHS[ptype]
    values = []
    for ref in extra:
        value = bytes(width)
        if pname == "UniqueId":
            # Index, time and random planes. Use a deterministic non-zero ID per path.
            seed = ("lfsm/uid/" + "/".join(paths[ref])).encode("utf-8")
            value = struct.pack(">I", ref) + hashlib.sha256(seed).digest()[:12]
        elif pname == "SourceAssetId":
            value = (1).to_bytes(8, "big")  # Zigzag -1 (no linked asset).
        values.append(value)
    return head + join_planes(tail, count, width, values)


def rewrite(data, objects, new, edits, paths):
    classes = {}
    count = sum(map(len, new.values()))
    children = defaultdict(list)
    for refs in new.values():
        for ref in refs:
            children[objects[ref]["parent"]].append(ref)
    out = bytearray(data[:32])
    original = U32.unpack_from(data, 20)[0]
    require(original + count == len(objects), "Unexpected original instance count")
    U32.pack_into(out, 20, len(objects))
    for tag, body, raw in chunks(data):
        r = Reader(body)
        updated = None
        if tag == "SSTR" and count:
            require(r.u32() == 0 and r.u32() > 0 and body[24:28] == bytes(4),
                    "Shared string zero must represent an empty tag list")
        if tag == "INST":
            cid, kind, fmt, n = r.u32(), r.string().decode(), r.u8(), r.u32()
            refs = r.refs(n)
            classes[cid] = kind, refs
            extra = new.get(kind)
            if extra:
                require(fmt == 0 and r.p == len(body), f"Unsupported INST format for {kind}")
                updated = (U32.pack(cid) + pack_string(kind.encode()) + b"\0" +
                           U32.pack(n + len(extra)) + pack_refs(refs + extra))
        if tag == "PROP":
            cid, pname, ptype = r.u32(), r.string().decode(), r.u8()
            kind, refs = classes[cid]
            extra = new.get(kind, [])
            if extra or (pname == "Source" and any(ref in edits for ref in refs)):
                updated = property_body(body, r, pname, ptype, refs, extra, edits, objects, paths)
        if tag == "PRNT" and count:
            version, n = r.u8(), r.u32()
            old_children, old_parents = r.refs(n), r.refs(n)
            require(version == 0 and n == original and r.p == len(body), "Unsupported PRNT")
            kids, pars = [], []
            def append(ref, parent):
                for child in children.get(ref, ()):
                    append(child, ref)
                kids.append(ref)
                pars.append(parent)
            for ref, parent in zip(old_children, old_parents):
                append(ref, parent)
            require(len(kids) == len(objects) == len(set(kids)), "Incomplete parent graph")
            updated = b"\0" + U32.pack(len(kids)) + pack_refs(kids) + pack_refs(pars)
        out.extend(raw if updated is None or updated == body else encode_chunk(tag, updated))
    require(set(new).issubset({kind for kind, _ in classes.values()}), "Missing target class")
    return out


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--base", type=Path, default=Path("place/LiftForSeaMonsters.rbxl"))
    cli.add_argument("--src", type=Path, default=Path("src"))
    cli.add_argument("--out", type=Path, default=Path("build/LiftForSeaMonsters-Tidebound.rbxl"))
    cli.add_argument("--metadata-dir", type=Path)
    args = cli.parse_args()
    require(args.base.resolve() != args.out.resolve(), "Use a distinct output file")
    require(any((args.src / x).is_dir() for x in LIVE), "Expected live source tree")
    original = args.base.read_bytes()
    objects = parse(args.base)
    new, edits, paths = overlay(objects, args.src)
    updated = rewrite(original, objects, new, edits, paths)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=args.out.parent) as temp:
        preview = Path(temp) / "check.rbxl"
        preview.write_bytes(updated)
        require(parse(preview) == objects, "Round-trip mismatched a class, name, parent or script")
        if args.metadata_dir:
            index = Path(temp) / "export"
            subprocess.run([sys.executable, str(Path(__file__).with_name("rbxl_export.py")),
                            str(preview), str(index)], check=True)
            args.metadata_dir.mkdir(parents=True, exist_ok=True)
            for filename in ("TREE.txt", "scripts.json"):
                shutil.copyfile(index / filename, args.metadata_dir / filename)
        preview.replace(args.out)
    print(f"Verified {len(objects):,} instances, {len(edits)} edits and",
          {kind: len(refs) for kind, refs in new.items()})
    for ref in edits:
        print("Edited", ".".join(paths[ref]))
    print("Wrote", args.out, "SHA256", hashlib.sha256(updated).hexdigest())


if __name__ == "__main__":
    main()
