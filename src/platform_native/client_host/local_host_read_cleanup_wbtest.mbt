///|
#cfg(target="js")
test "SDK Host close retains its Read until the original file child returns" {
  let (parent, root_opening, custody) = product_staging_test_roots()
  let path = parent + "/sdk-installation"
  let filesystem = @node_filesystem.node_local_filesystem()
  let root = local_adoption_open_private_root(parent, custody, root_opening~).unwrap()
  defer root.close().unwrap()
  let bytes = b"original Source"
  let generation = local_adoption_write(root, "input.txt", bytes).unwrap()
  let reader = root.open_reader("input.txt", generation).unwrap()
  let acknowledge = Ref(false)
  let returned = Ref(false)
  let pending : NativeLocalHostCloseIssue = Installation(
    AdoptionOriginal(OriginalResourceScopePending),
  )
  exercise_initial_recovery_open(
    path,
    parent,
    filesystem,
    @local_journal.open_host_journal,
    (result, journal, close, read_retained) => {
      assert_true(result is Ok(None))
      let journal = journal.unwrap()
      assert_true(read_retained())
      assert_true(
        close()
        is Err(Installation(AdoptionOriginal(OriginalResourceScopePending))),
      )
      assert_true(read_retained())
      assert_false(returned.val)
      assert_true(
        journal.with_original_read(_ => "new operation")
        is Err(OriginalResourceScopePending),
      )
      let chunk = reader.next(bytes.length()).unwrap()
      assert_eq(chunk.bytes, bytes)
      reader.finish().unwrap()
      acknowledge.val = true
      close().unwrap()
      assert_true(returned.val)
      assert_false(read_retained())
      assert_true(reader.next(1) is Err(@filesystem.ReaderClosed))
    },
    return_read_children=() => {
      if !acknowledge.val {
        return Err(pending)
      }
      reader.close().unwrap()
      returned.val = true
      Ok(())
    },
  )
}
