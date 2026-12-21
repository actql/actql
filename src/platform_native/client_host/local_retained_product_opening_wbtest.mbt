///|
test "original Local Host returns its Read only after the Journal and Runtime close" {
  let pending = Ref(true)
  let order = []
  let close_journal = () => {
    order.push("journal")
    Ok(())
  }
  let close_runtime = () => {
    order.push("runtime")
    if pending.val {
      Err("close pending")
    } else {
      Ok(())
    }
  }
  let close_read = () => {
    order.push("read")
    Ok(())
  }
  assert_eq(
    close_original_local_host_in_order(close_journal, close_runtime, close_read),
    Err("close pending"),
  )
  assert_eq(order, ["journal", "runtime"])
  order.clear()
  pending.val = false
  assert_eq(
    close_original_local_host_in_order(close_journal, close_runtime, close_read),
    Ok(()),
  )
  assert_eq(order, ["journal", "runtime", "read"])
  order.clear()
  assert_eq(
    close_original_local_host(
      () => (None, None),
      () => None,
      None,
      _ => "unexpected close issue",
      return_read_children=close_read,
    ),
    Ok(()),
  )
  assert_eq(order, ["read"])
}

///|
#cfg(target="js")
test "SDK Product does not initialize a root containing a malformed retired format marker" {
  let (path, root_opening, custody) = product_staging_test_roots()
  let root = local_adoption_open_private_root(path, custody, root_opening~).unwrap()
  defer root.close().unwrap()
  let marker = "host-format.json"
  let original = b"wrong-format"
  local_adoption_write(root, marker, original).unwrap() |> ignore
  let generation = root.inspect_generation(marker).unwrap()

  let filesystem = @node_filesystem.node_local_filesystem()
  let resources = open_fixed_test_read_resources()
  let (host, read, pair) = resources.originals().unwrap()
  let database_opens = Ref(0)
  let adoption = Ref(None)
  let journal = Ref(None)
  let opening = prepare_native_local_retained_product_opening(
    path,
    4096,
    host,
    pair,
    read,
    epoch_test_crypto(),
    0L,
    journal_open=(path, fresh, limit) => {
      database_opens.val += 1
      @local_journal.open_configured_https_host_journal(path, fresh, limit)
    },
    root_primitives=filesystem,
    shared=true,
  )
  defer close_original_local_host(
    () => (Some(opening), adoption.val),
    () => None,
    Some(resources),
    issue => issue,
  ).unwrap()
  assert_true(
    opening.open_adopted_sdk_journal(
      filesystem.read_effective_account,
      value => adoption.val = Some(value),
      value => journal.val = Some(value),
      operator_home=path,
      source_profile=None,
      require_mock=false,
      https=None,
      fresh_at=Some("1970-01-01T00:00:01.000Z"),
    )
    is Err(AdoptedSdkObservation(Filesystem(GenerationMismatch))),
  )
  assert_true(adoption.val is None && journal.val is None)
  assert_eq(database_opens.val, 0)
  assert_eq(root.inspect_generation(marker).unwrap(), generation)
  assert_eq(local_adoption_read(root, marker, 4096L).unwrap().0, original)
  let names : Array[String] = []
  let scanned : Result[Result[Unit, Unit], @filesystem.NativeFilesystemIssue] = root.scan_file_names(
    4L,
    name => {
      names.push(name)
      Ok(())
    },
  )
  assert_true(scanned is Ok(Ok(_)))
  assert_eq(names, [marker])
}

///|
#cfg(target="js")
test "SDK Product retains its initial Account through one Journal and a cold Read" {
  let (parent, _, _) = product_staging_test_roots()
  let path = parent + "/sdk-installation"
  let filesystem = @node_filesystem.node_local_filesystem()
  let opens = []
  let account_cids = []
  for fresh_at in [Some("1970-01-01T00:00:01.000Z"), None] {
    let resources = open_fixed_test_read_resources()
    let (host, read, pair) = resources.originals().unwrap()
    let opening = prepare_native_local_retained_product_opening(
      path,
      4096,
      host,
      pair,
      read,
      epoch_test_crypto(),
      0L,
      journal_open=(filename, fresh, limit) => {
        opens.push(fresh)
        @local_journal.open_host_journal(filename, fresh, limit)
      },
      root_primitives=filesystem,
      shared=true,
    )
    let adoption = Ref(None)
    let journal = Ref(None)
    defer close_original_local_host(
      () => (Some(opening), adoption.val),
      () => None,
      Some(resources),
      issue => issue,
    ).unwrap()
    assert_eq(
      opening
      .open_adopted_sdk_journal(
        filesystem.read_effective_account,
        value => adoption.val = Some(value),
        value => journal.val = Some(value),
        operator_home=parent,
        source_profile=None,
        require_mock=false,
        https=None,
        fresh_at~,
      )
      .unwrap(),
      None,
    )
    let journal = journal.val.unwrap()
    let (account_id, account_cid) = journal
      .with_original_read(_ => {
        let account = journal.configuration_in_original_read().unwrap()
        (account.account_id(), account.configuration_cid())
      })
      .unwrap()
    let (principal, _) = @host.client_local_product_default_control()
    assert_eq(account_id, principal)
    account_cids.push(account_cid)
  }
  assert_eq(opens, [true, false])
  assert_eq(account_cids.length(), 2)
  assert_eq(account_cids[0], account_cids[1])
}
