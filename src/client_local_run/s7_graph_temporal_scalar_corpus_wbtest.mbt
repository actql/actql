///|
test "S7 original compat-40 publishes and reads its named Result through Common memory" {
  let source_text =
    #|SELECT n FROM UNNEST(GENERATE_ARRAY(1,7,2)) n ORDER BY n
  let storage =
    #|[{"n":"1"},{"n":"3"},{"n":"5"},{"n":"7"}]
  let schema =
    #|{"n":{"nullable":false,"type":"int64"}}
  check_original_s7_named_publication(
    source_text,
    ["{\"n\":\"1\"}", "{\"n\":\"3\"}", "{\"n\":\"5\"}", "{\"n\":\"7\"}"],
    storage,
    ["n"],
    schema,
  )
}

///|
test "S7 original compat-41 publishes and reads its named Result through Common memory" {
  let source_text =
    #|SELECT DATE_DIFF(DATE '2026-01-03',DATE '2026-01-01',DAY) AS n
  let storage =
    #|[{"n":"2"}]
  let schema =
    #|{"n":{"nullable":false,"type":"int64"}}
  check_original_s7_named_publication(
    source_text,
    ["{\"n\":\"2\"}"],
    storage,
    ["n"],
    schema,
    unordered=true,
  )
}

///|
test "S7 original compat-42 publishes and reads its named Result through Common memory" {
  let source_text =
    #|SELECT REGEXP_EXTRACT('review-123','[0-9]+') AS m
  let storage =
    #|[{"m":"123"}]
  let schema =
    #|{"m":{"nullable":true,"type":"string"}}
  check_original_s7_named_publication(
    source_text,
    ["{\"m\":\"123\"}"],
    storage,
    ["m"],
    schema,
    unordered=true,
  )
}

///|
test "S7 original compat-44 publishes and reads its named Result through Common memory" {
  let source_text =
    #|WITH records AS (SELECT 1 AS id, 10 AS occurred_ms, 1 AS kind UNION ALL SELECT 2, 20, 2) FROM records AS e |> sequence(by: [], id: e.id, time: e.occurred_ms, pattern: [{as: first, where: e.kind = 1}, {as: second, where: e.kind = 2}], within: 20, max_output_rows: 100) |> SELECT first_id, second_id
  let storage =
    #|[{"first_id":1,"second_id":2}]
  let schema =
    #|{"first_id":{"nullable":false,"type":"number"},"second_id":{"nullable":false,"type":"number"}}
  check_original_s7_named_publication(
    source_text,
    ["{\"first_id\":1,\"second_id\":2}"],
    storage,
    ["first_id", "second_id"],
    schema,
    unordered=true,
  )
}

///|
test "S7 original compat-50 publishes and reads its named Result through Common memory" {
  let source_text =
    #|WITH n AS (SELECT 1 AS node_key, 7 AS p), g AS (GRAPH (NODE TABLES (n AS N KEY (node_key) LABEL Node PROPERTIES (p)))) FROM GRAPH g |> MATCH WALK (a:Node) |> SELECT a.p AS value
  let storage =
    #|[{"value":7}]
  let schema =
    #|{"value":{"nullable":false,"type":"number"}}
  check_original_s7_named_publication(
    source_text,
    ["{\"value\":7}"],
    storage,
    ["value"],
    schema,
    unordered=true,
  )
}

///|
test "S7 original compat-51 publishes and reads its named Result through Common memory" {
  let source_text =
    #|WITH n AS (SELECT 1 AS node_key, 7 AS p), g AS (GRAPH (NODE TABLES (n AS N KEY (node_key) LABEL Node PROPERTIES (p)))) FROM g |> node_rows() |> SELECT p,node_key
  let storage =
    #|[{"node_key":1,"p":7}]
  let schema =
    #|{"node_key":{"nullable":false,"type":"number"},"p":{"nullable":false,"type":"number"}}
  check_original_s7_named_publication(
    source_text,
    ["{\"p\":7,\"node_key\":1}"],
    storage,
    ["p", "node_key"],
    schema,
    unordered=true,
  )
}

///|
test "S7 original compat-52 publishes and reads its named Result through Common memory" {
  let source_text =
    #|WITH r AS (SELECT 1 AS id, 10 AS clock) FROM r |> to_events(id:id,time:clock) |> events() |> SELECT id,clock
  let storage =
    #|[{"clock":10,"id":1}]
  let schema =
    #|{"clock":{"nullable":false,"type":"number"},"id":{"nullable":false,"type":"number"}}
  check_original_s7_named_publication(
    source_text,
    ["{\"id\":1,\"clock\":10}"],
    storage,
    ["id", "clock"],
    schema,
    unordered=true,
  )
}

