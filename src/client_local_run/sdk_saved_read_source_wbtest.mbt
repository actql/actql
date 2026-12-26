///|
// Actual Common compilation/Receipt/commit inputs, saved through the existing
// codecs and original row reader. The epoch authenticator, adoption identity
// and Store port are metadata fixtures, not physical Host/funding evidence.
fn sdk_saved_source_snapshot(
  fixture : SDKReadFixture,
  observations~ : Bool = true,
) -> @host.ClientSavedSubmissionSnapshot raise {
  let plan = fixture.preflight.intent.plan
  let reference = @host.admit_client_submission_reference_record(
    fixture.reference_wire,
  ).unwrap()
  let original = @host.capture_client_run_observation_originals(
    plan.compiled,
    plan.definition,
  ).unwrap()
  let run : @host.ClientJournalPhysicalRow = {
    key: @host.client_request_scope_cid(plan.request),
    revision: 0L,
    body: @host.client_run_journal_row_body(
      {
        request: plan.request,
        definition: plan.definition,
        dispatch_reserved: true,
        physical_start_claimed: true,
        cancellation_head: None,
        publication_binding: None,
        publication_policy_originals: None,
        effect_material_originals: None,
        task_materials_cid: None,
        checkpoint: None,
        debug_park: None,
      },
      local_run_policy_originals=Some(
        @utf8.decode(
          @host.client_local_run_policy_original_body(fixture.original),
        ),
      ),
      run_observation_originals=if observations {
        Some(original.wire().unwrap())
      } else {
        None
      },
    ).unwrap(),
  }
  let submitted : @host.ClientJournalPhysicalRow = {
    key: @host.client_submission_reference_record_request_id(reference),
    revision: 0L,
    body: @host.client_submitted_intent_journal_row_body(
      fixture.reference_wire,
      @host.prepare_client_submitted_intent(
        "{\"kind\":\"aql\",\"input\":{\"format\":\"aql\",\"text\":\"SELECT 1 AS n\"},\"parameters\":null}",
        65536, 8192, 64,
      ).unwrap(),
      run_admission=Some((plan.request, local_run_definition_cid(plan), 0L)),
      run_state_observation=Some((0L, None)),
    ).unwrap(),
  }
  @host.read_client_saved_submission(
    reference,
    (table, key) => {
      if table == "client_runs" && key == run.key {
        Ok(Some(run))
      } else if table == "client_submitted_intents" && key == submitted.key {
        Ok(Some(submitted))
      } else {
        Ok(None)
      }
    },
    row => {
      @host.decode_client_run_journal_row_with_observation_originals(row.body)
      .map(decoded => {
        let value = decoded.0
        let inspection : @host.ClientRunJournalInspection = {
          request: value.request,
          definition: value.definition,
          checkpoint: None,
          cancellation_head: value.cancellation_head,
          task_materials_cid: value.task_materials_cid,
        }
        inspection
      })
      .map_err(_ => "invalid saved Run")
    },
    "unavailable saved original",
  )
  .unwrap()
  .unwrap()
}

///|
fn sdk_saved_source(
  fixture : SDKReadFixture,
  observations~ : Bool = true,
  adoption~ : String = "sha256:" + "a".repeat(64),
  admission~ : @authorization.LocalReadAdmission? = None,
) -> Result[LocalSDKReadSource, LocalSDKReadOriginalsIssue] raise {
  let (principal, connection, _, _, _, _, _) = @publication.local_sdk_result_read_selection_parameters(
    fixture.selection,
  )
  prepare_local_saved_sdk_read_source(
    sdk_saved_source_snapshot(fixture, observations~),
    fixture.original,
    (source_free_original_policy_cid, source_free_original_policy),
    fixture.account,
    principal,
    connection,
    adoption,
    fixture.owner,
    fixture.view,
    selection=fixture.selection,
    admission~,
  )
}

///|
test "SDK read identity projection borrows the existing live and saved originals" {
  let fixture = sdk_read_fixture(bound_scope=true)
  defer (fixture.cleanup)()
  let live = local_sdk_read_source(
    fixture.preflight,
    selection=fixture.selection,
  )
  let saved = sdk_saved_source(fixture).unwrap()
  for source in [live, saved] {
    let (request, definition) = local_sdk_read_source_run_identity(source)
    assert_true(physical_equal(request, source.request()))
    assert_true(physical_equal(definition, source.definition()))
  }
  let (request, definition) = local_sdk_read_source_run_identity(saved)
  let snapshot = sdk_saved_source_snapshot(fixture)
  let row = @host.client_saved_submission_run_row(snapshot).unwrap()
  let (decoded, _, _) = @host.decode_client_run_journal_row_with_retained_identity(
    row.body,
    request,
    definition,
  ).unwrap()
  assert_true(physical_equal(decoded.request, request))
  assert_true(physical_equal(decoded.definition, definition))
}

