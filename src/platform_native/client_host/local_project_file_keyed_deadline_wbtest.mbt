///|
#cfg(target="js")
extern "js" fn keyed_deadline_test_clocks(
  wall : () -> Double,
  monotonic : () -> Double,
) -> () -> Unit =
  #|(wall, monotonic) => {
  #|  const dateNow = Date.now;
  #|  const prior = Object.getOwnPropertyDescriptor(performance, 'now');
  #|  Date.now = wall;
  #|  Object.defineProperty(performance, 'now', { value: monotonic, configurable: true });
  #|  return () => {
  #|    Date.now = dateNow;
  #|    if (prior === undefined) delete performance.now;
  #|    else Object.defineProperty(performance, 'now', prior);
  #|  };
  #|}

///|
#cfg(target="js")
test "Project File reads use the same Run expiry and retain the duration limit of one body" {
  assert_eq(project_file_listing_limits.max_duration_ms, 30_000)
  assert_eq(project_file_max_body_bytes, 16_777_216)
  assert_true(project_file_body_window_current(5_000L, 35_000L))
  assert_false(project_file_body_window_current(5_000L, 35_001L))
  assert_true(project_file_body_window_current(75_000L, 85_000L))

  let declaration = relation_snapshot_fixture_declaration()
  let (wire, cid) = relation_snapshot_fixture_environment(declaration)
  let base = @host.admit_client_check_environment(
    wire,
    cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let lookup = env => {
    let checked = @environment.check_lookup_execution(
      @checked.checking_environment_wire(env),
      { max_work: 1000000, max_bytes: 1000000, },
    ).unwrap()
    @environment.lookup_execution_policy(checked)
  }
  assert_true(lookup(base) is None)
  let default_policy = project_file_lookup_policy()
  let installed = native_local_file_check_environment(
    base,
    [],
    Some(default_policy),
  ).unwrap()
  let installed_lookup = lookup(installed).unwrap()
  let until = @host.client_local_run_definition_until(
    "1970-01-01T00:00:01.000Z",
  ).unwrap()
  let lifetime = @values.timestamp_epoch_milliseconds(until).unwrap() - 1_000L
  assert_eq(
    @environment.lookup_execution_ceiling(installed_lookup, TotalDurationMs),
    lifetime,
  )

  let explicit = local_file_lookup_policy(1_024L, 1_200L)
  let selected = native_local_file_check_environment(base, [], Some(explicit)).unwrap()
  let retained = native_local_file_check_environment(
    selected,
    [],
    Some(default_policy),
  ).unwrap()
  let retained_lookup = lookup(retained).unwrap()
  assert_eq(
    @environment.lookup_execution_ceiling(retained_lookup, TotalDurationMs),
    1_200L,
  )
  assert_eq(
    @environment.lookup_execution_ceiling(
      retained_lookup,
      RequestBytesPerAttempt,
    ),
    1_024L,
  )
  assert_eq(
    @environment.lookup_execution_cid(retained_lookup),
    @environment.lookup_execution_cid(lookup(selected).unwrap()),
  )

  let compiled = source_policy_compilation(
    relation_snapshot_fixture_program(declaration),
    "sha256:" + "a".repeat(64),
  )
  let definition = @host.issue_client_compiled_run_definition(
    compiled, "local", "file-keyed-deadline", "1970-01-01T00:00:01.000Z", "1970-01-01T00:01:40.000Z",
  ).unwrap()
  let wall = Ref(20_000.0)
  let wall_reads = Ref(0)
  let monotonic = Ref(5_000.0)
  let restore = keyed_deadline_test_clocks(
    () => {
      wall_reads.val += 1
      wall.val
    },
    () => monotonic.val,
  )
  defer restore()
  let window = keyed_run_window(definition)
  wall.val = 0.0
  monotonic.val = 84_999.0
  assert_true(window())
  monotonic.val = 85_000.0
  assert_false(window())
  monotonic.val = 4_999.0
  assert_false(window())
  assert_eq(wall_reads.val, 1)
  wall.val = 100_000.0
  let expired = keyed_run_window(definition)
  assert_false(expired())
  assert_eq(wall_reads.val, 2)
}

///|
async test "Keyed reads preserve duration expiry before or after the returned Read" {
  let current = Ref(false)
  let starts = Ref(0)
  let closes = Ref(0)
  let returned : Array[() -> Bool] = []
  let read : async () -> NativeLocalSiteKeyedOutcome noraise = () => {
    starts.val += 1
    current.val = false
    {
      capture: None,
      close: () => {
        closes.val += 1
        true
      },
      stopped: true,
      failure: None,
    }
  }
  let issue = read_site_keyed_within_run(() => current.val, read, close => {
    returned.push(close)
  })
  assert_true(issue is Err(SiteReadFailure(HttpDurationLimit)))
  assert_eq(starts.val, 0)
  assert_eq(returned.length(), 0)

  current.val = true
  let issue = read_site_keyed_within_run(() => current.val, read, close => {
    returned.push(close)
  })
  assert_true(issue is Err(SiteReadFailure(HttpDurationLimit)))
  assert_eq(starts.val, 1)
  assert_eq(returned.length(), 1)
  assert_eq(closes.val, 0)
  assert_true(returned[0]())
  assert_eq(closes.val, 1)

  let issue = read_site_keyed_within_run(
    () => true,
    () => {
      capture: None,
      close: () => true,
      stopped: true,
      failure: Some(HttpResponseLimit),
    },
    close => returned.push(close),
  )
  assert_true(issue is Err(SiteReadFailure(HttpResponseLimit)))
  assert_eq(
    HttpDurationLimit.diagnostic(),
    ("ACTQL_E_EXECUTION_LIMIT", "Source read exceeded its duration limit"),
  )
}
