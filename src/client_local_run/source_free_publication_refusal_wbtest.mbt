///|
fn s7_memory_assert_empty(
  memory : @memory_test.MemoryJournal,
  namespaces : Array[String],
) -> Unit raise {
  for namespace_name in namespaces {
    assert_true(
      @memory_test.read_memory_submission_point(
        memory,
        ReadAfter({ namespace_name, key: "", }),
      ).unwrap()
      is None,
    )
  }
}

///|
fn s7_memory_refused_preparation(
  source_text : String,
  environment : @checked.CheckEnvironment,
  values_max_rows~ : Int32? = None,
  known_problem~ : (String, String)? = None,
) -> @input.LocalPreparationIssue raise {
  let input_wire = s7_original_submission_wire(source_text)
  let (intent, reference) = s7_submission_original(input_wire)
  let memory = @memory_test.new_memory_submission_journal()
  let port = @memory_test.funded_memory_port()
  assert_true(
    @memory_test.memory_step_disposition(memory, port, BeginImmediate)
    is TransactionAcknowledged,
  )
  let key = @memory_test.memory_stage_preparing(
    memory, reference, intent, 1500.0,
  )
  assert_true(
    @memory_test.memory_step_disposition(memory, port, Commit)
    is TransactionAcknowledged,
  )
  let before = @memory_test.memory_write_counts(memory)
  assert_eq(before, (1, 3))
  guard s7_prepare_submitted_input(input_wire, environment, values_max_rows)
    is Err(issue) else {
    fail("the original submitted input must refuse before Run admission")
  }
  assert_eq(@memory_test.memory_write_counts(memory), before)
  let read_original = memory => {
    @host.read_client_saved_submission(
      reference,
      (namespace_name, key) => s7_memory_point(memory, namespace_name, key),
      _ => Err("a refused preparation must never invoke Run inspection"),
      "original preparation custody",
    )
  }
  if known_problem is Some(problem) {
    assert_true(
      @memory_test.memory_step_disposition(memory, port, BeginImmediate)
      is TransactionAcknowledged,
    )
    let preparing = read_original(memory).unwrap().unwrap()
    let original = @host.client_saved_submission_row(preparing)
    assert_eq(original.revision, 0L)
    let failure = @host.client_saved_submission_preparation_failure_body(
      preparing, intent, problem,
    ).unwrap()
    assert_eq(
      (port.compare_exchange)(memory, key, original.revision, failure),
      Ok(1L),
    )
    assert_true(
      @memory_test.memory_step_disposition(memory, port, Commit)
      is TransactionAcknowledged,
    )
  }
  let expected_counts = if known_problem is Some(_) {
    (before.0 + 1, before.1 + 1)
  } else {
    before
  }
  let memory = s7_memory_cold_reopen(memory)
  assert_true(
    @memory_test.memory_step_disposition(memory, port, BeginDeferred)
    is TransactionAcknowledged,
  )
  let saved = read_original(memory).unwrap().unwrap()
  let retained = @host.client_saved_submission_record(saved)
  assert_eq(
    @host.client_submitted_intent_wire(retained.intent),
    @host.client_submitted_intent_wire(intent),
  )
  assert_eq(
    @host.client_saved_submission_revision(saved),
    if known_problem is Some(_) {
      1L
    } else {
      0L
    },
  )
  assert_eq(retained.preparation_problem, known_problem)
  assert_true(retained.run_admission is None)
  assert_true(@host.client_saved_submission_run_row(saved) is None)
  s7_memory_assert_empty(memory, [
    "client_runs", "client_run_reference_index", "publication_contract", "result_payload",
  ])
  assert_true(
    @memory_test.memory_step_disposition(memory, port, Commit)
    is TransactionAcknowledged,
  )
  assert_eq(@memory_test.memory_write_counts(memory), expected_counts)
  @memory_test.close_memory_journal(memory).unwrap() |> ignore
  issue
}

