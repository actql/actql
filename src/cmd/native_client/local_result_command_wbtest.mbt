///|
fn result_command_child(argv : Array[String]) -> @argparse.Matches raise {
  guard command().parse(argv=argv[:], env=Map([])).subcommand
    is Some(("result", child)) else {
    fail("missing Result command")
  }
  child
}

///|
test "public Result selects the original Run ID without file or attempt substitution" {
  let child = result_command_child([
    "result", "original-run", "--result", "answer",
  ])
  assert_eq(required(child, "run"), "original-run")
  assert_eq(optional(child, "result"), Some("answer"))
  for
    name in [
      "ref-file", "submission-ref-file", "attempt-id", "purpose", "max-output-bytes",
    ] {
    assert_eq(optional(child, name), None)
  }
  assert_eq(local_result_format(child), "jsonl")
  assert_true(local_product_operation("result"))
}

///|
async test "Remote Result requires an endpoint before opening connection files" {
  let parsed = command().parse(
    argv=[
      "--mode", "remote", "--connection-file", "absent-connection.json", "--token-file",
      "absent-token", "result", "original-run",
    ],
    env=Map([]),
  )
  let reason = execute(parsed) catch { ClientStop(message) => message }
  assert_eq(reason, "missing or repeated option --endpoint")
}

///|
test "Result defaults use exactly one committed name and preserve explicit names" {
  assert_eq(local_result_name("[\"answer\"]", None), "answer")
  assert_eq(local_result_name("[\"a\",\"b\"]", Some("b")), "b")
  assert_eq(local_result_names("[\"a\",\"b\"]", [Some("b"), Some("a")]), [
    "b", "a",
  ])
  for wire in ["[]", "[\"a\",\"b\"]"] {
    let reason = local_result_name(wire, None) catch {
      ClientStop(message) => message
    }
    assert_eq(reason, "LocalResultNameRequired")
  }
  let missing = local_result_name("[\"answer\"]", Some("other")) catch {
    ClientStop(message) => message
  }
  assert_eq(missing, "LocalResultNotDeclared")
}

///|
test "Result inventory refuses malformed duplicate and overlong names" {
  for
    wire in [
      "{}",
      "[1]",
      "[\"\"]",
      "[\"answer\",\"answer\"]",
      "[\"" + "x".repeat(129) + "\"]",
    ] {
    let reason = local_result_name(wire, None) catch {
      ClientStop(message) => message
    }
    assert_eq(reason, "LocalResultInventoryUnavailable")
  }
  assert_eq(
    local_result_name("[\"" + "x".repeat(128) + "\"]", None),
    "x".repeat(128),
  )
}

///|
test "Result format is presentation only and unsupported delivery adapters are not ignored" {
  for format in ["json", "jsonl", "csv"] {
    let child = result_command_child([
      "result", "original-run", "--format", format,
    ])
    assert_eq(local_result_format(child), format)
    local_result_stdout_only(child)
  }
  let invalid = result_command_child([
    "result", "original-run", "--format", "JSON",
  ])
  let reason = local_result_format(invalid) catch {
    ClientStop(message) => message
  }
  assert_eq(reason, "InvalidLocalReadSelection")
  for name in ["output", "deliver", "receipt"] {
    let child = result_command_child([
      "result",
      "original-run",
      "--" + name,
      "explicit-target",
    ])
    let reason = try {
      local_result_stdout_only(child)
      "unexpected success"
    } catch {
      ClientStop(message) => message
    }
    assert_eq(reason, "LocalResultFileDeliveryUnavailable")
  }
  let child = result_command_child(["result", "original-run", "--json"])
  let reason = try {
    local_result_stdout_only(child)
    "unexpected success"
  } catch {
    ClientStop(message) => message
  }
  assert_eq(reason, "LocalResultJsonEnvelopeUnavailable")
}

