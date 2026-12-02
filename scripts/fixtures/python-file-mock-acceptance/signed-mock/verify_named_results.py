"""Same-Run Result readback for the pinned ordinary Mock approval fixture."""

import base64
import hashlib
import json
import os
from pathlib import Path
import sqlite3

from file_published_result_schema import content_cid, read_published_result_schemas, require_cid


async def observe_original_checkpoint(invoke, client, execution, original_data, oracle):
    """Bind the one pending Checkpoint and rendered diff to its original Run."""
    ref = dict(execution.ref)
    state = (await invoke(execution.status)).to_dict()
    assert state["status"] == "waiting_checkpoint"
    page = (await invoke(client.checkpoints, limit=2)).to_dict()
    assert set(page) == {"items"} and len(page["items"]) == 1
    summary = page["items"][0]
    checkpoint = state["checkpoint"]
    assert checkpoint["checkpoint_id"] == summary["checkpointId"]
    assert checkpoint["checkpoint_cid"] == summary["checkpointCid"]
    assert summary["kind"] == "effect_set" and summary["phase"] == "commit"
    assert summary["subject"] == {
        "kind": "run_unit", "runId": state["run_id"],
        "runDefinitionCid": ref["runDefinitionCid"],
    }
    assert summary["requiredArtifact"]["type"] == "effect_set_preview"
    preview_cid = require_cid(summary["requiredArtifact"]["cid"])
    projected = await invoke(client.review_checkpoint, summary)
    assert projected["checkpoint_cid"] == summary["checkpointCid"]
    assert projected["artifact_cid"] == summary["reviewProjectionCid"]
    raw = projected["bytes"]
    review = json.loads(raw)
    assert review["effect_preview_cid"] == preview_cid
    assert review["authority_scope_cid"] == ref["authorityScopeCid"]
    assert review["approval_claims"] == summary["requirements"]

    names = oracle["preview"]["orderedEffectNames"]
    changes = oracle["preview"]["changes"]
    assert review["displayed_scope"]["effects"] == [
        {"effect_id": name, "kind": "update",
         "target": "connector://salesforce/" + change["resource"], "count": 1}
        for name, change in zip(names, changes, strict=True)
    ]
    for wanted, name, row in zip(changes, names, review["displayed_rows"], strict=True):
        assert row["effect_id"] == name and row["target_row_identity"] == wanted["id"]
        assert row["preview_strength"] == "full_diff"
        require_cid(row["row_preview_cid"])
        assert row["target_guard"]["state"] == "version"
        require_cid(row["target_guard"]["version_cid"])
        before, = [source for source in original_data["salesforce"][wanted["resource"]]["rows"]
                   if source["id"] == wanted["id"]]
        assert before["value"] == wanted["before"]
        assert row["before"] == {"state": "present", "value": before}
        after = {"state": "present", "value": {"value": wanted["after"]}}
        assert row["intended_changes"] == row["after"] == after

    return {
        "processId": os.getpid(), "run": ref, "status": state, "checkpoint": summary,
        "reviewSha256": hashlib.sha256(raw).hexdigest(),
    }


def verify_checkpoint_reopen(capture, decision):
    assert capture["processId"] != decision["processId"]
    for key in ("run", "checkpoint", "reviewSha256"):
        assert capture[key] == decision[key], key
    assert capture["status"]["run_id"] == decision["status"]["run_id"]


def _assert_signed_contract(document, identity_field, key_id):
    preimage = dict(document)
    identity = preimage.pop(identity_field)
    assert require_cid(identity) == content_cid(preimage)
    proof = document["proof"]
    assert proof["scheme"] == "ed25519-v1" and proof["key_id"] == key_id
    signature = base64.b64decode(proof["signature"], validate=True)
    assert len(signature) == 64 and base64.b64encode(signature).decode("ascii") == proof["signature"]
    return identity


