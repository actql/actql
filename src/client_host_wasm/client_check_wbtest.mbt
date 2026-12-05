///|
fn local_check_test_object(body : String) -> @decode.ObjectView {
  let source = @source.parse_json_bytes(@utf8.encode(body), {
    max_input_bytes: 1048576,
    max_nodes: 16384,
    max_depth: 64,
  }).unwrap()
  let cursor = @decode.admit(source, {
    max_nodes: 16384,
    max_depth: 64,
    max_string_bytes: 1048576,
    max_total_string_bytes: 1048576,
  }).unwrap()
  @decode.open_object(cursor).unwrap()
}

///|
fn local_check_test_environment() -> @checked.CheckEnvironment {
  // Actual generated product configuration is DATA, not a physical supplier.
  let original = @host.client_local_product_bootstrap_originals(
    "/local-check-fixture", "2026-10-20T00:00:00.000Z",
  ).unwrap()
  @host.admit_local_relation_check_environment(
    original.environment,
    environment_body_cid(original.environment),
  ).unwrap()
}

///|
fn local_check_test_report(
  environment : @checked.CheckEnvironment,
  document : String,
  format : String,
) -> @decode.ObjectView raise {
  let writer = @encode.writer(4096, 16, 2)
  @encode.begin_object(writer)
  for
    (key, text) in [
      ("kind", "text"),
      ("scope", "bound_input"),
      ("document", document),
      ("format", format),
      ("context", "ctx:profile-local"),
      ("revision", "rev:" + "1".repeat(64)),
      ("correlation", "corr:profile-local"),
    ] {
    @encode.key(writer, key)
    @encode.string_value(writer, text)
  }
  @encode.end_object(writer)
  let wire = client_check_report(
    environment,
    local_check_test_object(@encode.finish(writer)),
  ).unwrap()
  let outcome = local_check_test_object(wire)
  assert_eq(required_text(outcome, "outcome"), Some("completed"), msg=wire)
  @decode.open_object(@decode.required(outcome, "report").unwrap()).unwrap()
}

///|
test "Local public Check reports a real constant query without preparing a Run" {
  let report = client_check_report(
    local_check_test_environment(),
    local_check_test_object(
      (
        #|{"kind":"text","scope":"bound_input","document":"SELECT 1 AS id","format":"sql","context":"ctx:original-local","revision":"rev:1111111111111111111111111111111111111111111111111111111111111111","correlation":"corr:original"}
      ),
    ),
  ).unwrap()
  let outcome = local_check_test_object(report)
  assert_eq(required_text(outcome, "outcome"), Some("completed"))
  let result = @decode.open_object(@decode.required(outcome, "report").unwrap()).unwrap()
  assert_eq(required_text(result, "context_ref"), Some("ctx:original-local"))
  assert_eq(required_text(result, "verdict"), Some("verified"))
  assert_true(@decode.lookup(outcome, "correlation_ref") is None)
}

///|
test "Local public Check keeps authored syntax rejection in Common" {
  let report = client_check_report(
    local_check_test_environment(),
    local_check_test_object(
      (
        #|{"kind":"text","scope":"bound_input","document":"SELECT !","format":"sql","context":"ctx:invalid-local","revision":"rev:2222222222222222222222222222222222222222222222222222222222222222","correlation":"corr:invalid"}
      ),
    ),
  ).unwrap()
  let outcome = local_check_test_object(report)
  assert_eq(required_text(outcome, "outcome"), Some("completed"))
  let result = @decode.open_object(@decode.required(outcome, "report").unwrap()).unwrap()
  assert_eq(required_text(result, "verdict"), Some("invalid"))
  assert_eq(required_text(result, "context_ref"), Some("ctx:invalid-local"))
  assert_true(@decode.lookup(outcome, "correlation_ref") is None)
}

///|
test "Python Local Check admits the pinned numeric profile for PIVOT SUM and COUNT" {
  let environment = local_check_test_environment()
  let profiles = @checked.checking_environment_profile_selection(environment)
  assert_eq(
    profiles.numeric_profile_cid,
    Some(
      "sha256:d771391b2e4f3e52a3cf48810571a09c6c272df64fbb77c245dfabcf456be5df",
    ),
  )
  let prefix =
    #|WITH r AS (
    #|  SELECT 'east' AS side, 1 AS v UNION ALL
    #|  SELECT 'west', 2 UNION ALL SELECT 'west', 3
    #|)
  for
    (document, format) in [
      (
        prefix + "\nFROM r |> PIVOT(SUM(v) FOR side IN ('east','west'))",
        "aql-text",
      ),
      (prefix + " SELECT SUM(v) AS n FROM r", "sql"),
      (prefix + " SELECT COUNT(v) AS n FROM r", "sql"),
    ] {
    let report = local_check_test_report(environment, document, format)
    assert_eq(required_text(report, "verdict"), Some("verified"), msg=document)
    assert_eq(
      @decode.array_length(@decode.required(report, "requirements").unwrap()),
      Some(0),
    )
  }
}

