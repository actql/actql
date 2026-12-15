///|
#external
priv type OwnerObservationDrivePorts

///|
extern "js" fn owner_array(
  value : ExplorerHostValue,
) -> FixedArray[ExplorerHostValue] = "value => value"

///|
extern "js" fn owner_indices(value : ExplorerHostValue) -> FixedArray[Int32] = "value => value"

///|
extern "js" fn owner_absent() -> ExplorerHostValue = "() => undefined"

///|
extern "js" fn owner_envelope(
  run_ref : ExplorerHostValue,
  consistency : String,
  ordering : String,
  owners : ExplorerHostValue,
  versions : ExplorerHostValue,
) -> ExplorerHostValue =
  #|(ref, consistency, ordering, owners, revisionVector) => ({ref, consistency, ordering, owners, revisionVector})

///|
extern "js" fn owner_problem(kind : String) -> ExplorerHostValue = "kind => ({kind})"

///|
extern "js" fn owner_unavailable(
  owner : String,
  problem : ExplorerHostValue,
) -> ExplorerHostValue =
  #|(owner, problem) => ({owner, kind:"unavailable", ...(problem === undefined ? {} : {problem})})

///|
extern "js" fn owner_collected(
  source : ExplorerHostValue,
  view : ExplorerHostValue,
  vector : ExplorerHostValue,
  revoked : Bool,
) -> ExplorerHostValue =
  #|(source, view, vector, revoked) => ({source, view, vector, revoked})

///|
extern "js" fn owner_add_read_limit(
  request : ExplorerHostValue,
  max_wire_bytes : Int32,
) -> ExplorerHostValue = "(request, maxWireBytes) => ({...request, maxWireBytes})"

///|
extern "js" fn owner_add_history_limits(
  request : ExplorerHostValue,
  after : ExplorerHostValue,
  max_entries : Int32,
  max_wire_bytes : Int32,
) -> ExplorerHostValue =
  #|(request, after, maxEntries, maxWireBytes) => ({...request, after, maxEntries, maxWireBytes})

///|
extern "js" fn owner_authorize_run(
  ports : OwnerObservationDrivePorts,
) -> @js_async.Promise[ExplorerHostValue] = "ports => ports.authorize()"

///|
extern "js" fn owner_sources(
  ports : OwnerObservationDrivePorts,
) -> @js_async.Promise[ExplorerHostValue] = "ports => ports.sources()"

///|
extern "js" fn owner_call_source(
  source : ExplorerHostValue,
  operation : String,
  request : ExplorerHostValue,
) -> @js_async.Promise[ExplorerHostValue] = "(source, operation, request) => source[operation](request)"

///|
extern "js" fn owner_prepare(
  ports : OwnerObservationDrivePorts,
  sources : ExplorerHostValue,
) -> ExplorerHostValue = "(ports, sources) => ports.prepare(sources)"

///|
extern "js" fn owner_copy(
  ports : OwnerObservationDrivePorts,
  value : ExplorerHostValue,
) -> ExplorerHostValue = "(ports, value) => ports.copy(value)"

///|
extern "js" fn owner_bytes(
  ports : OwnerObservationDrivePorts,
  value : ExplorerHostValue,
) -> Int32 = "(ports, value) => ports.bytes(value)"

///|
extern "js" fn owner_key(
  ports : OwnerObservationDrivePorts,
  owner : ExplorerHostValue,
) -> String = "(ports, owner) => ports.key(owner)"

///|
extern "js" fn owner_snapshot_projection(
  ports : OwnerObservationDrivePorts,
  snapshot : ExplorerHostValue,
  limit : Int32,
) -> ExplorerHostValue = "(ports, snapshot, limit) => ports.snapshot(snapshot, limit)"

///|
extern "js" fn owner_history_plan(
  ports : OwnerObservationDrivePorts,
  owner : ExplorerHostValue,
  formal : Bool,
  cursor : Int32,
) -> ExplorerHostValue = "(ports, owner, formal, cursor) => ports.historyPlan(owner, formal, cursor)"

