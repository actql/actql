///|
#cfg(target="js")
test "project CSV refusals return the Root before leaving the original Read" {
  let directory = create_epoch_test_directory()
  let name = "input.csv"
  let bytes = b"id,name\n1,A\n2,B\n3,C\n"
  let root = open_private_host_test_root(path=directory)
  let generation = local_adoption_write(root, name, bytes).unwrap()
  root.close().unwrap()

  let resources = open_fixed_test_read_resources()
  defer resources.close().unwrap()
  let (host, read, pair) = resources.originals().unwrap()
  let original = native_local_journal_original_resources(host, pair, read, 0L)
  let primitives = @node_filesystem.node_local_filesystem()
  let reader_opens = Ref(0)
  let filesystem : @filesystem.LocalRootPrimitives = {
    ..primitives,
    open_read: path => {
      (primitives.open_read)(path).map(fd => {
        reader_opens.val += 1
        fd
      })
    },
  }
  let released = original
    .stage(@arena.HostRead, () => {
      let returns = Ref(0)
      let limited_cleanup = NativeLocalHttpSourceCleanup::new()
      let limited : Result[Unit, NativeLocalSourceReadFailure] = with_native_local_source_file(
        limited_cleanup,
        directory,
        name,
        Some(filesystem),
        generation.size - 1L,
        () => {
          returns.val += 1
          limited_cleanup.close()
        },
        (_, _, _) => Err(SourceUnavailable),
      )
      guard limited is Err(FileReadLimit(TransferLimit)) && returns.val == 1 else {
        return Err(InvalidInput)
      }

      let refused_cleanup = NativeLocalHttpSourceCleanup::new()
      let failed_root : Ref[@filesystem.Root?] = Ref(None)
      let refused : Result[Unit, NativeLocalSourceReadFailure] = with_native_local_source_file(
        refused_cleanup,
        directory,
        name,
        Some(filesystem),
        generation.size,
        () => {
          returns.val += 1
          refused_cleanup.close()
        },
        (root, _, observed) => {
          failed_root.val = Some(root)
          if observed == generation &&
            root.require_current_original_read() is Ok(_) {
            Err(FileReadLimit(RetentionLimit))
          } else {
            Err(SourceUnavailable)
          }
        },
      )
      guard refused is Err(FileReadLimit(RetentionLimit)) &&
        failed_root.val is Some(root) &&
        root.require_current_original_read() is Err(_) &&
        returns.val == 2 &&
        reader_opens.val == 0 else {
        return Err(OriginalResourceScopePending)
      }

      let next = NativeLocalHttpSourceCleanup::new()
      Ok(
        with_native_local_source_file(
          next,
          directory,
          name,
          Some(filesystem),
          generation.size,
          () => next.close(),
          (root, name, observed) => {
            guard observed == generation &&
              root.require_current_original_read() is Ok(_) &&
              local_adoption_read_observed(root, name, Some(generation.size))
              is Ok((reopened, current)) &&
              current == generation else {
              return Err(SourceUnavailable)
            }
            Ok(reopened)
          },
        ),
      )
    })
    .unwrap()
  assert_true(released is Ok(reopened) && reopened == bytes)
  assert_eq(reader_opens.val, 1)
}
