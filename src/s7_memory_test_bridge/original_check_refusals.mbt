///|
/// Archived ordinary Check outcomes for original SQL that cannot start.
pub fn original_pre_run_check_cases() -> Array[(String, String, String)] {
  [
    (
      "compat-23",
      (
        #|SELECT VECTOR_INNER_PRODUCT([1.0,0.0],[0.0,2.0]) AS dot, VECTOR_L2_DISTANCE([1.0,0.0],[1.0,2.0]) AS dist, VECTOR_COSINE_SIMILARITY([1.0,0.0],[2.0,0.0]) AS cos
      ),
      "program_invalid",
    ),
    (
      "compat-26",
      (
        #|WITH records AS (SELECT 'a' AS id, 10 AS at, 1 AS kind UNION ALL SELECT 'b', 20, 2) FROM records AS e |> sequence(by: [], id: e.id, time: e.at, pattern: [{as: first, where: e.kind = 1}, {as: second, where: e.kind = 2}], within: 20, max_output_rows: 100) |> SELECT first_id, second_id
      ),
      "query_syntax_invalid",
    ),
    (
      "compat-28",
      (
        #|SELECT a.n AS l, b.m AS r FROM UNNEST([1,2]) AS a(n) CROSS JOIN UNNEST([3,4]) AS b(m) MAX_OUTPUT_ROWS 2
      ),
      "query_syntax_invalid",
    ),
    (
      "compat-30",
      (
        #|WITH r AS (SELECT 1 AS id, 10 AS v UNION ALL SELECT 2, 20 UNION ALL SELECT 3, 20) SELECT ARRAY_AGG(v) AS vals FROM r
      ),
      "query_syntax_invalid",
    ),
    (
      "compat-31",
      (
        #|WITH r AS (SELECT 1 AS id, 10 AS v UNION ALL SELECT 2, 20 UNION ALL SELECT 3, 20) SELECT ARRAY_AGG(v ORDER BY id) AS vals FROM r
      ),
      "program_invalid",
    ),
    (
      "compat-32",
      (
        #|WITH r AS (SELECT 1 AS id, 10 AS v UNION ALL SELECT 2, 20 UNION ALL SELECT 3, 20) SELECT id FROM r LIMIT 0
      ),
      "query_syntax_invalid",
    ),
    (
      "compat-33",
      (
        #|SELECT 1 AS x; SELECT 2 AS x
      ),
      "query_syntax_invalid",
    ),
    (
      "compat-34",
      (
        #|SELECT [1,'a'] AS vals
      ),
      "program_invalid",
    ),
    (
      "compat-36",
      (
        #|SELECT NO_SUCH_ACTQL_FUNCTION(1) AS n
      ),
      "implementation_limit",
    ),
    (
      "compat-39",
      (
        #|SELECT JSON_VALUE(PARSE_JSON('{"a":"ok"}'), '$.a') AS v
      ),
      "implementation_limit",
    ),
    (
      "compat-45",
      (
        #|SELECT obj.a AS v FROM (SELECT {a: 'ok'} AS obj)
      ),
      "query_syntax_invalid",
    ),
    (
      "compat-46",
      (
        #|WITH accounts AS (SELECT 'a' AS id,'Alice' AS name UNION ALL SELECT 'b','Bob'), refs AS (SELECT 'r1' AS id, 'a' AS from_id,'b' AS to_id), g AS (GRAPH (NODE TABLES (accounts AS Account KEY (id) LABEL Account PROPERTIES (name)) EDGE TABLES (refs AS Referred KEY (id) SOURCE KEY (from_id) REFERENCES Account DESTINATION KEY (to_id) REFERENCES Account LABEL Referred NO PROPERTIES))) FROM g |> node_rows() |> SELECT node_key |> ORDER BY node_key
      ),
      "query_expression_invalid",
    ),
  ]
}
