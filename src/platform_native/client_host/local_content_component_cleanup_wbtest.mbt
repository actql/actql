///|
#cfg(target="js")
fn content_component_test_output(
  authority : String,
) -> (
  @publication.GeneratedContentReference,
  @publication_store.NativeGeneratedContentOutput,
) raise {
  let number = @value_contract.primitive(NumberType, nullable=false)
  let schema = @schema.from_presence_fields(
    [(@schema.Unqualified("id"), number, @schema.Required)],
    max_fields=1,
    max_name_bytes=64,
  ).unwrap()
  let profile = @publication.prepare_content_serialization_profile(
    ContentJsonl,
    schema,
    ["id"],
    "{\"name\":\"ids.jsonl\"}",
    {
      max_fields: 1,
      max_name_bytes: 64,
      max_work: 1000,
      max_options_bytes: 128,
      max_options_nodes: 16,
      max_options_depth: 4,
    },
  ).unwrap()
  let encoder = @publication.start_content_byte_encoder(
    profile,
    max_rows=2,
    max_bytes=64,
    max_value_nodes=16,
    max_value_depth=4,
    max_frames=16,
  ).unwrap()
  @publication.bind_content_byte_input(encoder, 2, () => true).unwrap()
  let output = @publication_store.start_native_generated_content_output(encoder).unwrap()
  assert_true(output.advance(64).0 is Ok(true))
  for id in [1.0, 2.0] {
    let value = @values.checked_number_value(id, number).unwrap()
    @publication.start_content_byte_row(encoder, _ => Some(value)).unwrap()
    assert_true(output.advance(64).0 is Ok(true))
  }
  let completed = @publication.finish_content_bytes(encoder).unwrap()
  assert_eq((completed.row_count, completed.size_bytes), (2, 18))
  let reference = @publication.prepare_generated_content_reference(
    encoder,
    {
      content_store_id: "content-component-cleanup",
      content_store_cid: authority,
      workspace_scope_cid: "sha256:" + "2".repeat(64),
      storage_scope: "workspace",
      retention_class: "component",
      expires_at: None,
      availability_evidence_cid: "sha256:" + "3".repeat(64),
      effective_data_policy_cid: "sha256:" + "4".repeat(64),
      data_classification: "internal",
      issuer_contract_cid: "sha256:" + "5".repeat(64),
      capture_authority_cid: "sha256:" + "6".repeat(64),
    },
    { max_bytes: 4096, max_nodes: 100, max_depth: 8, max_text_units: 4096, },
  ).unwrap()
  // SHA-256 of the fixture's two authored JSONL rows, {"id":1} and {"id":2}.
  assert_eq(
    @publication.generated_content_reference_storage(reference).2,
    "sha256:c63f6dd68b68601e7315ea40d28bc34e55379e4fa65f82b1d32228429aeafcde",
  )
  (reference, output)
}

///|
#cfg(target="js")
test "published Content cleanup returns only the selected holding of equal output" {
  let (parent, _, _) = product_staging_test_roots()
  let path = parent + "/sdk-installation"
  let filesystem = @node_filesystem.node_local_filesystem()
  let authority = "sha256:" + "1".repeat(64)
  let first = "sha256:" + "a".repeat(64)
  let second = "sha256:" + "b".repeat(64)
  let (candidate, output) = content_component_test_output(authority)
  let (equal_candidate, equal_output) = content_component_test_output(authority)
  assert_eq(
    @publication.generated_content_reference_wire(candidate),
    @publication.generated_content_reference_wire(equal_candidate),
  )
  exercise_initial_recovery_open(
    path,
    parent,
    filesystem,
    @local_journal.open_host_journal,
    (result, journal, _, _) => {
      assert_true(result is Ok(None))
      let host = journal.unwrap().original_host().unwrap()
      let store = open_node_publisher_test_store(host, authority)
      let selected = store
        .prepare_generated_content_custody(candidate, first)
        .unwrap()
      let sibling = store
        .prepare_generated_content_custody(equal_candidate, second)
        .unwrap()
      assert_false(
        selected.matches_generated_selection(store, equal_candidate, second),
      )
      selected.persist_generated_output(output).unwrap()
      sibling.persist_generated_output(equal_output).unwrap()
      selected.confirm(4).unwrap()
      sibling.confirm(4).unwrap()
      return_terminal_content_generation(selected, true).unwrap()
      return_terminal_content_generation(selected, true).unwrap()
      assert_true(sibling.matches_generated_confirmed(equal_candidate))
      assert_true(store.close() is Err(CleanupPending))
      return_terminal_content_generation(sibling, true).unwrap()
      assert_true(store.close().unwrap())
    },
  )
  exercise_initial_recovery_open(
    path,
    parent,
    filesystem,
    @local_journal.open_host_journal,
    (result, journal, _, _) => {
      assert_true(result is Ok(None))
      let host = journal.unwrap().original_host().unwrap()
      let store = open_node_publisher_test_store(host, authority)
      for (holding, original) in [(first, candidate), (second, equal_candidate)] {
        let restored = store
          .prepare_generated_content_custody(original, holding)
          .unwrap()
        restored.restore().unwrap()
        restored.confirm(3).unwrap()
        assert_true(restored.matches_generated_confirmed(original))
        assert_true(restored.retry_cleanup().unwrap())
      }
      let usage = store.capacity_usage().unwrap()
      assert_eq((usage.reserved_bytes, usage.reserved_objects), (36L, 2L))
      assert_true(store.close().unwrap())
    },
  )
}
