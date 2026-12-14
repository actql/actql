///|
fn delivery_test_cid(character : String) -> String {
  "sha256:" + character.repeat(64)
}

///|
fn delivery_test_contract(
  name : String,
  body : String,
) -> @run_publication.PublicationContract {
  @run_publication.seal_publication_contract(name, body, 32768, 256, 16).unwrap()
}

///|
fn delivery_test_root() -> (
  @run_publication.PublicationContract,
  @run_publication.PublicationContract,
  @run_publication.PublicationContract,
) {
  let c = delivery_test_cid("a")
  let artifact = delivery_test_contract(
    "result_artifact",
    "{\"version\":\"actql-result-artifact/0.1\"," +
    "\"result_definition_cid\":\"" +
    c +
    "\",\"invocation_cid\":\"" +
    delivery_test_cid("b") +
    "\",\"logical_result_cid\":\"" +
    delivery_test_cid("c") +
    "\",\"result_schema_cid\":\"" +
    delivery_test_cid("d") +
    "\",\"ordering_evidence_cid\":\"" +
    delivery_test_cid("e") +
    "\",\"actual_row_count\":2,\"actual_completeness\":\"complete\"," +
    "\"effective_data_policy_cid\":\"" +
    delivery_test_cid("f") +
    "\",\"effective_retention_policy_cid\":\"" +
    delivery_test_cid("1") +
    "\",\"provenance_evidence_cids\":[\"" +
    delivery_test_cid("2") +
    "\"]}",
  )
  let manifest = delivery_test_contract(
    "result_manifest",
    "{\"version\":\"actql-result-manifest/0.1\"," +
    "\"run_definition_cid\":\"" +
    delivery_test_cid("3") +
    "\",\"invocation_cid\":\"" +
    delivery_test_cid("b") +
    "\",\"results\":{\"answer\":" +
    @run_publication.publication_contract_json(artifact) +
    "}}",
  )
  let index = delivery_test_contract(
    "public_index_entry",
    "{\"version\":\"actql-public-index-entry/0.1\"," +
    "\"namespace_id\":\"namespace_id\",\"authority_scope_cid\":\"" +
    delivery_test_cid("4") +
    "\",\"run_definition_cid\":\"" +
    delivery_test_cid("3") +
    "\",\"invocation_cid\":\"" +
    delivery_test_cid("b") +
    "\",\"result_manifest_cid\":\"" +
    @run_publication.publication_contract_identity(manifest) +
    "\",\"run_receipt_cid\":\"" +
    delivery_test_cid("5") +
    "\",\"captured_run_cid\":\"" +
    delivery_test_cid("6") +
    "\",\"durable_result_binding_cids\":[\"" +
    delivery_test_cid("7") +
    "\"],\"publication_request_cid\":\"" +
    delivery_test_cid("8") +
    "\",\"publication_attempt_cid\":\"" +
    delivery_test_cid("9") +
    "\",\"committed_at\":\"2026-09-18T00:00:00.000Z\"}",
  )
  (index, manifest, artifact)
}

///|
test "serialization profiles have independent fixed identities" {
  assert_eq(
    @run_publication.result_serialization_contract_cid("json", 4096, 16, 4).unwrap(),
    "sha256:f23fea019c655e7d23cc4636c1c766436ab3002aa24e00348aa8539735b848db",
  )
  assert_eq(
    @run_publication.result_serialization_contract_cid("jsonl", 4096, 16, 4).unwrap(),
    "sha256:61035606b44ad7f4dc24127825bcc46636f40ce5e06881cf9c97996dcb3bde84",
  )
  assert_eq(
    @run_publication.result_serialization_contract_cid("csv", 4096, 16, 4).unwrap(),
    "sha256:8bd0190f95dc6ae0aedea29755c907fd94ecdb677709b124b0f104fa339e9fd2",
  )
  assert_true(
    @run_publication.result_serialization_contract_cid("other", 4096, 16, 4)
    is Err(DeliveryIssuanceUnsupportedFormat("other")),
  )
}