def _verify_signed_checkpoint_input(original, signed, decision, signer):
    assert decision in ("approved", "rejected")
    summary = original["checkpoint"]
    assert signed["checkpointCid"] == summary["checkpointCid"]
    resolution = json.loads(signed["resolutionWire"])
    resolution_cid = _assert_signed_contract(resolution, "resolution_cid", signer.key_id)
    assert resolution["decision"] == decision and resolution["actor"] == signer.reviewer_id
    assert resolution["checkpoint_id"] == summary["checkpointId"]
    assert resolution["checkpoint_cid"] == summary["checkpointCid"]
    assert resolution["required_artifact_cid"] == summary["requiredArtifact"]["cid"]
    assert resolution["review_projection_cid"] == summary["reviewProjectionCid"]
    assert resolution["run_id"] == summary["subject"]["runId"]
    assert resolution["run_definition_cid"] == original["run"]["runDefinitionCid"]

    evidence_wire = signed["approvalEvidenceWire"]
    if decision == "rejected":
        assert evidence_wire == "" and "approval_evidence_cid" not in resolution
        return resolution_cid

    scope = original["run"]["authorityScopeCid"]
    assert signer.authority_scope_cid == scope
    evidence = json.loads(evidence_wire)
    assert resolution["approval_evidence_cid"] == content_cid(evidence)
    assert evidence["checkpoint_cid"] == summary["checkpointCid"]
    assert evidence["review_projection_cid"] == summary["reviewProjectionCid"]
    approval = evidence["compatibility_approval"]
    _assert_signed_contract(approval, "attestation_cid", signer.key_id)
    assert approval["approver"] == signer.reviewer_id
    assert approval["authority_scope_cid"] == scope
    assert approval["effect_preview_cid"] == summary["requiredArtifact"]["cid"]
    assert approval["review_projection_cid"] == summary["reviewProjectionCid"]
    assert approval["claims"] == summary["requirements"]
    return resolution_cid


def verify_committed_checkpoint_answer(original, reply, decision, signer):
    """Inspect the actual resolve reply and its SDK-signed input."""
    result, = reply["results"]
    signed, = reply["signed"]
    resolution_cid = _verify_signed_checkpoint_input(original, signed, decision, signer)
    assert result == {
        "checkpointCid": original["checkpoint"]["checkpointCid"], "status": "committed",
        "decision": decision, "resolutionCid": resolution_cid,
    }


def verify_unregistered_checkpoint_answer(before, after, reply, admitted_signer, other_signer):
    """Verify one refused approval on a fresh original waiting Run."""
    assert other_signer.key_id != admitted_signer.key_id
    assert other_signer.reviewer_id == admitted_signer.reviewer_id
    assert other_signer.authority_scope_cid == admitted_signer.authority_scope_cid
    result, = reply["results"]
    signed, = reply["signed"]
    _verify_signed_checkpoint_input(before, signed, "approved", other_signer)
    assert result == {
        "checkpointCid": before["checkpoint"]["checkpointCid"], "status": "invalid",
        "reason": "AnswerPrincipalMismatch",
    }
    assert after["processId"] == before["processId"]
    for key in ("run", "checkpoint", "reviewSha256"):
        assert after[key] == before[key], key
    for key in ("run_id", "revision", "checkpoint", "result_availability", "control"):
        assert after["status"].get(key) == before["status"].get(key), key
    assert after["status"]["status"] == before["status"]["status"] == "waiting_checkpoint"
    assert after["status"]["result_available"] is False


def require_named_status(state, capture, oracle):
    assert state["run_id"] == capture["status"]["run_id"]
    assert state["status"] == "succeeded"
    availability = state["result_availability"]
    assert set(availability) == set(oracle["publicResultOrder"])
    for result in availability.values():
        assert result["state"] == "available" or (
            result["state"] == "unknown" and result["reason"] == "verification_pending"
        )