///|
test "S7 original compat-53 publishes and reads its named Result through Common memory" {
  let source_text =
    #|SELECT JSON_VALUE('{"a":"ok"}', '$.a') AS v
  let storage =
    #|[{"v":"ok"}]
  let schema =
    #|{"v":{"nullable":true,"type":"string"}}
  check_original_s7_named_publication(
    source_text,
    ["{\"v\":\"ok\"}"],
    storage,
    ["v"],
    schema,
    unordered=true,
  )
}

///|
test "S7 original compat-54 publishes and reads its named Result through Common memory" {
  let source_text =
    #|WITH p AS (SELECT 'x' AS id, 10 AS east, 20 AS west) FROM p |> UNPIVOT(v FOR side IN (east,west)) |> SELECT id,side,v |> ORDER BY side
  let storage =
    #|[{"id":"x","side":"east","v":10},{"id":"x","side":"west","v":20}]
  let schema =
    #|{"id":{"max_utf8_bytes":1,"nullable":false,"type":"string"},"side":{"nullable":false,"type":"string"},"v":{"nullable":false,"type":"number"}}
  check_original_s7_named_publication(
    source_text,
    [
      "{\"id\":\"x\",\"side\":\"east\",\"v\":10}", "{\"id\":\"x\",\"side\":\"west\",\"v\":20}",
    ],
    storage,
    ["id", "side", "v"],
    schema,
  )
}

///|
test "S7 original compat-55 publishes and reads its named Result through Common memory" {
  let source_text =
    #|SELECT DATE_ADD(DATE '2026-02-28', INTERVAL 1 DAY) AS d
  let storage =
    #|[{"d":"2026-03-01"}]
  let schema =
    #|{"d":{"nullable":false,"type":"date"}}
  check_original_s7_named_publication(
    source_text,
    ["{\"d\":\"2026-03-01\"}"],
    storage,
    ["d"],
    schema,
    unordered=true,
  )
}

///|
test "S7 original compat-56 publishes and reads its named Result through Common memory" {
  let source_text =
    #|SELECT FORMAT_TIMESTAMP('yyyy/MM/dd HH:mm:ss.SSS', TIMESTAMP '2026-01-02 03:04:05.123456+00') AS t
  let storage =
    #|[{"t":"2026/01/02 03:04:05.123"}]
  let schema =
    #|{"t":{"nullable":false,"type":"string"}}
  check_original_s7_named_publication(
    source_text,
    ["{\"t\":\"2026/01/02 03:04:05.123\"}"],
    storage,
    ["t"],
    schema,
    unordered=true,
  )
}

///|
test "S7 original compat-57 publishes and reads its named Result through Common memory" {
  let source_text =
    #|SELECT quantize(CAST('0.456' AS DECIMAL(8,3)),2) AS d
  let storage =
    #|[{"d":"0.46"}]
  let schema =
    #|{"d":{"nullable":false,"precision":38,"scale":2,"type":"decimal"}}
  check_original_s7_named_publication(
    source_text,
    ["{\"d\":\"0.46\"}"],
    storage,
    ["d"],
    schema,
    unordered=true,
  )
}

///|
test "S7 original compat-58 publishes and reads its named Result through Common memory" {
  let source_text =
    #|WITH r AS (SELECT 1 AS id, 10 AS v UNION ALL SELECT 2, 20 UNION ALL SELECT 3, 20) FROM r |> ASSERT UNIQUE BY (id) |> AGGREGATE STRING_AGG(CAST(id AS STRING), ',' ORDER BY id DESC) AS ids
  let storage =
    #|[{"ids":"3,2,1"}]
  let schema =
    #|{"ids":{"nullable":true,"type":"string"}}
  check_original_s7_named_publication(
    source_text,
    ["{\"ids\":\"3,2,1\"}"],
    storage,
    ["ids"],
    schema,
    unordered=true,
  )
}

