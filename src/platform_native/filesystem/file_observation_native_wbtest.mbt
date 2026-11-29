///|
#borrow(root, name)
extern "C" fn test_observation_mutation(
  root : Root,
  name : Bytes,
  length : Int,
  kind : Int,
) -> Bool = "actql_native_filesystem_test_observation_mutation"

///|
fn observed_fixture_path(name : String) -> String raise {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_FILE_OBSERVATION_ROOT")
    is Some(path) else {
    fail("selected observation case requires its owned fixture Root")
  }
  path + "/" + name
}

///|
test "file observation keeps original mode generation and same Reader" {
  let root = open_root(observed_fixture_path("exact")).unwrap()
  let original = root.observe_file("file").unwrap()
  assert_eq(original.mode().unwrap(), 0o644)
  assert_eq(original.generation().unwrap().size, 3L)
  original.check_current().unwrap()
  let reader = original.open_reader_with_custody().unwrap()
  assert_eq(reader.next(3).unwrap().bytes, b"abc")
  original.check_reader(reader).unwrap()
  reader.finish().unwrap()
  original.check_current().unwrap()
  root.close().unwrap()
  assert_true(original.check_current() is Err(GenerationMismatch))
}

///|
test "observed file refuses mode change and same size overwrite" {
  for (name, kind) in [("mode", 1), ("overwrite", 2)] {
    let root = open_root(observed_fixture_path(name)).unwrap()
    let original = root.observe_file("file").unwrap()
    assert_true(test_observation_mutation(root, b"file", 4, kind))
    assert_eq(
      root.inspect_generation("file").unwrap().unwrap(),
      original.generation().unwrap(),
    )
    assert_true(original.check_current() is Err(GenerationMismatch))
    guard original.open_reader_with_custody() is Err(failure) else {
      fail("changed observation admitted a Reader")
    }
    assert_true(failure.issue() is GenerationMismatch)
    failure.retry_cleanup().unwrap()
    root.close().unwrap()
  }
}

///|
test "file observation refuses missing symlink and directory names" {
  for name in ["missing", "symlink", "directory"] {
    let root = open_root(observed_fixture_path(name)).unwrap()
    assert_true(root.observe_file("file") is Err(GenerationMismatch))
    root.close().unwrap()
  }
}

///|
test "observed Reader cannot be borrowed from another same path Root" {
  let root = open_root(observed_fixture_path("exact")).unwrap()
  let other = open_root(observed_fixture_path("exact")).unwrap()
  let original = root.observe_file("file").unwrap()
  let foreign = other
    .open_reader("file", original.generation().unwrap())
    .unwrap()
  assert_true(original.check_reader(foreign) is Err(GenerationMismatch))
  foreign.close().unwrap()
  root.close().unwrap()
  other.close().unwrap()
}

///|
test "ordinary file metadata and bytes use the same retained basename and Root" {
  let path = observed_fixture_path("ordinary")
  let root = open_root(path).unwrap()
  let directory = root.observe_directory().unwrap()
  let name = "input π.jsonl"
  assert_true(root.observe_file(name) is Err(InvalidName))
  let original = directory.observe_ordinary_file(name).unwrap()
  let metadata = original.metadata().unwrap()
  assert_eq(metadata.size, 3L)
  assert_eq(metadata.modified_seconds, 1704067200L)
  assert_eq(metadata.modified_nanoseconds, 125000000)
  let reader = original.open_reader_with_custody().unwrap()
  assert_eq(reader.next(3).unwrap().bytes, b"abc")
  original.check_reader(reader).unwrap()
  reader.finish().unwrap()
  reader.close().unwrap()
  assert_eq(original.metadata().unwrap(), metadata)
  let other = open_root(path).unwrap()
  let foreign = other
    .observe_directory()
    .unwrap()
    .observe_ordinary_file(name)
    .unwrap()
    .open_reader_with_custody()
    .unwrap()
  assert_true(original.check_reader(foreign) is Err(GenerationMismatch))
  foreign.close().unwrap()
  other.close().unwrap()
  assert_true(directory.observe_ordinary_file("../file") is Err(InvalidName))
  assert_true(
    directory.observe_ordinary_file("alias") is Err(GenerationMismatch),
  )
  root.close().unwrap()
  assert_true(original.metadata() is Err(GenerationMismatch))
}

///|
test "ordinary generation survives Root close and checks the independently opened file" {
  let path = observed_fixture_path("ordinary-generation")
  let listing_root = open_root(path).unwrap()
  let listed = listing_root
    .observe_directory()
    .unwrap()
    .observe_ordinary_file("file")
    .unwrap()
  let metadata = listed.metadata().unwrap()
  let generation = listed.remember_generation().unwrap()
  listing_root.close().unwrap()
  assert_true(
    listed.check_original_generation(generation) is Err(GenerationMismatch),
  )

  let foreign_root = open_root(
    observed_fixture_path("ordinary-generation-foreign"),
  ).unwrap()
  let foreign = foreign_root
    .observe_directory()
    .unwrap()
    .observe_ordinary_file("file")
    .unwrap()
  assert_eq(foreign.metadata().unwrap(), metadata)
  assert_true(
    foreign.check_original_generation(generation) is Err(GenerationMismatch),
  )
  foreign_root.close().unwrap()

  let root = open_root(path).unwrap()
  let current = root
    .observe_directory()
    .unwrap()
    .observe_ordinary_file("file")
    .unwrap()
  current.check_original_generation(generation).unwrap()
  let reader = current.open_reader_with_custody().unwrap()
  assert_eq(reader.next(3).unwrap().bytes, b"abc")
  current.check_reader(reader).unwrap()
  reader.finish().unwrap()
  reader.close().unwrap()

  assert_true(test_observation_mutation(root, b"file", 4, 2))
  let changed = root
    .observe_directory()
    .unwrap()
    .observe_ordinary_file("file")
    .unwrap()
  assert_eq(changed.metadata().unwrap().size, metadata.size)
  assert_true(
    changed.check_original_generation(generation) is Err(GenerationMismatch),
  )
  root.close().unwrap()
}

///|
test "ordinary file refuses metadata and new Reader after same size replacement" {
  let root = open_root(observed_fixture_path("ordinary-change")).unwrap()
  let original = root
    .observe_directory()
    .unwrap()
    .observe_ordinary_file("file")
    .unwrap()
  assert_eq(original.metadata().unwrap().size, 3L)
  assert_true(test_observation_mutation(root, b"file", 4, 2))
  assert_true(original.metadata() is Err(GenerationMismatch))
  guard original.open_reader_with_custody() is Err(failure) else {
    fail("changed ordinary observation admitted a Reader")
  }
  assert_true(failure.issue() is GenerationMismatch)
  failure.retry_cleanup().unwrap()
  root.close().unwrap()
}

///|
test "ordinary file refuses a replacement directory while its Reader is held" {
  let root = open_root(observed_fixture_path("ordinary-parent")).unwrap()
  let original = root
    .observe_directory()
    .unwrap()
    .observe_ordinary_file("file")
    .unwrap()
  let reader = original.open_reader_with_custody().unwrap()
  assert_true(test_directory_replacement(root))
  assert_true(original.metadata() is Err(GenerationMismatch))
  assert_true(original.check_reader(reader) is Err(GenerationMismatch))
  guard original.open_reader_with_custody() is Err(failure) else {
    fail("replacement directory admitted a Reader")
  }
  assert_true(failure.issue() is GenerationMismatch)
  failure.retry_cleanup().unwrap()
  reader.close().unwrap()
  root.close().unwrap()
}
