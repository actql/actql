///|
fn assert_s7_large_managed_refusal(
  source_text : String,
  task : Int32,
  step : Int32,
  values_max_rows~ : Int32? = None,
) -> Unit raise {
  exercise_original_s7_memory_refusal(
    source_text,
    expected_failure=Some(("logical.measure.host_limit", task, step)),
    values_max_rows~,
  )
}

///|
fn assert_s7_large_start_capacity_refusal(
  source_text : String,
  cause : String,
  values_max_rows~ : Int32? = None,
) -> Unit raise {
  exercise_original_s7_memory_refusal(
    source_text,
    expected_start_refusal=Some((cause, 0)),
    values_max_rows~,
  )
}

///|
fn assert_s7_large_join_profile_refusal(
  source_text : String,
  extent : Int32,
) -> Unit raise {
  let report = original_s7_check_report(source_text)
  guard report.get("runnable") is Some(Object(runnable)) else {
    fail("large original must report Check runnability")
  }
  assert_true(runnable.get("verdict") is Some(String("yes")))
  let environment = ordinary_product_test_environment(
    s7_local_memory_environment, true,
  )
  assert_true(
    s7_memory_refused_preparation(
      source_text,
      environment,
      values_max_rows=Some(extent),
      known_problem=Some(
        ("ClientProgramImplementationLimit", "implementation_limit"),
      ),
    )
    is Preparation(ValuesProfileUnsupported),
  )
}

///|
fn assert_s7_large_sum_verified(source_text : String) -> Unit raise {
  let report = original_s7_check_report(source_text)
  assert_true(report.get("verdict") is Some(String("verified")))
}

///|
test "S7 large original compat-74 retains its checked profile or original managed refusal" {
  let source_text =
    #|SELECT COUNT(*) AS n, SUM(v) AS s FROM UNNEST(GENERATE_ARRAY(1, 10000)) AS v
  assert_s7_large_sum_verified(source_text)
  // The checked group input still carries the array. Its recursive
  // workspace stays prepaid even when output storage grows on demand.
  assert_s7_large_start_capacity_refusal(
    source_text, "resource.execution_limit",
  )
}

///|
test "S7 large original compat-75 retains its checked profile or original managed refusal" {
  let source_text =
    #|WITH a AS (SELECT v AS id FROM UNNEST(GENERATE_ARRAY(1, 10000)) AS v), b AS (SELECT v AS id FROM UNNEST(GENERATE_ARRAY(1, 100)) AS v) SELECT COUNT(*) AS n FROM a JOIN b ON a.id=b.id
  assert_s7_large_managed_refusal(source_text, 1, 1)
  assert_s7_large_join_profile_refusal(source_text, 10000)
}

///|
test "S7 large original compat-76 retains its checked profile or original managed refusal" {
  let source_text =
    #|SELECT v AS n FROM UNNEST(GENERATE_ARRAY(1, 10000)) AS v ORDER BY v
  assert_s7_large_managed_refusal(source_text, 0, 1)
  assert_s7_large_managed_refusal(
    source_text,
    0,
    1,
    values_max_rows=Some(10000),
  )
}

///|
test "S7 large original compat-78 retains its checked profile or original managed refusal" {
  let source_text =
    #|SELECT v AS n FROM UNNEST(GENERATE_ARRAY(1, 10000)) AS v ORDER BY v LIMIT 100
  assert_s7_large_managed_refusal(source_text, 0, 1)
  assert_s7_large_managed_refusal(
    source_text,
    0,
    1,
    values_max_rows=Some(10000),
  )
}

///|
test "S7 large original compat-77 retains its checked profile or original managed refusal" {
  let source_text =
    #|WITH a AS (SELECT v AS id FROM UNNEST(GENERATE_ARRAY(1, 10000)) AS v) SELECT MOD(id, 10) AS bucket, COUNT(*) AS n FROM a GROUP BY MOD(id, 10) ORDER BY bucket
  // The original array needs the root plus 10,000 elements. Raising the
  // Values row bound does not raise the 10,000-node expression budget.
  assert_s7_large_managed_refusal(source_text, 0, 1)
  assert_s7_large_managed_refusal(
    source_text,
    0,
    1,
    values_max_rows=Some(10000),
  )
}

///|
test "S7 large original compat-79 retains its checked profile or original managed refusal" {
  let source_text =
    #|SELECT COUNT(*) AS n, SUM(v) AS s FROM UNNEST(GENERATE_ARRAY(1, 100000)) AS v
  assert_s7_large_sum_verified(source_text)
  assert_s7_large_managed_refusal(source_text, 0, 1)
}

