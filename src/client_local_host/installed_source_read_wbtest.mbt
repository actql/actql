///|
// Pure nominal correspondence using existing independently authored checked
// Source fixtures. This is not an operational parent, physical backing or
// permission positive, and constructs no substitute imported child.
fn installed_source_read_prepared_fixture() -> @publication_host.PreparedClientProgram {
  // The fixture generator keeps this pin tied to the Source environment.
  let environment = @publication_host.admit_client_check_environment(
    source_query_original_environment,
    "sha256:0d8a77f3d00696039c14c01f226ab2af668c447a01f08d6ef7bf329e6d6b154d",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  @publication_host.prepare_effect_free_client_program(
    source_query_original_document,
    Json,
    environment,
    None,
    @publication_host.client_standard_program_preparation_limits(),
  ).unwrap()
}

///|
test "Source read requirement keeps the same checked Program and occurrence" {
  let prepared = installed_source_read_prepared_fixture()
  let foreign = installed_source_read_prepared_fixture()
  let requirement = original_row_requirement(prepared)
  let other = original_row_requirement(foreign)
  assert_eq(
    @planning.query_requirement_cid(requirement),
    @planning.query_requirement_cid(other),
  )
  assert_true(
    @publication_host.client_query_requirement_matches_program(
      prepared, 0, 0, requirement,
    ),
  )
  assert_true(
    !@publication_host.client_query_requirement_matches_program(
      foreign, 0, 0, requirement,
    ),
  )
  assert_true(
    !@publication_host.client_query_requirement_matches_program(
      prepared, 0, 0, other,
    ),
  )
  for (stage, input) in [(-1, 0), (0, -1), (0, 1), (1, 0), (2, 0)] {
    assert_true(
      !@publication_host.client_query_requirement_matches_program(
        prepared, stage, input, requirement,
      ),
    )
  }
}

///|
// A Source read without an admitted Run cannot issue capacity. Copying a
// retired consumer cannot revive it.
test "Source read consumer identity without an admitted Run is unavailable" {
  let value : ClientInstalledSourceRead = {
    original: None,
    managed_run: None,
    ledger: None,
    owner: None,
    declaration: None,
    requirement: None,
    acquisition: None,
    whole_input: None,
    run: None,
    capture: None,
    order_residual: None,
    start: Unstarted,
  }
  assert_true(
    check_installed_source_read_current(value) is Err(ForeignOriginal),
  )
  value.original = Some(value)
  assert_true(check_installed_source_read_current(value) is Err(Retired))
  // Equal-looking capacity cannot replace an admitted Run.
  let expected = @resources.create_ledger({
    planning_work: 1,
    attempts: 1,
    holdings: 1,
    transfer_bytes: 1L,
    retained_bytes: 1L,
    execution_bytes: 1L,
  }).unwrap()
  assert_true(
    check_installed_source_read_retained_ledger(value, expected) is Err(Retired),
  )
  let copied = { ..value, }
  assert_true(
    check_installed_source_read_current(copied) is Err(ForeignOriginal),
  )
  assert_true(retire_installed_source_read(copied) is Err(ForeignOriginal))
  retire_installed_source_read(value).unwrap()
  assert_true(check_installed_source_read_current(value) is Err(Retired))
}

///|
// These component cases supply rows directly, with no installed reader to
// quote or return. Use the real accounted RowHost and its managed Source
// owner; an installed read still starts through its selected provider.
#cfg(target="js")
fn start_component_query_rows(
  read : ClientInstalledSourceRead,
  acquisition : @row_source_host.RowAcquisition,
  nonce : String,
  verify : (@row_source_host.RowAttempt) -> Bool,
  transfer_bytes : Int64,
  execution_scratch : Int64,
) -> Result[@row_source_host.RowRun, ClientInstalledSourceReadIssue] {
  claim_installed_source_read_start(read, acquisition).bind(ledger => {
    retain_installed_source_read_run(
      read,
      @row_source_host.start_accounted_row_acquisition(
        acquisition, nonce, verify, ledger, transfer_bytes, execution_scratch,
      ),
    )
  })
}