async def observe_saved_delivery_attempts(invoke, execution, prior, oracle, missing_id):
    """Bind existing delivery and absence before choosing a new body."""
    for name in oracle["publicResultOrder"]:
        warm = prior["results"][name]["delivery"]
        attempt_id = warm["attempt"]["attempt_id"]
        result = await invoke(execution.result, name)
        assert (await invoke(result.delivery_attempt, attempt_id)).to_dict() == warm
        missing = (await invoke(result.delivery_attempt, missing_id())).to_dict()
        assert missing["kind"] == "not_found"


async def observe_named_results(invoke, read_rows, execution, state, capture, oracle, delivery_oracle):
    """Read the original named Results with their real SDK delivery attempts."""
    ref = dict(execution.ref)
    assert ref == capture["run"]
    require_named_status(state, capture, oracle)

    names = oracle["publicResultOrder"]
    results = {}
    for name in names:
        expected = oracle["results"][name]["rows"]
        fields = [field["name"] for field in oracle["results"][name]["columns"]]
        assert fields == delivery_oracle[name]["fields"], name
        rows = []

        def append(row):
            assert len(rows) < len(expected), name
            assert list(row) == fields and all(type(value) is str for value in row.values()), name
            rows.append(row)

        result = await invoke(execution.result, name)
        reader = await invoke(result.rows)
        await read_rows(reader, append)
        assert reader.rows_yielded == len(expected) and rows == expected, name

        delivery = (await invoke(reader.delivery_attempt)).to_dict()
        assert delivery["kind"] == "found", name
        attempt = delivery["attempt"]
        record = delivery["record"]
        release = delivery["hostReleaseReceipt"]
        assert attempt["attempt_id"] == reader.attempt_id
        assert record["state"] == "succeeded", name
        assert record["result_delivery_receipt_cid"] == release["result_delivery_receipt_cid"]
        assert attempt["run_definition_cid"] == ref["runDefinitionCid"]
        assert attempt["result_name"] == name
        assert release["run_definition_cid"] == ref["runDefinitionCid"]
        assert release["result_name"] == name
        assert release["delivered_byte_count"] == delivery_oracle[name]["deliveredJsonlBytes"]
        assert release["delivered_sha256"] == delivery_oracle[name]["deliveredJsonlSha256"]
        results[name] = {"rows": rows, "delivery": delivery}

    return {"processId": os.getpid(), "run": ref, "status": state, "results": results}


def observe_closed_publication(project, observation, oracle):
    """Read this phase's original index only after its first Host close."""
    database = Path(project).resolve(strict=True) / ".actql" / "state" / "client.sqlite3"
    assert database.is_file() and not database.is_symlink()
    assert all(not database.with_name(database.name + suffix).exists() for suffix in ("-journal", "-wal", "-shm"))
    connection = sqlite3.connect(database.as_uri() + "?mode=ro&immutable=1", uri=True)
    try:
        connection.execute("BEGIN")
        publication = read_published_result_schemas(
            connection,
            observation["run"],
            observation["status"]["run_id"],
            oracle["results"],
        )
    finally:
        connection.close()

    for name, result in observation["results"].items():
        attempt = result["delivery"]["attempt"]
        assert attempt["result_manifest_cid"] == publication["manifestCid"], name
        assert attempt["result_artifact_cid"] == publication["results"][name]["artifactCid"], name

    return publication


def verify_approval_and_saved(approved, saved, oracle):
    """Compare the separately captured public and closed-Store observations."""
    assert approved["processId"] != saved["processId"]
    assert approved["run"] == saved["run"]
    assert approved["status"]["run_id"] == saved["status"]["run_id"]
    assert approved["status"]["status"] == saved["status"]["status"] == "succeeded"
    assert approved["publication"] == saved["publication"]
    names = oracle["publicResultOrder"]
    assert list(approved["results"]) == list(saved["results"]) == names
    attempt_ids = set()
    for observation in (approved, saved):
        for name in names:
            result = observation["results"][name]
            assert result["rows"] == oracle["results"][name]["rows"], name
            attempt_id = result["delivery"]["attempt"]["attempt_id"]
            assert attempt_id not in attempt_ids, name
            attempt_ids.add(attempt_id)
