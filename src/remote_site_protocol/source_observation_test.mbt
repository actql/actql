///|
// Protocol fixtures prove admission and durable binding only. Actual Native
// acquisition is exercised separately under the physical capture owner.
fn source_observation_fixture_values(
  snapshot~ : String = "snapshot-1",
  checkpoint_values? : Int32,
  source_nodes~ : Int32 = 256,
  source_bytes~ : Int32 = 8192,
) -> (@publication.RunEvidenceValue, @publication.RunEvidenceValue) raise {
  let contract = "sha256:" + "b".repeat(64)
  let other = "sha256:" + "d".repeat(64)
  let input = @publication.seal_run_evidence_value(
    "source_input_logical",
    "{\"version\":\"actql-source-input-logical/0.1\"," +
    "\"logical_relation_cid\":\"" +
    other +
    "\"," +
    "\"relation_schema_cid\":\"" +
    other +
    "\"," +
    "\"source_contract_cid\":\"" +
    contract +
    "\"," +
    "\"completeness\":\"complete\"," +
    "\"ordering_evidence\":{\"stable\":false,\"keys\":[]}}",
    8192,
    256,
    16,
  ).unwrap()
  let writer = @encode.writer(source_bytes, source_nodes, 16)
  @encode.begin_object(writer)
  for
    (key, value) in [
      ("version", "actql-source-evidence/0.1"),
      ("source_ref", "connector://crm/main/r#v"),
      ("input_logical_cid", @publication.run_evidence_value_identity(input)),
      ("source_contract_cid", contract),
      ("schema_evidence_cid", other),
      ("capability_evidence_cid", other),
      ("authority_scope_cid", "sha256:" + "c".repeat(64)),
      ("source_data_policy_cid", other),
      ("effective_data_policy_cid", other),
      ("data_classification", "internal"),
      ("source_view_contract_cid", contract),
      ("output_carrier", "relation"),
      ("read_mode", "snapshot"),
      ("observed_at", "2026-10-03T00:00:01.000Z"),
      ("snapshot_ref", snapshot),
      ("completeness", "complete"),
      ("consistency_level", "snapshot"),
    ] {
    @encode.key(writer, key)
    @encode.string_value(writer, value)
  }
  @encode.key(writer, "ordering_evidence")
  @encode.begin_object(writer)
  @encode.key(writer, "stable")
  @encode.bool_value(writer, false)
  @encode.key(writer, "keys")
  @encode.begin_array(writer)
  @encode.end_array(writer)
  @encode.end_object(writer)
  if checkpoint_values is Some(count) {
    @encode.key(writer, "checkpoint")
    @encode.begin_array(writer)
    for _ in 0..<count {
      @encode.null_value(writer)
    }
    @encode.end_array(writer)
  }
  @encode.end_object(writer)
  let source = @publication.seal_run_evidence_value(
    "source_evidence",
    @encode.finish(writer),
    source_bytes,
    source_nodes,
    16,
  ).unwrap()
  (source, input)
}

///|
fn source_observation_fixture(
  request : @remote_site_protocol.DispatchRequest,
  snapshot~ : String = "snapshot-1",
) -> @remote_site_protocol.RemoteSourceObservation raise {
  let (source, input) = source_observation_fixture_values(snapshot~)
  @remote_site_protocol.prepare_remote_source_observation(
    request, 0, source, input, "2026-10-03T00:00:00.000Z", "2026-10-03T00:00:01.000Z",
  ).unwrap()
}

///|
fn source_observation_fixture_string(value : String) -> String raise {
  let writer = @encode.writer(2 * 65537 + 2, 1, 1)
  @encode.string_value(writer, value)
  @encode.finish(writer)
}

///|
fn assert_source_observation_round_trip(
  request : @remote_site_protocol.DispatchRequest,
  source : @publication.RunEvidenceValue,
  input : @publication.RunEvidenceValue,
) -> String raise {
  let started = "2026-10-03T00:00:00.000Z"
  let completed = "2026-10-03T00:00:01.000Z"
  let candidate = @remote_site_protocol.prepare_remote_source_observation(
    request, 0, source, input, started, completed,
  ).unwrap()
  let wire = @remote_site_protocol.remote_source_observation_json(candidate)
  let restored = @remote_site_protocol.admit_remote_source_observation_json(
    wire, request,
  ).unwrap()
  assert_eq(
    @remote_site_protocol.remote_source_observation_projection(restored),
    (
      0,
      @publication.run_evidence_value_json(source),
      @publication.run_evidence_value_json(input),
      started,
      completed,
    ),
  )
  assert_eq(
    @remote_site_protocol.remote_source_observation_json(restored),
    wire,
  )
  wire
}

