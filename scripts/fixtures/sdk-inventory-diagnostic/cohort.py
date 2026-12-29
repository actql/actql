"""Verify the published archives and, optionally, the installed consumer."""

import hashlib
import io
import json
import os
import sys
import tarfile
import zipfile
from pathlib import Path

root = Path(__file__).resolve().parent
plan = json.loads(Path(os.environ.get("ACTQL_TABLE111_SELECTION", root / "selection.json")).read_text())
archives = Path(os.environ["ACTQL_TABLE111_ARCHIVES"])
native_name = f"native-cli-linux-local-{plan['run']}-{plan['attempt']}"
node_name = f"actql-client-packages-{plan['run']}-{plan['attempt']}-{plan['sourceSha']}"


def sha(data):
    return hashlib.sha256(data).hexdigest()


def official_zip(identifier, name, digest):
    metadata = json.loads((archives / f"{identifier}.json").read_text())
    data = (archives / f"{identifier}.zip").read_bytes()
    assert metadata["id"] == identifier and metadata["name"] == name, metadata["name"]
    assert metadata["workflow_run"]["id"] == plan["run"]
    assert metadata["workflow_run"]["head_sha"] == plan["sourceSha"]
    assert metadata["digest"] == "sha256:" + digest
    assert sha(data) == digest
    return zipfile.ZipFile(io.BytesIO(data))


def package_members(data):
    with tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as archive:
        return {member.name.removeprefix("package/"): sha(archive.extractfile(member).read())
                for member in archive if member.isfile() and member.name.startswith("package/")}


def package_identity(data):
    with tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as archive:
        return json.load(archive.extractfile("package/package.json"))["name"]


def product_identity(data, prefix, has_binary):
    with tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as archive:
        metadata = json.load(archive.extractfile(prefix + "artifact.json"))
        assert metadata["sourceSha"] == plan["sourceSha"]
        assert metadata["platform"] == "linux-x64-gnu"
        runtime = archive.extractfile(prefix + metadata["localRuntime"]["path"]).read()
        assert len(runtime) == metadata["localRuntime"]["bytes"]
        assert sha(runtime) == metadata["localRuntime"]["sha256"]
        manifest = json.loads(runtime)
        assert manifest["sourceSha"] == plan["sourceSha"]
        assert manifest["platform"] == metadata["platform"]
        members = {}
        for entry in manifest["libraries"] + manifest["assets"]:
            body = archive.extractfile(prefix + entry["path"]).read()
            assert len(body) == entry["bytes"] and sha(body) == entry["sha256"], entry["path"]
            members[entry["path"]] = sha(body)
            if "license" in entry:
                members[entry["license"]] = sha(archive.extractfile(prefix + entry["license"]).read())
        if has_binary:
            binary = archive.extractfile(prefix + "bin/actql-native-client").read()
            assert sha(binary) == metadata["binarySha256"]
        return {"binarySha256": metadata["binarySha256"], "localRuntimeSha256": sha(runtime),
                "runtimeMembers": members}


def read_package(archive, prefix):
    [name] = [entry for entry in archive.namelist()
              if entry.startswith(prefix) and entry.endswith(".tgz")]
    return Path(name).name, archive.read(name)


def packages():
    with official_zip(plan["nativeArtifact"], native_name, plan["nativeZipSha256"]) as native:
        for package in ("actql", "@actql/cli-linux-x64-gnu"):
            prefix = "release/" + package.removeprefix("@").replace("/", "-")
            if package == "actql":
                prefix += "-0."
            name, data = read_package(native, prefix)
            assert package_identity(data) == package
            yield package, name, data
    with official_zip(plan["nodeArtifact"], node_name, plan["nodeZipSha256"]) as node:
        receipt = json.loads(node.read("packed-client-packages.json"))
        assert receipt["revision"] == plan["sourceSha"]
        assert set(receipt["tarballs"]) == {"client-wire", "sdk", "local-node", "node"}
        for key, digest in receipt["tarballs"].items():
            name, data = read_package(node, f"actql-{key}-0.")
            assert sha(data) == digest
            assert package_identity(data) == f"@actql/{key}"
            yield f"@actql/{key}", name, data


command = sys.argv[1:]
assert command == ["stage"] or (len(command) == 2 and command[0] == "verify")
receipt = {"sourceSha": plan["sourceSha"], "packages": {}}
if command == ["stage"]:
    (archives / "packages").mkdir(exist_ok=True)
for package, name, data in packages():
    receipt["packages"][package] = {"tar": name, "sha256": sha(data)}
    if package == "@actql/cli-linux-x64-gnu":
        receipt["native"] = product_identity(data, "package/", has_binary=True)
    elif package == "@actql/local-node":
        receipt["node"] = product_identity(data, "package/_build/local-runtime/", has_binary=False)
        with tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as archive:
            abi = archive.extractfile(
                "package/_build/js/release/build/client_values_host_abi/client_values_host_abi.js"
            ).read()
            receipt["nodeAbiSha256"] = sha(abi)
    if command == ["stage"]:
        output = archives / "packages" / name
        if output.exists():
            assert sha(output.read_bytes()) == sha(data), str(output)
        else:
            output.write_bytes(data)
    else:
        installed = Path(command[1]) / "node_modules" / package
        for member, digest in package_members(data).items():
            assert sha((installed / member).read_bytes()) == digest, f"{package}/{member}"
assert receipt["native"] == receipt["node"]
print(json.dumps(receipt, indent=2))
