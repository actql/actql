///|
test "Native file reclamation refuses an exact directory generation" {
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_PRIVATE_ROOT").unwrap()
  let root = open_private_root(path).unwrap()
  let directory = root.create_directory("reclamation-directory").unwrap()
  let observation = FixedArray::make(4, 0UL)
  assert_eq(
    stat_reclaim_name_once_ffi(root, b"reclamation-directory\x00", observation),
    0,
  )
  let generation : NativeFileGeneration = {
    device: directory.device,
    inode: directory.inode,
    size: observation[3].reinterpret_as_int64(),
  }
  assert_true(
    root.reclaim_generation("reclamation-directory", generation)
    is Err(GenerationMismatch),
  )
  assert_true(
    root.remove_directory("reclamation-directory", directory).unwrap(),
  )
  root.close().unwrap()
}