///|
fn exercise_original_s7_memory_refusal(
  source_text : String,
  expected_failure~ : (String, Int32, Int32)? = None,
  expected_start_refusal~ : (String, Int32)? = None,
  values_max_rows~ : Int32? = None,
) -> Unit raise {
  let (memory, intent, reference, submitted) = prepare_s7_memory_submission(
    source_text, values_max_rows,
  )
  let mut original = None
  let mut after_append = None
  exercise_source_free_named_publication(
    source_text,
    [],
    "",
    [],
    (_, _, _) => fail("a refused original cannot publish a Result"),
    expected_failure~,
    expected_start_refusal~,
    original=Some((submitted, reference)),
    before_compute=Some(plan => {
      assert_true(original is None)
      s7_memory_stage_run(memory, reference, intent, plan)
      original = Some(plan)
      after_append = Some(@memory_test.memory_write_counts(memory))
    }),
  )
  let plan = original.unwrap()
  assert_eq(@memory_test.memory_write_counts(memory), after_append.unwrap())
  assert_eq(after_append.unwrap().0, 2)
  let memory = s7_memory_cold_reopen(memory)
  let port = @memory_test.funded_memory_port()
  assert_true(
    @memory_test.memory_step_disposition(memory, port, BeginDeferred)
    is TransactionAcknowledged,
  )
  let key = @host.client_request_scope_cid(plan.request)
  let stored_run = s7_memory_point(memory, "client_runs", key).unwrap().unwrap()
  assert_eq(stored_run.revision, 0L)
  let run = s7_memory_inspect_run(stored_run).unwrap()
  assert_eq(@host.client_request_scope_cid(run.request), key)
  let (locator, original_body) = @host.client_saved_run_reference_locator(
    reference,
    plan.request,
    plan.definition,
  ).unwrap()
  let saved = s7_memory_point(memory, "client_run_reference_index", locator)
    .unwrap()
    .unwrap()
  assert_eq(saved.body, original_body)
  s7_memory_assert_empty(memory, ["publication_contract", "result_payload"])
  assert_true(
    @memory_test.memory_step_disposition(memory, port, Commit)
    is TransactionAcknowledged,
  )
  assert_eq(@memory_test.memory_write_counts(memory), after_append.unwrap())
  @memory_test.close_memory_journal(memory).unwrap() |> ignore
}

///|
fn assert_s7_original_syntax_refusal(
  source_text : String,
  authored_byte : Int32,
  aggregate_order_required~ : Bool = false,
) -> Unit raise {
  let environment = ordinary_product_test_environment(
    @host.client_local_product_assets().environment,
    false,
  )
  let problem = if aggregate_order_required {
    ("ClientProgramAggregateOrderRequired", "invalid_input")
  } else {
    ("ClientProgramInvalidInput", "invalid_input")
  }
  guard s7_memory_refused_preparation(
      source_text,
      environment,
      known_problem=Some(problem),
    )
    is Frontend(QuerySyntax(diagnostic)) else {
    fail("original source must refuse before preparation and any Run")
  }
  guard diagnostic.span is Some(span) else {
    fail("original syntax refusal must retain its authored location")
  }
  assert_eq(span.start_byte, authored_byte)
  if aggregate_order_required {
    assert_true(diagnostic.issue is AggregateOrderRequired)
  } else {
    assert_true(diagnostic.issue is Syntax(_))
  }
}

///|
test "S7 original compat-26 retains its authored syntax refusal before any Run" {
  let source_text =
    #|WITH records AS (SELECT 'a' AS id, 10 AS at, 1 AS kind UNION ALL SELECT 'b', 20, 2) FROM records AS e |> sequence(by: [], id: e.id, time: e.at, pattern: [{as: first, where: e.kind = 1}, {as: second, where: e.kind = 2}], within: 20, max_output_rows: 100) |> SELECT first_id, second_id
  assert_s7_original_syntax_refusal(source_text, 41)
}

///|
test "S7 original compat-28 retains its authored syntax refusal before any Run" {
  let source_text =
    #|SELECT a.n AS l, b.m AS r FROM UNNEST([1,2]) AS a(n) CROSS JOIN UNNEST([3,4]) AS b(m) MAX_OUTPUT_ROWS 2
  assert_s7_original_syntax_refusal(source_text, 49)
}

///|
test "S7 original compat-30 retains its authored syntax refusal before any Run" {
  let source_text =
    #|WITH r AS (SELECT 1 AS id, 10 AS v UNION ALL SELECT 2, 20 UNION ALL SELECT 3, 20) SELECT ARRAY_AGG(v) AS vals FROM r
  assert_s7_original_syntax_refusal(
    source_text,
    89,
    aggregate_order_required=true,
  )
}

