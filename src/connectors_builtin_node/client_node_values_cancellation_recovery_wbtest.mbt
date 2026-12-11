///|
fn cancellation_recovery_plan() -> ClientNodeValuesCancellationWrite {
  {
    action: @publication_host.AcceptCancellation,
    before: { key: "run", revision: 4L, body: b"admitted run", },
    issued_before: { key: "issued", revision: 5L, body: b"5", },
    writes: [
      {
        target: { namespace_name: "client_runs", key: "run", },
        expected_revision: Some(4L),
        body: b"cancelled run",
      },
      {
        target: { namespace_name: "client_cancellations", key: "attempt", },
        expected_revision: None,
        body: b"receipt",
      },
      {
        target: { namespace_name: "client_cancel_originals", key: "attempt", },
        expected_revision: None,
        body: b"receipt witness",
      },
      {
        target: { namespace_name: "client_cancel_custody", key: "issued", },
        expected_revision: Some(5L),
        body: b"6",
      },
    ],
    retire: Some({
      namespace_name: "client_pending_checkpoints",
      row: {
        key: "pending",
        revision: 2L,
        body: b"original pending checkpoint",
      },
    }),
  }
}

///|
fn cancellation_recovery_before(
  table : String,
  key : String,
  low : Double,
  high : Double,
  body : Bytes,
) -> Bool {
  high == 0.0 &&
  (match (table, key) {
    ("client_runs", "run") => low == 4.0 && body == b"admitted run"
    ("client_cancel_custody", "issued") => low == 5.0 && body == b"5"
    ("client_pending_checkpoints", "pending") =>
      low == 2.0 && body == b"original pending checkpoint"
    _ => false
  })
}

///|
fn cancellation_recovery_before_absent(table : String, key : String) -> Bool {
  key == "attempt" &&
  (table == "client_cancellations" || table == "client_cancel_originals")
}

///|
test "cancellation readback accepts the exact predecessor without notifying stop" {
  let committed = Ref(false)
  assert_true(
    client_recover_node_values_cancellation(
      cancellation_recovery_plan(),
      cancellation_recovery_before,
      cancellation_recovery_before_absent,
      () => true,
      () => committed.val = true,
    ),
  )
  assert_false(committed.val)
}

///|
test "cancellation readback refuses mixed predecessors and successors" {
  let committed = Ref(false)
  assert_false(
    client_recover_node_values_cancellation(
      cancellation_recovery_plan(),
      (table, key, low, high, body) => {
        if table == "client_cancel_custody" && key == "issued" {
          low == 6.0 && high == 0.0 && body == b"6"
        } else {
          cancellation_recovery_before(table, key, low, high, body)
        }
      },
      cancellation_recovery_before_absent,
      () => true,
      () => committed.val = true,
    ),
  )
  assert_false(committed.val)
}

///|
test "cancellation readback refuses a different current owner before reading" {
  let committed = Ref(false)
  let reads = Ref(0)
  let owner = "admitted owner"
  let current_owner = "another owner"
  assert_false(
    client_recover_node_values_cancellation(
      cancellation_recovery_plan(),
      (table, key, low, high, body) => {
        reads.val += 1
        cancellation_recovery_before(table, key, low, high, body)
      },
      cancellation_recovery_before_absent,
      () => current_owner == owner,
      () => committed.val = true,
    ),
  )
  assert_eq(reads.val, 0)
  assert_false(committed.val)
}

///|
test "cancellation readback refuses a lease that changes during observation" {
  let committed = Ref(false)
  let admitted_lease = 4
  let current_lease = Ref(admitted_lease)
  assert_false(
    client_recover_node_values_cancellation(
      cancellation_recovery_plan(),
      cancellation_recovery_before,
      (table, key) => {
        current_lease.val = 5
        cancellation_recovery_before_absent(table, key)
      },
      () => current_lease.val == admitted_lease,
      () => committed.val = true,
    ),
  )
  assert_eq(current_lease.val, 5)
  assert_false(committed.val)
}
