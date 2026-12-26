///|
extern "js" fn installed_run_observer_test_ports(
  emit : (String, String, String, Double, String) -> Bool,
  select_rows : (Int32) -> Unit,
) -> InstalledLocalRunObserver =
  #| (emit, selectRows) => ({
  #|   emitRunFact: (_ns, _scope, _definition, operation, event, fields, duration, key) =>
  #|     emit(operation, event, JSON.stringify(fields), duration ?? -1, key ?? ""),
  #|   emitRunSelectedRows: (_ns, _scope, _definition, rows) => selectRows(rows),
  #| })

///|
test "installed Run observation ABI preserves task duration and admitted owner rows" {
  let records : Array[(String, String, String, Double, String)] = []
  let rows : Array[Int32] = []
  let ports = installed_run_observer_test_ports(
    (operation, event, fields, duration, key) => {
      records.push((operation, event, fields, duration, key))
      records.length() != 4
    },
    count => rows.push(count),
  )
  let observation = ports
    .installed_run_observation(project => project())
    .unwrap()
  let emit = fact => {
    (observation.emit)(
      {
        namespace_id: "ns",
        authority_scope_cid: "scope",
        definition_cid: "def",
      },
      fact,
    )
  }
  let owner : @publication.RunOwnerObservation = {
    status: Succeeded,
    revision: 7L,
    physical_stop_confirmed: true,
  }
  emit(ObservedTaskStart(2))
  emit(ObservedTaskCompletion(2, 1.5))
  emit(ObservedResultCommit)
  emit(ObservedOwner(owner, Some(1)))
  assert_eq(rows.length(), 0)
  emit(ObservedOwner(owner, Some(1)))
  emit(ObservedOwner({ ..owner, revision: -1L, }, Some(1)))
  assert_eq(records[0], ("compute", "task_started", "{\"task\":2}", -1.0, ""))
  assert_eq(
    records[1],
    (
      "compute", "task_completed", "{\"task\":2,\"outcome\":\"succeeded\"}", 1.5,
      "",
    ),
  )
  assert_eq(
    records[2],
    ("publication", "result_committed", "{\"outcome\":\"succeeded\"}", -1.0, ""),
  )
  assert_eq(records.length(), 5)
  assert_eq(
    records[4],
    (
      "run", "owner_observed", "{\"outcome\":\"succeeded\",\"revision\":7,\"physicalStop\":\"confirmed\"}",
      -1.0, "succeeded;7;?;1",
    ),
  )
  assert_eq(rows, [1])
  emit(ObservedPhysicalStartReservation)
  emit(ObservedDispatchCleanup)
  assert_eq(records[5], ("run", "physical_start_reserved", "{}", -1.0, ""))
  assert_eq(records[6], ("cleanup", "cleanup_completed", "{}", -1.0, ""))
}