///|
extern "js" fn owner_history_projection(
  ports : OwnerObservationDrivePorts,
  page : ExplorerHostValue,
  owner : ExplorerHostValue,
  after : ExplorerHostValue,
  entries : Int32,
  limit : Int32,
) -> ExplorerHostValue =
  #|(ports, page, owner, after, entries, limit) => ports.history(page, owner, after, entries, limit)

///|
extern "js" fn owner_snapshot_input(
  version : String,
  run_ref : ExplorerHostValue,
  owner : ExplorerHostValue,
  snapshot : ExplorerHostValue,
) -> ExplorerHostValue = "(version, ref, owner, snapshot) => ({version, ref, owner, snapshot})"

///|
extern "js" fn owner_canonical_wire(
  ports : OwnerObservationDrivePorts,
  input : ExplorerHostValue,
) -> String = "(ports, input) => ports.canonical(input)"

///|
extern "js" fn owner_projection(
  ports : OwnerObservationDrivePorts,
  owner : ExplorerHostValue,
  snapshot : ExplorerHostValue,
  problem : ExplorerHostValue,
  history : ExplorerHostValue,
  head : ExplorerHostValue,
  digest : () -> String,
) -> ExplorerHostValue =
  #|(ports, owner, snapshot, problem, history, head, digest) => ports.project(owner, snapshot, problem, history, head, digest)

///|
extern "js" fn owner_disclosure(
  ports : OwnerObservationDrivePorts,
  collected : FixedArray[ExplorerHostValue],
  keys : FixedArray[String],
) -> ExplorerHostValue = "(ports, collected, keys) => ports.disclose(collected, keys)"

///|
extern "js" fn owner_unmatched(
  ports : OwnerObservationDrivePorts,
  envelope : ExplorerHostValue,
  indices : FixedArray[Int32],
) -> Unit = "(ports, envelope, indices) => ports.unmatched(envelope, indices)"

///|
extern "js" fn owner_fit(
  ports : OwnerObservationDrivePorts,
  view : ExplorerHostValue,
  vector : ExplorerHostValue,
  limit : Int32,
  append_view : () -> Unit,
  append_vector : () -> Unit,
) -> Bool = "(ports, view, vector, limit, appendView, appendVector) => ports.fit(view, vector, limit, appendView, appendVector)"

///|
extern "js" fn owner_cursors(
  request : ExplorerHostValue,
) -> FixedArray[ExplorerHostValue] =
  #|request => request.cursors ?? []

///|
async fn[T] owner_await(
  action : () -> @js_async.Promise[T],
) -> Result[T, @node_journal.HostError] noraise {
  explorer_await(action, "RunObservationAccessDenied")
}

///|
async fn owner_check_run(
  ports : OwnerObservationDrivePorts,
) -> Unit raise ExplorerOperationFailure {
  let allowed = explorer_require(owner_await(() => owner_authorize_run(ports)))
  guard @node_journal.is_true(allowed) else {
    raise ExplorerOperationFailure(
      @node_journal.coded_error("RunObservationAccessDenied"),
    )
  }
}

///|
async fn owner_permitted(
  ports : OwnerObservationDrivePorts,
  source : ExplorerHostValue,
  request : ExplorerHostValue,
) -> Bool raise ExplorerOperationFailure {
  let run = explorer_require(owner_await(() => owner_authorize_run(ports)))
  @node_journal.is_true(run) &&
  @node_journal.is_true(
    explorer_require(
      owner_await(() => owner_call_source(source, "authorize", request)),
    ),
  )
}

///|
extern "js" fn owner_new_array() -> ExplorerHostValue = "() => []"

///|
extern "js" fn owner_append(
  array : ExplorerHostValue,
  value : ExplorerHostValue,
) -> Unit = "(array, value) => {array.push(value)}"

///|
fn owner_hidden(kind : String) -> ExplorerHostValue {
  owner_collected(
    owner_absent(),
    owner_unavailable(kind, owner_absent()),
    owner_absent(),
    false,
  )
}

