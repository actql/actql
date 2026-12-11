///|
#external
type StaticExplanationJsValue

///|
extern "js" fn static_explanation_await(
  action : () -> StaticExplanationJsValue,
  done : (StaticExplanationJsValue) -> Unit,
  refuse : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] =
  #|async (action, done, refuse) => {
  #|  let value;
  #|  try { value = await action(); } catch (cause) { refuse(cause); return; }
  #|  done(value);
  #|}

///|
extern "js" fn static_explanation_true(
  value : StaticExplanationJsValue,
) -> Bool = "(value) => value === true"

///|
extern "js" fn static_explanation_function(
  value : StaticExplanationJsValue,
) -> Bool = "(value) => typeof value === 'function'"

///|
extern "js" fn static_explanation_sync(
  action : StaticExplanationJsValue,
  require_true : Bool,
) -> Bool =
  #|(action, requireTrue) => {
  #|  const value = action();
  #|  if (typeof value?.then === "function") {
  #|    void Promise.resolve(value).catch(() => {});
  #|    return false;
  #|  }
  #|  return !requireTrue || value === true;
  #|}

///|
extern "js" fn static_explanation_read_facets(
  source : StaticExplanationJsValue,
  text : (String) -> String?,
  unset : () -> String?,
  transfer : (String?, String?, String?) -> @publication_host.ClientStaticExplanationFacets,
) -> @publication_host.ClientStaticExplanationFacets =
  #|(source, text, unset, transfer) => {
  #|  const field = (value) => typeof value === "string" ? text(value) : unset();
  #|  const {plan, facts, context} = source && typeof source === "object" ? source : {};
  #|  return transfer(field(plan), field(facts), field(context));
  #|}

///|
extern "js" fn static_explanation_error(
  code : String,
) -> @node_journal.HostError = "(code) => Object.assign(new Error(code), {code})"

///|
extern "js" fn static_explanation_outcome_value(
  value : StaticExplanationJsValue,
) -> StaticExplanationJsValue = "(value) => ({value})"

///|
extern "js" fn static_explanation_outcome_error(
  failure : @node_journal.HostError,
) -> StaticExplanationJsValue = "(failure) => ({failure})"

///|
extern "js" fn unwrap_static_explanation_visit(
  visit : (StaticExplanationJsValue, StaticExplanationJsValue) -> @js_async.Promise[
    StaticExplanationJsValue,
  ],
) -> StaticExplanationJsValue =
  #|(visit) => (facets, current) => {
  #|  const pending = visit(facets, current).then((outcome) => {
  #|    if ("failure" in outcome) throw outcome.failure;
  #|    return outcome.value;
  #|  });
  #|  void pending.catch(() => {});
  #|  return pending;
  #|}

///|
async fn static_explanation_host_result(
  action : () -> StaticExplanationJsValue,
) -> Result[StaticExplanationJsValue, @node_journal.HostError] {
  @node_journal.await_host(
    (done, refuse) => static_explanation_await(action, done, refuse),
    cause => cause,
    static_explanation_error("StaticExplanationOriginalUnavailable"),
  )
}

///|
fn static_explanation_outcome(
  result : Result[
    StaticExplanationJsValue,
    @publication_host.ClientStaticExplanationIssue[@node_journal.HostError],
  ],
) -> StaticExplanationJsValue {
  match result {
    Ok(value) => static_explanation_outcome_value(value)
    Err(StaticExplanationHostFailure(cause)) =>
      static_explanation_outcome_error(cause)
    Err(StaticExplanationReadLimit) =>
      static_explanation_outcome_error(
        static_explanation_error("StaticExplanationReadLimit"),
      )
    Err(StaticExplanationOriginalUnavailable) =>
      static_explanation_outcome_error(
        static_explanation_error("StaticExplanationOriginalUnavailable"),
      )
    Err(StaticExplanationAccessDenied) =>
      static_explanation_outcome_error(
        static_explanation_error("StaticExplanationAccessDenied"),
      )
    Err(StaticExplanationEncodingRejected) =>
      static_explanation_outcome_error(
        static_explanation_error("StaticExplanationEncodingRejected"),
      )
  }
}

///|
#export_name("clientNodeReadStaticExplanation")
pub fn client_node_read_static_explanation(
  max_bytes : Double,
  max_nodes : Double,
  max_depth : Double,
  authorize : () -> StaticExplanationJsValue,
  live : () -> Unit,
  authorize_egress : StaticExplanationJsValue,
  authorize_debug : () -> Bool,
  with_original : (StaticExplanationJsValue) -> StaticExplanationJsValue,
  deliver : (String) -> StaticExplanationJsValue,
) -> @js_async.Promise[StaticExplanationJsValue] {
  @js_async.Promise::from_async(() => {
    let ports : @publication_host.ClientStaticExplanationPorts[
      StaticExplanationJsValue,
      @node_journal.HostError,
    ] = {
      authorize: () => {
        static_explanation_host_result(authorize).map(static_explanation_true)
      },
      require_live: () => @node_journal.attempt(live),
      authorize_egress: () => {
        @node_journal.attempt(() => {
          static_explanation_sync(authorize_egress, true)
        })
      },
      authorize_debug: () => @node_journal.attempt(authorize_debug),
      with_original: visit => {
        let invoke = unwrap_static_explanation_visit((source, current) => {
          @js_async.Promise::from_async(() => {
            static_explanation_outcome(
              visit({
                has_current: static_explanation_function(current),
                read_facets: () => {
                  @node_journal.attempt(() => {
                    static_explanation_read_facets(
                      source,
                      text => Some(text),
                      () => None,
                      (plan, facts, context) => { plan, facts, context, },
                    )
                  })
                },
                current: () => {
                  @node_journal.attempt(() => {
                    static_explanation_sync(current, false)
                  })
                },
              }),
            )
          })
        })
        static_explanation_host_result(() => with_original(invoke))
      },
      deliver: wire => static_explanation_host_result(() => deliver(wire)),
    }
    static_explanation_outcome(
      @publication_host.client_read_static_explanation(
        max_bytes, max_nodes, max_depth, ports,
      ),
    )
  })
}