///|
test "S7 original compat-32 retains its authored syntax refusal before any Run" {
  let source_text =
    #|WITH r AS (SELECT 1 AS id, 10 AS v UNION ALL SELECT 2, 20 UNION ALL SELECT 3, 20) SELECT id FROM r LIMIT 0
  assert_s7_original_syntax_refusal(source_text, 105)
}

///|
test "S7 original compat-33 retains its authored syntax refusal before any Run" {
  let source_text =
    #|SELECT 1 AS x; SELECT 2 AS x
  assert_s7_original_syntax_refusal(source_text, 15)
}

///|
test "S7 original compat-31 retains its checked refusal before any Run" {
  let source_text =
    #|WITH r AS (SELECT 1 AS id, 10 AS v UNION ALL SELECT 2, 20 UNION ALL SELECT 3, 20) SELECT ARRAY_AGG(v ORDER BY id) AS vals FROM r
  let environment = ordinary_product_test_environment(
    @host.client_local_product_assets().environment,
    false,
  )
  let problem = ("ClientProgramOrderUnresolved", "operation_failed")
  guard s7_memory_refused_preparation(
      source_text,
      environment,
      known_problem=Some(problem),
    )
    is Frontend(frontend) &&
    @input.client_query_order_problem(frontend) == Some(problem) &&
    frontend
    is QueryLowering(
      BindingPreparation(LocalProgram(Order(_, PipelineOrder(issue))))
      | BindingPreparationSource(
        LocalProgram(Order(_, PipelineOrder(issue))),
        _,
      ),
    ) else {
    fail("the original aggregate must refuse at its Common ordering proof")
  }
  assert_true(issue.kind is UnresolvedOrder)
}

///|
test "S7 original compat-34 retains its checked refusal before any Run" {
  let source_text =
    #|SELECT [1,'a'] AS vals
  let environment = ordinary_product_test_environment(
    @host.client_local_product_assets().environment,
    false,
  )
  assert_true(
    s7_memory_refused_preparation(source_text, environment)
    is Preparation(Check(_)),
  )
}

///|
test "S7 original compat-36 retains its checked refusal before any Run" {
  let source_text =
    #|SELECT NO_SUCH_ACTQL_FUNCTION(1) AS n
  let environment = ordinary_product_test_environment(
    @host.client_local_product_assets().environment,
    false,
  )
  assert_true(
    s7_memory_refused_preparation(source_text, environment)
    is Frontend(QueryLowering(Expression({ issue: UnsupportedFunction, .. }))),
  )
}

///|
test "S7 original compat-27 refuses at its original managed advance without publication" {
  let source_text =
    #|WITH r AS (SELECT 1 AS id, 10 AS v UNION ALL SELECT 2, 20 UNION ALL SELECT 3, 20) FROM r |> ASSERT UNIQUE BY (v) |> SELECT v
  exercise_original_s7_memory_refusal(
    source_text,
    expected_failure=Some(("assertion.duplicate_key", 11, 11)),
  )
}

///|
test "S7 original compat-29 refuses at its original managed advance without publication" {
  let source_text =
    #|WITH r AS (SELECT 1 AS id, 10 AS v UNION ALL SELECT 2, 20 UNION ALL SELECT 3, 20) SELECT (SELECT v FROM r) AS scalar
  exercise_original_s7_memory_refusal(
    source_text,
    expected_failure=Some(("assertion.predicate_failed", 13, 13)),
  )
}

///|
test "S7 original compat-35 refuses at its original managed advance without publication" {
  let source_text =
    #|SELECT CAST('2026-01-01T00:00:00Z' AS TIMESTAMP) AS ts
  exercise_original_s7_memory_refusal(
    source_text,
    expected_failure=Some(("evaluation.timestamp_canonical_required", 0, 1)),
  )
}

///|
test "S7 original compat-37 refuses at its original managed advance without publication" {
  let source_text =
    #|SELECT a.n AS l, b.m AS r FROM (SELECT 1 AS n UNION ALL SELECT 2) a CROSS JOIN (SELECT 3 AS m UNION ALL SELECT 4) b MAX_OUTPUT_ROWS 2
  exercise_original_s7_memory_refusal(
    source_text,
    expected_failure=Some(("rows.row_limit", 14, 14)),
  )
}