///|
test "installed named SDK reads retain the exact Run member and actual Account tuple" {
  let name = "before_change"
  let fixture = sdk_read_fixture(bound_scope=true, result_name=name)
  defer (fixture.cleanup)()
  let live = local_sdk_read_source(
    fixture.preflight,
    selection=fixture.selection,
  )
  let keyed = sdk_saved_source(fixture).unwrap()
  let prepare = (source, result_name) => {
    prepare_local_sdk_read_originals_for_source(
      source,
      fixture.account,
      fixture.original,
      fixture.selection,
      "sha256:" + "a".repeat(64),
      fixture.owner,
      fixture.view,
      result_name,
      "jsonl",
      "named-read",
      "2026-10-13T00:00:03.000Z",
      16,
    )
  }
  let live_authorization = local_sdk_read_original(
    prepare(live, name).unwrap(),
    0,
  ).unwrap()
  let saved_authorization = local_sdk_read_original(
    prepare(keyed, name).unwrap(),
    0,
  ).unwrap()
  assert_eq(live_authorization, saved_authorization)
  assert_true(live_authorization.0.contains("\"resource\":\"result\""))
  assert_true(
    live_authorization.0.contains("\"result_name\":\"before_change\""),
  )
  assert_false(live_authorization.0.contains("result/before_change"))
  assert_true(prepare(live, "after_change") is Err(Preflight(MissingResult)))
  assert_true(prepare(keyed, "after_change") is Err(StoredChain(_)))
}

///|
test "saved SDK read source preserves original evidence and delivery formulas without a new plan" {
  let fixture = sdk_read_fixture(bound_scope=true)
  let source = sdk_saved_source(fixture).unwrap()
  let name = "answer"
  let (_, _, _, _, format, _, _) = @publication.local_sdk_result_read_selection_parameters(
    fixture.selection,
  )
  let at = "2026-10-13T00:00:03.000Z"
  let attempt = "same-saved-read"
  let saved = prepare_local_sdk_read_originals_for_source(
    source,
    fixture.account,
    fixture.original,
    fixture.selection,
    "sha256:" + "a".repeat(64),
    fixture.owner,
    fixture.view,
    name,
    format,
    attempt,
    at,
    16,
  ).unwrap()
  let live = prepare_local_sdk_read_originals(
    fixture.preflight,
    fixture.account,
    fixture.original,
    fixture.selection,
    "sha256:" + "a".repeat(64),
    fixture.owner,
    fixture.view,
    name,
    format,
    attempt,
    at,
    16,
  ).unwrap()
  for ordinal in 0..<3 {
    assert_eq(
      local_sdk_read_original(saved, ordinal).unwrap(),
      local_sdk_read_original(live, ordinal).unwrap(),
    )
  }
  let (key, body) = local_sdk_read_evidence_packet(saved).unwrap()
  fn read(
    table : String,
    wanted : String,
  ) -> Result[@host.ClientJournalPhysicalRow?, String] {
    if table == "client_local_read_evidence" && wanted == key {
      Ok(Some({ key, revision: 0L, body, }))
    } else {
      Ok(None)
    }
  }
  let grant = issue_local_sdk_read_grant_for_source(
    source,
    fixture.account,
    fixture.original,
    fixture.selection,
    "sha256:" + "a".repeat(64),
    fixture.owner,
    fixture.view,
    name,
    format,
    attempt,
    at,
    16,
    read,
    () => Ok(()),
  ).unwrap()
  let original_grant = issue_local_sdk_read_grant_from_store(
    fixture.preflight,
    fixture.account,
    fixture.original,
    fixture.selection,
    "sha256:" + "a".repeat(64),
    fixture.owner,
    fixture.view,
    name,
    format,
    attempt,
    at,
    16,
    read,
    () => Ok(()),
  ).unwrap()
  assert_eq(
    @publication.publication_contract_json(grant),
    @publication.publication_contract_json(original_grant),
  )
  let delivery = prepare_local_sdk_read_delivery_for_source(
    source,
    fixture.account,
    fixture.original,
    fixture.selection,
    "sha256:" + "a".repeat(64),
    fixture.owner,
    fixture.view,
    name,
    format,
    attempt,
    at,
    16,
    read,
    () => Ok(()),
  ).unwrap()
  let original_delivery = prepare_local_sdk_read_delivery_from_store(
    fixture.preflight,
    fixture.account,
    fixture.original,
    fixture.selection,
    "sha256:" + "a".repeat(64),
    fixture.owner,
    fixture.view,
    name,
    format,
    attempt,
    at,
    16,
    read,
    () => Ok(()),
  ).unwrap()
  for ordinal in 0..<3 {
    assert_eq(
      local_sdk_read_delivery_original(delivery, ordinal).unwrap(),
      local_sdk_read_delivery_original(original_delivery, ordinal).unwrap(),
    )
  }
  (fixture.cleanup)()
}

