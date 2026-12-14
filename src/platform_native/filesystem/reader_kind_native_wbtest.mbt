///|
test "Reader distinguishes file generation refusal from a missing file with bounded diagnostics" {
  guard filesystem_custody_fixture_path() is Some(path) else {
    fail("selected physical Reader case requires owned Store root")
  }
  let root = open_root(path, diagnostic_ceiling=Some(1)).unwrap()
  let name = "reader-kind-" + @env.now().to_string()
  let writer = root.create_writer(name + "-stage", 3L).unwrap()
  writer.append(b"abc").unwrap()
  let generation = writer.seal(name).unwrap()
  let wrong = { ..generation, inode: generation.inode ^ 1UL, }
  assert_true(root.open_reader(name, wrong) is Err(GenerationMismatch))
  assert_true(root.open_reader(name + "-missing", generation) is Err(Read(_)))
  let reader = root.open_reader(name, generation).unwrap()
  assert_eq(reader.next(3).unwrap().bytes, b"abc")
  reader.finish().unwrap()
  writer.cancel().unwrap()
  root.reclaim_generation(name, generation).unwrap()
  root.close().unwrap()
}
