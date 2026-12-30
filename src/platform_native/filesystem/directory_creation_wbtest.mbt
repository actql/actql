///|
#cfg(any(target="native", target="js"))
priv struct DirectoryCreationFixture {
  root : Root
  set_mode : (Int32) -> Unit raise
  no_space : () -> Unit
  replace_root : () -> Unit raise
}

///|
#cfg(target="native")
#borrow(root)
extern "C" fn test_directory_create_no_space(root : Root) -> Unit = "actql_native_filesystem_test_create_directory_no_space"

///|
#cfg(target="native")
fn directory_creation_fixture() -> DirectoryCreationFixture {
  let parent_path = @env.get_env_var("ACTQL_TEST_NATIVE_PRIVATE_ROOT").unwrap()
  let parent = open_private_root(parent_path).unwrap()
  defer parent.close().unwrap()
  let name = "directory-creation-refusals"
  parent.create_directory(name).unwrap() |> ignore
  let root = open_root(parent_path + "/" + name).unwrap()
  root.private_ownership().unwrap() |> ignore
  {
    root,
    set_mode: mode => assert_true(test_private_mode(root, mode)),
    no_space: () => test_directory_create_no_space(root),
    replace_root: () => assert_true(test_directory_replacement(root)),
  }
}

///|
#cfg(target="js")
extern "js" fn directory_creation_scratch() -> String =
  #| () => {
  #|   const fs = process.getBuiltinModule('node:fs');
  #|   const os = process.getBuiltinModule('node:os');
  #|   const base = fs.realpathSync(fs.mkdtempSync(os.tmpdir() + '/actql-create-directory-'));
  #|   fs.mkdirSync(base + '/selected', {mode: 0o700});
  #|   process.once('exit', () => fs.rmSync(base, {recursive: true, force: true}));
  #|   return base + '/selected';
  #| }

///|
#cfg(target="js")
extern "js" fn test_directory_chmod(path : String, mode : Int32) -> Unit =
  #| (path, mode) => process.getBuiltinModule('node:fs').chmodSync(path, mode)

///|
#cfg(target="js")
extern "js" fn test_directory_replace_path(path : String) -> Unit =
  #| path => {
  #|   const fs = process.getBuiltinModule('node:fs');
  #|   fs.renameSync(path, path + '.moved');
  #|   fs.mkdirSync(path, {mode: 0o700});
  #| }

///|
#cfg(target="js")
extern "js" fn test_directory_create_no_space_at(path : String) -> () -> Unit =
  #| path => {
  #|   const fs = process.getBuiltinModule('node:fs');
  #|   const mkdir = fs.mkdirSync;
  #|   const restore = () => { fs.mkdirSync = mkdir; };
  #|   fs.mkdirSync = (name, ...args) => {
  #|     if (name !== path) return mkdir(name, ...args);
  #|     restore();
  #|     throw Object.assign(new Error('injected before mkdir'), {code: 'ENOSPC'});
  #|   };
  #|   return restore;
  #| }

///|
#cfg(target="js")
fn directory_creation_fixture() -> DirectoryCreationFixture {
  let path = directory_creation_scratch()
  let physical = @node_filesystem.node_local_filesystem()
  let no_space = Ref(false)
  let filesystem = {
    ..physical,
    mkdir: (name, mode) => {
      if no_space.val {
        no_space.val = false
        let restore = test_directory_create_no_space_at(name)
        defer restore()
        (physical.mkdir)(name, mode)
      } else {
        (physical.mkdir)(name, mode)
      }
    },
  }
  let root = open_root_in_current_read_context_with_custody(
    path,
    4096,
    private_root=true,
    primitives=filesystem,
  ).unwrap()
  root.private_ownership().unwrap() |> ignore
  {
    root,
    set_mode: mode => test_directory_chmod(path, mode),
    no_space: () => no_space.val = true,
    replace_root: () => test_directory_replace_path(path),
  }
}

///|
#cfg(any(target="native", target="js"))
test "directory creation confirms only an unacquired child on the same Root" {
  let fixture = directory_creation_fixture()
  let root = fixture.root
  defer root.close().unwrap()
  let original = root.private_read_ownership().unwrap()
  for mode in [0o500, 0o555, 0o750] {
    (fixture.set_mode)(mode)
    let read_owner = root.private_read_ownership()
    if mode == 0o500 {
      assert_eq(read_owner.unwrap(), original)
      assert_true(root.private_ownership() is Err(_))
    } else {
      assert_true(read_owner is Err(_))
    }
    let refused = root.create_directory("mode-refusal")
    // Restore the owned directory before checking the outcome.
    (fixture.set_mode)(0o700)
    assert_true(refused is Err(DirectoryCreationRefused(PermissionDenied)))
    assert_eq(root.inspect_directory("mode-refusal").unwrap(), None)
  }
  (fixture.no_space)()
  assert_true(
    root.create_directory("full-refusal")
    is Err(DirectoryCreationRefused(NoSpace)),
  )
  assert_eq(root.inspect_directory("full-refusal").unwrap(), None)
  let existing = root.create_directory("conflict").unwrap()
  assert_true(root.create_directory("conflict") is Err(Conflict))
  assert_eq(root.inspect_directory("conflict").unwrap(), Some(existing))
  (fixture.replace_root)()
  assert_true(root.private_read_ownership() is Err(_))
  guard root.create_directory("foreign-root") is Err(unknown) else {
    fail("a different directory took the original Root name")
  }
  assert_false(unknown is DirectoryCreationRefused(_) || unknown is Conflict)
}

///|
#cfg(target="native")
test "ordinary relative and aliased Roots preserve directory conflicts" {
  let cwd = @env.current_dir().unwrap()
  let mut level = 0
  for component in cwd.split("/") {
    if !component.is_empty() {
      level += 1
    }
  }
  let parent = @env.get_env_var("ACTQL_TEST_NATIVE_PRIVATE_ROOT").unwrap()
  let relative = "../".repeat(level) +
    parent.strip_prefix("/").unwrap().to_owned()
  let aliased = @env.get_env_var("ACTQL_TEST_NATIVE_PRIVATE_ALIAS").unwrap()
  for (path, name) in [(relative, "relative-area"), (aliased, "aliased-area")] {
    let root = open_root(path + "/nested").unwrap()
    defer root.close().unwrap()
    let identity = root.create_directory(name).unwrap()
    assert_true(root.create_directory(name) is Err(Conflict))
    assert_eq(root.inspect_directory(name).unwrap(), Some(identity))
    test_directory_create_no_space(root)
    assert_true(
      root.create_directory(name + "-unconfirmed") is Err(WriterCreate(_)),
    )
    assert_eq(root.inspect_directory(name + "-unconfirmed").unwrap(), None)
    assert_true(root.remove_directory(name, identity).unwrap())
  }
}
