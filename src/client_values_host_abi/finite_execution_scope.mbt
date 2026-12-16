///|
fn scoped_failure_value(
  value : @publication_js.JsDeliveryValue,
) -> WorkersFiniteJsValue = "%identity"

///|
pub(all) enum WorkersFiniteDriveOutcome {
  Finished(FixedArray[(Int32, Double)])
  Refused(@client.LocalValuesExecutionFailure, WorkersFiniteJsValue?)
}

///|
/// Drive the already admitted compute owner. Only authorization and the
/// physical scheduling turn are borrowed from the surrounding JS environment.
#export_name("workersFiniteDriveOriginal")
pub fn workers_finite_drive_original(
  owner : WorkersFiniteRunOwner,
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  current : () -> Bool,
  authorize : (Int32) -> @js_async.Promise[Unit],
  now : () -> Double,
  yield_turn : () -> @js_async.Promise[Unit],
) -> @js_async.Promise[WorkersFiniteDriveOutcome] {
  @js_async.Promise::from_async(() => {
    let original = find_execution(owner.executions, finite_host_reference(host)).unwrap()
    strategy_host_require_activation(host)
    let scope = @client.open_local_materializing_tasks(host, current)
    match
      @client.drive_scheduled_local_task_execution(
        scope,
        256,
        index => @publication_js.observe_js_operation(() => authorize(index)),
        now,
        () => @publication_js.observe_js_operation(yield_turn) is Ok(_),
      ) {
      Ok((release, completed)) => {
        original.release = Some(release)
        Finished(FixedArray::from_array(completed[:]))
      }
      Err((issue, cause)) => Refused(issue, cause.map(scoped_failure_value))
    }
  })
}

///|
extern "js" fn bind_finite_original_recovery(
  cleanup : @publication_js.JsHostCleanup,
  pending : () -> Bool,
  retry : () -> Bool,
) -> @publication_js.JsHostCleanup =
  #|(cleanup, pending, retry) => {
  #|  cleanup.rememberRecovery({status: () => ({pending: pending()}), retry});
  #|  return cleanup;
  #|}

///|
extern "js" fn begin_finite_original_close(
  cleanup : @publication_js.JsHostCleanup,
) -> Bool = "cleanup => cleanup.beginClose()"

///|
#export_name("workersFiniteOriginalCleanup")
pub fn workers_finite_original_cleanup(
  owner : WorkersFiniteRunOwner,
  setup : WorkersFiniteJsValue,
  outcome : WorkersFiniteDriveOutcome,
  release : () -> Bool,
) -> (@publication_js.JsHostCleanup, () -> Unit) {
  let cleanup = @publication_js.open_js_host_cleanup()
  let (pending, retry, stop) = match outcome {
    Finished(_) =>
      (
        () => !workers_finite_original_released(owner, setup),
        release,
        () => if begin_finite_original_close(cleanup) { ignore(release()) },
      )
    Refused(issue, _) =>
      (
        () => @client.local_values_execution_failure_cleanup_pending(issue),
        () => @client.retry_local_values_execution_failure_cleanup(issue),
        () => ignore(begin_finite_original_close(cleanup)),
      )
  }
  (bind_finite_original_recovery(cleanup, pending, retry), stop)
}

///|
#export_name("workersFiniteOriginalFailureIssue")
pub fn workers_finite_original_failure_issue(
  failure : @client.LocalValuesExecutionFailure,
) -> @client.LocalValuesExecutionIssue {
  @client.local_values_execution_failure_issue(failure)
}

///|
#export_name("workersFiniteFinishExecution")
pub fn workers_finite_finish_execution(
  ready : Bool,
  consume : () -> @js_async.Promise[WorkersFiniteJsValue],
  execution_failure : () -> WorkersFiniteJsValue,
  stop : () -> @js_async.Promise[Unit],
  reclaim : () -> @js_async.Promise[Bool],
  cleanup_pending : () -> Bool,
  pending_failure : () -> WorkersFiniteJsValue,
  execution_error : (FixedArray[WorkersFiniteJsValue], Bool) -> WorkersFiniteJsValue,
) -> @js_async.Promise[Result[WorkersFiniteJsValue, WorkersFiniteJsValue]] {
  @js_async.Promise::from_async(() => {
    @client.finish_client_compute_scope(
      ready,
      () => {
        @publication_js.observe_js_operation(consume).map_err(
          scoped_failure_value,
        )
      },
      execution_failure,
      () => {
        @publication_js.observe_js_operation(stop).map_err(scoped_failure_value)
      },
      () => {
        @publication_js.observe_js_operation(reclaim).map_err(
          scoped_failure_value,
        )
      },
      pending_failure,
    ).map_err(errors => {
      execution_error(
        FixedArray::from_array(errors[:]),
        @client.client_compute_requires_release(!cleanup_pending()),
      )
    })
  })
}
