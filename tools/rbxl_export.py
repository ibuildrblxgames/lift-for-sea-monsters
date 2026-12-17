#!/usr/bin/env python3
"""Extract every script from a Roblox binary place file (.rbxl) into folders, plus a tree of
all instances. Usage: rbxl_export.py <place.rbxl> <out_dir>"""
import json
import os
import re
import struct
import sys

import lz4.block
import zstandard

SCRIPT_CLASSES = {"Script": ".server.luau", "LocalScript": ".client.luau", "ModuleScript": ".luau"}


def read_chunks(data):
    assert data[:8] == b"<roblox!", "not a binary place file"
    pos = 32
    while pos < len(data):
        name = data[pos:pos + 4].decode("ascii", "replace")
        clen, ulen, _ = struct.unpack_from("<III", data, pos + 4)
        pos += 16
        if clen == 0:
            body = data[pos:pos + ulen]
            pos += ulen
        else:
            raw = data[pos:pos + clen]
            pos += clen
            if raw[:4] == b"\x28\xb5\x2f\xfd":
                body = zstandard.ZstdDecompressor().decompress(raw, max_output_size=ulen)
            else:
                body = lz4.block.decompress(raw, uncompressed_size=ulen)
        yield name, body
        if name == "END\x00":
            break


class Reader:
    def __init__(self, b):
        self.b, self.p = b, 0

    def u8(self):
        v = self.b[self.p]
        self.p += 1
        return v

    def u32(self):
        v = struct.unpack_from("<I", self.b, self.p)[0]
        self.p += 4
        return v

    def string(self):
        n = self.u32()
        s = self.b[self.p:self.p + n]
        self.p += n
        return s

    def ints(self, count):
        """interleaved, zigzag-encoded big-endian int32 array"""
        raw = self.b[self.p:self.p + 4 * count]
        self.p += 4 * count
        out = []
        for i in range(count):
            v = (raw[i] << 24) | (raw[count + i] << 16) | (raw[2 * count + i] << 8) | raw[3 * count + i]
            out.append((v >> 1) ^ -(v & 1))
        return out

    def refs(self, count):
        vals = self.ints(count)
        acc, out = 0, []
        for v in vals:
            acc += v
            out.append(acc)
        return out


def parse(path):
    data = open(path, "rb").read()
    classes = {}  # classId -> (className, [referents])
    inst = {}  # referent -> {"class", "name", "source", "parent"}
    for name, body in read_chunks(data):
        r = Reader(body)
        if name == "INST":
            cid = r.u32()
            cname = r.string().decode("utf-8", "replace")
            r.u8()  # object format
            count = r.u32()
            refs = r.refs(count)
            classes[cid] = (cname, refs)
            for ref in refs:
                inst[ref] = {"class": cname, "name": "", "parent": None}
        elif name == "PROP":
            cid = r.u32()
            pname = r.string().decode("utf-8", "replace")
            ptype = r.u8()
            cname, refs = classes.get(cid, ("?", []))
            if ptype == 0x01 and pname in ("Name", "Source"):
                for ref in refs:
                    s = r.string()
                    key = "name" if pname == "Name" else "source"
                    inst[ref][key] = s.decode("utf-8", "replace")
        elif name == "PRNT":
            r.u8()
            count = r.u32()
            child = r.refs(count)
            parent = r.refs(count)
            for c, p in zip(child, parent):
                if c in inst:
                    inst[c]["parent"] = p if p != -1 else None
    return inst


SAFE = re.compile(r'[<>:"/\\|?*\x00-\x1f]')


def safe(name):
    n = SAFE.sub("_", name).strip().rstrip(".") or "_"
    return n[:120]


def main():
    src, out = sys.argv[1], sys.argv[2]
    inst = parse(src)
    children = {}
    for ref, d in inst.items():
        children.setdefault(d["parent"], []).append(ref)

    def path_of(ref):
        parts = []
        while ref is not None:
            parts.append(inst[ref]["name"])
            ref = inst[ref]["parent"]
        return list(reversed(parts))

    scripts = 0
    total = 0
    used = set()
    index = []
    for ref, d in inst.items():
        ext = SCRIPT_CLASSES.get(d["class"])
        if not ext:
            continue
        parts = path_of(ref)
        folder = os.path.join(out, "src", *[safe(p) for p in parts[:-1]])
        base = os.path.join(folder, safe(parts[-1]))
        # a script with script children: its source goes in a folder of its own (init file)
        if children.get(ref):
            base = os.path.join(base, "init")
        fname = base + ext
        k = 2
        while fname.lower() in used:
            fname = f"{base}~{k}{ext}"
            k += 1
        used.add(fname.lower())
        os.makedirs(os.path.dirname(fname), exist_ok=True)
        text = d.get("source", "")
        with open(fname, "w", encoding="utf-8", newline="\n") as f:
            f.write(text)
        scripts += 1
        total += len(text)
        index.append({"path": ".".join(parts), "class": d["class"], "file": os.path.relpath(fname, out).replace(os.sep, "/"), "lines": text.count("\n") + 1})

    # the whole instance tree (every object, scripts marked)
    lines = []

    def walk(ref, depth):
        d = inst[ref]
        kids = children.get(ref, [])
        tag = f"{d['name']} [{d['class']}]"
        if len(kids) > 0:
            tag += f" ({len(kids)})"
        lines.append("  " * depth + tag)
        # collapse long runs of identical leaf parts so the tree stays readable
        groups = {}
        for c in kids:
            groups.setdefault((inst[c]["name"], inst[c]["class"], bool(children.get(c))), []).append(c)
        for (n, cl, has), members in groups.items():
            if not has and len(members) > 3 and cl not in SCRIPT_CLASSES:
                lines.append("  " * (depth + 1) + f"{n} [{cl}] x{len(members)}")
            else:
                for c in members:
                    walk(c, depth + 1)

    for root in children.get(None, []):
        walk(root, 0)
    with open(os.path.join(out, "TREE.txt"), "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    index.sort(key=lambda e: e["path"])
    with open(os.path.join(out, "scripts.json"), "w", encoding="utf-8") as f:
        json.dump(index, f, indent=1)
    print(f"instances {len(inst)}, scripts {scripts}, source {total // 1024} KB, tree lines {len(lines)}")


if __name__ == "__main__":
    main()