///|
test "committed Result projection selects the exact indexed binding" {
  let run_definition_cid = delivery_test_cid("1")
  let invocation_cid = delivery_test_cid("2")
  let definition_cid = delivery_test_cid("3")
  let logical_cid = delivery_test_cid("4")
  let schema_cid = delivery_test_cid("5")
  let ordering_cid = delivery_test_cid("6")
  let retention_cid = delivery_test_cid("7")
  let material_cid = delivery_test_cid("8")
  let store_cid = delivery_test_cid("9")
  let codec_cid = delivery_test_cid("a")
  let physical_digest = "b".repeat(64)
  let artifact = delivery_test_contract(
    "result_artifact",
    "{\"version\":\"actql-result-artifact/0.1\"," +
    "\"result_definition_cid\":\"" +
    definition_cid +
    "\",\"invocation_cid\":\"" +
    invocation_cid +
    "\",\"logical_result_cid\":\"" +
    logical_cid +
    "\",\"result_schema_cid\":\"" +
    schema_cid +
    "\",\"ordering_evidence_cid\":\"" +
    ordering_cid +
    "\",\"actual_row_count\":2,\"actual_completeness\":\"complete\"," +
    "\"effective_data_policy_cid\":\"" +
    delivery_test_cid("c") +
    "\",\"effective_retention_policy_cid\":\"" +
    retention_cid +
    "\",\"provenance_evidence_cids\":[\"" +
    delivery_test_cid("d") +
    "\"]}",
  )
  let manifest = delivery_test_contract(
    "result_manifest",
    "{\"version\":\"actql-result-manifest/0.1\"," +
    "\"run_definition_cid\":\"" +
    run_definition_cid +
    "\",\"invocation_cid\":\"" +
    invocation_cid +
    "\",\"results\":{\"answer\":" +
    @run_publication.publication_contract_json(artifact) +
    "}}",
  )
  let binding = delivery_test_contract(
    "durable_result_binding",
    "{\"version\":\"actql-durable-result-binding/0.1\"," +
    "\"run_definition_cid\":\"" +
    run_definition_cid +
    "\",\"result_definition_cid\":\"" +
    definition_cid +
    "\",\"invocation_cid\":\"" +
    invocation_cid +
    "\",\"logical_result_cid\":\"" +
    logical_cid +
    "\",\"result_schema_cid\":\"" +
    schema_cid +
    "\",\"ordering_evidence_cid\":\"" +
    ordering_cid +
    "\",\"codec_contract_cid\":\"" +
    codec_cid +
    "\",\"result_fields\":[\"value\"]," +
    "\"material_generation_cid\":\"" +
    material_cid +
    "\",\"store_authority_cid\":\"" +
    store_cid +
    "\",\"effective_retention_policy_cid\":\"" +
    retention_cid +
    "\",\"row_count\":2,\"byte_count\":24,\"physical_sha256\":\"" +
    physical_digest +
    "\"}",
  )
  let index = delivery_test_contract(
    "public_index_entry",
    "{\"version\":\"actql-public-index-entry/0.1\"," +
    "\"namespace_id\":\"namespace_id\",\"authority_scope_cid\":\"" +
    delivery_test_cid("e") +
    "\",\"run_definition_cid\":\"" +
    run_definition_cid +
    "\",\"invocation_cid\":\"" +
    invocation_cid +
    "\",\"result_manifest_cid\":\"" +
    @run_publication.publication_contract_identity(manifest) +
    "\",\"run_receipt_cid\":\"" +
    delivery_test_cid("f") +
    "\",\"captured_run_cid\":\"" +
    delivery_test_cid("0") +
    "\",\"durable_result_binding_cids\":[\"" +
    @run_publication.publication_contract_identity(binding) +
    "\"],\"publication_request_cid\":\"" +
    delivery_test_cid("a") +
    "\",\"publication_attempt_cid\":\"" +
    delivery_test_cid("b") +
    "\",\"committed_at\":\"2026-09-18T00:00:00.000Z\"}",
  )
  let index_read = @run_publication.project_public_index_read(index).unwrap()
  assert_eq(
    index_read.result_manifest_cid,
    @run_publication.publication_contract_identity(manifest),
  )
  assert_eq(index_read.publication_request_cid, delivery_test_cid("a"))
  assert_eq(index_read.publication_attempt_cid, delivery_test_cid("b"))
  assert_eq(index_read.durable_result_binding_cids, [
    @run_publication.publication_contract_identity(binding),
  ])
  let resolved = @run_publication.project_committed_result_read(
    index,
    manifest,
    "answer",
    [binding],
  ).unwrap()
  assert_eq(
    resolved.result_artifact_cid,
    @run_publication.publication_contract_identity(artifact),
  )
  assert_eq(resolved.material_generation_cid, material_cid)
  // The actual Artifact owns this identity; neither the retention contract
  // identity nor the material generation is a replacement Data Policy.
  assert_eq(resolved.effective_data_policy_cid, delivery_test_cid("c"))
  assert_eq(resolved.result_fields, ["value"])
  assert_eq(resolved.row_count, 2L)
  assert_eq(resolved.byte_count, 24L)
  // A changed Policy creates a different Manifest. An old committed index
  // cannot be reused to make its Artifact Policy look current.
  let artifact_source = @source.parse_json(
    @run_publication.publication_contract_json(artifact),
    { max_input_bytes: 32768, max_nodes: 256, max_depth: 16, },
  ).unwrap()
  let artifact_value = @json.from_source(artifact_source, 256, 16, 32768)
  let artifact_body = @json.stringify_value(
    @json.object_without_field(artifact_value, "result_artifact_cid").unwrap(),
    32768,
    256,
    16,
  )
  let changed_artifact = delivery_test_contract(
    "result_artifact",
    artifact_body.replace_all(
      old="\"effective_data_policy_cid\":\"" + delivery_test_cid("c") + "\"",
      new="\"effective_data_policy_cid\":\"" + delivery_test_cid("f") + "\"",
    ),
  )
  let source = @source.parse_json(
    @run_publication.publication_contract_json(manifest),
    { max_input_bytes: 32768, max_nodes: 256, max_depth: 16, },
  ).unwrap()
  let value = @json.from_source(source, 256, 16, 32768)
  let changed_body = @json.stringify_value(
    @json.object_without_field(value, "result_manifest_cid").unwrap(),
    32768,
    256,
    16,
  )
  let changed_manifest = delivery_test_contract(
    "result_manifest",
    changed_body.replace_all(
      old=@run_publication.publication_contract_json(artifact),
      new=@run_publication.publication_contract_json(changed_artifact),
    ),
  )
  assert_true(
    @run_publication.project_committed_result_read(
      index,
      changed_manifest,
      "answer",
      [binding],
    )
    is Err(DeliveryIssuanceReferenceMismatch("result_manifest_cid")),
  )
  assert_true(
    @run_publication.project_committed_result_read(index, manifest, "missing", [
      binding,
    ])
    is Err(DeliveryIssuanceUnknownResult("missing")),
  )
  assert_true(
    @run_publication.project_committed_result_read(index, manifest, "answer", [])
    is Err(DeliveryIssuanceReferenceMismatch("index.bindings")),
  )
}

