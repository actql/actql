///|
async test "an HTTPS delivery retains one pending terminal write through Host close" {
  let tries = Ref(0)
  let read : InstalledLocalSavedRead = {
    connection: None,
    publication_store: local_store_access(),
    running: false,
    terminal: Some(() => {
      tries.val += 1
      tries.val == 2
    }),
  }
  assert_true(read.close() is Err(SavedRead(ReadPending)))
  assert_true(read.terminal is Some(_))
  assert_true(read.close() is Ok(_))
  assert_true(read.terminal is None)
  assert_true(read.close() is Ok(_))
  assert_eq(tries.val, 2)
}
