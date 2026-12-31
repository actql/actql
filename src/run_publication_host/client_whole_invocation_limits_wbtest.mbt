///|
// The Run is genuinely bound; no Source capture or callback is needed to
// reject invalid limits before selecting its Direct acquisition inventory.
test "Whole invocation preserves invalid-limit precedence before Source selection" {
  let prepared = multi_source_prepared(pure_three_source_document)
  let compilation = issue_prepared_client_task_compilation(
    prepared,
    run_materials_manifests(),
    client_standard_values_sequence_limits(),
    1000,
    1000,
    1000000,
    100000,
    100,
  ).unwrap()
  let run = issue_client_task_compiled_run(
    prepared,
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = issue_client_compiled_run_definition(
    run, "whole-limit-order", "original-run", "2026-11-11T00:00:00.000Z", "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let invoke = (bytes, nodes, depth) => {
    issue_client_compiled_direct_sources_invocation(
      run,
      definition,
      select_client_direct_acquisition_occurrences(prepared, 1000000).unwrap(),
      [],
      [],
      [],
      [],
      [],
      "sha256:" + "a".repeat(64),
      prepared_client_publication_data_policy_cid(prepared).unwrap(),
      "2026-11-11T00:00:00.000Z",
      "2026-11-11T00:00:01.000Z",
      bytes,
      nodes,
      depth,
      retained_source_metadata=0L,
      keyed=None,
    )
  }
  for
    (bytes, nodes, depth) in [
      (0, 100000, 100),
      (-1, 100000, 100),
      (1000000, 0, 100),
      (1000000, -1, 100),
      (1000000, 100000, 0),
      (1000000, 100000, -1),
    ] {
    assert_true(
      invoke(bytes, nodes, depth) is Err(@publication.RunEvidenceInvalidLimits),
    )
  }
  // With valid limits this same empty inventory must still be refused;
  // neither the limit check nor metadata selection creates observations.
  assert_true(
    invoke(1000000, 100000, 100)
    is Err(@publication.RunEvidenceReferenceMismatch("source_coverage")),
  )
}

///|
test "Whole invocation reuses the same sealed 256 report bytes from its original capture" {
  let prepared = multi_source_prepared(
    (
      #|{"version":"actql/0.1","id":"whole-captured-listing","stages":[{"id":"capture","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"steps":[{"select":["id","amount"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id","amount"]}}}],"results":{"rows":{"from":{"stage":"capture","result":"rows"}}}}
    ),
  )
  let compilation = issue_prepared_client_task_compilation(
    prepared,
    run_materials_manifests(),
    client_standard_values_sequence_limits(),
    1000,
    1000,
    1000000,
    100000,
    100,
  ).unwrap()
  let authority = "sha256:" + "a".repeat(64)
  let run = issue_client_task_compiled_run(
    prepared,
    compilation,
    authority,
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = issue_client_compiled_run_definition(
    run, "whole-listing-scope", "whole-listing-run", "2026-11-12T00:00:00.000Z",
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let (capture, identity, acquisition, logical, original) = mixed_whole_infer_capture(
    prepared,
    0,
    Ref(true),
  )
  let source = original_source_listing_fixture(original, logical)
  let needed = client_invocation_source_metadata_growth([source], 65536, 8192).unwrap()
  assert_true(needed > 0L)
  let wire = @publication.run_evidence_value_json(source)
  let restore = (budget, depth) => {
    restore_client_invocation_source_evidence(wire, 65536, 8192, depth, extra => {
      extra == needed && extra <= budget
    })
  }
  let saved = restore(needed, 64).unwrap()
  assert_eq(@publication.run_evidence_value_json(saved), wire)
  assert_true(restore(needed - 1L, 64) is None)
  assert_true(restore(needed, 1) is None)
  let policy = prepared_client_publication_data_policy_cid(prepared).unwrap()
  let issue = (evidence, retained) => {
    issue_client_compiled_whole_source_invocation(
      run,
      definition,
      select_client_direct_acquisition_occurrences(prepared, 1000000).unwrap(),
      capture,
      identity,
      acquisition,
      evidence,
      logical,
      authority,
      policy,
      "2026-11-12T00:00:00.000Z",
      "2026-11-12T00:00:01.000Z",
      65536,
      8192,
      64,
      retained_source_metadata=retained,
    )
  }
  let (observation, _) = issue(saved, needed).unwrap()
  assert_true(
    @publication.run_evidence_value_json(observation).contains(
      @publication.run_evidence_value_identity(source),
    ),
  )
  assert_true(
    issue(source, needed - 1L) is Err(@publication.RunEvidenceInvalidWire),
  )
  let foreign = original_source_listing_fixture(
    original,
    logical,
    authority_scope_cid="sha256:" + "c".repeat(64),
  )
  assert_true(
    issue(foreign, needed)
    is Err(@publication.RunEvidenceReferenceMismatch("source_evidence")),
  )
}