///|
test "read grant and attempt bind an exact committed Result" {
  let (index, manifest, artifact) = delivery_test_root()
  let retention = delivery_test_contract(
    "result_retention_policy",
    "{\"version\":\"actql-result-retention-policy/0.1\"," +
    "\"retention_contract_cid\":\"" +
    delivery_test_cid("a") +
    "\",\"effective_data_policy_cid\":\"" +
    delivery_test_cid("b") +
    "\",\"available_until\":\"2026-09-18T02:00:00.000Z\"," +
    "\"delete_by\":\"2026-09-18T03:00:00.000Z\"," +
    "\"extension_ceiling_at\":\"2026-09-18T04:00:00.000Z\"," +
    "\"metadata_retention_policy_cid\":\"" +
    delivery_test_cid("c") +
    "\",\"metadata_delete_by\":\"2026-09-18T05:00:00.000Z" +
    "\",\"clock_contract_cid\":\"" +
    delivery_test_cid("d") +
    "\"}",
  )
  assert_eq(
    @run_publication.result_read_retention_policy_cid(manifest, "answer"),
    Ok(delivery_test_cid("1")),
  )
  assert_true(
    @run_publication.result_read_availability(
      manifest, "answer", retention, "2026-09-18T01:00:00.000Z",
    )
    is Err(DeliveryIssuanceReferenceMismatch("effective_retention_policy_cid")),
  )
  let grant = @run_publication.issue_result_read_grant(
    index,
    manifest,
    ["answer"],
    ["csv", "json"],
    "principal",
    "download",
    delivery_test_cid("a"),
    4096,
    2,
    "2026-09-19T00:00:00.000Z",
    delivery_test_cid("b"),
    delivery_test_cid("c"),
    32768,
    256,
    16,
  ).unwrap()
  let authorization = delivery_test_cid("b")
  let ceiling = delivery_test_cid("a")
  let egress = delivery_test_cid("c")
  let foreign = delivery_test_cid("d")
  assert_true(
    @run_publication.result_read_grant_matches_evidence(
      grant, authorization, ceiling, egress,
    ),
  )
  assert_false(
    @run_publication.result_read_grant_matches_evidence(
      grant, foreign, ceiling, egress,
    ),
  )
  assert_false(
    @run_publication.result_read_grant_matches_evidence(
      grant, authorization, foreign, egress,
    ),
  )
  assert_false(
    @run_publication.result_read_grant_matches_evidence(
      grant, authorization, ceiling, foreign,
    ),
  )
  assert_false(
    @run_publication.result_read_grant_matches_evidence(
      manifest, authorization, ceiling, egress,
    ),
  )
  let grant_wire = @run_publication.publication_contract_json(grant)
  assert_true(grant_wire.contains("\"formats\":[\"json\",\"csv\"]"))
  assert_true(
    grant_wire.contains(
      "\"results\":[{\"result_artifact_cid\":\"" +
      @run_publication.publication_contract_identity(artifact) +
      "\",\"result_name\":\"answer\"}]",
    ),
  )
  let attempt = @run_publication.issue_delivery_attempt(
    index, manifest, grant, "answer", "json", "attempt-1", "2026-09-18T01:00:00.000Z",
    32768, 256, 16,
  ).unwrap()
  assert_eq(
    @run_publication.delivery_result_definition_cid(manifest, attempt),
    Ok(delivery_test_cid("a")),
  )
  assert_true(@run_publication.result_read_grant_allows_bytes(grant, 4096))
  assert_false(@run_publication.result_read_grant_allows_bytes(grant, 4097))
  assert_true(
    @run_publication.result_read_grant_valid_at(
      grant, "2026-09-19T00:00:00.000Z",
    ),
  )
  assert_false(
    @run_publication.result_read_grant_valid_at(
      grant, "2026-09-19T00:00:00.001Z",
    ),
  )
  assert_true(
    @run_publication.publication_contract_json(attempt).contains(
      "\"serialization_contract_cid\":\"" +
      "sha256:f23fea019c655e7d23cc4636c1c766436ab3002aa24e00348aa8539735b848db" +
      "\"",
    ),
  )
  assert_true(
    @run_publication.issue_delivery_attempt(
      index, manifest, grant, "answer", "jsonl", "attempt-2", "2026-09-18T01:00:00.000Z",
      32768, 256, 16,
    )
    is Err(DeliveryIssuanceUnsupportedFormat("jsonl")),
  )
  assert_true(
    @run_publication.issue_delivery_attempt(
      index, manifest, grant, "answer", "json", "attempt-expired", "2026-09-19T00:00:00.001Z",
      32768, 256, 16,
    )
    is Err(DeliveryIssuanceExpiredGrant),
  )
}

