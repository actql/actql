///|
// Independently canonicalized ASCII fixture bodies and self-CIDs. These are
// metadata-only contracts, not a physical Store, permission or Run execution.
let client_saved_manifest_definition : String = [
  "{\"authorization_context_cid\":\"sha256:3333333333333333333333333333333333333333333333333333333333333333\",\"compiled_plan_cid\":\"sha256:1111111111111111111111111111111111111111111111111111111111111111\",\"created_at\":\"2026-10-21T00:00:00.000Z\",\"input_artifact_set_cid\":\"sha256:4444444444444444444444444444444444444444444444444444444444444444\",\"invocation_template_cid\":\"sha256:2222222222222222222222222222222222222222222222222222222222222222\",\"run_definition_cid\":\"sha256:0a872d347ec29b6eb772d3d8421fe4e0daa6f1f1526d3762349461d374335945\",\"run_id\":\"saved-manifest-fixture\",\"scope_id\":\"saved-manifest-fixture\",\"valid_until\":\"2026-10-22T00:00:00.000Z\",\"version\":\"actql-run-definition/0.1\"}",
].join("")

///|
let client_saved_manifest_manifest : String = [
  "{\"invocation_cid\":\"sha256:6666666666666666666666666666666666666666666666666666666666666666\",\"result_manifest_cid\":\"sha256:7950da50f0d52d4a5ca2203741bb2af7076083e71797eb13bcbea904edfa0fb0\",\"results\":{\"answer\":{\"actual_completeness\":\"complete\",\"actual_row_count\":1,\"effective_data_policy_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"effective_retention_policy_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"invocation_cid\":\"sha256:6666666666666666666666666666666666666666666666666666666666666666\",\"logical_result_cid\":\"sha256:7777777777777777777777777777777777777777777777777777777777777777\",\"ordering_evidence_cid\":\"sha256:9999999999999999999999999999999999999999999999999999999999999999\",\"provenance_evidence_cids\":[],\"result_artifact_cid\":\"sha256:680cfa71f42bb8a8b171e52c068aae35e07b7668d4cc6670cd4d60b78e7a540a\",\"result_definition",
  "_cid\":\"sha256:5555555555555555555555555555555555555555555555555555555555555555\",\"result_schema_cid\":\"sha256:8888888888888888888888888888888888888888888888888888888888888888\",\"version\":\"actql-result-artifact/0.1\"}},\"run_definition_cid\":\"sha256:0a872d347ec29b6eb772d3d8421fe4e0daa6f1f1526d3762349461d374335945\",\"version\":\"actql-result-manifest/0.1\"}",
].join("")

///|
let client_saved_manifest_state : String = [
  "{\"next_action\":{\"kind\":\"refresh_availability\",\"results\":[\"answer\"]},\"result_availability\":{\"answer\":{\"observed_at\":\"2026-10-21T00:00:01.000Z\",\"reason\":\"verification_pending\",\"state\":\"unknown\"}},\"result_available\":false,\"revision\":4,\"run_id\":\"saved-manifest-fixture\",\"status\":\"succeeded\",\"updated_at\":\"2026-10-21T00:00:01.000Z\",\"version\":\"actql-run-state/0.1\"}",
].join("")

