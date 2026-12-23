///|
extern "js" fn original_node_http_header_bound() -> Int32 =
  #|() => process.getBuiltinModule('node:http').maxHeaderSize

///|
test "GitHub Source backs initial requests then grows only actual native response geometry" {
  let initial = github_source_read_construction_capacity(
    4000000,
    400000,
    32,
    100,
    10,
    100,
    0,
    original_node_http_header_bound(),
  ).unwrap()
  let small = github_source_read_construction_capacity(
    4000000,
    400000,
    32,
    100,
    10,
    100,
    512,
    original_node_http_header_bound(),
  ).unwrap()
  let full = github_source_read_construction_capacity(
    4000000,
    400000,
    32,
    100,
    10,
    100,
    4000000,
    original_node_http_header_bound(),
  ).unwrap()
  assert_true(@execution.execution_capacity_retained_bytes(initial) > 0L)
  assert_true(
    @execution.execution_capacity_retained_bytes(small) >
    @execution.execution_capacity_retained_bytes(initial),
  )
  assert_true(
    @execution.execution_capacity_execution_bytes(small) >
    @execution.execution_capacity_retained_bytes(small),
  )
  assert_true(
    @execution.execution_capacity_execution_bytes(full) >
    @execution.execution_capacity_execution_bytes(small),
  )
  assert_true(
    github_source_read_construction_capacity(
      4000000,
      400000,
      32,
      100,
      10,
      100,
      4000001,
      original_node_http_header_bound(),
    )
    is None,
  )
  assert_true(
    github_source_read_construction_capacity(
      4000000,
      400000,
      32,
      100,
      10,
      100,
      -1,
      original_node_http_header_bound(),
    )
    is None,
  )
  assert_true(
    github_source_read_construction_capacity(
      4000000,
      400000,
      32,
      100,
      0,
      100,
      1,
      original_node_http_header_bound(),
    )
    is None,
  )
  assert_true(
    github_source_read_construction_capacity(
      2147483647,
      2147483647,
      32,
      2147483647,
      2147483647,
      2147483647,
      2147483647,
      original_node_http_header_bound(),
    )
    is None,
  )
}

///|
test "GitHub Source quotes outer cursor history and bounded failure aliases" {
  let response_bytes = 512
  let quote = github_source_read_prefix_construction_capacity(
    4000000, 400000, 32, 100, 10, 100, response_bytes, 16384, 10, 5120L, 4608L, response_bytes,
  ).unwrap()
  // The exact 10-response quote still funds the cursor-history wrapper and
  // two escape entries: 24 + 2 * (4H11R13W), or 536 bytes on both axes.
  // Up to two 100-subject pages coexist, each with one word per comment flag.
  let subject_comment_flags_bytes = 2L * 100L * 8L
  assert_eq(
    @execution.execution_capacity_retained_bytes(quote),
    13087904L + subject_comment_flags_bytes,
  )
  // Only the current response's indexed nodes own a path-depth word. The
  // response byte count bounds those nodes and the shared tariff is 8B/word.
  let indexed_depth_bytes = 8L * response_bytes.to_int64()
  assert_eq(
    @execution.execution_capacity_execution_bytes(quote),
    53123156L + subject_comment_flags_bytes + indexed_depth_bytes,
  )
}

///|
test "GitHub Source prefix quotes retained occurrences without constructing future pages" {
  let quote = (responses, bytes) => {
    github_source_read_prefix_construction_capacity(
      4000000,
      400000,
      32,
      100,
      10,
      100,
      bytes,
      original_node_http_header_bound(),
      responses,
      responses.to_int64() * bytes.to_int64(),
      Int32::max(0, responses - 1).to_int64() * bytes.to_int64(),
      bytes,
    ).unwrap()
  }
  let initial = quote(0, 0)
  let first = quote(1, 1153)
  let second = quote(2, 1153)
  let all = quote(10, 1153)
  assert_true(
    @execution.execution_capacity_retained_bytes(first) >
    @execution.execution_capacity_retained_bytes(initial),
  )
  assert_true(
    @execution.execution_capacity_retained_bytes(second) >
    @execution.execution_capacity_retained_bytes(first),
  )
  assert_true(
    @execution.execution_capacity_execution_bytes(second) >
    @execution.execution_capacity_execution_bytes(first),
  )
  assert_true(
    @execution.execution_capacity_execution_bytes(first) <
    @execution.execution_capacity_execution_bytes(all),
  )
  let original = github_source_read_construction_capacity(
    4000000,
    400000,
    32,
    100,
    10,
    100,
    1153,
    original_node_http_header_bound(),
  ).unwrap()
  assert_eq(
    @execution.execution_capacity_retained_bytes(all),
    @execution.execution_capacity_retained_bytes(original),
  )
  assert_eq(
    @execution.execution_capacity_execution_bytes(all),
    @execution.execution_capacity_execution_bytes(original),
  )
  for count in [-1, 11] {
    assert_true(
      github_source_read_prefix_construction_capacity(
        4000000,
        400000,
        32,
        100,
        10,
        100,
        1153,
        original_node_http_header_bound(),
        count,
        1153L,
        0L,
        1153,
      )
      is None,
    )
  }
  assert_true(
    github_source_read_prefix_construction_capacity(
      4000000,
      400000,
      32,
      100,
      10,
      100,
      1153,
      original_node_http_header_bound(),
      0,
      0L,
      0L,
      0,
    )
    is None,
  )
}

