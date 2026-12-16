///|
#external
pub type NodeQueryValue

///|
extern "js" fn absent_node_query_value() -> NodeQueryValue = "() => undefined"

///|
extern "js" fn reject_node_query(
  cause : @node_journal.HostError,
) -> NodeQueryValue = "cause => Promise.reject(cause)"

///|
pub(all) struct NodeQueryWorkspacePorts {
  begin : () -> Unit
  close : (@node_journal.HostError) -> Unit
  work : () -> @js_async.Promise[NodeQueryValue]
  refused : (@node_journal.HostError) -> @node_journal.HostError
}

///|
extern "js" fn no_node_query_failure() -> @node_journal.HostError = "() => undefined"

///|
#export_name("clientRunNodeQueryWorkspace")
pub fn client_run_node_query_workspace(
  ports : NodeQueryWorkspacePorts,
) -> @js_async.Promise[NodeQueryValue] {
  @js_async.Promise::from_async(() => {
    try {
      restore_effect_port(ports.begin)
      let result = await_effect_restore_port(ports.work) catch {
        NodeEffectRestoreHostFailure(cause) => {
          restore_effect_port(() => (ports.close)(cause))
          return reject_node_query((ports.refused)(cause))
        }
      }
      restore_effect_port(() => (ports.close)(no_node_query_failure()))
      result
    } catch {
      NodeEffectRestoreHostFailure(cause) => reject_node_query(cause)
    }
  })
}

///|
pub(all) struct NodeQueryAttachPorts {
  check_abort : () -> Unit
  authorize : (NodeQueryValue?) -> @js_async.Promise[Bool]
  begin : () -> Unit
  close : (@node_journal.HostError) -> Unit
  attach : (NodeQueryValue?) -> @js_async.Promise[NodeQueryValue]
}

///|
#export_name("clientRunNodeQueryAttach")
pub fn client_run_node_query_attach(
  operation : NodeQueryValue,
  retained : Bool,
  ports : NodeQueryAttachPorts,
) -> @js_async.Promise[NodeQueryValue] {
  @js_async.Promise::from_async(() => {
    try {
      restore_effect_port(ports.check_abort)
      let original = if retained { Some(operation) } else { None }
      if retained &&
        !await_effect_restore_port(() => (ports.authorize)(original)) {
        return reject_node_query(
          @node_journal.coded_error("ClientConnectionDenied"),
        )
      }
      await_effect_restore_port(() => {
        client_run_node_query_workspace({
          begin: ports.begin,
          close: ports.close,
          work: () => (ports.attach)(original),
          refused: cause => cause,
        })
      })
    } catch {
      NodeEffectRestoreHostFailure(cause) => reject_node_query(cause)
    }
  })
}

///|
pub(all) struct NodeQueryStatusPorts {
  check_abort : () -> Unit
  read_connection : () -> Bool
  write_connection : () -> Bool
  authorize : () -> @js_async.Promise[Bool]
  authorize_current : () -> Bool
  denied : () -> Unit
}

///|
pub struct NodeQueryStatus {
  ports : NodeQueryStatusPorts
  dispatch : Bool
  internal_stop : Bool
  mut admitted : Bool
  mut settling : Bool
  mut release_started : Bool
  readers : Array[NodeQueryReader]
  generations : Array[() -> Unit]
  mut failure : @node_journal.HostError
}

///|
pub(all) struct NodeQueryReader {
  close : () -> @js_async.Promise[NodeQueryValue]
  pending : () -> Bool
}

///|
#export_name("clientOwnNodeQueryStatus")
pub fn client_own_node_query_status(
  ports : NodeQueryStatusPorts,
  dispatch : Bool,
  signed : Bool,
) -> NodeQueryStatus {
  {
    ports,
    dispatch,
    internal_stop: dispatch && signed,
    admitted: false,
    settling: false,
    release_started: false,
    readers: [],
    generations: [],
    failure: no_node_query_failure(),
  }
}

///|
fn NodeQueryStatus::check_abort(self : Self) -> Unit {
  if !self.settling {
    (self.ports.check_abort)()
  }
}

///|
fn NodeQueryStatus::check_current(self : Self) -> Bool {
  self.check_abort()
  let connected = if self.dispatch {
    (self.ports.write_connection)()
  } else {
    (self.ports.read_connection)()
  }
  connected && (self.internal_stop || (self.ports.authorize_current)())
}

