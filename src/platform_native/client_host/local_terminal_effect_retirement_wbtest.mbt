///|
#cfg(target="native")
test "acknowledged waiting Effect cancellation selects only its stopped terminal review" {
  for stopped in [false, true] {
    let (host, reference, preparation, request, allowed, definition, issued) = effect_material_original_host_fixture(
      "cancelled-terminal-effect-retirement-" + stopped.to_string(),
    )
    defer host.close().unwrap()
    host
    .accept_submitted_effect_material_original(
      epoch_test_crypto(),
      "operator",
      "cli",
      reference,
      preparation,
      request,
      allowed,
      definition,
      issued,
      1002.0,
    )
    .unwrap()
    |> ignore
    let journal = host.journal
    let operations = standalone_journal_access(host.database)
    let namespace_id = @publication.run_definition_namespace(definition).unwrap()
    let binding = installed_publication_binding(
      namespace_id,
      "sha256:" + "a".repeat(64),
      1UL,
      2UL,
    ).unwrap()
    journal.bind_publication(request, binding, () => true, operations).unwrap()
    let start = claim_native_client_retained_work_first_start(
      journal,
      request,
      () => true,
    ).unwrap()
    let started = journal.retained(request).unwrap().unwrap()
    let artifact = submitted_effect_checkpoint_artifact(
      host.database,
      allowed,
      definition,
    )
    let waiting = match
      journal.wait_effect_checkpoint_with_operations(
        request,
        allowed,
        artifact,
        started.revision,
        {
          authorization_context_cid: @host.client_request_authority_scope_cid(
            request,
          ),
          environment_binding_cid: @host.prepared_client_effect_computation_environment_cid(
            @host.client_effect_compilation_owner(allowed.compilation),
          ),
        },
        [],
        "2026-10-10T00:00:30.000Z",
        () => true,
        operations~,
      ) {
      Ok(value) => value
      Err(Checkpoint(EffectBinding(OriginalLifetime))) =>
        fail("waiting review outside the admitted lifetime")
      Err(Checkpoint(EffectBinding(ForeignSubject))) =>
        fail("waiting review has a foreign subject")
      Err(Checkpoint(InvalidMaterial)) =>
        fail("waiting review has invalid material")
      Err(issue) =>
        fail("waiting review: " + selected_policy_journal_issue(issue))
    }
    if stopped {
      journal
      .retain_waiting_effect_stop(
        reference,
        start,
        waiting,
        () => true,
        operations,
      )
      .unwrap()
    }
    let selected = Ref(None)
    let cancellation = journal
      .cancel_operation_with_operations(
        request,
        namespace_id,
        "cancel-waiting-review",
        waiting.revision.to_int(),
        () => true,
        { binding: Some(binding), observe: (_, _) => Ok(false), },
        operations,
        return_refused_write=false,
        retirement=selected,
      )
      .unwrap()
    assert_true(cancellation.action is @host.AcceptCancellation)
    assert_eq(cancellation.observed_revision, waiting.revision + 1L)
    guard selected.val is Some(review) else {
      fail("missing committed review reference")
    }
    assert_eq(review.request, request)
    assert_eq(review.checkpoint_id, artifact.artifact.checkpoint.checkpoint_id)
    assert_eq(review.checkpoint_cid, artifact.artifact.checkpoint_cid)
    assert_eq(review.namespace_id, namespace_id)

    let locator_key = @host.client_checkpoint_locator_key(
      @host.client_request_authority_scope_cid(request),
      review.checkpoint_id,
    )
    let locator_row = host.database
      .read("client_checkpoint_id_index", locator_key)
      .unwrap()
    let locator = @host.decode_client_checkpoint_locator({
      key: locator_key,
      body: locator_row.body,
      revision: locator_row.revision,
    }).unwrap()
    let select = binding => {
      host.select_terminal_effect_retirement(
        binding,
        namespace_id,
        65536,
        locator,
        locator_row.body,
        operations,
      )
    }
    assert_true(select("foreign-store") is Ok(None))
    if !stopped {
      assert_true(select(binding) is Ok(None))
      continue
    }
    guard select(binding) is Ok(Some(retired)) else {
      fail("missing exact stopped review")
    }
    assert_true(
      retired.checkpoint.unwrap().state.status is @publication.Cancelled,
    )
    assert_eq(retired.revision, cancellation.observed_revision)
    assert_eq(
      retired.checkpoint.unwrap().artifact.checkpoint_cid,
      review.checkpoint_cid,
    )
  }
}