///|
fn assert_authored_s7_expression_refusal(
  source_text : String,
  byte_range : (Int32, Int32),
  implementation_limit~ : Bool = false,
) -> Unit raise {
  let environment = ordinary_product_test_environment(
    s7_local_memory_environment, true,
  )
  guard s7_memory_refused_preparation(source_text, environment)
    is Frontend(QueryLowering(Expression({ issue, origin: Some(origin), }))) else {
    fail("the original expression must retain its Common Check refusal")
  }
  assert_true(@origin.kind(origin) == @origin.Authored)
  assert_eq(
    (@origin.start(origin).byte_offset, @origin.end(origin).byte_offset),
    byte_range,
  )
  if implementation_limit {
    assert_true(issue is UnsupportedFunction)
  } else {
    assert_true(issue is UnknownReference)
  }
}

///|
fn original_s7_check_report(source_text : String) -> Map[String, Json] raise {
  let environment = ordinary_product_test_environment(
    s7_local_memory_environment, true,
  )
  let aliases = "{\"environmentCid\":\"" +
    @checked.checking_environment_cid(environment) +
    "\",\"aliases\":[]}"
  let projected = @input.client_program_check_source(
    source_text,
    "aql",
    environment,
    aliases,
    None,
    None,
    "ctx:" + "a".repeat(64),
    "rev:" + @sha.hex(@utf8.encode(source_text)),
    None,
    None,
    "corr:" + "c".repeat(32),
    "bound_input",
    None,
  )
  guard @json.parse(projected) is Object(envelope) &&
    envelope.get("outcome") is Some(String("completed")) &&
    envelope.get("report") is Some(Object(report)) else {
    fail("the original Check must issue a scoped report: " + projected)
  }
  report
}

///|
fn s7_original_check_reason_codes(
  report : Map[String, Json],
) -> Array[String] raise {
  guard report.get("reasons") is Some(Array(reasons)) else {
    fail("the original Check must report ordered reasons")
  }
  reasons.map(reason => {
    guard reason is Object(value) && value.get("code") is Some(String(code)) else {
      fail("the original Check reason must have a code")
    }
    code
  })
}

///|
fn assert_original_s7_default_check_codes(
  case_id : String,
  source_text : String,
  report : Map[String, Json],
  expected : Array[String],
) -> Unit raise {
  let codes = s7_original_check_reason_codes(report)
  assert_eq(codes, expected)
  println(
    "S7_DEFAULT_CHECK\t" +
    case_id +
    "\t" +
    @sha.hex(@utf8.encode(source_text)) +
    "\t" +
    codes.join(","),
  )
}

