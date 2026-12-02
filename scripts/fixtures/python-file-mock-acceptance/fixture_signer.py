"""Test-only signer for the isolated ordinary Python Mock acceptance."""

import argparse
import base64
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory


ROLES = {"admitted": "mock-fixture-reviewer", "unregistered": "mock-fixture-unregistered"}
REVIEWER_ID = "mock-fixture-reviewer"
ED25519_SPKI = bytes.fromhex("302a300506032b6570032100")
CID = re.compile(rb"sha256:[0-9a-f]{64}")


def _digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def _openssl(options, *arguments):
    executable = Path(options["executable"]).resolve(strict=True)
    if _digest(executable) != options["sha256"]:
        raise ValueError("Unexpected Mock fixture signing tool")
    result = subprocess.run(
        [str(executable), *map(str, arguments)],
        stdin=subprocess.DEVNULL, capture_output=True, timeout=5, check=False,
    )
    if result.returncode != 0:
        raise ValueError("Mock fixture signing tool refused")
    return result.stdout


def _public_key(options, key):
    raw = _openssl(options, "pkey", "-inform", "DER", "-in", key, "-pubout", "-outform", "DER")
    if len(raw) != len(ED25519_SPKI) + 32 or not raw.startswith(ED25519_SPKI):
        raise ValueError("Expected the fixture's original Ed25519 public key")
    return base64.b64encode(raw[len(ED25519_SPKI):]).decode("ascii")


def signer(*, role, project, authority_scope_cid):
    from actql_sdk import Signer

    root = Path(__file__).resolve(strict=True).parent
    project = Path(project).resolve(strict=True)
    if role not in ROLES or root == project or project in root.parents:
        raise ValueError("Expected an external Mock fixture signer and a known role")
    if not isinstance(authority_scope_cid, str) or CID.fullmatch(authority_scope_cid.encode("utf-8")) is None:
        raise ValueError("Expected the original Mock Checkpoint authority scope")
    inputs = json.loads((root / "signing-tool.json").read_bytes())
    key = root / f"{role}.pkcs8"
    roles = json.loads((root / "review-keys.json").read_bytes())
    expected = {"keyId": ROLES[role], "reviewerId": REVIEWER_ID, "publicKey": _public_key(inputs, key)}
    if roles[role] != expected:
        raise ValueError("Mock fixture signer and public manifest disagree")

    def sign(original):
        if type(original) is not bytes or CID.fullmatch(original) is None:
            raise ValueError("Expected original unsigned Checkpoint CID bytes")
        with TemporaryDirectory(prefix="actql-review-fixture-") as scratch:
            document = Path(scratch) / "original-cid"
            document.write_bytes(original)
            signature = _openssl(inputs, "pkeyutl", "-sign", "-inkey", key,
                                 "-keyform", "DER", "-rawin", "-in", document)
        if len(signature) != 64:
            raise ValueError("Expected a 64-byte Mock fixture signature")
        return signature

    return Signer(ROLES[role], REVIEWER_ID, sign, authority_scope_cid)


def prepare(directory, executable, sha256):
    directory.mkdir(mode=0o700)
    options = {"executable": str(executable.resolve(strict=True)), "sha256": sha256}
    roles = {}
    for role, key_id in ROLES.items():
        key = directory / f"{role}.pkcs8"
        encoded = _openssl(options, "genpkey", "-algorithm", "ED25519", "-outform", "DER")
        with os.fdopen(os.open(key, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "wb") as stream:
            stream.write(encoded)
        roles[role] = {"keyId": key_id, "reviewerId": REVIEWER_ID, "publicKey": _public_key(options, key)}
    if roles["admitted"]["publicKey"] == roles["unregistered"]["publicKey"]:
        raise ValueError("Mock fixture keys must be distinct")
    (directory / "signing-tool.json").write_text(json.dumps(options) + "\n")
    manifest = directory / "review-keys.json"
    manifest.write_text(json.dumps(roles, indent=2) + "\n")
    module = directory / "fixture_signer.py"
    module.write_bytes(Path(__file__).read_bytes())
    return {"supplier": str(module), "reviewKeys": str(manifest), "reviewKeysSha256": _digest(manifest)}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("openssl", type=Path)
    parser.add_argument("openssl_sha256")
    args = parser.parse_args()
    print(json.dumps(prepare(args.directory.resolve(), args.openssl, args.openssl_sha256)))