///|
test "S7 large original compat-80 retains its checked profile or original managed refusal" {
  let source_text =
    #|WITH a AS (SELECT v AS id FROM UNNEST(GENERATE_ARRAY(1, 100000)) AS v), b AS (SELECT v AS id FROM UNNEST(GENERATE_ARRAY(1, 100)) AS v) SELECT COUNT(*) AS n FROM a JOIN b ON a.id=b.id
  assert_s7_large_managed_refusal(source_text, 1, 1)
  assert_s7_large_join_profile_refusal(source_text, 100000)
}

///|
test "S7 large original compat-81 retains its checked profile or original managed refusal" {
  let source_text =
    #|SELECT v AS n FROM UNNEST(GENERATE_ARRAY(1, 100000)) AS v ORDER BY v
  assert_s7_large_managed_refusal(source_text, 0, 1)
  assert_s7_large_managed_refusal(
    source_text,
    0,
    1,
    values_max_rows=Some(100000),
  )
}

///|
test "S7 large original compat-82 retains its checked profile or original managed refusal" {
  let source_text =
    #|WITH a AS (SELECT v AS id FROM UNNEST(GENERATE_ARRAY(1, 100000)) AS v) SELECT MOD(id, 10) AS bucket, COUNT(*) AS n FROM a GROUP BY MOD(id, 10) ORDER BY bucket
  assert_s7_large_managed_refusal(source_text, 0, 1)
  assert_s7_large_managed_refusal(
    source_text,
    0,
    1,
    values_max_rows=Some(100000),
  )
}

///|
test "S7 large original compat-83 retains its checked profile or original managed refusal" {
  let source_text =
    #|SELECT v AS n FROM UNNEST(GENERATE_ARRAY(1, 100000)) AS v ORDER BY v LIMIT 100
  assert_s7_large_managed_refusal(source_text, 0, 1)
  assert_s7_large_managed_refusal(
    source_text,
    0,
    1,
    values_max_rows=Some(100000),
  )
}

///|
test "S7 large original compat-84 retains its checked profile or original managed refusal" {
  let source_text =
    #|SELECT COUNT(*) AS n, SUM(v) AS s FROM UNNEST(GENERATE_ARRAY(1, 1000000)) AS v
  assert_s7_large_sum_verified(source_text)
  assert_s7_large_managed_refusal(source_text, 0, 1)
}

///|
test "S7 large original compat-85 retains its checked profile or original managed refusal" {
  let source_text =
    #|WITH a AS (SELECT v AS id FROM UNNEST(GENERATE_ARRAY(1, 1000000)) AS v), b AS (SELECT v AS id FROM UNNEST(GENERATE_ARRAY(1, 100)) AS v) SELECT COUNT(*) AS n FROM a JOIN b ON a.id=b.id
  assert_s7_large_managed_refusal(source_text, 1, 1)
  assert_s7_large_join_profile_refusal(source_text, 1000000)
}

///|
test "S7 large original compat-86 retains its checked profile or original managed refusal" {
  let source_text =
    #|SELECT v AS n FROM UNNEST(GENERATE_ARRAY(1, 1000000)) AS v ORDER BY v
  assert_s7_large_managed_refusal(source_text, 0, 1)
  assert_s7_large_managed_refusal(
    source_text,
    0,
    1,
    values_max_rows=Some(1000000),
  )
}

///|
test "S7 large original compat-87 retains its checked profile or original managed refusal" {
  let source_text =
    #|WITH a AS (SELECT v AS id FROM UNNEST(GENERATE_ARRAY(1, 1000000)) AS v) SELECT MOD(id, 10) AS bucket, COUNT(*) AS n FROM a GROUP BY MOD(id, 10) ORDER BY bucket
  assert_s7_large_start_capacity_refusal(
    source_text, "resource.execution_limit",
  )
  assert_s7_large_start_capacity_refusal(
    source_text,
    "resource.execution_limit",
    values_max_rows=Some(1000000),
  )
}

///|
test "S7 large original compat-88 retains its checked profile or original managed refusal" {
  let source_text =
    #|SELECT v AS n FROM UNNEST(GENERATE_ARRAY(1, 1000000)) AS v ORDER BY v LIMIT 100
  assert_s7_large_managed_refusal(source_text, 0, 1)
  assert_s7_large_managed_refusal(
    source_text,
    0,
    1,
    values_max_rows=Some(1000000),
  )
}