///|
test "read grant use claims are durable, bounded, and retry-idempotent" {
  let (index, manifest, _) = delivery_test_root()
  let grant = @run_publication.issue_result_read_grant(
    index,
    manifest,
    ["answer"],
    ["json"],
    "principal",
    "download",
    delivery_test_cid("a"),
    4096,
    1,
    "2026-09-19T00:00:00.000Z",
    delivery_test_cid("b"),
    delivery_test_cid("c"),
    32768,
    256,
    16,
  ).unwrap()
  let first = @run_publication.issue_delivery_attempt(
    index, manifest, grant, "answer", "json", "attempt-1", "2026-09-18T01:00:00.000Z",
    32768, 256, 16,
  ).unwrap()
  let claim = @run_publication.prepare_delivery_grant_usage_claim(
    grant,
    None,
    first,
    32768,
    256,
    16,
  ).unwrap()
  assert_true(@run_publication.delivery_grant_usage_claim_is_new(claim))
  let wire = @run_publication.delivery_grant_usage_claim_wire(claim)
  let retry = @run_publication.prepare_delivery_grant_usage_claim(
    grant,
    Some(wire),
    first,
    32768,
    256,
    16,
  ).unwrap()
  assert_false(@run_publication.delivery_grant_usage_claim_is_new(retry))
  assert_eq(@run_publication.delivery_grant_usage_claim_wire(retry), wire)
  let second = @run_publication.issue_delivery_attempt(
    index, manifest, grant, "answer", "json", "attempt-2", "2026-09-18T01:00:01.000Z",
    32768, 256, 16,
  ).unwrap()
  assert_true(
    @run_publication.prepare_delivery_grant_usage_claim(
      grant,
      Some(wire),
      second,
      32768,
      256,
      16,
    )
    is Err(DeliveryGrantUsageExhausted),
  )
  let saved = Some((0L, @utf8.encode(wire)))
  assert_true(
    @run_publication.prepare_first_delivery_grant_use(
      grant, first, saved, 32768, 256, 16,
    )
    is Err(PreviouslyClaimedGrantUse),
  )
  assert_true(
    @run_publication.prepare_first_delivery_grant_use(
      grant, second, saved, 32768, 256, 16,
    )
    is Err(GrantUseRefused(DeliveryGrantUsageExhausted)),
  )
  assert_true(
    @run_publication.prepare_delivery_grant_usage_claim(
      grant,
      Some(
        "{\"delivery_attempt_cids\":[],\"grant_cid\":\"" +
        @run_publication.publication_contract_identity(grant) +
        "\",\"max_uses\":1,\"use_count\":1," +
        "\"version\":\"actql-result-read-grant-usage/0.1\"}",
      ),
      first,
      32768,
      256,
      16,
    )
    is Err(DeliveryGrantUsageInvalidWire),
  )
}

///|
test "a retained delivery retry leaves a second grant use available" {
  let (index, manifest, _) = delivery_test_root()
  let grant = @run_publication.issue_result_read_grant(
    index,
    manifest,
    ["answer"],
    ["json"],
    "principal",
    "download",
    delivery_test_cid("a"),
    4096,
    2,
    "2026-09-19T00:00:00.000Z",
    delivery_test_cid("b"),
    delivery_test_cid("c"),
    32768,
    256,
    16,
  ).unwrap()
  let attempt = id => {
    @run_publication.issue_delivery_attempt(
      index, manifest, grant, "answer", "json", id, "2026-09-18T01:00:00.000Z", 32768,
      256, 16,
    ).unwrap()
  }
  let first = attempt("first")
  let claim = @run_publication.prepare_delivery_grant_usage_claim(
    grant,
    None,
    first,
    32768,
    256,
    16,
  ).unwrap()
  let wire = @run_publication.delivery_grant_usage_claim_wire(claim)
  let retry = @run_publication.prepare_delivery_grant_usage_claim(
    grant,
    Some(wire),
    first,
    32768,
    256,
    16,
  ).unwrap()
  assert_false(@run_publication.delivery_grant_usage_claim_is_new(retry))
  assert_eq(@run_publication.delivery_grant_usage_claim_wire(retry), wire)
  let (revision, independent) = @run_publication.prepare_first_delivery_grant_use(
    grant,
    attempt("second"),
    Some((0L, @utf8.encode(wire))),
    32768,
    256,
    16,
  ).unwrap()
  assert_eq(revision, Some(0L))
  assert_true(@run_publication.delivery_grant_usage_claim_is_new(independent))
  let saved = Some(
    (
      1L,
      @utf8.encode(
        @run_publication.delivery_grant_usage_claim_wire(independent),
      ),
    ),
  )
  assert_true(
    @run_publication.prepare_first_delivery_grant_use(
      grant,
      attempt("third"),
      saved,
      32768,
      256,
      16,
    )
    is Err(GrantUseRefused(DeliveryGrantUsageExhausted)),
  )
}