///|
#export_name("clientNodeQueryStatusAuthorized")
pub fn client_node_query_status_authorized(state : NodeQueryStatus) -> Bool {
  state.check_abort()
  state.admitted
}

///|
#export_name("clientAuthorizeNodeQueryStatus")
pub fn client_authorize_node_query_status(
  state : NodeQueryStatus,
) -> @js_async.Promise[Bool] {
  @js_async.Promise::from_async(() => {
    let allowed = state.internal_stop || (state.ports.authorize)().wait()
    state.admitted = allowed && state.check_current()
    state.admitted
  })
}

///|
#export_name("clientConfirmNodeQueryStatus")
pub fn client_confirm_node_query_status(state : NodeQueryStatus) -> Unit {
  state.admitted = state.check_current()
  if !state.admitted {
    (state.ports.denied)()
  }
}

///|
#export_name("clientSettleNodeQueryStatus")
pub fn client_settle_node_query_status(
  state : NodeQueryStatus,
  issued : Bool,
) -> Unit {
  if issued {
    client_confirm_node_query_status(state)
  }
  state.settling = issued
}

///|
#export_name("clientBeginNodeQueryStatusObservation")
pub fn client_begin_node_query_status_observation(
  state : NodeQueryStatus,
) -> Unit {
  state.release_started = false
  client_confirm_node_query_status(state)
}

///|
#export_name("clientKeepNodeQueryReader")
pub fn client_keep_node_query_reader(
  state : NodeQueryStatus,
  reader : NodeQueryReader,
) -> Unit {
  state.readers.push(reader)
}

///|
#export_name("clientKeepNodeQueryGeneration")
pub fn client_keep_node_query_generation(
  state : NodeQueryStatus,
  current : () -> Unit,
) -> Unit {
  state.generations.push(current)
}

///|
#export_name("clientCheckNodeQueryGenerations")
pub fn client_check_node_query_generations(state : NodeQueryStatus) -> Unit {
  for current in state.generations {
    current()
  }
}

///|
#export_name("clientNodeQueryReaderPending")
pub fn client_node_query_reader_pending(state : NodeQueryStatus) -> Bool {
  state.readers.any(reader => (reader.pending)())
}

///|
#export_name("clientRetryNodeQueryReaders")
pub fn client_retry_node_query_readers(
  state : NodeQueryStatus,
) -> @js_async.Promise[Bool] {
  @js_async.Promise::from_async(() => {
    let readers = state.readers.copy()
    for index = readers.length(); index > 0; index = index - 1 {
      (readers[index - 1].close)().wait() |> ignore
    }
    client_node_query_reader_pending(state)
  })
}

///|
pub(all) struct NodeQueryStatusReadPorts {
  read : () -> @js_async.Promise[NodeQueryValue]
  finish : () -> Unit
  pending : (@node_journal.HostError) -> Unit
}

///|
async fn release_node_query_status(
  state : NodeQueryStatus,
  ports : NodeQueryStatusReadPorts,
) -> Unit raise NodeEffectRestoreFailure {
  state.release_started = true
  let failure = try {
    await_effect_restore_port(() => client_retry_node_query_readers(state))
    |> ignore
    None
  } catch {
    NodeEffectRestoreHostFailure(cause) => Some(cause)
  }
  if client_node_query_reader_pending(state) {
    restore_effect_port(() => (ports.pending)(state.failure))
  }
  state.readers.clear()
  state.generations.clear()
  restore_effect_port(ports.finish)
  if failure is Some(cause) {
    raise NodeEffectRestoreHostFailure(cause)
  }
}

///|
#export_name("clientReleaseNodeQueryStatus")
pub fn client_release_node_query_status(
  state : NodeQueryStatus,
  ports : NodeQueryStatusReadPorts,
) -> @js_async.Promise[NodeQueryValue] {
  @js_async.Promise::from_async(() => {
    try {
      release_node_query_status(state, ports)
      absent_node_query_value()
    } catch {
      NodeEffectRestoreHostFailure(cause) => reject_node_query(cause)
    }
  })
}

