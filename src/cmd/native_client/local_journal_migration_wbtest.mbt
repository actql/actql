///|
test "Local adopt rejects the retired Journal migration option" {
  try
    command().parse(
      argv=["--mode", "local", "adopt", "--migrate-journal", "--json"],
      env=Map([]),
    )
  catch {
    _ => ()
  } noraise {
    _ => fail("the retired migration option was accepted")
  }
}