///|
test "S7 original compat-59 publishes and reads its named Result through Common memory" {
  let source_text =
    #|WITH n AS (SELECT 1 AS id, 'Alice' AS name UNION ALL SELECT 2, 'Bob'), e AS (SELECT 1 AS id, 1 AS src, 2 AS dst), g AS (GRAPH (NODE TABLES (n AS N KEY (id) LABEL Person PROPERTIES (name)) EDGE TABLES (e AS E KEY (id) SOURCE KEY (src) REFERENCES N DESTINATION KEY (dst) REFERENCES N LABEL Knows NO PROPERTIES))) FROM GRAPH g |> MATCH WALK (a:Person)-[:Knows]->(b:Person) |> SELECT a.name AS source,b.name AS reached
  let storage =
    #|[{"reached":"Bob","source":"Alice"}]
  let schema =
    #|{"reached":{"max_utf8_bytes":5,"nullable":false,"type":"string"},"source":{"max_utf8_bytes":5,"nullable":false,"type":"string"}}
  check_original_s7_named_publication(
    source_text,
    ["{\"source\":\"Alice\",\"reached\":\"Bob\"}"],
    storage,
    ["source", "reached"],
    schema,
    unordered=true,
  )
}

///|
test "S7 original compat-60 publishes and reads its named Result through Common memory" {
  let source_text =
    #|WITH n AS (SELECT 1 AS id, 'Alice' AS name UNION ALL SELECT 2, 'Bob'), e AS (SELECT 1 AS id, 1 AS src, 2 AS dst), g AS (GRAPH (NODE TABLES (n AS N KEY (id) LABEL Person PROPERTIES (name)) EDGE TABLES (e AS E KEY (id) SOURCE KEY (src) REFERENCES N DESTINATION KEY (dst) REFERENCES N LABEL Knows NO PROPERTIES))) FROM GRAPH g |> MATCH (a:Person)-[:Knows]->(b:Person) |> SELECT a.name AS source,b.name AS reached
  let storage =
    #|[{"reached":"Bob","source":"Alice"}]
  let schema =
    #|{"reached":{"max_utf8_bytes":5,"nullable":false,"type":"string"},"source":{"max_utf8_bytes":5,"nullable":false,"type":"string"}}
  check_original_s7_named_publication(
    source_text,
    ["{\"source\":\"Alice\",\"reached\":\"Bob\"}"],
    storage,
    ["source", "reached"],
    schema,
    unordered=true,
  )
}

///|
test "S7 original compat-61 publishes and reads its named Result through Common memory" {
  let source_text =
    #|WITH r AS (SELECT 1 AS n, 'a' AS s UNION ALL SELECT 2, 'b' UNION ALL SELECT 3, 'c') SELECT STRING_AGG(s, ',' ORDER BY n DESC) AS letters FROM r
  let storage =
    #|[{"letters":"c,b,a"}]
  let schema =
    #|{"letters":{"nullable":true,"type":"string"}}
  check_original_s7_named_publication(
    source_text,
    ["{\"letters\":\"c,b,a\"}"],
    storage,
    ["letters"],
    schema,
    unordered=true,
  )
}

///|
test "S7 original compat-62 publishes and reads its named Result through Common memory" {
  let source_text =
    #|WITH r AS (SELECT 1 AS n, 'a' AS s UNION ALL SELECT 2, 'b' UNION ALL SELECT 3, 'c') FROM r |> ASSERT UNIQUE BY (n) |> AGGREGATE STRING_AGG(s, ',' ORDER BY n DESC) AS letters
  let storage =
    #|[{"letters":"c,b,a"}]
  let schema =
    #|{"letters":{"nullable":true,"type":"string"}}
  check_original_s7_named_publication(
    source_text,
    ["{\"letters\":\"c,b,a\"}"],
    storage,
    ["letters"],
    schema,
    unordered=true,
  )
}

///|
test "S7 original compat-63 publishes and reads its named Result through Common memory" {
  let source_text =
    #|WITH r AS (SELECT 1 AS id, 10 AS v UNION ALL SELECT 2, 20 UNION ALL SELECT 3, 20) FROM r |> EXTEND CAST(id AS STRING) AS s |> ASSERT UNIQUE BY (id) |> AGGREGATE STRING_AGG(s, ',' ORDER BY id DESC) AS ids
  let storage =
    #|[{"ids":"3,2,1"}]
  let schema =
    #|{"ids":{"nullable":true,"type":"string"}}
  check_original_s7_named_publication(
    source_text,
    ["{\"ids\":\"3,2,1\"}"],
    storage,
    ["ids"],
    schema,
    unordered=true,
  )
}