///|
#export_name("clientReadNodeQueryStatus")
pub fn client_read_node_query_status(
  state : NodeQueryStatus,
  ports : NodeQueryStatusReadPorts,
) -> @js_async.Promise[NodeQueryValue] {
  @js_async.Promise::from_async(() => {
    try {
      let value = await_effect_restore_port(ports.read) catch {
        NodeEffectRestoreHostFailure(cause) => {
          state.failure = cause
          if !state.release_started {
            release_node_query_status(state, ports)
          }
          return reject_node_query(cause)
        }
      }
      if !state.release_started {
        release_node_query_status(state, ports)
      }
      value
    } catch {
      NodeEffectRestoreHostFailure(cause) => reject_node_query(cause)
    }
  })
}

///|
#export_name("clientFundNodeQueryConstruction")
pub fn client_fund_node_query_construction(
  bytes : Int64,
  fund : (Int32) -> Unit,
) -> Bool {
  if bytes < 0L || bytes > 2147483647L {
    return false
  }
  fund(bytes.to_int())
  true
}

///|
#export_name("clientSelectNodeQueryStatusEvidence")
pub fn client_select_node_query_status_evidence(
  published : Bool,
  committed : Bool,
  retained_kind : String?,
) -> Int32 {
  if published {
    0
  } else if committed {
    1
  } else {
    match retained_kind {
      Some("retained") => 2
      Some(_) => 3
      None => 4
    }
  }
}

///|
pub struct NodeQueryDebugOwner {
  reopening : Set[String]
}

///|
#export_name("clientOwnNodeQueryDebug")
pub fn client_own_node_query_debug() -> NodeQueryDebugOwner {
  { reopening: Set([]), }
}

///|
#export_name("clientResumeNodeQueryDebug")
pub fn client_resume_node_query_debug(
  owner : NodeQueryDebugOwner,
  key : String,
  live : () -> Bool,
  resume_live : () -> @js_async.Promise[NodeQueryValue],
  reopen : () -> @js_async.Promise[NodeQueryValue],
) -> @js_async.Promise[NodeQueryValue] {
  @js_async.Promise::from_async(() => {
    try {
      guard !owner.reopening.contains(key) else {
        return reject_node_query(
          @node_journal.coded_error("ClientRunDebugEntryRevisionConflict"),
        )
      }
      if restore_effect_port(live) {
        return await_effect_restore_port(resume_live)
      }
      owner.reopening.insert(key)
      let value = await_effect_restore_port(reopen) catch {
        NodeEffectRestoreHostFailure(cause) => {
          owner.reopening.remove(key)
          return reject_node_query(cause)
        }
      }
      owner.reopening.remove(key)
      value
    } catch {
      NodeEffectRestoreHostFailure(cause) => reject_node_query(cause)
    }
  })
}

///|
#external
priv type NodeQueryDebugReady

///|
extern "js" fn new_node_query_debug_ready() -> NodeQueryDebugReady = "() => Promise.withResolvers()"

///|
extern "js" fn NodeQueryDebugReady::notify(self : Self) -> () -> Unit = "ready => ready.resolve"

///|
extern "js" fn NodeQueryDebugReady::before_finished(
  self : Self,
  finished : () -> NodeQueryValue,
) -> @js_async.Promise[Bool] =
  #|(ready, finished) => Promise.race([
  #|  ready.promise.then(() => true), Promise.resolve(finished()).then(() => false),
  #|])

///|
pub(all) struct NodeQueryDebugEntryPorts {
  retain_input : () -> NodeQueryValue
  prepare : () -> @js_async.Promise[NodeQueryValue]
  current : () -> Unit
  assert_intent : (NodeQueryValue) -> Unit
  supports_entry : (NodeQueryValue) -> Bool
  retain_request : (NodeQueryValue) -> Unit
  attach_request : (NodeQueryValue) -> NodeQueryValue
  matches_request : (NodeQueryValue, NodeQueryValue) -> Bool
  bind_request : (NodeQueryValue, NodeQueryValue) -> Unit
  open_entry : (NodeQueryValue, () -> Unit) -> @js_async.Promise[NodeQueryValue]
  finished : () -> NodeQueryValue
  finish_input : (NodeQueryValue) -> Unit
  retain_failure : (NodeQueryValue, @node_journal.HostError) -> @node_journal.HostError
  resume_live : () -> @js_async.Promise[NodeQueryValue]
}