///|
fn assert_source_observation_refused(
  request : @remote_site_protocol.DispatchRequest,
  wire : String,
  within : @publication.RunEvidenceValue,
  above : @publication.RunEvidenceValue,
  input : @publication.RunEvidenceValue,
) -> Unit raise {
  assert_true(
    @remote_site_protocol.prepare_remote_source_observation(
      request, 0, above, input, "2026-10-03T00:00:00.000Z", "2026-10-03T00:00:01.000Z",
    )
    is Err(InvalidDispatch),
  )
  // Use a genuinely sealed Source in the same envelope to test reception
  // independently of prepare_remote_source_observation's earlier refusal.
  let old_source = source_observation_fixture_string(
    @publication.run_evidence_value_json(within),
  )
  let new_source = source_observation_fixture_string(
    @publication.run_evidence_value_json(above),
  )
  let above_wire = wire.replace(old=old_source, new=new_source)
  assert_true(above_wire != wire)
  assert_true(
    @remote_site_protocol.admit_remote_source_observation_json(
      above_wire, request,
    )
    is Err(InvalidDispatch),
  )
}

///|
test "completed Source round trips 257 nodes and 512, and refuses 513" {
  let request = coordinator_request("source-observation-node-bound", 64)
  // The sealed body and its checkpoint container contribute 23 nodes.
  let evidence = fn(count : Int32) raise {
    source_observation_fixture_values(
      checkpoint_values=count - 23,
      source_nodes=513,
    )
  }
  let (previous, input) = evidence(257)
  let (within, _) = evidence(512)
  let (above, _) = evidence(513)
  for (expected, source) in [(257, previous), (512, within), (513, above)] {
    assert_eq(
      @publication.run_evidence_value_wire_usage(source).unwrap().1,
      expected,
    )
  }
  assert_source_observation_round_trip(request, previous, input) |> ignore
  let wire = assert_source_observation_round_trip(request, within, input)
  assert_source_observation_refused(request, wire, within, above, input)
}

///|
test "completed Source round trips 65536 bytes and refuses 65537" {
  let request = coordinator_request("source-observation-byte-bound", 66)
  let (base, input) = source_observation_fixture_values(snapshot="x")
  let base_bytes = @publication.run_evidence_value_wire_usage(base).unwrap().0
  let (within, _) = source_observation_fixture_values(
    snapshot="x".repeat(65536 - base_bytes + 1),
    source_bytes=65537,
  )
  let (above, _) = source_observation_fixture_values(
    snapshot="x".repeat(65537 - base_bytes + 1),
    source_bytes=65537,
  )
  assert_eq(
    @publication.run_evidence_value_wire_usage(within).unwrap().0,
    65536,
  )
  assert_eq(@publication.run_evidence_value_wire_usage(above).unwrap().0, 65537)
  let wire = assert_source_observation_round_trip(request, within, input)
  assert_source_observation_refused(request, wire, within, above, input)
}

///|
test "sealed completed file listing reports round trip with the original Source and input" {
  let request = coordinator_request("file-listing-observation", 65)
  let (_, input) = source_observation_fixture_values()
  let contract = "sha256:" + "b".repeat(64)
  let original = "sha256:" + "d".repeat(64)
  let completed = "2026-10-03T00:00:01.000Z"
  let mime_parameter = "x".repeat(128)
  let rows = Array::makei(101, index => {
    let row : @publication.CompletedFileListingReportRow = {
      row_ordinal: index,
      resource_ref_cid: "sha256:" + @sha.hex(@utf8.encode(index.to_string())),
      version: Some("18446744073709551615"),
      reported_media_type: Some("Text/Plain;v=\"\{mime_parameter}\""),
      media_type: Some("text/plain;v=\"\{mime_parameter}\""),
    }
    row
  })
  let source = @publication.seal_completed_file_listing_observation(
    {
      input,
      source_ref: "connector://gcs/dev/files#records",
      source_contract_cid: contract,
      schema_evidence_cid: original,
      capability_evidence_cid: original,
      authority_scope_cid: "sha256:" + "c".repeat(64),
      source_data_policy_cid: original,
      data_classification: "internal",
      source_view_contract_cid: contract,
      observed_at: completed,
      snapshot_ref: original,
    },
    rows.length(),
    rows,
  ).unwrap()
  assert_source_observation_round_trip(request, source, input) |> ignore
}