///|
test "saved SDK source refuses missing old originals foreign adoption and expired read" {
  let fixture = sdk_read_fixture(bound_scope=true)
  assert_true(
    sdk_saved_source(fixture, observations=false) is Err(InvalidOriginal),
  )
  assert_true(
    sdk_saved_source(fixture, adoption="sha256:" + "d".repeat(64))
    is Err(InvalidOriginal),
  )
  let source = sdk_saved_source(fixture).unwrap()
  let name = "answer"
  let (_, _, _, _, format, _, _) = @publication.local_sdk_result_read_selection_parameters(
    fixture.selection,
  )
  assert_true(
    prepare_local_sdk_read_originals_for_source(
      source,
      fixture.account,
      fixture.original,
      fixture.selection,
      "sha256:" + "a".repeat(64),
      fixture.owner,
      fixture.view,
      name,
      format,
      "expired-original",
      "2026-10-14T00:00:00.001Z",
      16,
    )
    is Err(Expired),
  )
  (fixture.cleanup)()
}

///|
test "saved SDK source cannot replace or revive its nominal stored view" {
  let fixture = sdk_read_fixture(bound_scope=true)
  let other = sdk_read_fixture(bound_scope=true)
  let source = sdk_saved_source(fixture).unwrap()
  let name = "answer"
  let (_, _, _, _, format, _, _) = @publication.local_sdk_result_read_selection_parameters(
    fixture.selection,
  )
  assert_true(
    prepare_local_sdk_read_originals_for_source(
      source,
      fixture.account,
      fixture.original,
      fixture.selection,
      "sha256:" + "a".repeat(64),
      other.owner,
      other.view,
      name,
      format,
      "foreign-view",
      "2026-10-13T00:00:03.000Z",
      16,
    )
    is Err(InvalidOriginal),
  )
  fixture.owner.cancel()
  assert_true(
    prepare_local_sdk_read_originals_for_source(
      source,
      fixture.account,
      fixture.original,
      fixture.selection,
      "sha256:" + "a".repeat(64),
      fixture.owner,
      fixture.view,
      name,
      format,
      "closed-view",
      "2026-10-13T00:00:03.000Z",
      16,
    )
    is Err(StoredChain(_)),
  )
  (fixture.cleanup)()
  (other.cleanup)()
}

///|
test "saved SDK source rejects a later valid finite Policy with another adoption" {
  let fixture = sdk_read_fixture(bound_scope=true)
  let source = sdk_saved_source(fixture).unwrap()
  let plan = fixture.preflight.intent.plan
  let at = @host.client_local_run_policy_original_issued_at(fixture.original)
  let bootstrap = @host.client_local_product_sdk_bootstrap_originals(
    "/private/local", at,
  ).unwrap()
  let foreign_adoption = "sha256:" + "d".repeat(64)
  // This is genuinely admitted metadata for the same request/definition and
  // retention, rather than an invalid JSON body or an altered policy deadline.
  // It must not replace the exact original already retained in the Run row.
  let foreign = @host.bind_client_local_run_policy_original(
    bootstrap.profile,
    @host.admit_client_submission_reference_record(fixture.reference_wire).unwrap(),
    plan.request,
    plan.definition,
    @host.client_local_run_policy_original_retention(fixture.original),
    at,
    foreign_adoption,
    @publication.local_sdk_result_read_selection_cid(fixture.selection),
  ).unwrap()
  let name = "answer"
  let (_, _, _, _, format, _, _) = @publication.local_sdk_result_read_selection_parameters(
    fixture.selection,
  )
  assert_true(
    prepare_local_sdk_read_originals_for_source(
      source,
      fixture.account,
      foreign,
      fixture.selection,
      foreign_adoption,
      fixture.owner,
      fixture.view,
      name,
      format,
      "foreign-finite-original",
      "2026-10-13T00:00:03.000Z",
      16,
    )
    is Err(InvalidOriginal),
  )
  (fixture.cleanup)()
}

