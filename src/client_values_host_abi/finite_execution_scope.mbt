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
async fn readied_finite_task(
  task : @client.LocalValuesPreparedTask,
  scope : @client.LocalValuesTaskExecutionScope[() -> Bool],
  current : () -> Bool,
  yield_turn : () -> @js_async.Promise[Unit],
) -> Result[Unit, @client.LocalValuesExecutionFailure] noraise {
  while true {
    if !current() {
      return Err(scope.fail(Fenced))
    }
    match task.advance_compute(256) {
      Ok(ComputeComplete) => break
      Ok(ComputePaused) =>
        return Err(scope.fail(Driver(Configuration(InputUnavailable))))
      Ok(ComputeYield) => ()
      Err(issue) => return Err(scope.fail(Driver(issue)))
    }
    if @publication_js.observe_js_operation(yield_turn) is Err(_) {
      return Err(scope.fail(Fenced))
    }
  }
  if !current() {
    return Err(scope.fail(Fenced))
  }
  task.complete()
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
    let completed : Array[(Int32, Double)] = []
    for _ in scope.steps() {
      let plan = match scope.prepare() {
        Ok(Some(value)) => value
        Ok(None) => break
        Err(issue) => return Refused(issue, None)
      }
      let index = plan.index()
      if @publication_js.observe_js_operation(() => authorize(index))
        is Err(issue) {
        return Refused(scope.fail(Fenced), Some(scoped_failure_value(issue)))
      }
      let entered = now()
      let task = match plan.start() {
        Ok(Some(value)) => value
        Ok(None) => break
        Err(issue) => return Refused(issue, None)
      }
      if readied_finite_task(task, scope, current, yield_turn) is Err(issue) {
        return Refused(issue, None)
      }
      completed.push((index, now() - entered))
    }
    match scope.finish() {
      Ok(value) => {
        original.release = Some(value)
        Finished(FixedArray::from_array(completed[:]))
      }
      Err(issue) => Refused(issue, None)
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
#export_name("workersFiniteOriginalCleanup")
pub fn workers_finite_original_cleanup(
  owner : WorkersFiniteRunOwner,
  setup : WorkersFiniteJsValue,
  failure : @client.LocalValuesExecutionFailure?,
  release : () -> Bool,
) -> @publication_js.JsHostCleanup {
  let (pending, retry) = match failure {
    None => (() => !workers_finite_original_released(owner, setup), release)
    Some(issue) =>
      (
        () => @client.local_values_execution_failure_cleanup_pending(issue),
        () => @client.retry_local_values_execution_failure_cleanup(issue),
      )
  }
  bind_finite_original_recovery(
    @publication_js.open_js_host_cleanup(),
    pending,
    retry,
  )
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
