///|
extern "js" fn observe_checkpoint_resume_page_run_reads(
  database : OriginalModelStateTestDatabase,
  observe : () -> Unit,
) -> Unit =
  #|(db, observe) => {
  #|  const prepare = db.prepare;
  #|  db.prepare = function(sql) {
  #|    const statement = prepare.call(this, sql);
  #|    const get = statement.get;
  #|    statement.get = function(namespace, ...args) {
  #|      if (namespace === 'client_runs') observe();
  #|      return get.call(this, namespace, ...args);
  #|    };
  #|    return statement;
  #|  };
  #|}

///|
fn with_checkpoint_resume_page_locator(
  verify : (@node_journal.Journal, String, String, Ref[Int32]) -> Unit raise,
  malformed~ : Bool = false,
) -> Unit raise {
  let (_, _, _, definition, request) = source_free_effect_originals_fixture()
  let authority = @publication_host.client_request_authority_scope_cid(request)
  let namespace_id = @publication.run_definition_namespace(definition).unwrap()
  let checkpoint_id = "resume-page-locator"
  fn cid(digit : String) {
    "sha256:" + digit.repeat(64)
  }
  let artifact = @checkpoint.seal_checkpoint(
    {
      checkpoint_id,
      continuation_state_cid: cid("3"),
      subject: RunUnit(
        run_id=@publication.run_definition_run_id(definition).unwrap(),
        unit_id="fixture-unit",
        run_definition_cid=@publication.publication_contract_identity(
          definition,
        ),
      ),
      phase: Commit,
      kind: EffectSet,
      required_artifact_cid: cid("4"),
      review_projection_cid: cid("6"),
      requirements: [EffectScopeApproved],
      reason_code: "review_required",
      human_summary: "Review the Effect",
      created_at: "2026-10-20T00:00:01.000Z",
      expires_at: "2026-10-21T00:00:00.000Z",
    },
    @publication_host.client_effect_ledger_wire_limits(),
  ).unwrap()
  let locator_key = @publication_host.client_checkpoint_locator_key(
    authority, checkpoint_id,
  )
  let locator = @publication_host.client_checkpoint_locator_body(
    request, artifact, 0L,
  ).unwrap()
  let root = model_state_test_directory()
  defer remove_model_state_test_directory(root)
  // A present Run row detects unintended reads. None of these cases needs
  // to decode it, so its bytes deliberately do not describe an admissible Run.
  let database = open_original_model_state_test_database(
    root,
    @publication_host.client_request_scope_cid(request),
    b"not a Run",
  )
  defer close_original_model_state_test_database(database)
  add_original_model_state_test_row(
    database,
    "client_checkpoint_id_index",
    locator_key,
    if malformed {
      b"not a locator"
    } else {
      locator
    },
  )
  let run_reads = Ref(0)
  observe_checkpoint_resume_page_run_reads(database, () => run_reads.val += 1)
  let points = bind_original_model_state_test_points(database)
  let journal = original_model_state_test_journal(database, points, "")
  verify(journal, namespace_id, authority, run_reads)
}

///|
fn read_checkpoint_resume_page_locator(
  journal : @node_journal.Journal,
  namespace_id : String,
  authority : String,
  fund_nested : (Int32, Int32, Int32) -> Bool,
) -> Result[ClientNodeCheckpointResumePage, ClientNodeEffectResolutionIssue] {
  let access : ClientNodeEffectJournalAccess = {
    current: () => true,
    fund_body: _ => true,
    fund_construction: None,
    fund_run: (_, _, _, _, _, _) => true,
    fund_submission: None,
    fund_nested,
    with_dispatch_original: None,
  }
  client_read_node_checkpoint_resume_page(
    journal,
    namespace_id,
    authority,
    "sha256:" + "f".repeat(64),
    1UL,
    2UL,
    "",
    true,
    access,
  )
}

///|
test "Checkpoint resume page preserves refusal to fund a valid locator" {
  with_checkpoint_resume_page_locator((
    journal,
    namespace_id,
    authority,
    run_reads,
  ) => {
    let reservations = Ref(0)
    let result = read_checkpoint_resume_page_locator(
      journal,
      namespace_id,
      authority,
      (_, _, _) => {
        reservations.val += 1
        false
      },
    )
    assert_true(result is Err(Capacity))
    assert_eq(reservations.val, 1)
    assert_eq(run_reads.val, 0)
  })
}

///|
test "Checkpoint resume page rejects a malformed locator after granting capacity" {
  with_checkpoint_resume_page_locator(
    (journal, namespace_id, authority, run_reads) => {
      let result = read_checkpoint_resume_page_locator(
        journal,
        namespace_id,
        authority,
        (_, _, _) => true,
      )
      assert_true(result is Err(Changed))
      assert_eq(run_reads.val, 0)
    },
    malformed=true,
  )
}

///|
test "Checkpoint resume page skips a foreign scope before reading its Run" {
  with_checkpoint_resume_page_locator((
    journal,
    namespace_id,
    authority,
    run_reads,
  ) => {
    let foreign = "sha256:" + "b".repeat(64)
    assert_true(foreign != authority)
    let page = read_checkpoint_resume_page_locator(
      journal,
      namespace_id,
      foreign,
      (_, _, _) => true,
    ).unwrap()
    assert_eq(page.effects.length(), 0)
    assert_eq(page.targets.length(), 0)
    assert_eq(page.models.length(), 0)
    assert_eq(page.waiting_reviews.length(), 0)
    assert_eq(page.next, "")
    assert_eq(run_reads.val, 0)
    // The same row with its own scope reaches the instrumented Run read.
    assert_true(
      read_checkpoint_resume_page_locator(journal, namespace_id, authority, (
        _,
        _,
        _,
      ) => true)
      is Err(_),
    )
    assert_true(run_reads.val > 0)
  })
}