///|
test "Python Local Check selects text-time from the original installed policy" {
  let assets = @host.client_local_product_assets()
  let cid = environment_body_cid(assets.environment)
  let publication = "{\"environmentCid\":\"" + cid + "\",\"aliases\":[]}"
  let (published, _) = admit_python_local_published_input(
    assets.environment,
    publication,
  ).unwrap()
  for environment in [local_check_test_environment(), published] {
    assert_eq(@checked.checking_environment_cid(environment), cid)
    assert_true(
      @checked.checking_environment_profile_selection(environment).expressions.text_time,
    )
    let timestamp = local_check_test_report(
      environment, "SELECT PARSE_TIMESTAMP('yyyy-MM-dd', '2026-01-02') AS x", "sql",
    )
    assert_eq(required_text(timestamp, "verdict"), Some("verified"))
    let invalid = local_check_test_report(
      environment, "SELECT PARSE_TIMESTAMP('%Y', '2026') AS x", "sql",
    )
    assert_eq(required_text(invalid, "verdict"), Some("invalid"))
  }
}

///|
fn s7_check_reason_codes(report : @decode.ObjectView) -> Array[String] {
  @decode.elements(@decode.required(report, "reasons").unwrap())
  .unwrap()
  .map(reason => {
    let object = @decode.open_object(reason).unwrap()
    required_text(object, "code").unwrap()
  })
}

///|
fn s7_check_assert_unstarted(
  memory : @memory_test.MemoryJournal,
  port : @host.ClientJournalPhysicalPort[
    @memory_test.MemoryJournal,
    @host.ClientJournalPhysicalReadStamp,
    String,
  ],
) -> Unit raise {
  assert_true(
    @memory_test.memory_step_disposition(memory, port, BeginDeferred)
    is TransactionAcknowledged,
  )
  for
    namespace_name in [
      "client_submitted_intents", "client_runs", "client_run_reference_index", "publication_contract",
      "result_payload",
    ] {
    assert_true(
      @memory_test.read_memory_submission_point(
        memory,
        ReadAfter({ namespace_name, key: "", }),
      ).unwrap()
      is None,
    )
  }
  assert_true(
    @memory_test.memory_step_disposition(memory, port, Commit)
    is TransactionAcknowledged,
  )
  assert_eq(@memory_test.memory_write_counts(memory), (0, 0))
}