///|
async fn collect_node_owner(
  request : ExplorerHostValue,
  ports : OwnerObservationDrivePorts,
  source : ExplorerHostValue,
  cursor_keys : FixedArray[String],
  max_entries : Int32,
  acquisition_bytes : Int32,
) -> ExplorerHostValue raise ExplorerOperationFailure {
  if explorer_is(explorer_field(source, "kind"), "problem") {
    let kind = explorer_text(explorer_field(source, "ownerKind"))
    if owner_permitted(ports, source, request) {
      let problem = owner_problem(
        explorer_text(explorer_field(source, "problem")),
      )
      return owner_collected(
        source,
        owner_unavailable(kind, problem),
        owner_absent(),
        false,
      )
    }
    return owner_hidden(kind)
  }
  let owner = explorer_require(
    @node_journal.attempt(() => {
      owner_copy(ports, explorer_field(source, "owner"))
    }),
  )
  let kind = explorer_text(explorer_field(owner, "kind"))
  guard owner_permitted(ports, source, request) else {
    return owner_hidden(kind)
  }
  let acquired = owner_await(() => {
    owner_call_source(
      source,
      "readSnapshot",
      owner_add_read_limit(request, acquisition_bytes),
    )
  })
  let (snapshot, snapshot_problem) = match
    acquired.bind(value => {
      @node_journal.attempt(() => {
        owner_snapshot_projection(ports, value, acquisition_bytes)
      })
    }) {
    Ok(projected) =>
      (
        explorer_field(projected, "snapshot"),
        explorer_field(projected, "snapshotProblem"),
      )
    Err(_) => (owner_absent(), owner_problem("acquisition_failed"))
  }
  guard owner_permitted(ports, source, request) else {
    return owner_hidden(kind)
  }
  let formal = explorer_is(explorer_field(source, "history"), "formal")
  let plan = explorer_require(
    @node_journal.attempt(() => {
      let index = @publication_host.client_owner_observation_match_cursor(
        cursor_keys,
        owner_key(ports, owner),
        formal,
      )
      owner_history_plan(ports, owner, formal, index)
    }),
  )
  let (history, head) = if @node_journal.is_true(explorer_field(plan, "read")) &&
    formal {
    let after = explorer_field(plan, "after")
    let page = owner_await(() => {
      owner_call_source(
        source,
        "readPage",
        owner_add_history_limits(request, after, max_entries, acquisition_bytes),
      )
    })
    match
      page.bind(value => {
        @node_journal.attempt(() => {
          owner_history_projection(
            ports, value, owner, after, max_entries, acquisition_bytes,
          )
        })
      }) {
      Ok(projected) =>
        (
          explorer_field(projected, "history"),
          explorer_field(projected, "head"),
        )
      Err(_) => (owner_problem("acquisition_failed"), owner_absent())
    }
  } else {
    (explorer_field(plan, "history"), owner_absent())
  }
  // Either physical read may have changed authority. Discard all protected facts.
  guard owner_permitted(ports, source, request) else {
    return owner_hidden(kind)
  }
  let projected = explorer_require(
    @node_journal.attempt(() => {
      owner_projection(
        ports,
        owner,
        snapshot,
        snapshot_problem,
        history,
        head,
        () => {
          let input = owner_snapshot_input(
            "actql-owner-snapshot/0.1",
            explorer_field(request, "ref"),
            owner,
            snapshot,
          )
          @publication_host.client_owner_observation_snapshot_cid(
            owner_canonical_wire(ports, input),
          )
        },
      )
    }),
  )
  owner_collected(
    source,
    explorer_field(projected, "view"),
    explorer_field(projected, "vector"),
    false,
  )
}

