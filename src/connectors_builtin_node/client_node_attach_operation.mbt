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
#external
type NodeAttachOutcome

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
extern "js" fn await_node_attach_scope(
  select : () -> @js_async.Promise[NodeAttachScope],
  done : (NodeAttachScope) -> Unit,
  refused : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] =
  #|async (select, done, refused) => {
  #|  let scope;
  #|  try { scope = await select(); } catch (cause) { refused(cause); return; }
  #|  done(scope);
  #|}

///|
extern "js" fn await_node_attach_authorization(
  authorize : (NodeAttachDefinition) -> @js_async.Promise[Bool],
  original : NodeAttachOriginal,
  done : (Bool) -> Unit,
  refused : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] =
  #|async (authorize, original, done, refused) => {
  #|  let allowed;
  #|  try { allowed = await authorize(original.runDefinition); } catch (cause) { refused(cause); return; }
  #|  done(allowed === true);
  #|}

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
) -> NodeAttachOutcome = "(original) => ({attachment: Object.freeze({ref: original.ref, durability: original.durability, revision: original.revision})})"

///|
extern "js" fn node_attach_failure(
  cause : @node_journal.HostError,
) -> NodeAttachOutcome = "(cause) => ({failure: cause})"

///|
extern "js" fn node_attach_type_error() -> @node_journal.HostError = "() => new TypeError('InvalidClientRunAttach')"

///|
extern "js" fn node_attach_error(code : String) -> @node_journal.HostError = "(code) => Object.assign(new Error(code), {code})"

///|
#export_name("clientNodeAttachRun")
pub fn client_node_attach_run(
  input : NodeAttachInput,
  select : () -> @js_async.Promise[NodeAttachScope],
  lookup : () -> NodeAttachOriginal,
  authorize : (NodeAttachDefinition) -> @js_async.Promise[Bool],
  current : () -> Bool,
) -> @js_async.Promise[NodeAttachOutcome] {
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
        match
          @node_journal.await_host(
            (done, refused) => await_node_attach_scope(select, done, refused),
            _ => (),
            (),
          ) {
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
        @node_journal.await_host(
          (done, refused) => {
            await_node_attach_authorization(authorize, original, done, refused)
          },
          _ => (),
          (),
        ).unwrap_or(false)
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
        node_attach_failure(node_attach_type_error())
      Err(ClientRunAttachDenied) =>
        node_attach_failure(node_attach_error("ClientRunAttachDenied"))
      Err(ClientOperationUnavailable) =>
        node_attach_failure(node_attach_error("ClientOperationUnavailable"))
      Err(AttachHostFailure(cause)) => node_attach_failure(cause)
    }
  })
}
