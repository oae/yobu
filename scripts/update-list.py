#!/usr/bin/env python3
"""Writes what Yobu reads of a release before it installs it: `yobu-update.json`, the list of its files, and `yobu-update.json.sig`, the signature
of that by the key of the track. Both go beside the files.
  update-list.py TRACK VERSION BUILD DAY TIME POINT FILE... < KEY
TIME: of the commit, in seconds. POINT: the public half as it stands in pkg/base/updates.blood; a key that does not belong to it signs nothing.
KEY: the private half, PKCS8 DER in base64. It is read from the standard input and given to openssl through a pipe, and lies in no file."""
import base64, hashlib, json, os, re, subprocess, sys

CURVE = bytes.fromhex("3059301306072a8648ce3d020106082a8648ce3d030107034200")


def through(data, *args, more=b""):
    """Runs openssl with `data` in a pipe that `{}` stands for."""
    r, w = os.pipe()
    os.write(w, data)
    os.close(w)
    p = subprocess.run(["openssl", *(a.format(f"/dev/fd/{r}") for a in args)], input=more, capture_output=True, pass_fds=[r])
    os.close(r)
    return p


def pem(kind, der):
    return f"-----BEGIN {kind} KEY-----\n{der}\n-----END {kind} KEY-----\n".encode()


def raw(der):
    """The two numbers of a signature, 32 bytes each, without the coat that openssl gives them."""
    at, out = 2, b""
    for _ in "rs":
        n = der[at + 1]
        out += der[at + 2:at + 2 + n].lstrip(b"\0").rjust(32, b"\0")
        at += 2 + n
    return out


def main():
    track, version, build, day, time, point, *files = sys.argv[1:]
    if track not in ("stable", "nightly") or not re.fullmatch(r"\d+\.\d+\.\d+", version) or not re.fullmatch("[0-9a-f]{8}", build) or not files:
        sys.exit("update-list.py: a track, a version, a clean build, its day, the time of its commit, the key's point and the files are needed")
    told = []
    for f in files:
        data = open(f, "rb").read()
        told.append({"name": os.path.basename(f), "size": len(data), "sha256": hashlib.sha256(data).hexdigest()})
    said = json.dumps({"format": 1, "track": track, "version": version, "build": build, "day": day, "time": int(time), "files": told}, indent=1).encode() + b"\n"
    signed = through(pem("PRIVATE", sys.stdin.read().strip()), "dgst", "-sha256", "-sign", "{}", more=said)
    if signed.returncode:
        sys.exit("update-list.py: openssl cannot sign with this key")
    # Openssl wants the signature in a file, and that one is no secret.
    beside = os.path.join(os.path.dirname(files[0]) or ".", "yobu-update.json")
    open(beside + ".der", "wb").write(signed.stdout)
    right = through(pem("PUBLIC", base64.b64encode(CURVE + bytes.fromhex(point)).decode()), "dgst", "-sha256", "-verify", "{}", "-signature", beside + ".der", more=said)
    os.remove(beside + ".der")
    if right.returncode:
        sys.exit("update-list.py: this is not the key that Yobu knows for " + track)
    open(beside, "wb").write(said)
    open(beside + ".sig", "w").write(raw(signed.stdout).hex() + "\n")
    print(f"{beside}: {track} {version}, build {build} of {day}, {len(files)} files")


main()