///|
#export_name("clientOpenNodeQueryDebugEntry")
pub fn client_open_node_query_debug_entry(
  ports : NodeQueryDebugEntryPorts,
) -> @js_async.Promise[NodeQueryValue] {
  @js_async.Promise::from_async(() => {
    try {
      let input = restore_effect_port(ports.retain_input)
      try {
        let prepared = await_effect_restore_port(ports.prepare)
        restore_effect_port(ports.current)
        restore_effect_port(() => (ports.assert_intent)(prepared))
        guard restore_effect_port(() => (ports.supports_entry)(prepared)) else {
          raise effect_restore_unavailable(
            "ClientRunDebugEntryOriginalUnavailable",
          )
        }
        restore_effect_port(() => (ports.retain_request)(prepared))
        let request = restore_effect_port(() => (ports.attach_request)(prepared))
        guard restore_effect_port(() => {
          (ports.matches_request)(request, prepared)
        }) else {
          raise effect_restore_unavailable(
            "ClientRunDebugEntryOriginalUnavailable",
          )
        }
        restore_effect_port(() => (ports.bind_request)(request, prepared))
        let ready = new_node_query_debug_ready()
        await_effect_restore_port(() => {
          (ports.open_entry)(request, ready.notify())
        })
        |> ignore
        guard await_effect_restore_port(() => {
          ready.before_finished(ports.finished)
        }) else {
          raise effect_restore_unavailable(
            "ClientRunDebugEntryOriginalUnavailable",
          )
        }
        restore_effect_port(() => (ports.finish_input)(input))
      } catch {
        NodeEffectRestoreHostFailure(cause) =>
          return reject_node_query((ports.retain_failure)(input, cause))
      }
      restore_effect_port(ports.current)
      await_effect_restore_port(ports.resume_live)
    } catch {
      NodeEffectRestoreHostFailure(cause) => reject_node_query(cause)
    }
  })
}

///|
pub struct NodeQueryMetadata {
  points : @publication_host.ClientJournalPointSelection
  mut original : NodeQueryValue?
}

///|
#export_name("clientOwnNodeQueryMetadata")
pub fn client_own_node_query_metadata() -> NodeQueryMetadata {
  {
    points: @publication_host.new_client_journal_point_selection(),
    original: None,
  }
}

///|
#export_name("clientNodeQueryMetadataCurrent")
pub fn client_node_query_metadata_current(
  owner : NodeQueryMetadata,
  current : () -> Bool,
  matches : (@publication_host.ClientJournalPointSelection) -> Bool,
) -> Bool {
  current() && (owner.original is None || matches(owner.points))
}

///|
#export_name("clientReadNodeQueryMetadataOriginal")
pub fn client_read_node_query_metadata_original(
  owner : NodeQueryMetadata,
  policy : @publication_host.ClientLocalNodeValuesInstalledPolicy?,
  current : () -> Bool,
  matches : ((@publication_host.ClientJournalPointSelection) -> Bool)?,
  read : (
    @publication_host.ClientLocalNodeValuesInstalledPolicy,
    @publication_host.ClientJournalPointSelection,
  ) -> NodeQueryValue,
) -> NodeQueryValue {
  guard policy is Some(policy) &&
    current() &&
    (matches is None || matches.unwrap()(owner.points)) else {
    @node_journal.abort_write(
      @node_journal.coded_error("RunObservationAccessDenied"),
    )
    return absent_node_query_value()
  }
  read(policy, owner.points)
}

///|
#export_name("clientReadNodeQueryMetadata")
pub fn client_read_node_query_metadata(
  owner : NodeQueryMetadata,
  current : () -> Bool,
  load : () -> NodeQueryValue,
) -> NodeQueryValue {
  if !current() {
    @node_journal.abort_write(
      @node_journal.coded_error("RunObservationAccessDenied"),
    )
  }
  match owner.original {
    Some(original) => original
    None => {
      let original = load()
      owner.original = Some(original)
      original
    }
  }
}

///|
extern "js" fn node_query_metadata(
  definition : String,
  program : String,
  prepared : String,
  authorization : String,
  debug_park : Bool,
  plan : NodeQueryValue,
) -> NodeQueryValue =
  #|(definitionWire, programDefinitionCid, prepared, authorization, hasDebugPark, plan) =>
  #|  Object.freeze({definitionWire, programDefinitionCid, prepared, authorization, hasDebugPark, ...plan})

///|
extern "js" fn node_query_metadata_plan(
  compiled : String,
  view : String,
) -> NodeQueryValue =
  #|(compiledPlanWire, planViewWire) =>
  #|  ({logicalPlanOriginal: Object.freeze({compiledPlanWire, planViewWire})})

