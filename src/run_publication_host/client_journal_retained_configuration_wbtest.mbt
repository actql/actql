///|
test "selected configuration groups fund every original before comparing and stop at the first refusal" {
  let files = [("one", b"a"), ("two", b"b"), ("three", b"c"), ("four", b"d")]
  for refuse in [0, 1, 2] {
    let calls : Array[String] = []
    let compare = fn(
      _store : Unit,
      guards : FixedArray[ClientJournalPhysicalExactRow],
    ) {
      for guard_row in guards {
        if guard_row.namespace_name != "client_local_settings" ||
          guard_row.row.revision != 0L {
          return Err("wrong selector")
        }
        calls.push(guard_row.row.key)
        calls.push(guard_row.row.body.length().to_string())
      }
      Ok(refuse != 1)
    }
    let result = check_client_journal_retained_configuration(
      Some(compare),
      (),
      files,
      Some(b"original"),
      files.length(),
      3,
      (original, index) => {
        let selected = original[index]
        calls.push("select:" + selected.0)
        selected
      },
      (_, positions) => {
        calls.push("fund:" + positions.to_string())
        if refuse == 2 {
          Err("short")
        } else {
          Ok(())
        }
      },
      "changed",
    )
    match refuse {
      1 => {
        assert_eq(result, Err("changed"))
        assert_eq(calls, [
          "fund:3", "select:one", "select:two", "manifest", "8", "file:one", "1",
          "file:two", "1",
        ])
      }
      2 => {
        assert_eq(result, Err("short"))
        assert_eq(calls, ["fund:3"])
      }
      _ => {
        assert_true(result is Ok(_))
        assert_eq(calls, [
          "fund:3", "select:one", "select:two", "manifest", "8", "file:one", "1",
          "file:two", "1", "fund:2", "select:three", "select:four", "file:three",
          "1", "file:four", "1",
        ])
      }
    }
  }
}

///|
test "configuration without a manifest groups only the selected files" {
  let files = [("first", b"a"), ("second", b"b")]
  for count in [0, 2] {
    let positions : Array[Int32] = []
    let keys : Array[String] = []
    let checked = check_client_journal_retained_configuration(
      Some((_, guards) => {
        for row in guards {
          keys.push(row.row.key)
          if row.row.revision != 0L {
            return Err("wrong revision")
          }
        }
        Ok(true)
      }),
      (),
      files,
      None,
      count,
      32,
      (selected, index) => selected[index],
      (_, size) => {
        positions.push(size)
        Ok(())
      },
      "changed",
    )
    assert_true(checked is Ok(_))
    if count == 0 {
      assert_true(positions.is_empty())
      assert_true(keys.is_empty())
    } else {
      assert_eq(positions, [2])
      assert_eq(keys, ["file:first", "file:second"])
    }
  }
}
