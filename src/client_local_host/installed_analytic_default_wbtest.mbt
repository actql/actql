///|
test "Local analytic runs the original LEFT JOIN under the installed policy" {
  let sql =
    #|WITH a AS (SELECT 1 AS seq,'東京' AS k,9 AS v,'Y' AS g UNION ALL SELECT 2 AS seq,'A' AS k,9 AS v,'Y' AS g UNION ALL SELECT 3 AS seq,CAST(NULL AS STRING) AS k,CAST(NULL AS NUMBER) AS v,'X' AS g UNION ALL SELECT 4 AS seq,'A' AS k,-3 AS v,'X' AS g UNION ALL SELECT 5 AS seq,'A' AS k,1 AS v,CAST(NULL AS STRING) AS g UNION ALL SELECT 6 AS seq,CAST(NULL AS STRING) AS k,-3 AS v,'X' AS g), b AS (SELECT 1 AS seq,'C' AS k,-1 AS v,CAST(NULL AS STRING) AS g) SELECT a.seq AS l,b.seq AS r,COUNT(b.seq) OVER(PARTITION BY a.seq) AS hits,ROW_NUMBER() OVER(PARTITION BY a.seq ORDER BY b.seq NULLS FIRST) AS rn FROM a LEFT JOIN b ON a.k=b.k ORDER BY l,r NULLS FIRST
  let rows = resource_lifecycle_execute_sql(sql)
  let expected = Array::makei(6, index => {
    Json::object({
      "l": Json::number((index + 1).to_double()),
      "r": Json::null(),
      "hits": Json::number(0),
      "rn": Json::number(1),
    })
  })
  assert_eq(rows.map(row => @json.parse(row)), expected)
}

///|
test "packaged analytic defaults use the original Local execution capacities" {
  let assets = @publication_host.client_local_product_assets()
  let value = @json.parse(assets.environment)
  guard value is Object(body) &&
    body.get("host_policy_profile") is Some(Object(host)) &&
    host.get("capacity") is Some(Object(capacity)) else {
    fail("packaged CheckEnvironment policy")
  }
  let execution = client_local_resource_policy().execution_bytes.to_double()
  for
    key in [
      "max_analytic_input_wire_bytes", "max_analytic_output_wire_bytes", "max_analytic_partition_wire_bytes",
    ] {
    assert_eq(capacity.get(key), Some(Json::number(execution)))
  }
  assert_eq(
    capacity.get("max_analytic_frame_memberships"),
    Some(Json::number(@execution.materialized_work_limit(None).to_double())),
  )
}

///|
test "Local analytic retains all columns over one thousand original row occurrences" {
  let digits = Array::makei(10, index => "SELECT \{index} AS digit").join(
    " UNION ALL ",
  )
  let sql = "WITH d AS (" +
    digits +
    "), input_rows AS (" +
    "SELECT a.digit*100+b.digit*10+c.digit AS id, a.digit AS bucket, " +
    "b.digit*10+c.digit AS score FROM d a CROSS JOIN d b CROSS JOIN d c) " +
    "SELECT id, bucket, score, ROW_NUMBER() OVER(PARTITION BY bucket ORDER BY score) AS rn, " +
    "COUNT(score) OVER(PARTITION BY bucket ORDER BY score ROWS BETWEEN UNBOUNDED PRECEDING " +
    "AND CURRENT ROW) AS hits FROM input_rows ORDER BY id"
  let rows = resource_lifecycle_execute_sql(sql)
  let expected = Array::makei(1000, index => {
    let rank = Json::number((index % 100 + 1).to_double())
    Json::object({
      "id": Json::number(index.to_double()),
      "bucket": Json::number((index / 100).to_double()),
      "score": Json::number((index % 100).to_double()),
      "rn": rank,
      "hits": rank,
    })
  })
  assert_eq(rows.map(row => @json.parse(row)), expected)
}

///|
test "packaged ARRAY_AGG item default matches the materializing Local row ceiling" {
  let value = @json.parse(
    @publication_host.client_local_product_assets().environment,
  )
  guard value is Object(environment) &&
    environment.get("host_policy_profile") is Some(Object(host)) &&
    host.get("capacity") is Some(Object(capacity)) else {
    fail("packaged CheckEnvironment policy")
  }
  let rows = client_local_materialized_row_ceiling(
    client_local_resource_policy(),
  ).unwrap()
  assert_eq(
    capacity.get("max_aggregate_array_items"),
    Some(Json::number(rows.to_double())),
  )
  assert_eq(capacity.get("max_nested_value_bytes"), Some(Json::number(1000)))
}
