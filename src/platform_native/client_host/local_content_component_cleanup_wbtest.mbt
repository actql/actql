///|
#cfg(target="js")
fn[Output] content_component_test_bytes(
  authority : String,
  start : (@publication.ContentByteEncoder) -> Output,
  advance : (Output, Int32) -> (
    Result[Bool, @publication.ContentSerializationIssue],
    Int32,
  ),
) -> (@publication.GeneratedContentReference, Output) raise {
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
  let output = start(encoder)
  assert_true(advance(output, 64).0 is Ok(true))
  for id in [1.0, 2.0] {
    let value = @values.checked_number_value(id, number).unwrap()
    @publication.start_content_byte_row(encoder, _ => Some(value)).unwrap()
    assert_true(advance(output, 64).0 is Ok(true))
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
fn content_component_test_output(
  authority : String,
) -> (
  @publication.GeneratedContentReference,
  @publication_store.NativeGeneratedContentOutput,
) raise {
  content_component_test_bytes(
    authority,
    encoder => {
      @publication_store.start_native_generated_content_output(encoder).unwrap()
    },
    @publication_store.NativeGeneratedContentOutput::advance,
  )
}

///|
#cfg(target="js")
test "shared backing confirms only the exact encoder and returns the original child on refusal" {
  let (parent, _, _) = product_staging_test_roots()
  let path = parent + "/sdk-installation"
  let filesystem = @node_filesystem.node_local_filesystem()
  let authority = "sha256:" + "1".repeat(64)
  let (candidate, backing) = content_component_test_bytes(
    authority,
    @publication.start_generated_content_backing,
    @publication.GeneratedContentBacking::advance,
  )
  let (_, foreign) = content_component_test_bytes(
    authority,
    @publication.start_generated_content_backing,
    @publication.GeneratedContentBacking::advance,
  )
  let limits : @values.ReferenceLimits = {
    max_bytes: 4096,
    max_nodes: 100,
    max_depth: 8,
    max_text_units: 4096,
  }
  exercise_initial_recovery_open(
    path,
    parent,
    filesystem,
    @local_journal.open_host_journal,
    (opened, journal, _, _) => {
      assert_true(opened is Ok(None))
      let host = journal.unwrap().original_host().unwrap()
      let store = open_node_publisher_test_store(host, authority)
      let retained = Ref(None)
      let refused = persist_native_generated_content_backing_in_read(
        store,
        candidate,
        "sha256:" + "a".repeat(64),
        foreign,
        limits,
        read_current=() => true,
        reference_current=() => true,
        retain=value => retained.val = Some(value),
      )
      assert_true(refused is Err(TerminalContentStore(StateCollision)))
      let failed = retained.val.unwrap()
      assert_true(
        failed.matches_generated_selection(
          store,
          candidate,
          "sha256:" + "a".repeat(64),
        ),
      )
      assert_true(failed.abandon_unpublished_generated().unwrap())
      let current = Ref(true)
      let (confirmed, _, available) = persist_native_generated_content_backing_in_read(
        store,
        candidate,
        "sha256:" + "b".repeat(64),
        backing,
        limits,
        read_current=() => current.val,
        reference_current=() => current.val,
        retain=value => retained.val = Some(value),
      ).unwrap()
      assert_true(physical_equal(retained.val.unwrap(), confirmed))
      assert_true(
        confirmed.matches_generated_confirmed(candidate) && available(),
      )
      assert_true(confirmed.retry_cleanup().unwrap())
      assert_true(available())
      current.val = false
      assert_false(available())
      assert_true(store.close().unwrap())
    },
  )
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

///|
#cfg(target="js")
test "published Content returns its pinned Store before reading the same SQLite Journal" {
  let (parent, _, _) = product_staging_test_roots()
  let path = parent + "/sdk-installation"
  let filesystem = @node_filesystem.node_local_filesystem()
  let authority = "sha256:" + "1".repeat(64)
  let holding = "sha256:" + "a".repeat(64)
  let (candidate, output) = content_component_test_output(authority)
  let request_limits : @resources.LedgerLimits = {
    planning_work: 32,
    attempts: 8,
    holdings: 8,
    transfer_bytes: 1048576L,
    retained_bytes: 1048576L,
    execution_bytes: 3L * 1048576L,
  }
  exercise_initial_recovery_open(
    path,
    parent,
    filesystem,
    @local_journal.open_host_journal,
    (opened, journal, _, _) => {
      assert_true(opened is Ok(None))
      let capture = journal.unwrap()
      let original = capture.original_resources.unwrap()
      let request = original.host.prepare_local_request_scope(())
      defer request.close().unwrap()
      let execution = request
        .acquire_nonmodel(
          request_limits.retained_bytes + request_limits.execution_bytes,
          request_limits,
          grow_in_process_window=false,
        )
        .unwrap()
      let runtime = local_runtime_empty(None)
      runtime.ready = true
      defer runtime.close().unwrap()
      let host = capture.original_host().unwrap()
      host.packaged_runtime = Some({
        current: runtime,
        installed_assets: (
          @host.client_local_product_assets(),
          native_values_work_test_installed_contracts(),
        ),
        files: [],
        pair: None,
        principal: "operator",
        connection: "cli",
        scope: "",
      })
      defer {
        host.packaged_runtime = None
      }
      let directory = @host.client_local_publication_results_directory()
      let owner = match
        host.session.parent.inspect_directory(directory).unwrap() {
        Some(owner) => owner
        None => host.session.parent.create_directory(directory).unwrap()
      }
      let route = prepare_native_local_original_store_operation(
        capture,
        runtime,
        PinnedJournal,
        execution~,
      ).unwrap()
      defer route.close_checked().unwrap()
      let (store, bridge, content) = capture
        .with_original_read(_ => {
          route.activate().unwrap()
          let bridge = route.sqlite_original().unwrap()
          let store = @publication_store.open_original_local_store_with_custody(
            CombinedJournal(route.combined_journal_original().unwrap()),
            Some(bridge),
            host.session.parent_path + "/" + directory,
            authority,
            4096L,
            8L,
            65536L,
            root_ownership=Some(owner),
            root_primitives=filesystem,
          ).unwrap()
          let content = store
            .prepare_generated_content_custody(candidate, holding)
            .unwrap()
          content.persist_generated_output(output).unwrap()
          content.confirm(4).unwrap()
          (store, bridge, content)
        })
        .unwrap()
      assert_true(
        route.return_business_journal_route()
        is Err(OriginalResourceScopePending),
      )
      return_terminal_content_generation(content, true).unwrap()
      assert_true(store.close().unwrap())
      assert_true(host.database.matches_original_store_operation(bridge))
      assert_false(route.receiver.ready)
      route.return_business_journal_route().unwrap()
      route.return_business_journal_route().unwrap()
      assert_false(host.database.matches_original_store_operation(bridge))
      assert_false(route.receiver.ready)
      capture
      .with_original_read(reopened => {
        guard physical_equal(reopened, host) else {
          return Err(NativeClientRunJournalIssue::CustodyLost)
        }
        Ok(
          capture.with_current_adoption_material_in_original_read((_, _, _) => {
            Ok(())
          }),
        )
      })
      .unwrap()
      .unwrap()
      .unwrap()
      let restored = open_node_publisher_test_store(host, authority)
      let selected = restored
        .prepare_generated_content_custody(candidate, holding)
        .unwrap()
      selected.restore().unwrap()
      selected.confirm(4).unwrap()
      assert_true(selected.matches_generated_confirmed(candidate))
      assert_true(selected.retry_cleanup().unwrap())
      let usage = restored.capacity_usage().unwrap()
      assert_eq((usage.reserved_bytes, usage.reserved_objects), (18L, 1L))
      assert_true(restored.close().unwrap())
    },
    request_preparation=request_limits,
  )
}