///|
test "delivery payload binding matches the committed logical Result" {
  let schema_wire = "{\"answer\":{\"nullable\":false,\"type\":\"integer\"}}"
  let schema_cid = "sha256:4b94cf57d7e0fa174c9edbdc43b22f3ca573038098f1b29ed64f39b149edc8a1"
  let definition_cid = delivery_test_cid("a")
  let invocation_cid = delivery_test_cid("b")
  let logical_cid = delivery_test_cid("c")
  let ordering_cid = delivery_test_cid("d")
  let retention_cid = delivery_test_cid("e")
  let artifact = delivery_test_contract(
    "result_artifact",
    "{\"version\":\"actql-result-artifact/0.1\"," +
    "\"result_definition_cid\":\"" +
    definition_cid +
    "\",\"invocation_cid\":\"" +
    invocation_cid +
    "\",\"logical_result_cid\":\"" +
    logical_cid +
    "\",\"result_schema_cid\":\"" +
    schema_cid +
    "\",\"ordering_evidence_cid\":\"" +
    ordering_cid +
    "\",\"actual_row_count\":1,\"actual_completeness\":\"complete\"," +
    "\"effective_data_policy_cid\":\"" +
    delivery_test_cid("f") +
    "\",\"effective_retention_policy_cid\":\"" +
    retention_cid +
    "\",\"provenance_evidence_cids\":[]}",
  )
  let run_definition_cid = delivery_test_cid("1")
  let authority_cid = delivery_test_cid("2")
  let manifest = delivery_test_contract(
    "result_manifest",
    "{\"version\":\"actql-result-manifest/0.1\"," +
    "\"run_definition_cid\":\"" +
    run_definition_cid +
    "\",\"invocation_cid\":\"" +
    invocation_cid +
    "\",\"results\":{\"answer\":" +
    @run_publication.publication_contract_json(artifact) +
    "}}",
  )
  let index = delivery_test_contract(
    "public_index_entry",
    "{\"version\":\"actql-public-index-entry/0.1\"," +
    "\"namespace_id\":\"namespace_id\",\"authority_scope_cid\":\"" +
    delivery_test_cid("3") +
    "\",\"run_definition_cid\":\"" +
    run_definition_cid +
    "\",\"invocation_cid\":\"" +
    invocation_cid +
    "\",\"result_manifest_cid\":\"" +
    @run_publication.publication_contract_identity(manifest) +
    "\",\"run_receipt_cid\":\"" +
    delivery_test_cid("4") +
    "\",\"captured_run_cid\":\"" +
    delivery_test_cid("5") +
    "\",\"durable_result_binding_cids\":[\"" +
    delivery_test_cid("6") +
    "\"],\"publication_request_cid\":\"" +
    delivery_test_cid("7") +
    "\",\"publication_attempt_cid\":\"" +
    delivery_test_cid("8") +
    "\",\"committed_at\":\"2026-09-18T00:00:00.000Z\"}",
  )
  let grant = @run_publication.issue_result_read_grant(
    index,
    manifest,
    ["answer"],
    ["json"],
    "principal",
    "download",
    delivery_test_cid("9"),
    1024,
    1,
    "2026-09-19T00:00:00.000Z",
    delivery_test_cid("0"),
    delivery_test_cid("9"),
    32768,
    256,
    16,
  ).unwrap()
  let attempt = @run_publication.issue_delivery_attempt(
    index, manifest, grant, "answer", "json", "attempt-binding", "2026-09-18T01:00:00.000Z",
    32768, 256, 16,
  ).unwrap()
  let material_cid = delivery_test_cid("6")
  let codec_cid = delivery_test_cid("7")
  let physical_digest = "8".repeat(64)
  let binding = delivery_test_contract(
    "durable_result_binding",
    "{\"version\":\"actql-durable-result-binding/0.1\"," +
    "\"run_definition_cid\":\"" +
    run_definition_cid +
    "\",\"result_definition_cid\":\"" +
    definition_cid +
    "\",\"invocation_cid\":\"" +
    invocation_cid +
    "\",\"logical_result_cid\":\"" +
    logical_cid +
    "\",\"result_schema_cid\":\"" +
    schema_cid +
    "\",\"ordering_evidence_cid\":\"" +
    ordering_cid +
    "\",\"codec_contract_cid\":\"" +
    codec_cid +
    "\",\"result_fields\":[\"answer\"]," +
    "\"material_generation_cid\":\"" +
    material_cid +
    "\",\"store_authority_cid\":\"" +
    authority_cid +
    "\",\"effective_retention_policy_cid\":\"" +
    retention_cid +
    "\",\"row_count\":1,\"byte_count\":12,\"physical_sha256\":\"" +
    physical_digest +
    "\"}",
  )
  let facts : @run_publication.DeliveryPayloadFacts = {
    store_authority_cid: authority_cid,
    material_generation_cid: material_cid,
    logical_result_cid: logical_cid,
    result_schema_cid: schema_cid,
    ordering_evidence_cid: ordering_cid,
    codec_contract_cid: codec_cid,
    result_fields: ["answer"],
    result_schema_wire: schema_wire,
    row_count: 1L,
    byte_count: 12L,
    physical_sha256: physical_digest,
  }
  assert_eq(
    @run_publication.validate_delivery_payload_binding(
      index, manifest, attempt, binding, facts, 32768, 256, 16,
    ),
    Ok(()),
  )
  let wrong : @run_publication.DeliveryPayloadFacts = {
    ..facts,
    logical_result_cid: delivery_test_cid("f"),
  }
  assert_true(
    @run_publication.validate_delivery_payload_binding(
      index, manifest, attempt, binding, wrong, 32768, 256, 16,
    )
    is Err(DeliveryIssuanceReferenceMismatch("binding.physical_facts")),
  )
}

