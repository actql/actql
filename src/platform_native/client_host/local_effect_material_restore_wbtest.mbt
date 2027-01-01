///|
/// Restore only the original journal-selected packet through the existing
/// bounded material Owner. Its saved invocation/profile is rechecked against
/// the independently retained Run and request. This explicit restoration is
/// separate from first live binding: it cannot displace that physical Owner,
/// issue a replacement journal, claim work or send a Provider request.
/// Current Run read authority is required again after the bounded restore.
#cfg(target="native")
fn NativeLocalHostConnection::restore_submitted_effect_material_original(
  self : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  reference : NativeClientSubmissionReference,
  request : @host.ClientRequestIdentity,
  now : Double,
  expressions : @context.ExpressionProfiles,
  operations : @context.PureOperationProfiles,
  manifests : @host.ClientCompilationManifests,
  limits : @host.ClientValuesRunMaterialsLimits,
  effect_limits : @host.ClientEffectComputationLimits,
) -> Result[
  @host.ClientEffectRunMaterials,
  NativeClientSubmittedEffectMaterialsIssue,
] {
  let original = match
    self.lookup_submitted_effect_material_original(
      crypto, principal, connection, reference, request, now,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let materials = restore_original_effect_material_packet(
    original,
    expressions,
    operations,
    manifests,
    limits,
    effect_limits,
    graph=self.graph_snapshot_store_selected(),
    before_typed_environment=_ => true,
    before_compilation=input => {
      @host.measure_prepared_client_effect_compilation_construction(
        input,
        manifests,
        @host.client_run_material_compilation_limits(limits),
      ).map_err(_ => @host.Compilation(Encoding))
    },
  )
  // Recheck current original Host/adoption/Account and immutable custody after
  // the pure restore, including before returning a material refusal. Control
  // revision changes alone do not replace packet
  // identity and do not turn a read into execution or a new admission.
  match
    self.require_original_effect_material_current(
      crypto, principal, connection, reference, request, now, original,
    ) {
    Ok(_) => ()
    Err(issue) => {
      if materials is Ok(value) {
        @host.clear_prepared_client_effect_custody_after_cleanup(value.prepared)
      }
      return Err(issue)
    }
  }
  materials.map_err(issue => Materials(issue))
}

///|
#cfg(target="native")
fn effect_original_restore_limits() -> @host.ClientValuesRunMaterialsLimits {
  {
    preparation: @host.client_standard_program_preparation_limits(),
    sequence: @host.client_standard_values_sequence_limits(),
    max_sequence_steps: 32,
    max_sequence_work: 64,
    max_evidence_bytes: 100000,
    max_evidence_nodes: 10000,
    max_evidence_depth: 100,
  }
}

///|
#cfg(target="native")
fn effect_original_restore_manifests() -> @host.ClientCompilationManifests {
  @host.admit_client_compilation_manifests(
    @environment.compiler_grammar_manifest_wire(),
    @environment.compiler_barrier_contract_manifest_wire(),
    10000,
    1000,
    20,
  ).unwrap()
}

///|
// Issue the genuine normalization before the first compilation. Replacing an
// already accepted legacy Template with a newly normalized one is not recovery.
#cfg(target="native")
fn effect_original_restorable_host_fixture(
  name : String,
) -> (
  NativeLocalHostConnection,
  NativeClientSubmissionReference,
  @host.ClientRequestIdentity,
  String,
) raise {
  let host = policy_host_fixture(name)
  let scope = host
    .authority_scope_cid("operator", "cli", epoch_test_crypto())
    .unwrap()
  let epoch = host.epoch.issue_epoch(scope, true, 1000.0).unwrap()
  let reference = prepare_native_client_submission_reference(
    epoch, "original-submit",
  ).unwrap()
  let intent = @host.prepare_client_submitted_intent(
    "{\"kind\":\"program\",\"input\":" +
    native_client_effect_fixture_document +
    ",\"parameters\":null}",
    65536,
    8192,
    64,
  ).unwrap()
  let preparation = native_client_effect_fixture_preparation(intent)
  guard preparation.preparation is EffectComputation(prepared) else {
    fail("missing original Effect preparation")
  }
  let normalization = @host.issue_prepared_client_effect_normalization(prepared).unwrap()
  let compilation = @host.issue_prepared_client_effect_compilation(
    prepared,
    effect_original_restore_manifests(),
    @host.client_standard_values_sequence_limits(),
    32,
    64,
    100000,
    10000,
    100,
    normalization=Some(normalization),
    source_free_policy=None,
  ).unwrap()
  let allowed = @host.issue_client_effect_allowed_run(
    compilation,
    scope,
    host.configuration().unwrap().configuration_cid(),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = @host.issue_client_effect_run_definition(
    allowed, "local-test", "original-effect-run", "2026-10-10T00:00:00.000Z", "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let request = @host.prepare_client_effect_request_identity(
    prepared,
    scope,
    reference.request_id,
    @host.source_free_caller_input_intent_cid(),
  ).unwrap()
  host.journal
  .record_submitted_intent(host.epoch, reference, intent, scope, true, 1001.0)
  .unwrap()
  |> ignore
  let issued = @host.issue_prepared_client_effect_normalization_materials(
    allowed,
    definition,
    normalization,
    request=Some(request),
    before_body=(_, _, _, _) => true,
  ).unwrap()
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
  (
    host,
    reference,
    request,
    @host.client_effect_issued_normalization_materials_wire(issued),
  )
}

///|
#cfg(target="native")
fn effect_original_restore_fixture_call(
  host : NativeLocalHostConnection,
  reference : NativeClientSubmissionReference,
  request : @host.ClientRequestIdentity,
  limits~ : @host.ClientValuesRunMaterialsLimits = effect_original_restore_limits(),
) -> Result[
  @host.ClientEffectRunMaterials,
  NativeClientSubmittedEffectMaterialsIssue,
] {
  host.restore_submitted_effect_material_original(
    epoch_test_crypto(),
    "operator",
    "cli",
    reference,
    request,
    1003.0,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
    effect_original_restore_manifests(),
    limits,
    @host.client_standard_effect_computation_limits(),
  )
}

///|
#cfg(target="native")
test "Native readonly restoration binds saved packet to original Run request and does not claim work after reopen" {
  let name = "local-effect-original-restore"
  let (host, reference, request, wire) = effect_original_restorable_host_fixture(
    name,
  )
  let original = host.journal.retained(request).unwrap().unwrap()
  let row = run_record_body(original).unwrap()
  host.close().unwrap()
  let host = policy_host_fixture(name, existing=true)
  for _ in 0..<2 {
    let materials = effect_original_restore_fixture_call(
      host, reference, request,
    ).unwrap()
    assert_eq(materials.request, Some(request))
    assert_eq(
      @publication.publication_contract_identity(materials.run_definition),
      @publication.publication_contract_identity(original.definition),
    )
    assert_eq(
      @host.client_effect_normalization_materials_cid(materials),
      Some(
        local_adoption_digest(epoch_test_crypto(), @utf8.encode(wire)).unwrap(),
      ),
    )
    assert_true(
      @host.restore_client_effect_run_normalization(materials) is Ok(_),
    )
    let retained = host.journal.retained(request).unwrap().unwrap()
    assert_eq(run_record_body(retained).unwrap(), row)
    assert_eq(retained.revision, original.revision)
    assert_false(retained.dispatch_reserved)
    assert_false(retained.physical_start_claimed)
    assert_eq(run_journal_custody(host.database, 8).unwrap().0, 1)
  }
  host.close().unwrap()
}

///|
#cfg(target="native")
test "Native readonly restoration does not upgrade a legacy unbound normalization profile" {
  let (host, reference, preparation, request, allowed, definition, issued) = effect_material_original_host_fixture(
    "local-effect-original-restore-legacy",
  )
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
  let row = run_record_body(host.journal.retained(request).unwrap().unwrap()).unwrap()
  assert_true(
    effect_original_restore_fixture_call(host, reference, request)
    is Err(Materials(_)),
  )
  assert_eq(
    run_record_body(host.journal.retained(request).unwrap().unwrap()).unwrap(),
    row,
  )
  assert_eq(
    native_client_retained_effect_materials_wire(
      host
      .lookup_submitted_effect_material_original(
        epoch_test_crypto(),
        "operator",
        "cli",
        reference,
        request,
        1003.0,
      )
      .unwrap(),
    ),
    @host.client_effect_issued_normalization_materials_wire(issued),
  )
  host.close().unwrap()
}

///|
#cfg(target="native")
test "Native readonly restoration preserves missing custody and capacity refusal without a new Run" {
  let (host, reference, _, request, _, _, _) = local_original_effect_material_fixture(
    "local-effect-original-restore-missing", true, true,
  )
  let row = run_record_body(host.journal.retained(request).unwrap().unwrap()).unwrap()
  assert_true(
    effect_original_restore_fixture_call(host, reference, request)
    is Err(Journal(MissingEffectMaterialOriginal)),
  )
  assert_eq(
    run_record_body(host.journal.retained(request).unwrap().unwrap()).unwrap(),
    row,
  )
  host.close().unwrap()
  let (host, reference, request, _) = effect_original_restorable_host_fixture(
    "local-effect-original-restore-limit",
  )
  let original = host.journal.retained(request).unwrap().unwrap()
  let row = run_record_body(original).unwrap()
  let limits = effect_original_restore_limits()
  assert_true(
    effect_original_restore_fixture_call(host, reference, request, limits={
      ..limits,
      max_sequence_steps: 0,
    })
    is Err(Materials(Compilation(_))),
  )
  assert_eq(
    run_record_body(host.journal.retained(request).unwrap().unwrap()).unwrap(),
    row,
  )
  assert_eq(run_journal_custody(host.database, 8).unwrap().0, 1)
  assert_false(original.dispatch_reserved)
  assert_false(original.physical_start_claimed)
  host.close().unwrap()
}

///|
#cfg(target="native")
test "Native original material bytes previously read do not retain authority after adopted Account revocation" {
  let name = "local-effect-original-restore-revoked"
  let (host, reference, request, wire) = effect_original_restorable_host_fixture(
    name,
  )
  let saved = host
    .lookup_submitted_effect_material_original(
      epoch_test_crypto(),
      "operator",
      "cli",
      reference,
      request,
      1003.0,
    )
    .unwrap()
  assert_eq(native_client_retained_effect_materials_wire(saved), wire)
  let record = host.journal.retained(request).unwrap().unwrap()
  let row = run_record_body(record).unwrap()
  let parent = host.session.source_root
  let account = name + ".account.json"
  parent
  .reclaim_generation(
    account,
    parent.inspect_generation(account).unwrap().unwrap(),
  )
  .unwrap()
  assert_true(
    effect_original_restore_fixture_call(host, reference, request)
    is Err(Journal(AuthorizationDenied)),
  )
  assert_eq(
    run_record_body(host.journal.retained(request).unwrap().unwrap()).unwrap(),
    row,
  )
  assert_false(record.dispatch_reserved)
  assert_false(record.physical_start_claimed)
  assert_eq(run_journal_custody(host.database, 8).unwrap().0, 1)
  host.close().unwrap()
}

///|
#cfg(target="native")
test "Native saved Effect approval reads the same material without advancing a cancelled physical start" {
  let (host, reference, request, wire) = effect_original_restorable_host_fixture(
    "saved-effect-approval-material-cancel",
  )
  let crypto = epoch_test_crypto()
  let (original, _, submission) = host
    .read_submitted_effect_approval_material_original(
      crypto, "operator", "cli", reference, request, 1003.0,
    )
    .unwrap()
  let start = claim_native_client_retained_work_first_start(
    host.journal,
    request,
    () => true,
  ).unwrap()
  let record = host.journal.retained(request).unwrap().unwrap()
  host.journal
  .cancellation_test_operation(
    request,
    "capture-cancel",
    "original-cancel",
    record.revision.to_int(),
    () => true,
    () => false,
  )
  .unwrap()
  |> ignore
  let cancelled = host.journal.retained(request).unwrap().unwrap()
  let before = run_record_body(cancelled).unwrap()
  let custody = run_journal_custody(host.database, 8).unwrap()
  assert_true(cancelled.cancellation_requested())
  assert_true(cancelled.physical_start_claimed)
  for _ in 0..<2 {
    let (saved, _, same_submission) = host
      .read_submitted_effect_approval_material_original(
        crypto, "operator", "cli", reference, request, 1003.0,
      )
      .unwrap()
    assert_eq(same_submission, submission)
    assert_eq(saved.materials_wire, wire)
    assert_eq(saved.materials_cid, original.materials_cid)
    assert_eq(saved.request, request)
    host
    .require_original_effect_material_current(
      crypto, "operator", "cli", reference, request, 1003.0, original,
    )
    .unwrap()
    assert_true(
      start.require_current(host.journal, request, () => true)
      is Err(NeedsOriginalReconciliation),
    )
    assert_eq(
      run_record_body(host.journal.retained(request).unwrap().unwrap()).unwrap(),
      before,
    )
    assert_eq(run_journal_custody(host.database, 8).unwrap(), custody)
  }
  host.close().unwrap()
}

///|
#cfg(target="native")
test "Native saved Effect approval validates current reader and same submission before comparing material" {
  let (host, reference, request, _) = effect_original_restorable_host_fixture(
    "saved-effect-approval-material-foreign",
  )
  let crypto = epoch_test_crypto()
  let (original, _, _) = host
    .read_submitted_effect_approval_material_original(
      crypto, "operator", "cli", reference, request, 1003.0,
    )
    .unwrap()
  let before = run_record_body(host.journal.retained(request).unwrap().unwrap()).unwrap()
  let restored = effect_original_restore_fixture_call(host, reference, request).unwrap()
  let other_request = @host.prepare_client_effect_request_identity(
    restored.prepared,
    @host.client_request_authority_scope_cid(request),
    "another-effect-approval-request",
    @host.client_request_input_cid(request),
  ).unwrap()
  let (_, _, _, foreign_run) = journal_test_run(
    "foreign-approval", "foreign-run",
  )
  assert_true(
    host.read_submitted_effect_approval_material_original(
      crypto, "operator", "cli", reference, other_request, 1003.0,
    )
    is Err(ChangedIntent),
  )
  for
    different in [
      { ..original, request: other_request, },
      { ..original, definition: foreign_run, },
      { ..original, materials_wire: "", },
    ] {
    assert_true(
      host.require_original_effect_material_current(
        crypto, "operator", "cli", reference, request, 1003.0, different,
      )
      is Err(Journal(CustodyLost)),
    )
  }
  assert_true(
    host.require_original_effect_material_current(
      crypto,
      "other",
      "cli",
      reference,
      request,
      1003.0,
      { ..original, request: other_request, },
    )
    is Err(Journal(AuthorizationDenied)),
  )
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  let parent = @filesystem.open_private_root(path).unwrap()
  let state_name = "saved-effect-approval-other-parent"
  parent.create_directory(state_name).unwrap() |> ignore
  parent.close().unwrap()
  let other = policy_host_fixture(
    "saved-effect-approval-other-host",
    state_parent=Some(path + "/" + state_name),
  )
  assert_true(
    other.authority_scope_cid("operator", "cli", crypto).unwrap() !=
    @host.client_request_authority_scope_cid(request),
  )
  assert_true(
    other.require_original_effect_material_current(
      crypto, "operator", "cli", reference, request, 1003.0, original,
    )
    is Err(Journal(AuthorizationDenied)),
  )
  assert_eq(run_journal_custody(other.database, 8).unwrap().0, 0)
  other.close().unwrap()
  assert_eq(
    run_record_body(host.journal.retained(request).unwrap().unwrap()).unwrap(),
    before,
  )
  host.close().unwrap()
  assert_true(
    host.require_original_effect_material_current(
      crypto, "operator", "cli", reference, request, 1003.0, original,
    )
    is Err(Journal(AuthorizationDenied)),
  )
}

///|
#cfg(target="native")
test "Native saved Effect approval refuses missing custody even after reading the material" {
  let (host, reference, request, _) = effect_original_restorable_host_fixture(
    "saved-effect-approval-material-missing",
  )
  let crypto = epoch_test_crypto()
  let (original, _, _) = host
    .read_submitted_effect_approval_material_original(
      crypto, "operator", "cli", reference, request, 1003.0,
    )
    .unwrap()
  let record = host.journal.retained(request).unwrap().unwrap()
  host.journal
  .transaction(() => {
    host.journal.save({ ..record, effect_material_originals: None, })
  })
  .unwrap()
  |> ignore
  let before = run_record_body(host.journal.retained(request).unwrap().unwrap()).unwrap()
  assert_true(
    host.require_original_effect_material_current(
      crypto, "operator", "cli", reference, request, 1003.0, original,
    )
    is Err(Journal(MissingEffectMaterialOriginal)),
  )
  assert_eq(
    run_record_body(host.journal.retained(request).unwrap().unwrap()).unwrap(),
    before,
  )
  host.close().unwrap()
}
