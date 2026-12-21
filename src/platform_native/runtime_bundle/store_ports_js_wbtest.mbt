///|
extern "js" fn new_bundle_test_root() -> String =
  #| () => {
  #|   const fs = process.getBuiltinModule('node:fs');
  #|   const os = process.getBuiltinModule('node:os');
  #|   const path = process.getBuiltinModule('node:path');
  #|   const root = fs.mkdtempSync(path.join(fs.realpathSync(os.tmpdir()), 'actql-bundle-store-'));
  #|   fs.writeFileSync(path.join(root, '.actql-runtime-bundle.sqlite3'), '', {flag: 'wx', mode: 0o600});
  #|   return root;
  #| }

///|
extern "js" fn remove_bundle_test_root(path : String) -> Unit = "(path) => process.getBuiltinModule('node:fs').rmSync(path, {recursive: true})"

///|
test "Node opens the signed RuntimeBundle catalog through the original physical ports" {
  let path = new_bundle_test_root()
  defer remove_bundle_test_root(path)
  let primitives = @node.node_local_filesystem()
  let crypto = @signature.bind_local_crypto(@node.node_local_crypto()).unwrap()
  let fresh = Ref(true)
  let opens = Ref(0)
  let opened_path = Ref("")
  let ports : NativeRuntimeBundleOpenPorts = {
    root: selected => {
      @filesystem.open_root_in_current_read_context_with_custody(
        selected,
        1024,
        private_root=true,
        primitives~,
      )
    },
    database: (selected, maximum) => {
      opens.val += 1
      opened_path.val = selected
      let db = match
        @node.open_node_local_journal(selected, fresh.val, maximum) {
        Ok(value) => value
        Err(issue) => return Err(DatabaseRefused(issue))
      }
      if fresh.val {
        db.begin_immediate().unwrap()
        db.initialize_local_journal_catalog().unwrap()
        db.commit().unwrap()
        fresh.val = false
      }
      Ok(db)
    },
  }
  let trust = native_bundle_authorities().map(authority => NativeRuntimeBundleTrust::{
    authority,
    admit_new_bundles: true,
  })
  let target = "aarch64-apple-darwin"
  let open = (existing_catalog_only : Bool) => {
    open_runtime_bundle_store_with_trust_and_ports(
      ports,
      crypto,
      path,
      trust,
      target,
      22L,
      8,
      8,
      1048576L,
      existing_catalog_only~,
    )
  }
  if primitives.open_advisory_lock is None {
    guard open(true) is Err(CleanupRequired(refusal)) else {
      fail("RuntimeBundle Store accepted missing advisory lock")
    }
    assert_true(refusal.issue() is Filesystem(@filesystem.UnsupportedTarget))
    assert_eq(opens.val, 0)
    refusal.retry_cleanup().unwrap()
    return
  }
  guard open(true) is Err(CleanupRequired(empty)) else {
    fail("A borrower created a missing RuntimeBundle catalog")
  }
  assert_true(empty.issue() is Database(@sqlite.NotFound))
  empty.retry_cleanup().unwrap()
  let database = @node.open_node_local_journal(opened_path.val, false, 1048576L).unwrap()
  assert_true(
    database.read("runtime_bundle", "catalog") is Err(@sqlite.NotFound),
  )
  database.close_checked().unwrap()

  let store = open(false).unwrap()
  guard open(true) is Err(CleanupRequired(occupied)) else {
    fail("A second Store acquired the same catalog lock")
  }
  occupied.retry_cleanup().unwrap()
  assert_eq(opens.val, 2)
  assert_eq(opened_path.val, path + "/.actql-runtime-bundle.sqlite3")

  let root = (ports.root)(path).unwrap()
  let writer = root.create_writer("runtime-stage", 11L).unwrap()
  writer.append(b"runtime-one").unwrap()
  let generation = writer.seal("runtime-component").unwrap()
  root.close().unwrap()
  let cid = native_bundle_cid("1")
  store
  .adopt(
    "actql-remote-runtime-bundle-signature/0.1",
    "key-a",
    cid,
    native_bundle_body("1"),
    native_bundle_signature("1"),
    "runtime-component",
    generation,
  )
  .unwrap()
  |> ignore
  store.activate(cid).unwrap() |> ignore
  let component = "sha256:" + @sha.hex(b"runtime-one")
  assert_true(
    store.acquire_active_component_with_custody(
      component, "different-target", "pid-1",
    )
    is Err(RefusedBeforeHolding(ComponentMismatch)),
  )
  assert_true(
    store.acquire_active_component_with_custody(
      component,
      target,
      "node-host",
      process_component=NodeHostModule,
    )
    is Err(RefusedBeforeHolding(ComponentMismatch)),
  )
  assert_false(store.release("node-host").unwrap())
  let binding = store
    .acquire_active_component(component, target, "pid-1")
    .unwrap()
  assert_eq(native_active_runtime_bundle_cid(binding), cid)
  store.close_checked().unwrap()

  let reopened = open(true).unwrap()
  defer reopened.close_checked().unwrap()
  assert_eq(opens.val, 3)
  reopened.verify_active_component_binding(binding).unwrap()
  assert_true(reopened.release("pid-1").unwrap())
  assert_true(
    reopened.verify_active_component_binding(binding) is Err(MissingBundle),
  )
}