///|
test "Result availability separates guarantee expiry and deletion deadline" {
  let retention = delivery_test_contract(
    "result_retention_policy",
    "{\"version\":\"actql-result-retention-policy/0.1\"," +
    "\"retention_contract_cid\":\"" +
    delivery_test_cid("a") +
    "\",\"effective_data_policy_cid\":\"" +
    delivery_test_cid("b") +
    "\",\"available_until\":\"2026-09-18T02:00:00.000Z\"," +
    "\"delete_by\":\"2026-09-18T03:00:00.000Z\"," +
    "\"extension_ceiling_at\":\"2026-09-18T04:00:00.000Z\"," +
    "\"metadata_retention_policy_cid\":\"" +
    delivery_test_cid("c") +
    "\",\"metadata_delete_by\":\"2026-09-18T05:00:00.000Z" +
    "\",\"clock_contract_cid\":\"" +
    delivery_test_cid("d") +
    "\"}",
  )
  let matching_artifact = delivery_test_contract(
    "result_artifact",
    "{\"version\":\"actql-result-artifact/0.1\"," +
    "\"result_definition_cid\":\"" +
    delivery_test_cid("a") +
    "\",\"invocation_cid\":\"" +
    delivery_test_cid("b") +
    "\",\"logical_result_cid\":\"" +
    delivery_test_cid("c") +
    "\",\"result_schema_cid\":\"" +
    delivery_test_cid("d") +
    "\",\"ordering_evidence_cid\":\"" +
    delivery_test_cid("e") +
    "\",\"actual_row_count\":0,\"actual_completeness\":\"complete\"," +
    "\"effective_data_policy_cid\":\"" +
    delivery_test_cid("f") +
    "\",\"effective_retention_policy_cid\":\"" +
    @run_publication.publication_contract_identity(retention) +
    "\",\"provenance_evidence_cids\":[\"" +
    delivery_test_cid("2") +
    "\"]}",
  )
  let matching_manifest = delivery_test_contract(
    "result_manifest",
    "{\"version\":\"actql-result-manifest/0.1\"," +
    "\"run_definition_cid\":\"" +
    delivery_test_cid("3") +
    "\",\"invocation_cid\":\"" +
    delivery_test_cid("b") +
    "\",\"results\":{\"answer\":" +
    @run_publication.publication_contract_json(matching_artifact) +
    "}}",
  )
  assert_eq(
    @run_publication.result_read_availability(
      matching_manifest, "answer", retention, "2026-09-18T02:00:00.000Z",
    ),
    Ok("available"),
  )
  assert_eq(
    @run_publication.result_read_availability(
      matching_manifest, "answer", retention, "2026-09-18T02:00:00.001Z",
    ),
    Ok("retention_expired"),
  )
  assert_eq(
    @run_publication.result_read_availability(
      matching_manifest, "answer", retention, "2026-09-18T03:00:00.000Z",
    ),
    Ok("delete_due"),
  )
  assert_eq(
    @run_publication.result_metadata_retention_state(
      retention, "2026-09-18T04:59:59.999Z",
    ),
    Ok("retained"),
  )
  assert_eq(
    @run_publication.result_metadata_retention_state(
      retention, "2026-09-18T05:00:00.000Z",
    ),
    Ok("delete_due"),
  )
  assert_eq(
    @run_publication.result_retention_clock_contract_cid(retention),
    Ok(delivery_test_cid("d")),
  )
  assert_true(
    @run_publication.trusted_clock_not_before(None, "2026-09-18T03:00:00.000Z"),
  )
  assert_true(
    @run_publication.trusted_clock_not_before(
      Some("2026-09-18T03:00:00.000Z"),
      "2026-09-18T03:00:00.000Z",
    ),
  )
  assert_false(
    @run_publication.trusted_clock_not_before(
      Some("2026-09-18T03:00:00.001Z"),
      "2026-09-18T03:00:00.000Z",
    ),
  )
  let extended = @run_publication.issue_result_retention_extension(
    retention, "2026-09-18T02:30:00.000Z", "2026-09-18T01:30:00.000Z", 32768, 256,
    16,
  ).unwrap()
  assert_eq(
    @run_publication.result_read_extended_availability(
      matching_manifest, "answer", retention, extended, "2026-09-18T02:15:00.000Z",
    ),
    Ok("available"),
  )
  assert_eq(
    @run_publication.result_read_extended_availability(
      matching_manifest, "answer", retention, extended, "2026-09-18T02:30:00.001Z",
    ),
    Ok("retention_expired"),
  )
  assert_true(
    @run_publication.issue_result_retention_extension(
      retention, "2026-09-18T03:00:00.001Z", "2026-09-18T01:30:00.000Z", 32768, 256,
      16,
    )
    is Err(DeliveryIssuanceReferenceMismatch("retention_extension")),
  )
  assert_true(
    @run_publication.issue_result_retention_extension(
      retention, "2026-09-18T01:59:59.999Z", "2026-09-18T01:30:00.000Z", 32768, 256,
      16,
    )
    is Err(DeliveryIssuanceReferenceMismatch("retention_extension")),
  )
}