///|
test "W0 original Check preserves vector and Calendar refusals with an empty memory Journal" {
  let assets = @host.client_local_product_assets()
  let environment = @host.admit_client_check_environment(
    assets.environment,
    environment_body_cid(assets.environment),
    { text_time: true, veca: true, },
    { rela: true, sga: true, tea: true, calendar: false, text_rank: false, },
    numeric_profile_cid=@checked.checking_environment_profile_selection(
        local_check_test_environment(),
      ).numeric_profile_cid,
  ).unwrap()
  assert_true(
    @checked.checking_environment_profile_selection(environment).expressions.veca,
  )
  let memory = @memory_test.new_memory_submission_journal()
  let port = @memory_test.funded_memory_port()
  let healthy = local_check_test_report(
    environment, "SELECT 1 AS n", "aql-text",
  )
  let runnable = @decode.open_object(
    @decode.required(healthy, "runnable").unwrap(),
  ).unwrap()
  assert_eq(required_text(runnable, "verdict"), Some("yes"))
  s7_check_assert_unstarted(memory, port)
  let original_vector =
    #|SELECT VECTOR_INNER_PRODUCT([1.0,0.0],[0.0,2.0]) AS dot, VECTOR_L2_DISTANCE([1.0,0.0],[1.0,2.0]) AS dist, VECTOR_COSINE_SIMILARITY([1.0,0.0],[2.0,0.0]) AS cos
  let array_report = local_check_test_report(
    environment, original_vector, "aql-text",
  )
  assert_eq(required_text(array_report, "verdict"), Some("invalid"))
  let runnable = @decode.open_object(
    @decode.required(array_report, "runnable").unwrap(),
  ).unwrap()
  assert_eq(required_text(runnable, "verdict"), Some("no"))
  assert_eq(s7_check_reason_codes(runnable), ["program_invalid"])
  s7_check_assert_unstarted(memory, port)
  for
    source_text in [
      (
        #|SELECT CAST('2026-01-31T15:01:00.000Z' AS TIMESTAMP) AS time |> calendar_bucket(time: time, into: month, unit: 'month', timezone: 'Asia/Tokyo') |> SELECT month
      ),
      (
        #|SELECT CAST('2026-01-31T15:01:00.000Z' AS TIMESTAMP) AS time |> calendar_bucket(time: time, into: month, unit: 'month', timezone: 'UTC') |> SELECT month
      ),
      (
        #|WITH days AS (calendar_series(start: '2026-01-01T00:00:00.000Z', end: '2026-03-01T00:00:00.000Z', unit: 'day', timezone: 'Asia/Tokyo')) FROM days AS d |> calendar_bucket(time: d.start, into: month, unit: 'month', timezone: 'Asia/Tokyo') |> AGGREGATE COUNT(*) AS days GROUP BY month
      ),
      (
        #|WITH days AS (calendar_series(start:'2000-01-01T00:00:00.000Z',end:'2000-01-03T00:00:00.000Z',unit:'day',timezone:'UTC')) FROM days |> SELECT start
      ),
    ] {
    let report = local_check_test_report(environment, source_text, "aql-text")
    assert_eq(
      required_text(report, "verdict"),
      Some("undetermined"),
      msg=source_text,
    )
    assert_true(s7_check_reason_codes(report).is_empty())
    let requirements = @decode.elements(
      @decode.required(report, "requirements").unwrap(),
    ).unwrap()
    guard requirements is [requirement] else {
      fail("missing original Calendar requirement")
    }
    let requirement = @decode.open_object(requirement).unwrap()
    assert_eq(
      required_text(requirement, "code"),
      Some("calendar_profile_required"),
    )
    let facts = @decode.open_object(
      @decode.required(requirement, "facts").unwrap(),
    ).unwrap()
    assert_eq(required_text(facts, "issue"), Some("selection_missing"))
    assert_eq(required_text(facts, "stage"), Some("checking"))
    assert_eq(required_text(facts, "supplier"), Some("checking_context_owner"))
    let runnable = @decode.open_object(
      @decode.required(report, "runnable").unwrap(),
    ).unwrap()
    assert_eq(required_text(runnable, "verdict"), Some("no"))
    assert_eq(s7_check_reason_codes(runnable), [
      "checking_context_missing", "calendar_profile_required",
    ])
    s7_check_assert_unstarted(memory, port)
  }
}

///|
fn s7_original_graph_check_environment() -> @checked.CheckEnvironment {
  let assets = @host.client_local_product_assets()
  @host.admit_client_check_environment(
    assets.environment,
    environment_body_cid(assets.environment),
    { text_time: true, veca: true, },
    { rela: true, sga: true, tea: true, calendar: false, text_rank: false, },
    numeric_profile_cid=@checked.checking_environment_profile_selection(
        local_check_test_environment(),
      ).numeric_profile_cid,
    graph=true,
  ).unwrap()
}

///|
test "W0 original compat-47 Check refuses the authored expression without opening a Run" {
  let environment = s7_original_graph_check_environment()
  let source_text =
    #|WITH accounts AS (SELECT 'a' AS id,'Alice' AS name UNION ALL SELECT 'b','Bob'), refs AS (SELECT 'r1' AS id, 'a' AS from_id,'b' AS to_id), g AS (GRAPH (NODE TABLES (accounts AS Account KEY (id) LABEL Account PROPERTIES (name)) EDGE TABLES (refs AS Referred KEY (id) SOURCE KEY (from_id) REFERENCES Account DESTINATION KEY (to_id) REFERENCES Account LABEL Referred NO PROPERTIES))) FROM g |> MATCH (a:Account)-[:Referred]->(b:Account) |> SELECT a AS node
  let report = local_check_test_report(environment, source_text, "aql-text")
  assert_eq(required_text(report, "verdict"), Some("invalid"))
  assert_eq(s7_check_reason_codes(report), ["query_expression_invalid"])
  let runnable = @decode.open_object(
    @decode.required(report, "runnable").unwrap(),
  ).unwrap()
  assert_eq(required_text(runnable, "verdict"), Some("no"))
  let memory = @memory_test.new_memory_submission_journal()
  s7_check_assert_unstarted(memory, @memory_test.funded_memory_port())
}

