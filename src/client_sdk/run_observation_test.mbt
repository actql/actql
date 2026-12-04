///|
let protocol : @client_sdk.RunStateProtocol = {
  version: "actql-run-state/0.1",
  statuses: ["running", "succeeded"],
}

///|
fn reply(
  id : String,
  revision : Int64,
  control : @client_sdk.ObservedControl?,
) -> @client_sdk.RunObservationReply {
  Decoded({ id: RunId(id), revision: RunRevision(revision), control, })
}

///|
test "decoded observations retain one run and independent revision order" {
  let view = @client_sdk.RunObservation::new()
  let control : @client_sdk.ObservedControl = {
    revision: ControlRevision(8L),
    cancellation_requested: true,
    physical_stop: Unknown,
  }
  assert_true(view.admit(protocol, reply("run", 42L, Some(control))) is Ok(_))
  assert_true(view.admit(protocol, reply("run", 43L, None)) is Ok(_))
  assert_true(
    view.admit(protocol, reply("other", 44L, None)) is Err(StaleObservation),
  )
  assert_true(
    view.admit(protocol, reply("run", 42L, None)) is Err(StaleObservation),
  )
  let conflict = { ..control, physical_stop: Confirmed, }
  assert_true(
    view.admit(protocol, reply("run", 44L, Some(conflict)))
    is Err(StaleObservation),
  )
  let older = { ..control, revision: ControlRevision(7L), }
  assert_true(
    view.admit(protocol, reply("run", 44L, Some(older)))
    is Err(StaleObservation),
  )
  assert_true(view.admit(protocol, reply("run", 43L, Some(control))) is Ok(_))
  let next = { ..conflict, revision: ControlRevision(9007199254740991L), }
  assert_true(view.admit(protocol, reply("run", 44L, Some(next))) is Ok(_))
  assert_true(
    view.admit(protocol, reply("run", 45L, Some(control)))
    is Err(StaleObservation),
  )
}

///|
test "rejected wire keeps the registered protocol classification order" {
  let view = @client_sdk.RunObservation::new()
  assert_true(view.admit(protocol, Rejected(None)) is Err(MalformedResponse))
  assert_true(
    view.admit(protocol, Rejected(Some({ version: "", status: "future", })))
    is Err(MalformedResponse),
  )
  assert_true(
    view.admit(
      protocol,
      Rejected(Some({ version: "future", status: "future", })),
    )
    is Err(ContractMismatch),
  )
  assert_true(
    view.admit(
      protocol,
      Rejected(Some({ version: protocol.version, status: "future", })),
    )
    is Err(UnknownState),
  )
  assert_true(
    view.admit(
      protocol,
      Rejected(Some({ version: protocol.version, status: "running", })),
    )
    is Err(MalformedResponse),
  )
  assert_true(view.admit(protocol, reply("original", 1L, None)) is Ok(_))
}
