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
  emit(ObservedCancellationAccepted(8L))
  emit(ObservedModelResponse("sha256:original-attempt"))
  assert_eq(
    records[7],
    (
      "run", "cancellation_requested", "{\"outcome\":\"accepted\",\"revision\":8}",
      -1.0, "",
    ),
  )
  assert_eq(
    records[8],
    (
      "infer", "transport_completed", "{\"outcome\":\"confirmed\",\"attemptCid\":\"sha256:original-attempt\"}",
      -1.0, "",
    ),
  )
  emit(ObservedSourceAttemptStarted)
  emit(ObservedModelAttemptStarted("sha256:started-attempt"))
  assert_eq(records[9], ("source", "attempt_started", "{}", -1.0, ""))
  assert_eq(
    records[10],
    (
      "infer", "attempt_started", "{\"attemptCid\":\"sha256:started-attempt\"}",
      -1.0, "",
    ),
  )
  emit(ObservedCheckpointResolved(3.5))
  assert_eq(
    records[11],
    ("approval", "checkpoint_resolved", "{\"outcome\":\"committed\"}", 3.5, ""),
  )
  emit(ObservedEffectApplication(WaitingCheckpoint))
  emit(ObservedEffectApplication(Cancelled))
  emit(ObservedEffectApplication(Succeeded))
  emit(ObservedEffectApplication(NeedsReconciliation))
  assert_eq(records.length(), 14)
  assert_eq(
    records[12],
    ("effect", "application_observed", "{\"outcome\":\"committed\"}", -1.0, ""),
  )
  assert_eq(
    records[13],
    (
      "effect", "application_observed", "{\"outcome\":\"needs_reconciliation\"}",
      -1.0, "",
    ),
  )
  emit(ObservedEffectFileWrite)
  assert_eq(records[14], ("effect", "write_observed", "{}", -1.0, ""))
  emit(ObservedEffectTargetVersionMismatch)
  assert_eq(
    records[15],
    (
      "effect", "dispatch_failed", "{\"primaryDiagnostic\":{\"code\":\"EffectTargetVersionMismatch\",\"phase\":\"effect_apply_preflight\",\"kind\":\"target_version_mismatch\"}}",
      -1.0, "",
    ),
  )
}

///|
extern "js" fn installed_admission_observer_test_ports(
  report : (String, String, String, String) -> Unit,
) -> InstalledLocalRunObserver =
  #| report => ({
  #|   accepted: report,
  #|   emitRunFact: (ns, scope, definition, operation, event) => {
  #|     report(ns, scope, definition, operation + ':' + event);
  #|     return true;
  #|   },
  #| })

///|
test "installed Run admission initializes and emits the original in one observation callback" {
  let records : Array[(String, String, String, String)] = []
  let callbacks : Array[() -> Unit] = []
  let ports = installed_admission_observer_test_ports((ns, scope, run, event) => {
    records.push((ns, scope, run, event))
  })
  let accepted = ports
    .accepted_run_observation(callback => callbacks.push(callback))
    .unwrap()
  accepted("namespace", "scope", "definition", "request")
  assert_eq(records.length(), 0)
  assert_eq(callbacks.length(), 1)
  callbacks[0]()
  assert_eq(records, [
    ("namespace", "scope", "definition", "request"),
    ("namespace", "scope", "definition", "run:definition_admitted"),
  ])
}
