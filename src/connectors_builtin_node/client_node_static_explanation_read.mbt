///|
#external
type StaticExplanationJsValue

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
  transfer : (String?, String?, String?, String?) -> @publication_host.ClientStaticExplanationFacets,
) -> @publication_host.ClientStaticExplanationFacets =
  #|(source, text, unset, transfer) => {
  #|  const field = (value) => typeof value === "string" ? text(value) : unset();
  #|  const {plan, facts, context, sourcePushdown} = source && typeof source === "object" ? source : {};
  #|  return transfer(field(plan), field(facts), field(context), field(sourcePushdown));
  #|}

///|
extern "js" fn static_explanation_outcome_value(
  value : StaticExplanationJsValue,
) -> @node_journal.HostOperationOutcome = "(value) => ({value})"

///|
extern "js" fn unwrap_static_explanation_visit(
  visit : (StaticExplanationJsValue, StaticExplanationJsValue) -> @js_async.Promise[
    @node_journal.HostOperationOutcome,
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
  action : () -> @js_async.Promise[StaticExplanationJsValue],
) -> Result[StaticExplanationJsValue, @node_journal.HostError] {
  @node_journal.await_value(
    action,
    cause => cause,
    @node_journal.coded_error("StaticExplanationOriginalUnavailable"),
  )
}

///|
fn static_explanation_outcome(
  result : Result[
    StaticExplanationJsValue,
    @publication_host.ClientStaticExplanationIssue[@node_journal.HostError],
  ],
) -> @node_journal.HostOperationOutcome {
  match result {
    Ok(value) => static_explanation_outcome_value(value)
    Err(StaticExplanationHostFailure(cause)) =>
      @node_journal.operation_failure(cause)
    Err(StaticExplanationReadLimit) =>
      @node_journal.operation_refusal("StaticExplanationReadLimit")
    Err(StaticExplanationOriginalUnavailable) =>
      @node_journal.operation_refusal("StaticExplanationOriginalUnavailable")
    Err(StaticExplanationAccessDenied) =>
      @node_journal.operation_refusal("StaticExplanationAccessDenied")
    Err(StaticExplanationEncodingRejected) =>
      @node_journal.operation_refusal("StaticExplanationEncodingRejected")
  }
}

///|
#export_name("clientNodeReadStaticExplanation")
pub fn client_node_read_static_explanation(
  max_bytes : Double,
  max_nodes : Double,
  max_depth : Double,
  authorize : () -> @js_async.Promise[StaticExplanationJsValue],
  live : () -> Unit,
  authorize_egress : StaticExplanationJsValue,
  authorize_debug : () -> Bool,
  with_original : (StaticExplanationJsValue) -> @js_async.Promise[
    StaticExplanationJsValue,
  ],
  deliver : (String) -> @js_async.Promise[StaticExplanationJsValue],
) -> @js_async.Promise[@node_journal.HostOperationOutcome] {
  @js_async.Promise::from_async(() => {
    let ports : @publication_host.ClientStaticExplanationPorts[
      StaticExplanationJsValue,
      @node_journal.HostError,
    ] = {
      authorize: () => {
        static_explanation_host_result(authorize).map(@node_journal.is_true)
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
                      (plan, facts, context, source_pushdown) => {
                        plan,
                        facts,
                        context,
                        source_pushdown,
                      },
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