///|
test "W0 original pre-Run Check preserves the public reasons with an empty memory Journal" {
  let environment = s7_original_graph_check_environment()
  let memory = @memory_test.new_memory_submission_journal()
  let port = @memory_test.funded_memory_port()
  for
    (case_id, source_text, expected) in @memory_test.original_pre_run_check_cases() {
    let report = local_check_test_report(environment, source_text, "aql-text")
    let runnable = @decode.open_object(
      @decode.required(report, "runnable").unwrap(),
    ).unwrap()
    assert_eq(required_text(runnable, "verdict"), Some("no"), msg=case_id)
    let codes = s7_check_reason_codes(runnable)
    assert_eq(codes, [expected], msg=case_id)
    s7_check_assert_unstarted(memory, port)
    println(
      "S7_PRE_RUN_CHECK\t" +
      case_id +
      "\t" +
      @sha.hex(@utf8.encode(source_text)) +
      "\t" +
      codes.join(","),
    )
  }
  @memory_test.close_memory_journal(memory).unwrap() |> ignore
}

///|
test "W0 original untyped large SUM refuses in Check and preparation under both input profiles" {
  let environment = local_check_test_environment()
  let context = @preparation.bind_local_input_context(
    environment,
    [],
    "python.local",
  ).unwrap()
  let memory = @memory_test.new_memory_submission_journal()
  let port = @memory_test.funded_memory_port()
  for extent in [10000, 100000, 1000000] {
    let source_text = "SELECT COUNT(*) AS n, SUM(v) AS s FROM UNNEST(GENERATE_ARRAY(1, " +
      extent.to_string() +
      ")) AS v"
    let report = local_check_test_report(environment, source_text, "aql-text")
    assert_eq(
      required_text(report, "verdict"),
      Some("invalid"),
      msg=source_text,
    )
    let runnable = @decode.open_object(
      @decode.required(report, "runnable").unwrap(),
    ).unwrap()
    assert_eq(required_text(runnable, "verdict"), Some("no"))
    assert_eq(s7_check_reason_codes(runnable), ["program_invalid"])
    let input_wire = Json::object({
      "input": Json::object({
        "format": Json::string("aql-text"),
        "text": Json::string(source_text),
      }),
      "kind": Json::string("aql"),
      "parameters": Json::null(),
    }).stringify()
    for values_max_rows in [None, Some(extent)] {
      assert_true(
        @preparation.prepare_local_submitted_input(
          input_wire,
          environment,
          Some(context),
          {
            ..@host.client_standard_program_preparation_limits(),
            values_max_rows,
          },
        )
        is Err(Preparation(Check(_))),
        msg=source_text,
      )
      s7_check_assert_unstarted(memory, port)
    }
  }
}

///|
test "Project Check settles only the bytes of present optional originals" {
  let root = @resources.create_ledger({
    planning_work: 1000,
    attempts: 8,
    holdings: 8,
    transfer_bytes: 4096L,
    retained_bytes: 4096L,
    execution_bytes: 4096L,
  }).unwrap()
  for
    (write_target_bytes, runtime_bytes, expected) in [
      (0L, 0L, 96L),
      (0L, 23L, 119L),
      (17L, 23L, 136L),
    ] {
    let capacity = @resources.reserve_capacity(root, 512L, 512L).unwrap()
    let held : StoredMockProjectCheck = {
      project: 0,
      base: 0,
      configuration: 0,
      capacity,
      charged: 512L,
      prepared_publication: None,
      write_target_bytes,
      write_targets: [],
      runtime_cid: None,
      data_path: None,
      local_file: None,
      environment: None,
    }
    assert_false(held.settle(root, 33L, 513L, runtime_bytes~))
    assert_eq(held.charged, 512L)
    assert_true(
      @resources.capacity_reservation_matches(root, capacity, 512L, 512L),
    )
    assert_true(held.settle(root, 33L, 63L, runtime_bytes~))
    assert_eq(held.charged, expected)
    assert_true(
      @resources.capacity_reservation_matches(
        root, capacity, expected, expected,
      ),
    )
    @resources.settle_capacity(root, capacity).unwrap()
  }
  assert_eq(@resources.ledger_usage(root).live_reservations, 0)
}