///|
test "completed Source candidate preserves original bytes and rejects substitution" {
  let request = coordinator_request("source-observation", 61)
  let candidate = source_observation_fixture(request)
  let wire = @remote_site_protocol.remote_source_observation_json(candidate)
  let restored = @remote_site_protocol.admit_remote_source_observation_json(
    wire, request,
  ).unwrap()
  assert_eq(
    @remote_site_protocol.remote_source_observation_projection(restored),
    @remote_site_protocol.remote_source_observation_projection(candidate),
  )
  assert_true(
    @remote_site_protocol.remote_source_observation_matches_capture(
      restored, 0, "snapshot-1",
    ),
  )
  assert_false(
    @remote_site_protocol.remote_source_observation_matches_capture(
      restored, 1, "snapshot-1",
    ),
  )
  let other_capture = source_observation_fixture(request, snapshot="snapshot-2")
  assert_false(
    @remote_site_protocol.remote_source_observation_matches_capture(
      other_capture, 0, "snapshot-1",
    ),
  )
  assert_true(
    @remote_site_protocol.admit_remote_source_observation_json(
      wire,
      coordinator_request("source-observation-foreign", 62),
    )
    is Err(_),
  )
  assert_true(
    @remote_site_protocol.admit_remote_source_observation_json(
      wire + " ",
      request,
    )
    is Err(_),
  )
  assert_true(
    @remote_site_protocol.admit_remote_source_observation_json(
      wire.replace(old="snapshot-1", new="snapshot-2"),
      request,
    )
    is Err(_),
  )
  assert_true(
    @remote_site_protocol.admit_remote_source_observation_json(
      wire.replace(old="\"task_ordinal\":0", new="\"task_ordinal\":-1"),
      request,
    )
    is Err(_),
  )
}

///|
test "Coordinator preserves completed Source with output and refuses replacement after restore" {
  let request = coordinator_request("durable-source-observation", 63)
  let candidate = source_observation_fixture(request)
  let journal = @remote_site_protocol.create_coordinator_dispatch_journal(
    "coordinator-a",
  ).unwrap()
  let admission = @remote_site_protocol.prepare_coordinator_dispatch_intent(
    journal, request,
  ).unwrap()
  let initial = @remote_site_protocol.admit_durable_coordinator_dispatch_record(
    @utf8.encode(
      @remote_site_protocol.coordinator_dispatch_admission_durable_json(
        admission,
      ).unwrap(),
    ),
  ).unwrap()
  let (_, record) = @remote_site_protocol.commit_coordinator_dispatch_intent(
    admission, true,
  ).unwrap()
  let (evidence, subject, measurement) = managed_output_for_coordinator(request)
  let transition = @remote_site_protocol.prepare_coordinator_managed_output_observation(
    record, 5, 3, 2, 0, true, false, evidence, subject, measurement,
  ).unwrap()
  let next = @remote_site_protocol.coordinator_dispatch_transition_durable_json(
    initial,
    transition,
    evidence=Some(evidence),
    subject=Some(subject),
    measurement=Some(measurement),
    source_observation=Some(candidate),
  ).unwrap()
  let durable = @remote_site_protocol.admit_durable_coordinator_dispatch_record(
    @utf8.encode(next),
  ).unwrap()
  assert_eq(
    @remote_site_protocol.remote_source_observation_json(
      @remote_site_protocol.durable_coordinator_dispatch_record_source_observation(
        durable,
      ).unwrap(),
    ),
    @remote_site_protocol.remote_source_observation_json(candidate),
  )
  let restored = @remote_site_protocol.restore_durable_coordinator_dispatch_record(
    @remote_site_protocol.create_coordinator_dispatch_journal("coordinator-a").unwrap(),
    durable,
  ).unwrap()
  let replay = @remote_site_protocol.prepare_coordinator_managed_output_observation(
    restored, 5, 3, 2, 0, true, false, evidence, subject, measurement,
  ).unwrap()
  assert_true(
    @remote_site_protocol.coordinator_dispatch_transition_is_replay(replay),
  )
  assert_eq(
    @remote_site_protocol.coordinator_dispatch_transition_durable_json(
      durable,
      replay,
      evidence=Some(evidence),
      subject=Some(subject),
      measurement=Some(measurement),
      source_observation=Some(candidate),
    ),
    Ok(next),
  )
  assert_true(
    @remote_site_protocol.coordinator_dispatch_transition_durable_json(
      durable,
      replay,
      evidence=Some(evidence),
      subject=Some(subject),
      measurement=Some(measurement),
      source_observation=Some(
        source_observation_fixture(request, snapshot="snapshot-2"),
      ),
    )
    is Err(StateCollision),
  )
}