///|
// Existing schema, framing, sink and terminal Owners, using only the saved
// read origin. The Store supplier is a typed double, not a physical COMMIT.
test "saved SDK source reaches existing payload codecs and terminal observation" {
  let fixture = sdk_read_fixture(bound_scope=true)
  defer (fixture.cleanup)()
  let source = sdk_saved_source(fixture).unwrap()
  let first = sdk_payload_committed_first_fixture(fixture, source)
  let rows = sdk_payload_codec_rows(fixture)
  let read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, String] = (
    table,
    key,
  ) => Ok(rows.get(table + "|" + key))
  let database : @host.ClientJournalPhysicalDatabaseIdentity = {
    device: 11UL,
    inode: 17UL,
  }
  let connection = @host.bind_client_journal_physical_connection(database)
  let generation = @host.bind_client_journal_fact_generation(connection)
  let mark = connection.observe_read_stamp(database, 3U).unwrap()
  let observed = generation.admit_read_with_return(mark, 4L, 0L).unwrap()
  let publication_database : @host.ClientJournalPhysicalDatabaseIdentity = {
    device: 11UL,
    inode: 19UL,
  }
  let publication_connection = @host.bind_client_journal_physical_connection(
    publication_database,
  )
  let publication_generation = @host.bind_client_journal_fact_generation(
    publication_connection,
  )
  let publication_mark = publication_connection
    .observe_read_stamp(publication_database, 3U)
    .unwrap()
  let publication_observed = publication_generation
    .admit_read_with_return(publication_mark, 8L, 0L)
    .unwrap()
  let current_at = "2026-10-13T00:00:05.000Z"
  let prepare = (read_frame : LocalSDKSavedRead) => {
    prepare_local_sdk_payload_encoding_for_source(
      source,
      fixture.account,
      fixture.original,
      fixture.selection,
      "sha256:" + "a".repeat(64),
      fixture.owner,
      fixture.view,
      first,
      "answer",
      "jsonl",
      "sdk-read-original",
      current_at,
      16,
      65536,
      65536,
      read,
      () => Ok(()),
      saved_read=Some(read_frame),
    ).unwrap()
  }
  let encoding = prepare({
    journal: (4L, observed, 0L),
    publication: (8L, publication_observed, 0L),
  })
  let journal_next = generation.admit_read_with_return(mark, 5L, 4L).unwrap()
  let publication_next = publication_generation
    .admit_read_with_return(publication_mark, 9L, 8L)
    .unwrap()
  let next : LocalSDKSavedRead = {
    journal: (5L, journal_next, 4L),
    publication: (9L, publication_next, 8L),
  }
  let refuse_read : (String, String) -> Result[
    @host.ClientJournalPhysicalRow?,
    String,
  ] = (_, _) => Err("physical read required")
  let validate = (encoder, read_frame, at, observe) => {
    validate_local_sdk_payload_encoding_source_current(
      source,
      fixture.account,
      fixture.original,
      fixture.selection,
      "sha256:" + "a".repeat(64),
      fixture.owner,
      fixture.view,
      first,
      "answer",
      "jsonl",
      "sdk-read-original",
      at,
      16,
      observe,
      () => Ok(()),
      saved_read=Some((encoder, read_frame)),
    )
  }
  let check = (read, at) => validate(encoding, read, at, refuse_read)
  assert_true(check(next, current_at) is Ok(_))
  assert_true(
    check({ ..next, publication: (9L, publication_next, 0L), }, current_at)
    is Err(Original(Observation("physical read required"))),
  )
  assert_true(
    check({ ..next, journal: (5L, journal_next, 0L), }, current_at)
    is Err(Original(Observation("physical read required"))),
  )
  assert_true(
    check({ ..next, publication: next.journal, }, current_at)
    is Err(Original(Observation("physical read required"))),
  )
  assert_true(
    check(
      next,
      @host.client_local_run_policy_original_read_expires_at(fixture.original),
    )
    is Err(Store(Preparation(Expired))),
  )
  let reopened = @host.bind_client_journal_physical_connection(
    publication_database,
  )
  let reopened_stamp = @host.bind_client_journal_fact_generation(reopened)
    .admit_read_with_return(
      reopened.observe_read_stamp(publication_database, 3U).unwrap(),
      9L,
      8L,
    )
    .unwrap()
  assert_true(
    check({ ..next, publication: (9L, reopened_stamp, 8L), }, current_at)
    is Err(Original(Observation("physical read required"))),
  )
  let later : LocalSDKSavedRead = {
    journal: (6L, generation.admit_read_with_return(mark, 6L, 5L).unwrap(), 5L),
    publication: (
      10L,
      publication_generation
      .admit_read_with_return(publication_mark, 10L, 9L)
      .unwrap(),
      9L,
    ),
  }
  assert_true(check(later, current_at) is Ok(_))
  // The Journal reader and mark are identical. Only the original
  // Publication connection observes a different peer generation.
  let publication_changed = publication_generation
    .admit_read_with_return(
      publication_connection
      .observe_read_stamp(publication_database, 4U)
      .unwrap(),
      11L,
      10L,
    )
    .unwrap()
  let changed_publication = {
    ..later,
    publication: (11L, publication_changed, 10L),
  }
  assert_true(
    check(changed_publication, current_at)
    is Err(Original(Observation("physical read required"))),
  )
  let mut reobserved = 0
  let counted = (table, key) => {
    reobserved += 1
    read(table, key)
  }
  assert_true(
    validate(encoding, changed_publication, current_at, (table, key) => {
      read(table, key).map(row => {
        row.map(actual => { ..actual, revision: actual.revision + 1L, })
      })
    })
    is Err(ChangedOriginal),
  )
  assert_true(!encoding.matches_saved_read(changed_publication))
  assert_true(
    validate(encoding, changed_publication, current_at, counted) is Ok(_),
  )
  assert_eq(reobserved, 4)

  let new_publication_mark = publication_connection
    .observe_read_stamp(publication_database, 4U)
    .unwrap()
  let next_after_publication_change = {
    ..changed_publication,
    publication: (
      12L,
      publication_generation
      .admit_read_with_return(new_publication_mark, 12L, 11L)
      .unwrap(),
      11L,
    ),
  }
  assert_true(check(next_after_publication_change, current_at) is Ok(_))

  let new_journal_mark = connection.observe_read_stamp(database, 4U).unwrap()
  let journal_changed = generation
    .admit_read_with_return(new_journal_mark, 7L, 6L)
    .unwrap()
  let changed_journal = {
    ..next_after_publication_change,
    journal: (7L, journal_changed, 6L),
  }
  assert_true(
    check(changed_journal, current_at)
    is Err(Original(Observation("physical read required"))),
  )
  let expires = @host.client_local_run_policy_original_read_expires_at(
    fixture.original,
  )
  assert_true(
    validate(encoding, changed_journal, expires, read)
    is Err(Store(Preparation(Expired))),
  )
  assert_true(!encoding.matches_saved_read(changed_journal))
  assert_true(validate(encoding, changed_journal, current_at, counted) is Ok(_))
  assert_eq(reobserved, 8)
  let lost_journal_return = {
    ..changed_journal,
    journal: (
      8L,
      generation.admit_read_with_return(new_journal_mark, 8L, 0L).unwrap(),
      0L,
    ),
  }
  assert_true(
    check(lost_journal_return, current_at)
    is Err(Original(Observation("physical read required"))),
  )
  assert_true(
    validate(encoding, lost_journal_return, current_at, counted) is Ok(_),
  )
  assert_eq(reobserved, 12)
  let next_after_return_loss = {
    ..lost_journal_return,
    journal: (
      9L,
      generation.admit_read_with_return(new_journal_mark, 9L, 8L).unwrap(),
      8L,
    ),
  }
  assert_true(check(next_after_return_loss, current_at) is Ok(_))
  let (ordinal, binding) = encoding
    .stored_payload_ordinals(fixture.owner, fixture.view, "answer", 16, 256)
    .unwrap()
  let selected = fixture.owner
    .observed_result_read_materials(fixture.view, "answer", 16)
    .unwrap()
  let names = @publication.manifest_result_names(
    fixture.owner.view_contract(fixture.view, 2).unwrap(),
  ).unwrap()
  assert_eq(names[ordinal], "answer")
  assert_eq(
    local_sdk_saved_result_coordinates(
      source,
      fixture.account,
      fixture.owner,
      fixture.view,
      "answer",
    ).unwrap(),
    (ordinal, binding),
  )
  assert_eq(
    @publication.publication_contract_identity(
      fixture.owner.view_binding(fixture.view, binding).unwrap(),
    ),
    selected.read.durable_result_binding_cid,
  )
  assert_true(
    encoding.stored_payload_ordinals(
      fixture.owner,
      fixture.view,
      "foreign",
      16,
      256,
    )
    is Err(Stored(_)),
  )
  assert_true(
    encoding.stored_payload_ordinals(
      fixture.owner,
      fixture.view,
      "answer",
      17,
      256,
    )
    is Err(InvalidLimit),
  )
  assert_true(
    encoding.stored_payload_ordinals(
      fixture.owner,
      fixture.view,
      "answer",
      16,
      1,
    )
    is Err(InvalidLimit),
  )
  assert_eq(encoding.feed(b"[{\"n\":1}]", true), Ok(b"{\"n\":1}\n"))
  assert_eq(encoding.confirm_chunk(), Ok(8L))
  let terminal = encoding
    .prepare_terminal_for_source(
      source,
      fixture.account,
      fixture.original,
      fixture.selection,
      "sha256:" + "a".repeat(64),
      fixture.owner,
      fixture.view,
      "answer",
      "jsonl",
      "sdk-read-original",
      "2026-10-13T00:00:06.000Z",
      16,
      read,
      () => Ok(()),
    )
    .unwrap()
  let terminal_targets = [
    (
      "publication_contract",
      @publication.publication_contract_identity(
        terminal.proposal.receipt.unwrap(),
      ),
      0,
    ),
    (
      "publication_contract",
      @publication.publication_contract_identity(terminal.proposal.record),
      0,
    ),
    (
      "delivery_record_head",
      terminal.proposal.head_key,
      terminal.proposal.streaming_head_bytes(),
    ),
  ]
  let current = () => Ok(())
  let direct = terminal.storage_read(false, None, current, -41).unwrap()
  assert_eq(direct.targets(), terminal_targets)
  assert_true(direct.is_head_position(2))
  let (key, revision, body) = terminal.proposal.streaming_head()
  let head : @host.ClientJournalPhysicalRow = { key, revision, body, }
  for
    candidate in [
      None,
      Some({ ..head, revision: revision + 1L, }),
      Some({ ..head, body: b"changed", }),
      Some({ ..head, key: "foreign", }),
    ] {
    assert_true(
      terminal.storage_read(true, candidate, current, -41) is Err(-41),
    )
  }
  let closed = terminal.storage_read(true, Some(head), current, -41).unwrap()
  assert_eq(closed.targets(), [terminal_targets[0], terminal_targets[1]])
  assert_false(closed.is_head_position(2))
  let absent_contracts = []
  let changes = closed
    .mutations((table, key) => {
      absent_contracts.push((table, key))
      if table == "delivery_record_head" {
        Err(-99)
      } else {
        Ok(None)
      }
    })
    .unwrap()
  assert_eq(absent_contracts, terminal_targets[:2].map(row => (row.0, row.1)))
  assert_eq(changes.map(row => row.target.key), [
    terminal_targets[0].1,
    terminal_targets[1].1,
    terminal_targets[2].1,
  ])
  assert_true(
    closed.mutations((_, key) => {
      Ok(Some({ key, revision: 0L, body: b"existing", }))
    })
    is Err(UnresolvedOriginal),
  )
  let mut current_checks = 0
  let retired = terminal
    .storage_read(
      true,
      Some(head),
      () => {
        current_checks += 1
        if current_checks == 1 {
          Ok(())
        } else {
          Err(-71)
        }
      },
      -41,
    )
    .unwrap()
  assert_true(retired.mutations((_, _) => Ok(None)) is Err(Query(-71)))
  assert_eq(current_checks, 2)
  let terminal_reads = []
  let proposal = terminal.storage_mutations_from_store(
    (table, key) => {
      terminal_reads.push((table, key))
      read(table, key)
    },
    () => Ok(()),
  )
  assert_true(proposal is Ok(_))
  assert_eq(
    terminal_reads,
    terminal_targets.map(target => (target.0, target.1)),
  )
  terminal_reads.clear()
  let conflicting = terminal.storage_mutations_from_store(
    (table, key) => {
      terminal_reads.push((table, key))
      Ok(Some({ key, revision: 0L, body: b"", }))
    },
    () => (Ok(()) : Result[Unit, Unit]),
  )
  assert_true(conflicting is Err(UnresolvedOriginal))
  assert_eq(terminal_reads, [(terminal_targets[0].0, terminal_targets[0].1)])
  assert_true(
    terminal.observe_for_source(
      source,
      fixture.account,
      fixture.original,
      fixture.selection,
      "sha256:" + "a".repeat(64),
      fixture.owner,
      fixture.view,
      "answer",
      "jsonl",
      "sdk-read-original",
      16,
      read,
      () => Ok(()),
    )
    is Err(UnresolvedOriginal),
  )
  sdk_terminal_saved_rows(rows, terminal)
  assert_true(
    terminal.observe_for_source(
      source,
      fixture.account,
      fixture.original,
      fixture.selection,
      "sha256:" + "a".repeat(64),
      fixture.owner,
      fixture.view,
      "answer",
      "jsonl",
      "sdk-read-original",
      16,
      read,
      () => Ok(()),
    )
    is Ok(_),
  )
  assert_true(
    @publication.publication_contract_json(terminal.proposal.receipt.unwrap()).contains(
      sdk_payload_expected_delivery_hash,
    ),
  )
}

