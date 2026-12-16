///|
fn scoped_failure_value(
  value : @publication_js.JsDeliveryValue,
) -> WorkersFiniteJsValue = "%identity"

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