///|
extern "js" fn node_query_sample_metadata(
  definition : String,
  program : String,
  plan : NodeQueryValue,
) -> NodeQueryValue = "(definitionWire, programDefinitionCid, plan) => ({definitionWire, programDefinitionCid, ...plan})"

///|
extern "js" fn node_query_sample_plan(
  compiled : String,
  view : String,
) -> NodeQueryValue = "(compiledPlanWire, planViewWire) => ({compiledPlanWire, planViewWire})"

///|
extern "js" fn node_query_metadata_failure(
  cause : @node_journal.HostError,
) -> @node_journal.HostError = "cause => Object.assign(new Error('MoonBitHostFailure', {cause}), {code: 'MoonBitHostFailure'})"

///|
#export_name("clientProjectNodeQueryMetadata")
pub fn client_project_node_query_metadata(
  saved : @publication_host.ClientLocalSavedRunOriginal,
  bind_records : () -> ClientNodePublicationRead,
  select_plan : Bool,
  sample : Bool,
) -> NodeQueryValue {
  let records = if select_plan { Some(bind_records()) } else { None }
  match client_journal_saved_run_metadata(saved, records) {
    Err(cause) => {
      @node_journal.abort_write(node_query_metadata_failure(cause))
      absent_node_query_value()
    }
    Ok(None) => {
      if !sample {
        @node_journal.abort_write(
          @node_journal.coded_error("ClientOperationUnavailable"),
        )
      }
      absent_node_query_value()
    }
    Ok(Some((definition, program, prepared, authorization, plan, debug_park))) =>
      if sample {
        node_query_sample_metadata(
          definition,
          program,
          plan
          .map(pair => node_query_sample_plan(pair.0, pair.1))
          .unwrap_or(absent_node_query_value()),
        )
      } else {
        node_query_metadata(
          definition,
          program,
          prepared,
          authorization,
          debug_park,
          plan
          .map(pair => node_query_metadata_plan(pair.0, pair.1))
          .unwrap_or(absent_node_query_value()),
        )
      }
  }
}

///|
pub(all) struct NodeQueryExplanationExtent {
  storedBytes : Double
  contextBytes : Double
  invocationTemplateBytes : Double
}

///|
#export_name("clientNodeQueryExplanationExtent")
pub fn client_node_query_explanation_extent(
  definition : String,
  compiled : String?,
  plan : String?,
  facts : String?,
  context : String?,
  template : String?,
  attempts : String?,
  measure_wire : (String) -> Double,
) -> NodeQueryExplanationExtent {
  fn wire_bytes(wire : String?) -> Double {
    match wire {
      None => 0.0
      Some(wire) => measure_wire(wire)
    }
  }
  let context_bytes = wire_bytes(context)
  let template_bytes = wire_bytes(template)
  let header = if context_bytes > 0.0 { 206.0 } else { 142.0 }
  let stored = header +
    wire_bytes(Some(definition)) +
    wire_bytes(compiled) +
    wire_bytes(plan) +
    wire_bytes(facts) +
    context_bytes +
    template_bytes +
    wire_bytes(attempts)
  {
    storedBytes: stored,
    contextBytes: context_bytes,
    invocationTemplateBytes: template_bytes,
  }
}

///|
extern "js" fn node_query_result_names(
  state : NodeQueryValue,
) -> FixedArray[String] = "state => Object.keys(state.result_availability)"

///|
extern "js" fn node_query_result_state(
  state : NodeQueryValue,
  name : String,
) -> String = "(state, name) => state.result_availability[name].state"

///|
extern "js" fn node_query_run_status(state : NodeQueryValue) -> String = "state => state.status"

///|
extern "js" fn node_query_lookup_kind(found : NodeQueryValue) -> String = "found => found.kind"

///|
extern "js" fn node_query_lookup_ref(found : NodeQueryValue) -> NodeQueryValue = "found => found.ref"

///|
extern "js" fn node_query_not_started() -> NodeQueryValue = "() => ({state: 'not_started'})"

///|
extern "js" fn node_query_started_unknown(
  reference : NodeQueryValue,
) -> NodeQueryValue = "reference => ({state: 'started_unknown', ref: reference})"

///|
extern "js" fn node_query_completed(
  reference : NodeQueryValue,
  names : FixedArray[String],
) -> NodeQueryValue = "(reference, resultNames) => ({state: 'completed_retained', ref: reference, resultNames})"

