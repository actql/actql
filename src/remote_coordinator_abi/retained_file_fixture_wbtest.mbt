///|
extern "js" fn retained_fixture_directory() -> String =
  #| () => {
  #|   const fs = process.getBuiltinModule('node:fs');
  #|   const path = process.getBuiltinModule('node:path');
  #|   return fs.mkdtempSync(path.join(process.getBuiltinModule('node:os').tmpdir(), 'actql-transfer-retained-'));
  #| }

///|
extern "js" fn remove_retained_fixture_directory(path : String) -> Unit =
  #| path => process.getBuiltinModule('node:fs').rmdirSync(path)

///|
test "retained file fixture inherits the exact byte and reader boundaries from Common" {
  let path = retained_fixture_directory()
  defer remove_retained_fixture_directory(path)
  let root = coordinator_retained_fixture_open(path, 7L, 4L).unwrap()
  let reservation = coordinator_retained_fixture_reserve(root, 6L).unwrap()
  assert_true(
    coordinator_retained_fixture_reserve(root, 2L) is Err("StoreCapacity"),
  )
  let held = coordinator_retained_fixture_start(reservation, "first").unwrap().file.unwrap()
  let bytes = b"ab\x00c"
  coordinator_retained_fixture_append(held, bytes).unwrap()
  let cid = "sha256:" + @sha.hex(bytes)
  assert_eq(coordinator_retained_fixture_seal(held, 4, cid), Ok(cid))
  assert_eq(coordinator_retained_fixture_reserved(root), 4L)
  let exact = coordinator_retained_fixture_reserve(root, 3L).unwrap()
  assert_eq(coordinator_retained_fixture_reserved(root), 7L)
  coordinator_retained_fixture_return(exact).unwrap()
  let first = coordinator_retained_fixture_open_reader(held, 2L).unwrap()
  let second = coordinator_retained_fixture_open_reader(held, 2L).unwrap()
  assert_eq(coordinator_retained_fixture_read_reserved(root), 4L)
  assert_true(
    coordinator_retained_fixture_open_reader(held, 1L)
    is Err("StoreReadCapacity"),
  )
  assert_eq(coordinator_retained_fixture_next(first, 2).unwrap().bytes, b"ab")
  coordinator_retained_fixture_return_reader(first).unwrap()
  assert_eq(coordinator_retained_fixture_read_reserved(root), 2L)
  assert_true(
    coordinator_retained_fixture_release(held)
    is Err("FixtureWriterCleanupPending"),
  )
  assert_eq(coordinator_retained_fixture_next(second, 2).unwrap().bytes, b"ab")
  assert_eq(
    coordinator_retained_fixture_next(second, 2).unwrap().bytes,
    b"\x00c",
  )
  assert_true(coordinator_retained_fixture_next(second, 2).unwrap().eof)
  coordinator_retained_fixture_finish_reader(second).unwrap()
  assert_eq(coordinator_retained_fixture_read_reserved(root), 0L)
  coordinator_retained_fixture_stop(held)
  coordinator_retained_fixture_release(held).unwrap()
  coordinator_retained_fixture_return(reservation).unwrap()
  assert_eq(coordinator_retained_fixture_reserved(root), 0L)
  coordinator_retained_fixture_close(root).unwrap()
}
