///|
test "owned file removal distinguishes absence from foreign generations and I/O errors" {
  let generation = (7UL, 8UL, 9L)
  let missing = fn(error : String) { error == "ENOENT" }
  assert_true(
    @physical_operations.select_file_removal(generation, Err("ENOENT"), missing)
    is Ok(AlreadyAbsent),
  )
  assert_true(
    @physical_operations.select_file_removal(generation, Err("EIO"), missing)
    is Err("EIO"),
  )
  assert_true(
    @physical_operations.select_file_removal(generation, Err("EINTR"), missing)
    is Err("EINTR"),
  )
  assert_true(
    @physical_operations.select_file_removal(
      generation,
      Ok((true, 7UL, 8UL, 9L)),
      missing,
    )
    is Ok(RemoveOriginal),
  )
  for
    observation in [
      (false, 7UL, 8UL, 9L),
      (true, 6UL, 8UL, 9L),
      (true, 7UL, 9UL, 9L),
      (true, 7UL, 8UL, 10L),
    ] {
    assert_true(
      @physical_operations.select_file_removal(
        generation,
        Ok(observation),
        missing,
      )
      is Ok(DifferentGeneration),
    )
  }
}
