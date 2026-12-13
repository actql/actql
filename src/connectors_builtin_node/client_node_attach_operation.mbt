///|
#external
type NodeAttachInput

///|
#external
type NodeAttachScope

///|
#external
type NodeAttachOriginal

///|
#external
type NodeAttachDefinition

///|
extern "js" fn node_attach_request(
  input : NodeAttachInput,
  make : (String, String, String, String) -> @publication_host.ClientAttachRequest,
) -> @publication_host.ClientAttachRequest =
  #|(input, make) => {
  #|  const text = value => typeof value === "string" ? value : "";
  #|  const ref = input.ref;
  #|  return make(text(input.principalId), text(ref?.namespaceId),
  #|    text(ref?.authorityScopeCid), text(ref?.runDefinitionCid));
  #|}

///|
extern "js" fn node_attach_scope(
  scope : NodeAttachScope,
  make : (String, String) -> @publication_host.ClientAttachScope,
) -> @publication_host.ClientAttachScope =
  #|(scope, make) => {
  #|  const text = value => typeof value === "string" ? value : "";
  #|  return make(text(scope?.namespaceId), text(scope?.authorityScopeCid));
  #|}

///|
extern "js" fn node_attach_definition(
  original : NodeAttachOriginal,
) -> NodeAttachDefinition = "(original) => original.runDefinition"

///|
extern "js" fn node_attach_lookup(
  lookup : () -> NodeAttachOriginal,
  found : (NodeAttachOriginal) -> NodeAttachOriginal?,
  absent : () -> NodeAttachOriginal?,
) -> NodeAttachOriginal? = "(lookup, found, absent) => { const value = lookup(); return value === undefined ? absent() : found(value); }"

///|
extern "js" fn node_attach_current(current : () -> Bool) -> Bool = "(current) => current() === true"

///|
extern "js" fn node_attach_unavailable(original : NodeAttachOriginal) -> Bool = "(original) => original.operationUnavailable === true"

///|
extern "js" fn node_attach_success(
  original : NodeAttachOriginal,
) -> @node_journal.HostOperationOutcome = "(original) => ({attachment: Object.freeze({ref: original.ref, durability: original.durability, revision: original.revision})})"

///|
#export_name("clientNodeAttachRun")
pub fn client_node_attach_run(
  input : NodeAttachInput,
  select : () -> @js_async.Promise[NodeAttachScope],
  lookup : () -> NodeAttachOriginal,
  authorize : (NodeAttachDefinition) -> @js_async.Promise[Bool],
  current : () -> Bool,
) -> @js_async.Promise[@node_journal.HostOperationOutcome] {
  @js_async.Promise::from_async(() => {
    let request = node_attach_request(input, (
      principal_id,
      namespace_id,
      authority_scope_cid,
      run_definition_cid,
    ) => {
      principal_id,
      scope: { namespace_id, authority_scope_cid, },
      run_definition_cid,
    })
    let ports : @publication_host.ClientAttachPorts[
      NodeAttachOriginal,
      @node_journal.HostError,
    ] = {
      authorized_scope: () => {
        match @node_journal.await_value(select, _ => (), ()) {
          Err(_) => Ok(None)
          Ok(raw) =>
            @node_journal.attempt(() => {
              Some(
                node_attach_scope(raw, (namespace_id, authority_scope_cid) => {
                  namespace_id,
                  authority_scope_cid,
                }),
              )
            })
        }
      },
      lookup: () => {
        @node_journal.attempt(() => {
          node_attach_lookup(lookup, original => Some(original), () => None)
        })
      },
      authorize: original => {
        @node_journal.await_value(
          () => authorize(node_attach_definition(original)),
          _ => (),
          (),
        )
        .map(@node_journal.is_true)
        .unwrap_or(false)
      },
      is_current: () => {
        @node_journal.attempt(() => node_attach_current(current)).unwrap_or(
          false,
        )
      },
      operation_unavailable: node_attach_unavailable,
    }
    match @publication_host.client_attach_run(request, ports) {
      Ok(original) => node_attach_success(original)
      Err(InvalidClientRunAttach) =>
        @node_journal.operation_failure(
          @node_journal.type_error("InvalidClientRunAttach"),
        )
      Err(ClientRunAttachDenied) =>
        @node_journal.operation_refusal("ClientRunAttachDenied")
      Err(ClientOperationUnavailable) =>
        @node_journal.operation_refusal("ClientOperationUnavailable")
      Err(AttachHostFailure(cause)) => @node_journal.operation_failure(cause)
    }
  })
}