///|
test "ordered SDK window budgets original UTF-8 and exact body limits" {
  let (positions, request, response) = local_sdk_ordered_body_window([
    ("é", "a", 0),
    ("r", "雪", 9),
  ]).unwrap()
  assert_eq(request, 31)
  assert_eq(response, 93)
  assert_eq(positions[0].key.namespace_name, "é")
  assert_eq(positions[1].key.key, "雪")
  assert_eq(positions[1].max_body_bytes, 9L)
  assert_true(
    local_sdk_ordered_body_window([("r", "k", 524239)]) is Some((_, _, 524288)),
  )
  assert_true(local_sdk_ordered_body_window([("r", "k", 524240)]) is None)
  assert_true(local_sdk_ordered_body_window([("r", "k", -1)]) is None)
  assert_true(
    local_sdk_ordered_body_window([("r", "é".repeat(4096), 1)]) is None,
  )
}

///|
test "ordered SDK body window admits only its current key and loads once" {
  let (targets, _, _) = local_sdk_ordered_body_window([
    ("contracts", "a", 32),
    ("contracts", "b", 32),
  ]).unwrap()
  let loads = Ref(0)
  let schemas = Ref(0)
  let original : @host.ClientJournalPhysicalRow = {
    key: "a",
    revision: 4L,
    body: b"original",
  }
  let read = local_sdk_ordered_body_reader(
    targets,
    () => {
      loads.val += 1
      Ok([Ok(Some(original)), Ok(None)])
    },
    "not the current position",
    leading=Some(
      (
        "schema",
        key => {
          schemas.val += 1
          Ok(Some({ key, revision: 0L, body: b"schema", }))
        },
      ),
    ),
  )
  assert_true(read("contracts", "b") is Err("not the current position"))
  assert_true(read("schema", "schema-id") is Ok(Some(_)))
  assert_eq(loads.val, 0)
  assert_true(
    read("contracts", "a") is Ok(Some(row)) &&
    row.key == original.key &&
    row.revision == original.revision &&
    row.body == original.body,
  )
  assert_true(read("schema", "schema-id") is Err("not the current position"))
  assert_true(read("contracts", "b") is Ok(None))
  assert_true(read("contracts", "b") is Err("not the current position"))
  assert_eq(loads.val, 1)
  assert_eq(schemas.val, 1)
}

///|
test "a failed ordered SDK physical window stays failed" {
  let (targets, _, _) = local_sdk_ordered_body_window([("contracts", "a", 32)]).unwrap()
  let loads = Ref(0)
  let read = local_sdk_ordered_body_reader(
    targets,
    () => {
      loads.val += 1
      Err("first physical refusal")
    },
    "not the current position",
  )
  assert_true(read("contracts", "a") is Err("first physical refusal"))
  assert_true(read("contracts", "a") is Err("first physical refusal"))
  assert_eq(loads.val, 1)
}
