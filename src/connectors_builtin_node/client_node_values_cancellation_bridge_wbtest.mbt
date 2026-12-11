///|
test "signed Local cancellation borrows one admitted connection and refuses a foreign connection" {
  for available in [true, false] {
    let connections = Ref(0)
    let current = Ref(0)
    let run_grants = Ref(0)
    let authorize = client_node_values_cancellation_authority(
      "local",
      "combined-signed",
      false,
      false,
      () => {
        connections.val += 1
        available
      },
      () => current.val += 1,
      () => {
        run_grants.val += 1
        false
      },
    )
    inspect(authorize(), content=available.to_string())
    inspect(authorize(), content=available.to_string())
    inspect(connections.val, content="1")
    inspect(current.val, content=if available { "2" } else { "0" })
    inspect(run_grants.val, content="0")
  }
}
