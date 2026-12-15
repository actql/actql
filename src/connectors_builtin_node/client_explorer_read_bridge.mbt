///|
#external
type ExplorerHostValue

///|
extern "js" fn explorer_field(
  value : ExplorerHostValue,
  key : String,
) -> ExplorerHostValue = "(value, key) => value[key]"

///|
extern "js" fn explorer_text(value : ExplorerHostValue) -> String = "value => value"

///|
extern "js" fn explorer_missing(value : ExplorerHostValue) -> Bool = "value => value === undefined"

///|
extern "js" fn explorer_is(value : ExplorerHostValue, text : String) -> Bool = "(value, text) => value === text"

///|
extern "js" fn explorer_host_success(
  value : ExplorerHostValue,
) -> @node_journal.HostOperationOutcome = "value => ({value})"

///|
priv suberror ExplorerOperationFailure {
  ExplorerOperationFailure(@node_journal.HostError)
}

///|
fn[T] explorer_require(
  result : Result[T, @node_journal.HostError],
) -> T raise ExplorerOperationFailure {
  match result {
    Ok(value) => value
    Err(cause) => raise ExplorerOperationFailure(cause)
  }
}

///|
async fn[T] explorer_await(
  action : () -> @js_async.Promise[T],
  unavailable : String,
) -> Result[T, @node_journal.HostError] noraise {
  @node_journal.await_value(
    action,
    cause => cause,
    @node_journal.coded_error(unavailable),
  ) catch {
    _ => Err(@node_journal.coded_error(unavailable))
  }
}

///|
extern "js" fn explorer_read_throw(cause : @node_journal.HostError) -> Unit = "cause => {throw cause}"

///|
extern "js" fn explorer_plan_original(
  original : ((() -> Unit) -> Unit) -> @js_async.Promise[ExplorerHostValue],
  retain : (() -> Unit) -> Bool,
  invalid : () -> Unit,
) -> @js_async.Promise[ExplorerHostValue] =
  #|(original, retain, invalid) => original(current => { if (!retain(current)) invalid(); })

///|
extern "js" fn explorer_read_absent_error() -> @node_journal.HostError = "() => undefined"

///|
extern "js" fn explorer_plan_is_text(value : ExplorerHostValue) -> Bool =
  #|value => typeof value === "string"

///|
extern "js" fn explorer_plan_text(value : ExplorerHostValue) -> String = "value => value"

///|
extern "js" fn explorer_result_authorized(value : ExplorerHostValue) -> Bool = "value => !!value"

///|
#export_name("clientNodeReadStaticPlan")
pub fn client_node_read_static_plan(
  max_bytes : Double,
  authorize : () -> @js_async.Promise[ExplorerHostValue],
  live : () -> Unit,
  original : ((() -> Unit) -> Unit) -> @js_async.Promise[ExplorerHostValue],
  wire_bytes : (String) -> Int32,
  decode : (String) -> ExplorerHostValue,
  pure : (ExplorerHostValue) -> Bool,
  effectful : (ExplorerHostValue) -> Bool,
  authorize_debug : () -> Bool,
  deliver : (ExplorerHostValue, () -> Unit) -> ExplorerHostValue,
) -> @js_async.Promise[@node_journal.HostOperationOutcome] {
  @js_async.Promise::from_async(() => {
    let invalid = () => @node_journal.type_error("InvalidClientHostPlanView")
    let ports : @publication_host.ClientStaticPlanReadPorts[
      (ExplorerHostValue, Bool),
      ExplorerHostValue,
      @node_journal.HostError,
    ] = {
      authorize: () => {
        explorer_await(authorize, "ClientConnectionDenied").map(
          @node_journal.is_true,
        )
      },
      live: () => @node_journal.attempt(live),
      original: retain => {
        let answer = explorer_await(
          () => {
            explorer_plan_original(original, retain, () => {
              explorer_read_throw(invalid())
            })
          },
          "InvalidClientHostPlanView",
        )
        match answer {
          Err(cause) => Err(cause)
          Ok(wire) =>
            @node_journal.attempt(() => {
              if !explorer_plan_is_text(wire) {
                explorer_read_throw(invalid())
              }
              let text = explorer_plan_text(wire)
              if wire_bytes(text).to_double() > max_bytes {
                explorer_read_throw(invalid())
              }
              let view = decode(text)
              let is_pure = pure(view)
              if !is_pure && !effectful(view) {
                explorer_read_throw(invalid())
              }
              let debug = is_pure &&
                @node_journal.is_true(
                  explorer_field(
                    explorer_field(view, "capabilities"),
                    "debug_entry",
                  ),
                )
              (view, debug)
            })
        }
      },
      debug_entry: view => view.1,
      authorize_debug: () => @node_journal.attempt(authorize_debug),
      current: current => @node_journal.attempt(current),
      deliver: (view, current) => {
        @node_journal.attempt(() => {
          deliver(view.0, () => {
            if current() is Err(cause) {
              explorer_read_throw(cause)
            }
          })
        })
      },
      denied: () => @node_journal.coded_error("ClientConnectionDenied"),
    }
    match @publication_host.client_read_static_plan(ports) {
      Ok(value) => explorer_host_success(value)
      Err(cause) => @node_journal.operation_failure(cause)
    }
  })
}

///|
#export_name("clientNodeDescribeResult")
pub fn client_node_describe_result(
  live : () -> Unit,
  authorize : () -> @js_async.Promise[ExplorerHostValue],
  begin : () -> Unit,
  read : () -> String,
  decode : (String) -> ExplorerHostValue,
  close : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[@node_journal.HostOperationOutcome] {
  @js_async.Promise::from_async(() => {
    let ports : @publication_host.ClientResultDescriptionPorts[
      ExplorerHostValue,
      @node_journal.HostError,
    ] = {
      live: () => @node_journal.attempt(live),
      authorize: () => {
        explorer_await(authorize, "ResultAccessDenied").map(
          explorer_result_authorized,
        )
      },
      begin: () => @node_journal.attempt(begin),
      describe: () => {
        @node_journal.attempt(() => {
          let wire = read()
          live()
          decode(wire)
        })
      },
      close: failure => {
        @node_journal.attempt(() => {
          close(failure.unwrap_or_else(explorer_read_absent_error))
        })
      },
      denied: () => @node_journal.coded_error("ResultAccessDenied"),
    }
    match @publication_host.client_describe_result(ports) {
      Ok(value) => explorer_host_success(value)
      Err(cause) => @node_journal.operation_failure(cause)
    }
  })
}