///|
test "legacy read retains its explicit original file and delivery selection" {
  guard command().parse(
      argv=[
        "read", "--ref-file", "original.json", "--submission-ref-file", "submission.json",
        "--purpose", "inspection", "--format", "jsonl", "--max-output-bytes", "4096",
        "--result-name", "answer", "--attempt-id", "original-attempt",
      ],
      env=Map([]),
    ).subcommand
    is Some(("read", child)) else {
    fail("legacy read lost")
  }
  for
    (name, value) in [
      ("ref-file", "original.json"),
      ("submission-ref-file", "submission.json"),
      ("purpose", "inspection"),
      ("format", "jsonl"),
      ("max-output-bytes", "4096"),
      ("result-name", "answer"),
      ("attempt-id", "original-attempt"),
    ] {
    assert_eq(required(child, name), value)
  }
}

///|
fn result_command_store(name : String) -> @local_store.Store raise {
  let selected = match @env.get_env_var("ACTQL_TEST_NATIVE_STORE_ROOT") {
    Some(root) => Some(root)
    None => @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT")
  }
  let base = request_lookup_some(selected, "result.Store.root")
  let parent = request_lookup_ok(
    @local_filesystem.open_private_root(base),
    "result.Store.parent",
  )
  request_lookup_ok(parent.create_directory(name), "result.Store.directory")
  |> ignore
  request_lookup_ok(parent.close(), "result.Store.parent.close")
  let library = request_lookup_ok(
    @local_sqlite.load_library(
      request_lookup_some(
        @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY"),
        "result.Store.library",
      ),
    ),
    "result.Store.load",
  )
  request_lookup_ok(
    @local_store.open_store(
      library,
      base + "/" + name,
      "sha256:" + "c".repeat(64),
      65536L,
      8L,
      131072L,
    ),
    "result.Store.open",
  )
}

///|
test "Result close boundary closes only its original and waits for confirmed cleanup" {
  let store = result_command_store("result-store-success")
  let other = result_command_store("result-store-independent")
  assert_true(store.capacity_usage() is Ok(_))
  local_result_store_close(store, "original-attempt")
  assert_true(store.capacity_usage() is Err(@local_store.Closed))
  assert_true(other.capacity_usage() is Ok(_))
  assert_true(other.close() is Ok(true))
}

///|
test "Result preparation refusal retains the original reason after the same close ACK" {
  let store = result_command_store("result-store-refusal")
  let reason = try {
    errdefer local_result_store_close(store, "original-attempt")
    stop("OriginalPolicyRefused")
  } catch {
    ClientStop(message) => message
  }
  assert_eq(reason, "OriginalPolicyRefused")
  assert_true(store.capacity_usage() is Err(@local_store.Closed))
}

///|
test "Result close boundary cannot turn a pending original Writer into a reply" {
  let store = result_command_store("result-store-pending")
  let request = @test_payload.prepare_publication_payload_request(
    "sha256:" + "c".repeat(64),
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "sha256:" + "d".repeat(64),
    "sha256:" + "e".repeat(64),
    "sha256:" + "f".repeat(64),
    "sha256:" + "1".repeat(64),
    "sha256:" + "2".repeat(64),
    16L,
    1L,
  ).unwrap()
  let writer = request_lookup_ok(store.begin_payload(request), "result.writer")
  let reason = try {
    local_result_store_close(store, "original-attempt")
    "must not escape"
  } catch {
    ClientStop(message) => message
  }
  assert_eq(reason, "LocalReadStoreCleanupPending attempt-id=original-attempt")
  // The same original Writer remains usable/owned, not replaced or discarded.
  writer.append(b"held").unwrap()
  writer.cancel().unwrap()
  assert_true(store.close() is Ok(true))
}