///|
#export_name("clientInspectNodeQueryAcquisition")
pub fn client_inspect_node_query_acquisition(
  lookup : () -> @js_async.Promise[NodeQueryValue],
  physical_start : (NodeQueryValue) -> Bool,
  observe : (NodeQueryValue) -> @js_async.Promise[NodeQueryValue],
) -> @js_async.Promise[NodeQueryValue] {
  @js_async.Promise::from_async(() => {
    try {
      let found = await_effect_restore_port(lookup)
      match node_query_lookup_kind(found) {
        "not_found" | "held" => return node_query_not_started()
        "found" => ()
        _ => raise effect_restore_unavailable("AcquisitionInspectionDenied")
      }
      let reference = node_query_lookup_ref(found)
      if !restore_effect_port(() => physical_start(reference)) {
        return node_query_not_started()
      }
      let state = await_effect_restore_port(() => observe(reference))
      if node_query_run_status(state) != "succeeded" {
        return node_query_started_unknown(reference)
      }
      let names = node_query_result_names(state)
      if names.length() == 0 {
        return node_query_started_unknown(reference)
      }
      for name in names {
        if node_query_result_state(state, name) != "available" {
          return node_query_started_unknown(reference)
        }
      }
      node_query_completed(reference, names)
    } catch {
      NodeEffectRestoreHostFailure(cause) => reject_node_query(cause)
    }
  })
}

///|
extern "js" fn node_query_value_missing(value : NodeQueryValue) -> Bool = "value => value === undefined"

///|
#export_name("clientRequireNodeQueryDebugEntry")
pub fn client_require_node_query_debug_entry(
  entry : NodeQueryValue,
) -> NodeQueryValue {
  if node_query_value_missing(entry) {
    @node_journal.abort_write(
      @node_journal.coded_error("ClientRunDebugEntryOriginalUnavailable"),
    )
  }
  entry
}

///|
#export_name("clientAssertNodeQueryDebugCurrent")
pub fn client_assert_node_query_debug_current(
  actor : () -> Bool,
  current : () -> Bool,
) -> Bool {
  if !actor() || !current() {
    @node_journal.abort_write(
      @node_journal.coded_error("ClientRunDebugEntryDenied"),
    )
  }
  true
}

///|
#export_name("clientAuthorizeNodeQueryRead")
pub fn client_authorize_node_query_read(
  connected : () -> Bool,
  allowed : () -> @js_async.Promise[Bool],
  current : () -> Bool,
) -> @js_async.Promise[Bool] {
  @js_async.Promise::from_async(() => {
    connected() && allowed().wait() && current()
  })
}

///|
#export_name("clientAuthorizeNodeQueryHistory")
pub fn client_authorize_node_query_history(
  connected : () -> Bool,
  allowed : () -> Bool,
) -> Bool {
  connected() && allowed() && connected()
}

///|
#export_name("clientAuthorizeNodeQuerySample")
pub fn client_authorize_node_query_sample(
  connected : () -> Bool,
  read_run : () -> Bool,
  read_sample : () -> Bool,
) -> Bool {
  connected() && read_run() && read_sample()
}

///|
#export_name("clientRecheckNodeQueryOriginal")
pub fn client_recheck_node_query_original(
  matches : () -> Bool,
  original : NodeQueryValue,
  reread : () -> NodeQueryValue,
) -> NodeQueryValue {
  if matches() {
    original
  } else {
    reread()
  }
}

///|
pub(all) struct NodeQueryDebugInspection {
  can_resume : Bool
  live_task : Bool
}

///|
#export_name("clientNodeQueryDebugInspection")
pub fn client_node_query_debug_inspection(
  enabled : Bool,
  authorize : () -> Bool,
  live : () -> Bool,
  ready : () -> Bool,
) -> NodeQueryDebugInspection {
  let can_resume = enabled && authorize()
  { can_resume, live_task: can_resume && live() && ready(), }
}

///|
#export_name("clientReadNodeQueryEffectSources")
pub fn client_read_node_query_effect_sources(
  installed : Bool,
  read : () -> FixedArray[NodeQueryValue],
  check_abort : () -> Unit,
  refusal : () -> NodeQueryValue,
) -> FixedArray[NodeQueryValue] {
  if !installed {
    return []
  }
  match @node_journal.attempt(read) {
    Ok(sources) => sources
    Err(_) => {
      check_abort()
      [refusal()]
    }
  }
}
