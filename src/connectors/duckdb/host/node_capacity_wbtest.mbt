///|
test "DuckDB capacity keeps the database and unbatched scratch separate" {
  assert_eq(
    duckdb_node_capacity_quote(1000L, 10L, 2L, 3L, 4L, 5L, 0L, 0L, 0L, 0L),
    [2404L, 3404L],
  )
  assert_eq(
    duckdb_node_capacity_quote(1000L, 10L, 3L, 3L, 4L, 5L, 0L, 0L, 0L, 0L),
    [2660L, 3660L],
  )
  for (rows, bytes) in [(0L, 0L), (0L, 1024L), (16L, 0L)] {
    assert_eq(
      duckdb_node_capacity_quote(
        1000L, 1000000L, 10000L, 3L, 4L, 5L, rows, bytes, 0L, 0L,
      ),
      [10561812L, 10562812L],
    )
  }
}

///|
test "DuckDB capacity quotes the selected frame alongside a pinned vector" {
  assert_eq(
    duckdb_node_capacity_quote(1000L, 10L, 2L, 3L, 4L, 5L, 2L, 10L, 0L, 0L),
    [1575508L, 1576508L],
  )
  for (transfer, cells) in [(10000000L, 100000L), (100000000L, 1000000L)] {
    assert_eq(
      duckdb_node_capacity_quote(
        134217728L, transfer, cells, 100L, 100L, 10000L, 100L, 100000L, 0L, 0L,
      ),
      [58280000L, 192497728L],
    )
  }
  for (bytes, scratch) in [(1024L, 1619732L), (1025L, 1619764L)] {
    assert_eq(
      duckdb_node_capacity_quote(
        1000L, 1000000L, 10000L, 3L, 4L, 5L, 16L, bytes, 0L, 0L,
      ),
      [scratch, scratch + 1000L],
    )
  }
  assert_eq(
    duckdb_node_capacity_quote(
      134217728L, 10000000L, 100000L, 20L, 100L, 10000L, 128L, 1000000L, 10000000L,
      256000L,
    ),
    [80296000L, 214513728L],
  )
}

///|
test "DuckDB capacity keeps Int64 precision and rejects one byte beyond it" {
  assert_eq(
    duckdb_node_capacity_quote(
      1000L, 9007199254740991L, 2L, 3L, 4L, 5L, 0L, 0L, 0L, 0L,
    ),
    [72057594037930252L, 72057594037931252L],
  )
  assert_eq(
    duckdb_node_capacity_quote(
      1048799L, 10L, 0L, 17583600302079L, 0L, 0L, 1L, 1L, 0L, 0L,
    ),
    [9223372036853727008L, 9223372036854775807L],
  )
  assert_eq(
    duckdb_node_capacity_quote(
      1048800L, 10L, 0L, 17583600302079L, 0L, 0L, 1L, 1L, 0L, 0L,
    ),
    [],
  )
}