///|
test "main output bypasses buffered replies only for actual Local payload routes" {
  let local_result = command().parse(
    argv=["--mode", "local", "result", "original-run"],
    env=Map([]),
  )
  assert_true(local_payload_already_streamed(local_result))
  let local_read = command().parse(
    argv=[
      "--mode", "local", "read", "--ref-file", "original.json", "--result-name",
      "answer", "--attempt-id", "original-attempt",
    ],
    env=Map([]),
  )
  assert_true(local_payload_already_streamed(local_read))
  assert_false(local_command_preparation_selected(local_read))
  assert_true(
    local_command_preparation_selected(
      local_read,
      retained_stream_selected=true,
    ),
  )
  assert_false(
    local_command_preparation_operation_selected(
      local_read,
      "read",
      false,
      retained_stream_selected=true,
    ),
  )
  assert_true(
    local_command_preparation_operation_selected(
      local_read,
      "read",
      true,
      retained_stream_selected=true,
    ),
  )
  let remote_read = command().parse(
    argv=[
      "read", "--ref-file", "original.json", "--result-name", "answer", "--attempt-id",
      "original-attempt",
    ],
    env=Map([]),
  )
  assert_false(local_payload_already_streamed(remote_read))
  assert_false(
    local_command_preparation_selected(
      remote_read,
      retained_stream_selected=true,
    ),
  )
  assert_false(
    local_command_preparation_operation_selected(
      remote_read,
      "read",
      true,
      retained_stream_selected=true,
    ),
  )
  let local_status = command().parse(
    argv=["--mode", "local", "status", "original-run"],
    env=Map([]),
  )
  assert_false(local_payload_already_streamed(local_status))
  let local_grant = command().parse(
    argv=[
      "--mode", "local", "lookup-preparation-grant", "--grant-ref-file", "grant.json",
      "--operation-cid", "sha256:original", "--issuer-file", "issuer.json",
    ],
    env=Map([]),
  )
  assert_false(local_payload_already_streamed(local_grant))
  assert_false(local_command_preparation_selected(local_grant))
  assert_true(
    local_command_preparation_selected(
      local_grant,
      retained_stream_selected=true,
    ),
  )
  assert_true(
    local_command_preparation_operation_selected(
      local_grant,
      "lookup-preparation-grant",
      false,
      retained_stream_selected=true,
    ),
  )
  let local_raw = command().parse(
    argv=[
      "--mode", "local", "lookup-preparation-raw", "--submission-ref-file", "submission.json",
      "--ref-file", "run.json", "--grant-ref-file", "grant.json", "--operation-cid",
      "sha256:original", "--use-id", "original-use",
    ],
    env=Map([]),
  )
  assert_false(local_payload_already_streamed(local_raw))
  assert_false(local_command_preparation_selected(local_raw))
  assert_true(
    local_command_preparation_selected(local_raw, retained_stream_selected=true),
  )
  assert_true(
    local_command_preparation_operation_selected(
      local_raw,
      "lookup-preparation-raw",
      false,
      retained_stream_selected=true,
    ),
  )
}

///|
// Only this original Store's ACK settles its cleanup. Keep the call directly
// around work so no additional callback holds decoded material through close.
fn local_result_store_close(
  store : @local_store.Store,
  attempt_id : String,
) -> Unit raise ClientStop {
  if !(store.close() is Ok(true)) {
    stop("LocalReadStoreCleanupPending attempt-id=" + attempt_id)
  }
}

///|
test "table output funds the exact displayed bytes and refuses one byte short before printing" {
  let schema = @publication.prepare_result_material_schema(
    "{\"n\":{\"type\":\"number\",\"nullable\":false}}",
    ["n"],
    1024,
    128,
    32,
    1,
  ).unwrap()
  let row = @publication.admit_result_material_row(schema, "{\"n\":42}").unwrap()
  let rows = Array::make(1001, row)
  let expected = "n\n--\n" + "42\n".repeat(1001)
  let charges : Array[Int64] = []
  let reserve = bytes => {
    charges.push(bytes)
    true
  }
  assert_eq(
    @publication.render_result_material_table(
      schema,
      rows,
      rows.length(),
      expected.length() - 1,
      reserve_output=reserve,
    ),
    Err(MaterialOutputLimit),
  )
  assert_true(charges.is_empty())
  assert_eq(
    @publication.render_result_material_table(
      schema,
      rows,
      rows.length(),
      expected.length(),
      reserve_output=reserve,
    ),
    Ok(expected),
  )
  assert_eq(charges, [expected.length().to_int64()])
  assert_eq(
    @publication.render_result_material_table(schema, [], 0, 4, reserve_output=_ => {
      false
    }),
    Err(MaterialOutputLimit),
  )
}