///|
test "GitHub first full row page does not quote two pages or a byte per label object" {
  let page = github_source_read_prefix_construction_capacity(
    4000000,
    400000,
    32,
    100,
    10,
    100,
    47562,
    original_node_http_header_bound(),
    1,
    47562L,
    0L,
    47562,
  ).unwrap()
  assert_true(@execution.execution_capacity_execution_bytes(page) < 536870912L)
  let next = github_source_read_prefix_construction_capacity(
    4000000,
    400000,
    32,
    100,
    10,
    100,
    47562,
    original_node_http_header_bound(),
    2,
    95124L,
    47562L,
    47562,
  ).unwrap()
  assert_true(
    @execution.execution_capacity_retained_bytes(next) >
    @execution.execution_capacity_retained_bytes(page),
  )
}

///|
test "GitHub Source quotes the actual retained bytes of uneven responses" {
  let quote = (responses, retained, previous, current) => {
    github_source_read_prefix_construction_capacity(
      4000000,
      400000,
      32,
      100,
      10,
      100,
      32768,
      original_node_http_header_bound(),
      responses,
      retained,
      previous,
      current,
    )
  }
  let first = quote(1, 32768L, 0L, 32768).unwrap()
  let equal = quote(3, 98304L, 65536L, 32768).unwrap()
  let uneven = quote(3, 38912L, 34816L, 4096).unwrap()
  assert_true(
    @execution.execution_capacity_retained_bytes(first) <
    @execution.execution_capacity_retained_bytes(uneven),
  )
  assert_true(
    @execution.execution_capacity_retained_bytes(uneven) <
    @execution.execution_capacity_retained_bytes(equal),
  )
  assert_true(
    @execution.execution_capacity_execution_bytes(first) <
    @execution.execution_capacity_execution_bytes(uneven),
  )
  assert_true(
    @execution.execution_capacity_execution_bytes(uneven) <
    @execution.execution_capacity_execution_bytes(equal),
  )
  for invalid in [-1L, 32767L, 38911L, 98305L] {
    assert_true(quote(3, invalid, 34816L, 4096) is None)
  }
  assert_true(quote(3, 38912L, -1L, 4096) is None)
  assert_true(quote(3, 38912L, 34816L, -1) is None)
}

///|
test "GitHub Source request quantity covers original escaped node cursor and all fixed document families" {
  let node = "\u{1}".repeat(256)
  let cursor = "\u{2}".repeat(1024)
  let issue = @catalog.issues_request(node, 100, Some(cursor), {
    state: "all",
    labels: [],
    since: None,
  }).unwrap()
  let pull = @catalog.pull_requests_request(node, 100, Some(cursor), {
    state: "all",
    labels: [],
  }).unwrap()
  let comment = @catalog.issue_comments_request(
    {
      node_id: node,
      number: 1L,
      native_type: "PullRequest",
      has_comments: true,
      updated_at: "",
      repository: { node_id: node, database_id: 1L, name_with_owner: "o/r", },
    },
    100,
    Some(cursor),
  ).unwrap()
  let subjects = @catalog.issue_comment_subjects_request(
    node,
    "PullRequest",
    100,
    Some(cursor),
  ).unwrap()
  let quoted = github_read_request_inventory().unwrap()
  for body in [issue, pull, comment, subjects] {
    assert_true(quoted.owned_utf16_units >= body.length().to_int64())
  }
  assert_true(
    @catalog.source_read_query_units() >= @catalog.issues_query.length(),
  )
  assert_true(
    @catalog.source_read_query_units() >= @catalog.pull_requests_query.length(),
  )
}