///|
let client_saved_manifest_envelope : String = [
  "{\"manifest\":\"{\\\"invocation_cid\\\":\\\"sha256:6666666666666666666666666666666666666666666666666666666666666666\\\",\\\"result_manifest_cid\\\":\\\"sha256:7950da50f0d52d4a5ca2203741bb2af7076083e71797eb13bcbea904edfa0fb0\\\",\\\"results\\\":{\\\"answer\\\":{\\\"actual_completeness\\\":\\\"complete\\\",\\\"actual_row_count\\\":1,\\\"effective_data_policy_cid\\\":\\\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\\\",\\\"effective_retention_policy_cid\\\":\\\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\\\",\\\"invocation_cid\\\":\\\"sha256:6666666666666666666666666666666666666666666666666666666666666666\\\",\\\"logical_result_cid\\\":\\\"sha256:7777777777777777777777777777777777777777777777777777777777777777\\\",\\\"ordering_evidence_cid\\\":\\\"sha256:9999999999999999999999999999999999999999999999999999999999999999\\\",\\\"provenance_evidence_cids\\\":[],\\\"result_artifact_cid\\\":\\\"sha256:680cfa71f42bb8a8b171e52c068a",
  "ae35e07b7668d4cc6670cd4d60b78e7a540a\\\",\\\"result_definition_cid\\\":\\\"sha256:5555555555555555555555555555555555555555555555555555555555555555\\\",\\\"result_schema_cid\\\":\\\"sha256:8888888888888888888888888888888888888888888888888888888888888888\\\",\\\"version\\\":\\\"actql-result-artifact/0.1\\\"}},\\\"run_definition_cid\\\":\\\"sha256:0a872d347ec29b6eb772d3d8421fe4e0daa6f1f1526d3762349461d374335945\\\",\\\"version\\\":\\\"actql-result-manifest/0.1\\\"}\",\"run_definition_cid\":\"sha256:0a872d347ec29b6eb772d3d8421fe4e0daa6f1f1526d3762349461d374335945\",\"state\":\"{\\\"next_action\\\":{\\\"kind\\\":\\\"refresh_availability\\\",\\\"results\\\":[\\\"answer\\\"]},\\\"result_availability\\\":{\\\"answer\\\":{\\\"observed_at\\\":\\\"2026-10-21T00:00:01.000Z\\\",\\\"reason\\\":\\\"verification_pending\\\",\\\"state\\\":\\\"unknown\\\"}},\\\"result_available\\\":false,\\\"revision\\\":4,\\\"run_id\\\":\\\"saved-manifest-fixture\\\",\\\"status\\\":\\\"succeeded\\\",\\\"updated_at\\\":\\\"2026-10-21T00:00:01.000Z\\\",\\",
  "\"version\\\":\\\"actql-run-state/0.1\\\"}\"}",
].join("")

///|
fn client_saved_manifest_fixture() -> (
  @publication.PublicationContract,
  @publication.PublicationContract,
) {
  let definition = @publication.admit_publication_contract(
    "run_definition", client_saved_manifest_definition, 65536, 8192, 64,
  ).unwrap()
  let manifest = @publication.admit_publication_contract(
    "result_manifest", client_saved_manifest_manifest, 65536, 8192, 64,
  ).unwrap()
  (definition, manifest)
}

///|
test "saved original Manifest getter preserves exact envelope and validated original" {
  let (definition, manifest) = client_saved_manifest_fixture()
  let original = prepare_client_run_state_original(
    definition, manifest, client_saved_manifest_state,
  ).unwrap()
  assert_true(physical_equal(original.original_manifest().unwrap(), manifest))
  assert_eq(original.wire(), client_saved_manifest_envelope)
  assert_eq(original.state_wire(), client_saved_manifest_state)
}

///|
test "restored Manifest comes from the same authenticated envelope and refuses changed identity" {
  let (definition, manifest) = client_saved_manifest_fixture()
  let restored = restore_client_run_state_original(
    definition, client_saved_manifest_envelope,
  ).unwrap()
  assert_eq(
    @publication.publication_contract_identity(
      restored.original_manifest().unwrap(),
    ),
    @publication.publication_contract_identity(manifest),
  )
  assert_eq(
    @publication.publication_contract_json(
      restored.original_manifest().unwrap(),
    ),
    client_saved_manifest_manifest,
  )
  assert_eq(restored.wire(), client_saved_manifest_envelope)
  assert_true(
    restore_client_run_state_original(
      definition,
      client_saved_manifest_envelope.replace(
        old=@publication.publication_contract_identity(manifest),
        new="sha256:" + "0".repeat(64),
      ),
    )
    is Err(CustodyLost),
  )
}