///|
test "delivery receipt and records preserve attempt occurrence" {
  let (index, manifest, _) = delivery_test_root()
  let grant = @run_publication.issue_result_read_grant(
    index,
    manifest,
    ["answer"],
    ["json"],
    "principal",
    "download",
    delivery_test_cid("a"),
    4096,
    1,
    "2026-09-19T00:00:00.000Z",
    delivery_test_cid("b"),
    delivery_test_cid("c"),
    32768,
    256,
    16,
  ).unwrap()
  let attempt = @run_publication.issue_delivery_attempt(
    index, manifest, grant, "answer", "json", "attempt-1", "2026-09-18T01:00:00.000Z",
    32768, 256, 16,
  ).unwrap()
  let streaming = @run_publication.issue_delivery_record(
    attempt,
    None,
    "streaming",
    0,
    "exact",
    None,
    None,
    None,
    None,
    "2026-09-18T01:00:00.000Z",
    [],
    32768,
    256,
    16,
  ).unwrap()
  let receipt = @run_publication.issue_result_delivery_receipt(
    index,
    manifest,
    grant,
    attempt,
    12,
    "d".repeat(64),
    32768,
    256,
    16,
  ).unwrap()
  let wrong_receipt = @run_publication.issue_result_delivery_receipt(
    index,
    manifest,
    grant,
    attempt,
    13,
    "e".repeat(64),
    32768,
    256,
    16,
  ).unwrap()
  assert_true(
    @run_publication.issue_delivery_record(
      attempt,
      Some(streaming),
      "succeeded",
      12,
      "exact",
      None,
      Some("d".repeat(64)),
      Some(wrong_receipt),
      None,
      "2026-09-18T01:00:01.000Z",
      [],
      32768,
      256,
      16,
    )
    is Err(DeliveryIssuanceReferenceMismatch("delivery_receipt")),
  )
  let succeeded = @run_publication.issue_delivery_record(
    attempt,
    Some(streaming),
    "succeeded",
    12,
    "exact",
    None,
    Some("d".repeat(64)),
    Some(receipt),
    None,
    "2026-09-18T01:00:01.000Z",
    [],
    32768,
    256,
    16,
  ).unwrap()
  let (planned_receipt, planned_record) = @run_publication.prepare_result_delivery_success(
    index,
    manifest,
    grant,
    attempt,
    streaming,
    12,
    "d".repeat(64),
    "2026-09-18T01:00:01.000Z",
    32768,
    256,
    16,
  ).unwrap()
  assert_eq(
    @run_publication.publication_contract_json(planned_receipt),
    @run_publication.publication_contract_json(receipt),
  )
  assert_eq(
    @run_publication.publication_contract_json(planned_record),
    @run_publication.publication_contract_json(succeeded),
  )
  let terminal = @run_publication.publication_store_terminal_proposal(
    attempt,
    streaming,
    planned_record,
    Some(planned_receipt),
  )
  assert_true(
    @run_publication.validate_delivery_success_evidence(
      attempt, receipt, succeeded,
    )
    is Ok(_),
  )
  assert_true(
    @run_publication.validate_delivery_success_evidence(
      attempt, receipt, streaming,
    )
    is Err(DeliveryIssuanceReferenceMismatch("delivery_record")),
  )
  assert_true(
    @run_publication.validate_delivery_success_evidence(
      attempt, wrong_receipt, succeeded,
    )
    is Err(DeliveryIssuanceReferenceMismatch("delivery_record")),
  )
  let mutations = terminal.mutations()
  let observe = missing_receipt => {
    terminal.observe_successor(
      (namespace_name, key, limit) => {
        if missing_receipt && key == mutations[0].1 {
          return Ok(None)
        }
        for (table, target, previous, body) in mutations {
          if table == namespace_name &&
            target == key &&
            limit == body.length().to_int64() {
            return Ok(
              Some((previous.map(value => value + 1L).unwrap_or(0L), body)),
            )
          }
        }
        Ok(None)
      },
      issue => issue,
    )
  }
  assert_eq(observe(false).unwrap(), 1L)
  // A matching mutable head alone does not confirm the original receipt.
  assert_true(observe(true) is Err(MissingContract))
  assert_true(
    @run_publication.prepare_result_delivery_success(
      index,
      manifest,
      grant,
      attempt,
      succeeded,
      12,
      "d".repeat(64),
      "2026-09-18T01:00:02.000Z",
      32768,
      256,
      16,
    )
    is Err(DeliveryIssuanceTransition(DeliveryStateMismatch)),
  )
  assert_true(
    @run_publication.publication_contract_json(succeeded).contains(
      "\"result_delivery_receipt_cid\":\"" +
      @run_publication.publication_contract_identity(receipt) +
      "\"",
    ),
  )
  assert_true(
    @run_publication.issue_delivery_record(
      attempt,
      Some(succeeded),
      "failed",
      12,
      "exact",
      None,
      None,
      None,
      Some(delivery_test_cid("e")),
      "2026-09-18T01:00:02.000Z",
      [],
      32768,
      256,
      16,
    )
    is Err(DeliveryIssuanceTransition(DeliveryStateMismatch)),
  )
}