///|
test "S7 original pre-Run Check compares the public reasons without creating a Run" {
  let memory = @memory_test.new_memory_submission_journal()
  let port = @memory_test.funded_memory_port()
  for
    (case_id, source_text, expected) in @memory_test.original_pre_run_check_cases() {
    let report = original_s7_check_report(source_text)
    guard report.get("runnable") is Some(Object(runnable)) else {
      fail("missing public Check runnability for " + case_id)
    }
    assert_eq(runnable.get("verdict"), Some(Json::string("no")), msg=case_id)
    let codes = s7_original_check_reason_codes(runnable)
    assert_eq(codes, [expected], msg=case_id)
    assert_true(
      @memory_test.memory_step_disposition(memory, port, BeginDeferred)
      is TransactionAcknowledged,
    )
    s7_memory_assert_empty(memory, [
      "client_submitted_intents", "client_runs", "client_run_reference_index", "publication_contract",
      "result_payload",
    ])
    assert_true(
      @memory_test.memory_step_disposition(memory, port, Commit)
      is TransactionAcknowledged,
    )
    assert_eq(@memory_test.memory_write_counts(memory), (0, 0))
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
fn assert_original_s7_calendar_requirement(
  case_id : String,
  source_text : String,
) -> Unit raise {
  let report = original_s7_check_report(source_text)
  assert_true(report.get("verdict") is Some(String("undetermined")))
  assert_eq(report.get("reasons"), Some(@json.parse("[]")))
  let requirement =
    #|[{"code":"calendar_profile_required","facts":{"issue":"selection_missing","stage":"checking","supplier":"checking_context_owner"}}]
  let runnable =
    #|{"reasons":[{"code":"checking_context_missing"},{"code":"calendar_profile_required"}],"verdict":"no"}
  assert_eq(report.get("requirements"), Some(@json.parse(requirement)))
  assert_eq(report.get("runnable"), Some(@json.parse(runnable)))
  guard report.get("runnable") is Some(Object(decision)) else {
    fail("the original Check must report a runnable decision")
  }
  assert_original_s7_default_check_codes(case_id, source_text, decision, [
    "checking_context_missing", "calendar_profile_required",
  ])
}

///|
test "S7 original compat-25 retains the actual prior Check without a Result oracle substitution" {
  let source_text =
    #|SELECT CAST('2026-01-31T15:01:00.000Z' AS TIMESTAMP) AS time |> calendar_bucket(time: time, into: month, unit: 'month', timezone: 'Asia/Tokyo') |> SELECT month
  assert_original_s7_calendar_requirement("compat-25", source_text)
}

///|
test "S7 original compat-39 retains the actual prior Check without a Result oracle substitution" {
  let source_text =
    #|SELECT JSON_VALUE(PARSE_JSON('{"a":"ok"}'), '$.a') AS v
  assert_authored_s7_expression_refusal(
    source_text,
    (18, 42),
    implementation_limit=true,
  )
}

///|
test "S7 original compat-43 retains the actual prior Check without a Result oracle substitution" {
  let source_text =
    #|SELECT CAST('2026-01-31T15:01:00.000Z' AS TIMESTAMP) AS time |> calendar_bucket(time: time, into: month, unit: 'month', timezone: 'UTC') |> SELECT month
  assert_original_s7_calendar_requirement("compat-43", source_text)
}

///|
test "S7 original compat-45 retains the actual prior Check without a Result oracle substitution" {
  let source_text =
    #|SELECT obj.a AS v FROM (SELECT {a: 'ok'} AS obj)
  assert_s7_original_syntax_refusal(source_text, 31)
}

///|
test "S7 original compat-46 retains the actual prior Check without a Result oracle substitution" {
  let source_text =
    #|WITH accounts AS (SELECT 'a' AS id,'Alice' AS name UNION ALL SELECT 'b','Bob'), refs AS (SELECT 'r1' AS id, 'a' AS from_id,'b' AS to_id), g AS (GRAPH (NODE TABLES (accounts AS Account KEY (id) LABEL Account PROPERTIES (name)) EDGE TABLES (refs AS Referred KEY (id) SOURCE KEY (from_id) REFERENCES Account DESTINATION KEY (to_id) REFERENCES Account LABEL Referred NO PROPERTIES))) FROM g |> node_rows() |> SELECT node_key |> ORDER BY node_key
  assert_authored_s7_expression_refusal(source_text, (412, 420))
}

///|
test "S7 original compat-47 retains the actual prior Check without a Result oracle substitution" {
  let source_text =
    #|WITH accounts AS (SELECT 'a' AS id,'Alice' AS name UNION ALL SELECT 'b','Bob'), refs AS (SELECT 'r1' AS id, 'a' AS from_id,'b' AS to_id), g AS (GRAPH (NODE TABLES (accounts AS Account KEY (id) LABEL Account PROPERTIES (name)) EDGE TABLES (refs AS Referred KEY (id) SOURCE KEY (from_id) REFERENCES Account DESTINATION KEY (to_id) REFERENCES Account LABEL Referred NO PROPERTIES))) FROM g |> MATCH (a:Account)-[:Referred]->(b:Account) |> SELECT a AS node
  assert_authored_s7_expression_refusal(source_text, (443, 444))
  let report = original_s7_check_report(source_text)
  assert_eq(report.get("verdict"), Some(Json::string("invalid")))
  assert_original_s7_default_check_codes("compat-47", source_text, report, [
    "query_expression_invalid",
  ])
}

///|
test "S7 original compat-48 retains the actual prior Check without a Result oracle substitution" {
  let source_text =
    #|WITH days AS (calendar_series(start: '2026-01-01T00:00:00.000Z', end: '2026-03-01T00:00:00.000Z', unit: 'day', timezone: 'Asia/Tokyo')) FROM days AS d |> calendar_bucket(time: d.start, into: month, unit: 'month', timezone: 'Asia/Tokyo') |> AGGREGATE COUNT(*) AS days GROUP BY month
  assert_original_s7_calendar_requirement("compat-48", source_text)
}

///|
test "S7 original compat-64 retains the actual prior Check without a Result oracle substitution" {
  let source_text =
    #|WITH days AS (calendar_series(start:'2000-01-01T00:00:00.000Z',end:'2000-01-03T00:00:00.000Z',unit:'day',timezone:'UTC')) FROM days |> SELECT start
  assert_original_s7_calendar_requirement("compat-64", source_text)
}