///|
test "restore a large complete Manifest only through its original funded state Read" {
  let (definition, _) = client_saved_manifest_fixture()
  let names = Array::makei(100, index => "r" + index.to_string())
  let rows = Array::make(100, 1L)
  assert_true(
    @publication.measure_complete_result_manifest_wire(names, rows) is None,
  )
  let measured = @publication.measure_complete_result_manifest_wire(
    names,
    rows,
    max_wire_bytes=CLIENT_RUN_STATE_ORIGINAL_BYTES,
  ).unwrap()
  guard @json.parse(client_saved_manifest_manifest) is Object(body) &&
    body.get("results") is Some(Object(results)) &&
    results.get("answer") is Some(artifact) else {
    abort("Invalid saved Manifest fixture")
  }
  let inventory : Map[String, Json] = Map([], capacity=names.length())
  for name in names {
    inventory[name] = artifact
  }
  body["results"] = Json::object(inventory)
  body.remove("result_manifest_cid")
  let manifest = @publication.seal_publication_contract(
    "result_manifest",
    Json::object(body).stringify(),
    CLIENT_RUN_STATE_ORIGINAL_BYTES,
    8192,
    64,
  ).unwrap()
  let manifest_bytes = @utf8.encode(
    @publication.publication_contract_json(manifest),
  ).length()
  assert_true(manifest_bytes > 65536)
  assert_true(@utf8.encode(measured).length() >= manifest_bytes)
  let at = "2026-10-21T00:00:01.000Z"
  let observations : Array[@publication.ResultAvailability] = names.map(name => {
    name,
    state: Available,
    reason: ConfirmedPresent,
  })
  let state = @publication.issue_succeeded_run_state(
    "saved-manifest-fixture",
    at,
    names,
    observations,
    names.map(_ => at),
    65536,
    8192,
    64,
  ).unwrap()
  let observation = @publication.prepare_run_state_observation(
    state, "saved-manifest-fixture", 4L, 65536, 8192, 64,
  ).unwrap()
  let original = prepare_client_run_state_original(
    definition,
    manifest,
    observation.wire(4L).unwrap(),
  ).unwrap()
  let envelope_bytes = @utf8.encode(original.wire()).length()
  assert_true(envelope_bytes <= CLIENT_RUN_STATE_ORIGINAL_BYTES)
  assert_true(
    admit_client_retained_run_state_original(
      definition,
      original.wire(),
      4L,
      observation.key(),
    )
    is Err(CustodyLost),
  )

  let quote = Ref(None)
  assert_true(
    admit_client_retained_run_state_original(
      definition,
      original.wire(),
      4L,
      observation.key(),
      before_construction=Some(stage => {
        quote.val = Some(stage)
        Err(CustodyLost)
      }),
    )
    is Err(CustodyLost),
  )
  let allocation = quote.val.unwrap()
  guard allocation
    is SubmittedJournalStateManifest(envelope, manifest_extent, _, _, _) else {
    abort("Expected the original Manifest reservation")
  }
  assert_eq(envelope, envelope_bytes)
  assert_eq(manifest_extent, manifest_bytes)
  let (_, peak, _) = client_submitted_journal_decode_construction(allocation).unwrap()
  let mut loans = 0
  let restored = admit_client_retained_run_state_original(
      definition,
      original.wire(),
      4L,
      observation.key(),
      before_construction=Some(stage => {
        loans += 1
        if client_submitted_journal_decode_construction(stage).unwrap().1 !=
          peak {
          return Err(CustodyLost)
        }
        Ok(())
      }),
    )
    .unwrap()
    .resolve()
    .unwrap()
  assert_eq(loans, 1)
  assert_eq(restored.wire(), original.wire())
  assert_eq(
    @publication.publication_contract_identity(
      restored.original_manifest().unwrap(),
    ),
    @publication.publication_contract_identity(manifest),
  )
}