///|
test "S7 original compat-65 publishes and reads its named Result through Common memory" {
  let source_text =
    #|WITH r AS (SELECT 1 AS id, CAST('2026-01-02T00:00:00.000Z' AS TIMESTAMP) AS clock UNION ALL SELECT 2, CAST('2026-01-02T00:00:07.000Z' AS TIMESTAMP)) FROM r |> row_window(time:clock,kind:'fixed',size:'5s') |> SELECT id,window_start,window_end |> ORDER BY id
  let storage =
    #|[{"id":1,"window_end":1767312005000,"window_start":1767312000000},{"id":2,"window_end":1767312010000,"window_start":1767312005000}]
  let schema =
    #|{"id":{"nullable":false,"type":"number"},"window_end":{"nullable":false,"type":"number"},"window_start":{"nullable":false,"type":"number"}}
  check_original_s7_named_publication(
    source_text,
    [
      "{\"id\":1,\"window_start\":1767312000000,\"window_end\":1767312005000}", "{\"id\":2,\"window_start\":1767312005000,\"window_end\":1767312010000}",
    ],
    storage,
    ["id", "window_start", "window_end"],
    schema,
  )
}

///|
test "S7 original compat-66 publishes and reads its named Result through Common memory" {
  let source_text =
    #|WITH r AS (SELECT 1 AS id, CAST('2026-01-02T00:00:00.000Z' AS TIMESTAMP) AS clock UNION ALL SELECT 2, CAST('2026-01-02T00:00:07.000Z' AS TIMESTAMP)) FROM r AS a |> to_events(id:a.id,time:a.clock) |> watermark_events(watermark_ms:1767312001000,policy:'drop') |> events() |> SELECT id
  let storage =
    #|[{"id":2}]
  let schema =
    #|{"id":{"nullable":false,"type":"number"}}
  check_original_s7_named_publication(
    source_text,
    ["{\"id\":2}"],
    storage,
    ["id"],
    schema,
    unordered=true,
  )
}

///|
test "S7 original compat-67 publishes and reads its named Result through Common memory" {
  let source_text =
    #|WITH nodes AS (SELECT 1 AS node_key, 7 AS p UNION ALL SELECT 2, 8), edges AS (SELECT 1 AS edge_key, 1 AS from_key, 2 AS to_key), g AS (GRAPH (NODE TABLES (nodes AS N KEY (node_key) LABEL Person PROPERTIES (p)) EDGE TABLES (edges AS E KEY (edge_key) SOURCE KEY (from_key) REFERENCES N DESTINATION KEY (to_key) REFERENCES N LABEL Knows NO PROPERTIES))) FROM GRAPH g |> MATCH WALK (a:Person)-[:Knows]->(b:Person) |> SELECT a.p AS source,b.p AS reached
  let storage =
    #|[{"reached":8,"source":7}]
  let schema =
    #|{"reached":{"nullable":false,"type":"number"},"source":{"nullable":false,"type":"number"}}
  check_original_s7_named_publication(
    source_text,
    ["{\"source\":7,\"reached\":8}"],
    storage,
    ["source", "reached"],
    schema,
    unordered=true,
  )
}

///|
test "S7 original compat-68 publishes and reads its named Result through Common memory" {
  let source_text =
    #|WITH nodes AS (SELECT 1 AS node_key, 7 AS p UNION ALL SELECT 2, 8), edges AS (SELECT 1 AS edge_key, 1 AS from_key, 2 AS to_key), g AS (GRAPH (NODE TABLES (nodes AS N KEY (node_key) LABEL Person PROPERTIES (p)) EDGE TABLES (edges AS E KEY (edge_key) SOURCE KEY (from_key) REFERENCES N DESTINATION KEY (to_key) REFERENCES N LABEL Knows NO PROPERTIES))) FROM GRAPH g |> MATCH x = ACYCLIC (:Person)-[:Knows]->(:Person) |> SELECT PATH_LENGTH(x) AS depth
  let storage =
    #|[{"depth":1}]
  let schema =
    #|{"depth":{"nullable":false,"type":"number"}}
  check_original_s7_named_publication(
    source_text,
    ["{\"depth\":1}"],
    storage,
    ["depth"],
    schema,
    unordered=true,
  )
}

///|
test "S7 original compat-69 publishes and reads its named Result through Common memory" {
  let source_text =
    #|WITH nodes AS (SELECT 1 AS node_key, 7 AS p UNION ALL SELECT 2, 8), edges AS (SELECT 1 AS edge_key, 1 AS from_key, 2 AS to_key), g AS (GRAPH (NODE TABLES (nodes AS N KEY (node_key) LABEL Person PROPERTIES (p)) EDGE TABLES (edges AS E KEY (edge_key) SOURCE KEY (from_key) REFERENCES N DESTINATION KEY (to_key) REFERENCES N LABEL Knows NO PROPERTIES))) FROM GRAPH g |> MATCH WALK (a:Person) |> SELECT a.p AS v |> ORDER BY v
  let storage =
    #|[{"v":7},{"v":8}]
  let schema =
    #|{"v":{"nullable":false,"type":"number"}}
  check_original_s7_named_publication(
    source_text,
    ["{\"v\":7}", "{\"v\":8}"],
    storage,
    ["v"],
    schema,
  )
}