///|
test "foreign index and manifest cannot issue read authority" {
  let (index, manifest, artifact) = delivery_test_root()
  let grant = @run_publication.issue_manifest_read_grant(
    index,
    manifest,
    "principal",
    "inspect",
    delivery_test_cid("a"),
    4096,
    1,
    "2026-09-19T00:00:00.000Z",
    delivery_test_cid("b"),
    32768,
    256,
    16,
  )
  assert_true(grant is Ok(_))
  guard grant is Ok(grant) else { fail("expected Manifest grant") }
  assert_true(@run_publication.manifest_read_grant_allows_bytes(grant, 4096))
  assert_false(@run_publication.manifest_read_grant_allows_bytes(grant, 4097))
  assert_true(
    @run_publication.manifest_read_grant_valid_at(
      grant, "2026-09-19T00:00:00.000Z",
    ),
  )
  assert_false(
    @run_publication.manifest_read_grant_valid_at(
      grant, "2026-09-19T00:00:00.001Z",
    ),
  )
  let foreign = delivery_test_contract(
    "result_manifest",
    "{\"version\":\"actql-result-manifest/0.1\"," +
    "\"run_definition_cid\":\"" +
    delivery_test_cid("4") +
    "\",\"invocation_cid\":\"" +
    delivery_test_cid("b") +
    "\",\"results\":{\"answer\":" +
    @run_publication.publication_contract_json(artifact) +
    "}}",
  )
  assert_true(
    @run_publication.issue_manifest_read_grant(
      index,
      foreign,
      "principal",
      "inspect",
      delivery_test_cid("a"),
      4096,
      1,
      "2026-09-19T00:00:00.000Z",
      delivery_test_cid("b"),
      32768,
      256,
      16,
    )
    is Err(DeliveryIssuanceReferenceMismatch("result_manifest_cid")),
  )
}

///|
test "read grant preserves finite Core Int byte and node boundaries" {
  let (index, manifest, _) = delivery_test_root()
  for
    bounds in [
      (8388608, 4096),
      (2147483646, 4096),
      (8388608, 2147483647),
      (2147483646, 2147483646),
    ] {
    match
      @run_publication.issue_result_read_grant(
        index,
        manifest,
        ["answer"],
        ["jsonl"],
        "principal",
        "download",
        delivery_test_cid("a"),
        2147483647,
        1,
        "2026-09-19T00:00:00.000Z",
        delivery_test_cid("b"),
        delivery_test_cid("c"),
        bounds.0,
        bounds.1,
        64,
      ) {
      Ok(_) => ()
      Err(issue) => {
        println(
          "wire=" + bounds.0.to_string() + ",nodes=" + bounds.1.to_string(),
        )
        assert_eq(Some(issue), None)
      }
    }
  }
}