///|
async fn observe_node_owners(
  request : ExplorerHostValue,
  ports : OwnerObservationDrivePorts,
  max_entries : Int32,
  max_wire_bytes : Int32,
) -> ExplorerHostValue raise ExplorerOperationFailure {
  owner_check_run(ports)
  let supplied = explorer_require(owner_await(() => owner_sources(ports)))
  let sources = explorer_require(
    @node_journal.attempt(() => owner_prepare(ports, supplied)),
  )
  guard !explorer_missing(sources) else {
    raise ExplorerOperationFailure(
      @node_journal.type_error("InvalidClientOwnerObservationSources"),
    )
  }
  owner_check_run(ports)
  let cursors = owner_cursors(request)
  let cursor_keys = explorer_require(
    @node_journal.attempt(() => {
      cursors.map(cursor => owner_key(ports, explorer_field(cursor, "owner")))
    }),
  )
  let owners = owner_new_array()
  let versions = owner_new_array()
  let envelope = owner_envelope(
    explorer_field(request, "ref"),
    "non_atomic",
    "owner_local",
    owners,
    versions,
  )
  let acquisition_bytes = explorer_require(
    @node_journal.attempt(() => {
      owner_unmatched(
        ports,
        envelope,
        FixedArray::makei(cursors.length(), index => index),
      )
      @publication_host.client_owner_observation_acquisition_bytes(
        max_wire_bytes,
        owner_bytes(ports, envelope),
      )
    }),
  )
  guard acquisition_bytes != 0 else {
    raise ExplorerOperationFailure(
      @node_journal.coded_error("ClientOwnerObservationLimit"),
    )
  }
  let collected : Array[ExplorerHostValue] = []
  for source in owner_array(sources) {
    collected.push(
      collect_node_owner(
        request, ports, source, cursor_keys, max_entries, acquisition_bytes,
      ),
    )
  }
  owner_check_run(ports)
  for index, record in collected {
    let source = explorer_field(record, "source")
    if explorer_missing(source) {
      continue
    }
    owner_check_run(ports)
    let permitted = explorer_require(
      owner_await(() => owner_call_source(source, "authorize", request)),
    )
    if !@node_journal.is_true(permitted) {
      let kind = explorer_text(
        explorer_field(explorer_field(record, "view"), "owner"),
      )
      collected[index] = owner_collected(
        source,
        owner_unavailable(kind, owner_absent()),
        owner_absent(),
        true,
      )
    }
  }
  let fits = explorer_require(
    @node_journal.attempt(() => {
      let disclosure = owner_disclosure(
        ports,
        FixedArray::from_array(collected[:]),
        cursor_keys,
      )
      let selected = owner_indices(explorer_field(disclosure, "selected"))
      owner_unmatched(
        ports,
        envelope,
        owner_indices(explorer_field(disclosure, "unmatched")),
      )
      let slot_bytes = @publication_host.client_owner_observation_slot_bytes(
        max_wire_bytes,
        owner_bytes(ports, envelope),
        selected.length(),
      )
      selected
      .iter()
      .all(index => {
        let record = collected[index]
        let view = explorer_field(record, "view")
        let vector = explorer_field(record, "vector")
        owner_fit(
          ports,
          view,
          vector,
          slot_bytes,
          () => owner_append(owners, view),
          () => owner_append(versions, vector),
        )
      })
    }),
  )
  guard fits else {
    raise ExplorerOperationFailure(
      @node_journal.coded_error("ClientOwnerObservationLimit"),
    )
  }
  owner_check_run(ports)
  guard explorer_require(
      @node_journal.attempt(() => owner_bytes(ports, envelope)),
    ) <=
    max_wire_bytes else {
    raise ExplorerOperationFailure(
      @node_journal.coded_error("ClientOwnerObservationLimit"),
    )
  }
  explorer_require(@node_journal.attempt(() => owner_copy(ports, envelope)))
}

///|
fn drive_node_owner_observations(
  request : ExplorerHostValue,
  ports : OwnerObservationDrivePorts,
  max_entries : Int32,
  max_wire_bytes : Int32,
) -> @js_async.Promise[@node_journal.HostOperationOutcome] {
  @js_async.Promise::from_async(() => {
    explorer_host_success(
      observe_node_owners(request, ports, max_entries, max_wire_bytes),
    ) catch {
      ExplorerOperationFailure(cause) => @node_journal.operation_failure(cause)
    }
  })
}