///|
test "S7 original compat-70 publishes and reads its named Result through Common memory" {
  let source_text =
    #|WITH r AS (SELECT 1 AS id, CAST('2026-01-02T00:00:00.000Z' AS TIMESTAMP) AS clock UNION ALL SELECT 2, CAST('2026-01-02T00:00:07.000Z' AS TIMESTAMP)) FROM r |> row_window(time:clock,kind:'fixed',size:'5s') |> SELECT id,window_start,window_end |> ORDER BY id
  let storage =
    #|[{"id":1,"window_end":1767312005000,"window_start":1767312000000},{"id":2,"window_end":1767312010000,"window_start":1767312005000}]
  let schema =
    #|{"id":{"nullable":false,"type":"number"},"window_end":{"nullable":false,"type":"number"},"window_start":{"nullable":false,"type":"number"}}
  check_original_s7_named_publication(
    source_text,
    [
      "{\"id\":1,\"window_start\":1767312000000,\"window_end\":1767312005000}", "{\"id\":2,\"window_start\":1767312005000,\"window_end\":1767312010000}",
    ],
    storage,
    ["id", "window_start", "window_end"],
    schema,
  )
}

///|
test "S7 original compat-71 publishes and reads its named Result through Common memory" {
  let source_text =
    #|WITH r AS (SELECT 1 AS id, CAST('2026-01-02T00:00:00.000Z' AS TIMESTAMP) AS clock UNION ALL SELECT 2, CAST('2026-01-02T00:00:07.000Z' AS TIMESTAMP)) FROM r |> row_window(time:clock,kind:'sliding',size:'5s',step:'2s') |> WHERE id=2 |> SELECT window_start |> ORDER BY window_start
  let storage =
    #|[{"window_start":1767312004000},{"window_start":1767312006000}]
  let schema =
    #|{"window_start":{"nullable":false,"type":"number"}}
  check_original_s7_named_publication(
    source_text,
    ["{\"window_start\":1767312004000}", "{\"window_start\":1767312006000}"],
    storage,
    ["window_start"],
    schema,
  )
}

///|
test "S7 original compat-24 publishes and reads its named Result through Common memory" {
  let source_text =
    #|WITH accounts AS (SELECT 'a' AS id,'Alice' AS name UNION ALL SELECT 'b','Bob'), refs AS (SELECT 'r1' AS id, 'a' AS from_id,'b' AS to_id), g AS (GRAPH (NODE TABLES (accounts AS Account KEY (id) LABEL Account PROPERTIES (name)) EDGE TABLES (refs AS Referred KEY (id) SOURCE KEY (from_id) REFERENCES Account DESTINATION KEY (to_id) REFERENCES Account LABEL Referred NO PROPERTIES))) FROM g |> MATCH (a:Account)-[:Referred]->(b:Account) |> SELECT a.name,b.name AS referred
  let storage =
    #|[{"name":"Alice","referred":"Bob"}]
  let schema =
    #|{"name":{"max_utf8_bytes":5,"nullable":false,"type":"string"},"referred":{"max_utf8_bytes":5,"nullable":false,"type":"string"}}
  check_original_s7_named_publication(
    source_text,
    ["{\"name\":\"Alice\",\"referred\":\"Bob\"}"],
    storage,
    ["name", "referred"],
    schema,
    unordered=true,
  )
}

///|
test "S7 original compat-49 publishes and reads its named Result through Common memory" {
  let source_text =
    #|WITH times AS (time_series(start:'2026-01-01T00:00:00.000Z',end:'2026-01-01T00:00:02.000Z',step:1000)) FROM times |> SELECT time
  let storage =
    #|[{"time":"2026-01-01T00:00:00.000Z"},{"time":"2026-01-01T00:00:01.000Z"}]
  let schema =
    #|{"time":{"nullable":false,"type":"timestamp"}}
  check_original_s7_named_publication(
    source_text,
    [
      "{\"time\":\"2026-01-01T00:00:00.000Z\"}", "{\"time\":\"2026-01-01T00:00:01.000Z\"}",
    ],
    storage,
    ["time"],
    schema,
    unordered=true,
  )
}
