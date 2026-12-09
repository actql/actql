///|
#external
type NodeInspectValue

///|
#external
type NodeInspectOriginal

///|
#external
priv type NodeInspectState

///|
#external
type NodeInspectOutcome

///|
extern "js" fn await_node_inspect_value(
  action : () -> @js_async.Promise[NodeInspectValue],
  done : (NodeInspectValue) -> Unit,
  refused : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] =
  #|async (action, done, refused) => {
  #|  let value;
  #|  try { value = await action(); } catch (cause) { refused(cause); return; }
  #|  done(value);
  #|}

///|
extern "js" fn node_inspect_allowed(value : NodeInspectValue) -> Bool = "(value) => value === true"

///|
extern "js" fn node_inspect_lookup(
  lookup : () -> NodeInspectOriginal,
  found : (NodeInspectOriginal) -> NodeInspectOriginal?,
  absent : () -> NodeInspectOriginal?,
) -> NodeInspectOriginal? = "(lookup, found, absent) => { const value = lookup(); return value === undefined ? absent() : found(value); }"

///|
extern "js" fn node_inspect_evidence(
  original : NodeInspectOriginal,
  found : (String, String) -> @publication_host.ClientInspectEvidence?,
  absent : () -> @publication_host.ClientInspectEvidence?,
) -> @publication_host.ClientInspectEvidence? =
  #|(original, found, absent) => {
  #|  const evidence = original.runAdmissionEvidence;
  #|  return evidence?.prepared === undefined || evidence.authorization === undefined
  #|    ? absent() : found(evidence.prepared, evidence.authorization);
  #|}

///|
extern "js" fn node_inspect_owners(
  observations : NodeInspectValue,
  owner : (String, String, NodeInspectState?) -> @publication_host.ClientInspectOwner[
    NodeInspectState,
  ],
  snapshot : (NodeInspectState) -> NodeInspectState?,
  absent : () -> NodeInspectState?,
) -> FixedArray[@publication_host.ClientInspectOwner[NodeInspectState]] =
  #|(observations, owner, snapshot, absent) => observations.owners.map(entry => {
  #|  const value = entry.snapshot?.value;
  #|  return owner(entry.kind, entry.owner, value === undefined ? absent() : snapshot(value));
  #|})

///|
extern "js" fn node_inspect_revisions(
  observations : NodeInspectValue,
  revision : (String, String, String, String?) -> @publication_host.ClientInspectRevision,
  cid : (String) -> String?,
  absent : () -> String?,
) -> FixedArray[@publication_host.ClientInspectRevision] =
  #|(observations, revision, cid, absent) => observations.revisionVector.map(entry => {
  #|  const {kind, scopeCid, streamCid} = entry.owner;
  #|  const value = entry.snapshotCid;
  #|  return revision(kind, scopeCid, streamCid, value === undefined ? absent() : cid(value));
  #|})

///|
extern "js" fn node_inspect_success(
  original : NodeInspectOriginal,
  prepared : String,
  authorization : String,
  state : NodeInspectState,
  snapshot_cid : String,
) -> NodeInspectOutcome = "(original, prepared, authorization, state, snapshotCid) => ({original, prepared, authorization, state, snapshotCid})"

///|
extern "js" fn node_inspect_failure(
  cause : @node_journal.HostError,
) -> NodeInspectOutcome = "(cause) => ({failure: cause})"

///|
extern "js" fn node_inspect_error(code : String) -> @node_journal.HostError = "(code) => Object.assign(new Error(code), {code})"

///|
async fn node_inspect_await(
  action : () -> @js_async.Promise[NodeInspectValue],
) -> Result[NodeInspectValue, @node_journal.HostError] {
  @node_journal.await_host(
    (done, refused) => await_node_inspect_value(action, done, refused),
    cause => cause,
    node_inspect_error("ClientOperationUnavailable"),
  )
}

///|
#export_name("clientNodeInspectRun")
pub fn client_node_inspect_run(
  scope_cid : String,
  run_definition_cid : String,
  authorize : () -> @js_async.Promise[NodeInspectValue],
  require_current : () -> Unit,
  lookup : () -> NodeInspectOriginal,
  observe : () -> @js_async.Promise[NodeInspectValue],
) -> @js_async.Promise[NodeInspectOutcome] {
  @js_async.Promise::from_async(() => {
    let ports : @publication_host.ClientInspectPorts[
      NodeInspectOriginal,
      NodeInspectState,
      @node_journal.HostError,
    ] = {
      authorize: () => node_inspect_await(authorize).map(node_inspect_allowed),
      require_current: () => @node_journal.attempt(require_current),
      lookup: () => {
        @node_journal.attempt(() => {
          node_inspect_lookup(lookup, value => Some(value), () => None)
        })
      },
      evidence: original => {
        @node_journal.attempt(() => {
          node_inspect_evidence(
            original,
            (prepared, authorization) => Some({ prepared, authorization, }),
            () => None,
          )
        })
      },
      observe: () => {
        node_inspect_await(observe).bind(raw => {
          @node_journal.attempt(() => {
            let owners = node_inspect_owners(
              raw,
              (kind, name, snapshot) => { kind, name, snapshot, },
              value => Some(value),
              () => None,
            )
            let revisions = node_inspect_revisions(
              raw,
              (kind, scope_cid, stream_cid, snapshot_cid) => {
                kind,
                scope_cid,
                stream_cid,
                snapshot_cid,
              },
              value => Some(value),
              () => None,
            )
            { owners, revisions, }
          })
        })
      },
    }
    match
      @publication_host.client_inspect_saved_run(
        scope_cid, run_definition_cid, ports,
      ) {
      Ok(selection) =>
        node_inspect_success(
          selection.original,
          selection.evidence.prepared,
          selection.evidence.authorization,
          selection.state,
          selection.snapshot_cid,
        )
      Err(RunObservationAccessDenied) =>
        node_inspect_failure(node_inspect_error("RunObservationAccessDenied"))
      Err(ClientOperationUnavailable) =>
        node_inspect_failure(node_inspect_error("ClientOperationUnavailable"))
      Err(InspectHostFailure(cause)) => node_inspect_failure(cause)
    }
  })
}
