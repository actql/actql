///|
/// Bind the shared operation to the configured Journal's physical read.
#export_name("clientNodeLookupControlOperation")
pub fn client_node_lookup_control_operation(
  operation_wire : String,
  current : () -> Bool,
  read : NodeControlHistoryRead,
  fund_metadata : (Int32) -> Unit,
  fund_construction : (Int64) -> Unit,
  max_definition_bytes : Int32,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, String] {
  @publication.read_control_operation_history(
    operation_wire,
    current,
    reference => {
      read_configured_control_history(
        reference, read, current, fund_metadata, fund_construction, max_definition_bytes,
      )
    },
    max_wire_bytes,
    max_nodes,
    max_depth,
  ).map_err(issue => {
    match issue {
      @publication.ControlHistoryReadDenied => "RunObservationAccessDenied"
      @publication.InvalidControlHistoryLookup =>
        "InvalidClientHostControlOperationLookup"
      @publication.ControlHistoryReadLimit => "RunControlReadLimit"
      @publication.CorruptControlHistoryReceipt => "ClientRunDebugEntryCorrupt"
      @publication.ControlHistoryOriginalIssue(code) => code
    }
  })
}

///|
#export_name("clientNodeLocalDebugEvidenceLimits")
pub fn client_node_local_debug_evidence_limits() -> (Int32, Int32, Int32) {
  @publication.local_debug_control_evidence_limits()
}

///|
#external
type NodeLocalDebugResumeReply

///|
#external
type NodeLocalDebugResumeDispatch

///|
#external
type NodeLocalDebugResumeDelivery

///|
extern "js" fn node_debug_resume_dispatch(
  start : () -> NodeLocalDebugResumeDispatch,
  complete : (String, String, Double) -> NodeLocalDebugResumeDelivery,
) -> NodeLocalDebugResumeDelivery =
  #|(start, complete) => {
  #|  const received = (value) => {
  #|    const kind = value?.kind;
  #|    if (kind === 'resume_accepted') return complete(kind, value.commandCid, value.revision);
  #|    return complete(kind === 'expired' ? 'expired' : '', '', 0);
  #|  };
  #|  const rejected = (cause) => {
  #|    if (cause?.code === 'ClientRunDebugEntryDenied') return complete('denied', '', 0);
  #|    if (cause?.outcome === 'unknown' || cause?.code === 'ClientRunDebugEntryReconciliationRequired') return complete('unknown', '', 0);
  #|    throw cause;
  #|  };
  #|  let result;
  #|  try { result = start(); }
  #|  catch (cause) { return rejected(cause); }
  #|  if (result instanceof Promise) return (async () => {
  #|    let value;
  #|    try { value = await result; }
  #|    catch (cause) { return rejected(cause); }
  #|    return received(value);
  #|  })();
  #|  return received(result);
  #|}

///|
extern "js" fn NodeLocalDebugResumeReply::found(self : Self) -> Bool = "(reply) => reply.state === 'found'"

///|
extern "js" fn node_debug_resume_unknown(
  wire : String,
) -> NodeLocalDebugResumeReply = "(wire) => Object.freeze(JSON.parse(wire))"

///|
extern "js" fn node_debug_resume_refuse(
  code : String,
) -> NodeLocalDebugResumeDelivery = "(code) => { throw Object.assign(new Error(code), {code}); }"

///|
#export_name("clientNodeProjectDebugResumeReply")
pub fn client_node_project_debug_resume_reply(
  command_cid : String,
  accepted_from_revision : Double,
  start : () -> NodeLocalDebugResumeDispatch,
  finish_command : () -> Unit,
  read_receipt : () -> NodeLocalDebugResumeReply,
  deliver : (NodeLocalDebugResumeReply) -> NodeLocalDebugResumeDelivery,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> NodeLocalDebugResumeDelivery {
  node_debug_resume_dispatch(start, (kind, observed_cid, observed_revision) => {
    let observed : @publication.LocalDebugResumeCompletion = match kind {
      "resume_accepted" => ResumeAccepted(observed_cid, observed_revision)
      "expired" => ResumeExpired
      "denied" => ResumeDenied
      "unknown" => ResumeAcceptanceUnknown
      _ => InvalidResumeAcceptance
    }
    match
      @publication.project_local_debug_resume_reply(
        command_cid,
        accepted_from_revision,
        observed,
        finish_command,
        () => {
          let reply = read_receipt()
          if reply.found() {
            Some(reply)
          } else {
            None
          }
        },
        node_debug_resume_unknown,
        max_bytes,
        max_nodes,
        max_depth,
      ) {
      Ok(reply) => deliver(reply)
      Err(@publication.InvalidLocalDebugResumeReply) =>
        node_debug_resume_refuse("InvalidClientHostControlOperationLookup")
      Err(@publication.LocalDebugResumeExpired) =>
        node_debug_resume_refuse("ClientRunDebugEntryExpired")
      Err(@publication.LocalDebugResumeDenied) =>
        node_debug_resume_refuse("RunObservationAccessDenied")
      Err(@publication.LocalDebugResumeReplyLimit) =>
        node_debug_resume_refuse("RunControlReadLimit")
    }
  })
}

///|
#external
priv type NodeControlHistoryRow

///|
#external
type NodeControlHistoryRead

///|
extern "js" fn NodeControlHistoryRead::select(
  self : Self,
  namespace_name : String,
  scope : String,
  run : String,
  operation : String,
  receipt_bytes : Int32,
  receipt_cid : String,
  definition_bytes : Int32,
  present : (NodeControlHistoryRow) -> NodeControlHistoryRow?,
  absent : () -> NodeControlHistoryRow?,
) -> NodeControlHistoryRow? =
  #|(read, namespace, scope, run, operation, bytes, cid, definitionBytes, present, absent) => {
  #|  const row = read(namespace, scope, run, operation, bytes, bytes === 0 ? null : cid, definitionBytes);
  #|  return row === undefined ? absent() : present(row);
  #|}

///|
extern "js" fn NodeControlHistoryRow::text(
  self : Self,
  field : String,
) -> String = "(row, field) => typeof row[field] === 'string' ? row[field] : ''"

///|
extern "js" fn NodeControlHistoryRow::integer(
  self : Self,
  field : String,
) -> Int64 = "(row, field) => Number.isSafeInteger(row[field]) ? BigInt(row[field]) : -1n"

///|
extern "js" fn NodeControlHistoryRow::is_null(
  self : Self,
  field : String,
) -> Bool = "(row, field) => row[field] === null"

///|
extern "js" fn NodeControlHistoryRow::columns(
  self : Self,
) -> FixedArray[String] = "(row) => Object.keys(row)"

///|
extern "js" fn NodeControlHistoryRow::same_field(
  self : Self,
  other : Self,
  field : String,
) -> Bool = "(before, after, field) => Object.hasOwn(after, field) && before[field] === after[field]"

///|
fn control_history_text(
  value : @identity.CanonicalValue,
  field : String,
) -> String {
  match @identity.object_field(value, field) {
    Some(@identity.String(text)) => text
    _ => ""
  }
}

///|
fn control_history_revision(
  value : @identity.CanonicalValue,
  field : String,
) -> Int64 {
  match @identity.object_field(value, field) {
    Some(@identity.Number(revision)) => revision.to_int64()
    _ => -1L
  }
}

///|
fn valid_control_history_row(row : NodeControlHistoryRow) -> Bool {
  let paused_at = row.integer("paused_at")
  let expires_at = row.integer("expires_at")
  let accepted_at = row.integer("resume_accepted_at")
  let parked = row.is_null("resume_wire")
  guard paused_at >= 0L &&
    paused_at < expires_at &&
    (if parked {
      row.is_null("resume_accepted_at")
    } else {
      row.text("resume_wire") != "" &&
      accepted_at >= paused_at &&
      accepted_at < expires_at
    }) else {
    return false
  }
  // The SQL tags both sides of the selection, including an entry-only store.
  match row.text("resume_source") {
    "task" => {
      let control_revision = row.integer("control_revision")
      let paused_revision = row.integer("paused_revision")
      let start_revision = row.integer("start_revision")
      let generation = row.integer("committed_generation")
      control_revision >= 2L &&
      control_revision <= 2147483646L &&
      control_revision % 2L == 0L &&
      @publication.valid_contract_cid(row.text("step_id")) &&
      (
        row.is_null("next_step_id") ||
        @publication.valid_contract_cid(row.text("next_step_id"))
      ) &&
      generation >= 1L &&
      generation <= 2147483647L &&
      start_revision >= 1L &&
      paused_revision > start_revision &&
      paused_revision <= 2147483646L &&
      (if parked {
        row.is_null("operation_id")
      } else {
        row.text("operation_id") != ""
      })
    }
    "entry" => {
      let revision = row.integer("parked_revision")
      @publication.valid_contract_cid(row.text("submitted_intent_cid")) &&
      revision >= 1L &&
      revision <= 2147483645L &&
      (if parked {
        row.is_null("resume_revision")
      } else {
        row.integer("resume_revision") == revision + 1L
      })
    }
    _ => false
  }
}

///|
/// Select the original from the configured journal's existing committed SQL
/// read. A second, length-constrained read is allowed only after funding both
/// bodies, and must match the original selection before either is admitted.
fn read_configured_control_history(
  reference : @identity.CanonicalValue,
  read : NodeControlHistoryRead,
  current : () -> Bool,
  fund_metadata : (Int32) -> Unit,
  fund_construction : (Int64) -> Unit,
  max_definition_bytes : Int32,
) -> Result[@publication.ControlOperationHistory, String] {
  let (evidence_bytes, evidence_nodes, evidence_depth) = @publication.local_debug_control_evidence_limits()
  let corrupt = "ClientRunDebugEntryCorrupt"
  let denied = "RunObservationAccessDenied"
  guard @identity.object_field(reference, "run_ref") is Some(run) else {
    return Err("InvalidClientHostControlOperationLookup")
  }
  let namespace_name = control_history_text(run, "namespaceId")
  let scope = control_history_text(run, "authorityScopeCid")
  let definition = control_history_text(run, "runDefinitionCid")
  let id = control_history_text(reference, "operation_id")
  let select = (bytes, cid, definition_bytes) => {
    read.select(
      namespace_name,
      scope,
      definition,
      id,
      bytes,
      cid,
      definition_bytes,
      row => Some(row),
      () => None,
    )
  }
  fund_metadata(1024 + 2 * evidence_bytes)
  guard current() else { return Err(denied) }
  let original = select(0, "", 0)
  guard current() else { return Err(denied) }
  guard original is Some(original) else {
    return Ok(@publication.ControlOperationUnobserved)
  }
  guard valid_control_history_row(original) else { return Err(corrupt) }
  guard !original.is_null("resume_wire") else {
    return Ok(@publication.ControlOperationUnobserved)
  }
  let command_wire = original.text("resume_wire")
  guard @publication.admit_run_evidence_value(
      "control_command", command_wire, evidence_bytes, evidence_nodes, evidence_depth,
    )
    is Ok(command) else {
    return Err("ClientRunDebugEntryInvalidCommand")
  }
  let command_value = @publication.run_evidence_value_data(command)
  guard @identity.object_field(command_value, "run_ref") is Some(command_run) &&
    control_history_text(command_run, "namespaceId") == namespace_name &&
    control_history_text(command_run, "authorityScopeCid") == scope &&
    control_history_text(command_run, "runDefinitionCid") == definition else {
    return Err("ClientRunDebugEntryForeignCommand")
  }
  guard control_history_text(command_value, "operation") == "resume" &&
    @identity.object_field(command_value, "interval") is Some(interval) &&
    @identity.object_field(interval, "guards") is Some(@identity.Null) &&
    (
      control_history_text(interval, "until") == "step" ||
      control_history_text(interval, "until") == "terminal"
    ) else {
    return Err("ClientRunDebugEntryUnsupportedCommand")
  }
  let task = original.text("resume_source") == "task"
  let revision = original.integer(
    if task {
      "paused_revision"
    } else {
      "parked_revision"
    },
  )
  let command_id = control_history_text(command_value, "operation_id")
  guard control_history_revision(command_value, "expected_control_revision") ==
    revision &&
    (!task || command_id == original.text("operation_id")) else {
    return Err(corrupt)
  }
  let command_cid = @publication.run_evidence_value_identity(command)
  guard command_id == id &&
    command_cid == control_history_text(reference, "command_cid") &&
    revision == control_history_revision(reference, "accepted_from_revision") else {
    return Ok(@publication.ControlOperationUnobserved)
  }
  if original.is_null("receipt_bytes") && original.is_null("receipt_cid") {
    return Ok(@publication.ControlOperationReceiptUnavailable)
  }
  let bytes = original.integer("receipt_bytes")
  let cid = original.text("receipt_cid")
  let definition_bytes = original.integer("definition_bytes")
  guard bytes > 0L &&
    bytes <= evidence_bytes.to_int64() &&
    definition_bytes > 0L &&
    definition_bytes <= max_definition_bytes.to_int64() &&
    @publication.valid_contract_cid(cid) else {
    return Err(corrupt)
  }
  for length in [bytes, definition_bytes] {
    let peak = client_program_local_debug_resume_receipt_construction_bytes(
      length.to_int(),
      evidence_nodes,
      evidence_depth,
      false,
    )
    guard peak > 0L else { return Err(corrupt) }
    fund_construction(peak)
    guard current() else { return Err(denied) }
  }
  let selected = select(bytes.to_int(), cid, definition_bytes.to_int())
  guard current() else { return Err(denied) }
  guard selected is Some(selected) else { return Err(corrupt) }
  // The two body columns alone differ between the probe and materialization.
  let columns = original.columns()
  guard selected.columns().length() == columns.length() else {
    return Err(corrupt)
  }
  for field in columns {
    if field != "receipt_wire" && field != "run_definition_wire" {
      guard original.same_field(selected, field) else { return Err(corrupt) }
    }
  }
  let definition_wire = selected.text("run_definition_wire")
  let receipt_wire = selected.text("receipt_wire")
  guard @publication.admit_publication_contract(
      "run_definition",
      definition_wire,
      definition_bytes.to_int(),
      evidence_nodes,
      evidence_depth,
    )
    is Ok(run_definition) &&
    @publication.publication_contract_identity(run_definition) == definition &&
    @publication.publication_contract_json(run_definition) == definition_wire &&
    @publication.run_definition_run_id(run_definition) is Ok(run_id) &&
    @publication.admit_run_evidence_value(
      "control_operation_receipt",
      receipt_wire,
      bytes.to_int(),
      evidence_nodes,
      evidence_depth,
    )
    is Ok(receipt) &&
    @publication.run_evidence_value_identity(receipt) == cid else {
    return Err(corrupt)
  }
  let receipt_value = @publication.run_evidence_value_data(receipt)
  guard control_history_text(receipt_value, "outcome") == "accepted" &&
    @identity.object_field(receipt_value, "observed_state") is Some(state) &&
    control_history_text(state, "run_id") == run_id &&
    control_history_text(state, "status") == "resuming" &&
    @identity.object_field(state, "resume_origin") is Some(origin) &&
    control_history_text(origin, "kind") == "manual" &&
    control_history_revision(state, "control_revision") == revision + 1L &&
    @admitted.epoch_milliseconds_timestamp(
      original.integer("resume_accepted_at"),
    ) ==
    Some(control_history_text(state, "updated_at")) else {
    return Err(corrupt)
  }
  Ok(@publication.ControlOperationReceiptRetained(receipt))
}

///|
/// The caller has already authorized and selected the original Saved Run.
#export_name("clientReadNodeCombinedControlHistory")
pub fn client_read_node_combined_control_history(
  saved : @publication_host.ClientLocalSavedRunOriginal,
  scope : String,
  operation_wire : String,
  current : () -> Bool,
  physical_read : ClientNodePublicationRead,
  fund : (Int64) -> Bool,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, String] {
  let (row, run) = saved.run()
  @publication_host.read_client_combined_control_history(
    row.key,
    run.definition,
    scope,
    operation_wire,
    current,
    (namespace_name, key, maximum) => {
      physical_read
      .point(namespace_name, key, maximum)
      .map_err(issue => {
        match issue {
          ReadRefused(
            @node_sqlite.PointHeaderInvalid
            | @node_sqlite.PointChanged,
          ) => @publication_host.CombinedControlHistoryReceiptCorrupt
          _ => @publication_host.CombinedControlHistoryReadUnavailable
        }
      })
    },
    (size, nodes, depth) => {
      let charge = client_program_local_debug_resume_receipt_construction_bytes(
        size, nodes, depth, false,
      )
      charge > 0L && fund(charge)
    },
    max_wire_bytes,
    max_nodes,
    max_depth,
  ).map_err(issue => {
    match issue {
      @publication.ControlHistoryReadDenied => "RunObservationAccessDenied"
      @publication.InvalidControlHistoryLookup =>
        "InvalidClientHostControlOperationLookup"
      @publication.ControlHistoryReadLimit => "RunControlReadLimit"
      @publication.CorruptControlHistoryReceipt => "ClientRunDebugEntryCorrupt"
      @publication.ControlHistoryOriginalIssue(
        @publication_host.ForeignControlHistoryRun,
      ) => "RunObservationAccessDenied"
      @publication.ControlHistoryOriginalIssue(
        @publication_host.CombinedControlHistoryReceiptCorrupt,
      ) => "ClientRunDebugEntryCorrupt"
      @publication.ControlHistoryOriginalIssue(
        @publication_host.CombinedControlHistoryReadUnavailable,
      ) => "RunControlReadLimit"
    }
  })
}

///|
extern "js" fn node_combined_debug_resume_error(
  code : String,
) -> @node_journal.HostError = "(code) => Object.assign(new Error(code), {code})"

///|
extern "js" fn node_combined_debug_resume_unknown() -> @node_journal.HostError = "() => Object.assign(new Error('ClientRunDebugEntryUnknown'), {code: 'ClientRunDebugEntryUnknown', outcome: 'unknown'})"

///|
extern "js" fn node_combined_debug_resume_committed(
  command_cid : String,
  revision : Int32,
  until : String,
  accepted_at : String,
  entry : @publication_host.ClientCombinedDebugAcceptedEntry?,
  task : @publication_host.ClientCombinedDebugTaskBoundary?,
) -> NodeLocalDebugResumeDispatch =
  #|(commandCid, revision, until, acceptedAt, entry, task) => Object.freeze({
  #|  kind: 'resume_accepted', commandCid, revision, until, acceptedAt: Date.parse(acceptedAt), entry, task,
  #|})

///|
#export_name("clientNodeCombinedDebugBoundary")
pub fn client_node_combined_debug_boundary(
  step_id : String?,
  logical_map_cid : String?,
  task : (Int32, Int32, Int32, String?)?,
) -> @publication_host.ClientCombinedDebugBoundary {
  {
    step_id,
    logical_map_cid,
    task: task.map(value => {
      let (start_revision, control_revision, committed_generation, next_step_id) = value
      { start_revision, control_revision, committed_generation, next_step_id, }
    }),
  }
}

///|
#export_name("clientNodeCombinedDebugParkFields")
pub fn client_node_combined_debug_park_fields(
  park : @publication_host.ClientDebugPark,
) -> (String, String, String?, String?, (Int32, Int32, Int32, String?)?) {
  (
    park.paused_at,
    park.expires_at,
    park.step_id,
    park.logical_map_cid,
    park.task.map(task => {
      (
        task.start_revision,
        task.control_revision,
        task.committed_generation,
        task.next_step_id,
      )
    }),
  )
}

///|
fn node_combined_debug_resume_issue(
  issue : @publication_host.ClientCombinedDebugResumeIssue,
) -> @node_journal.HostError {
  let code = match issue {
    @publication_host.CombinedDebugResumeDenied => "ClientRunDebugEntryDenied"
    @publication_host.CombinedDebugResumeExpired => "ClientRunDebugEntryExpired"
    @publication_host.CombinedDebugResumeChanged =>
      "ClientRunDebugEntryRevisionConflict"
    @publication_host.CombinedDebugResumeReceipt(_) =>
      "ClientRunDebugEntryReceiptRejected"
    @publication_host.CombinedDebugResumeEncoding(_) => "RunControlReadLimit"
  }
  node_combined_debug_resume_error(code)
}

///|
/// The installed Host passes the already authorized Saved Run and the live
/// boundary selected by its driver. The deadline is read from this Write.
#export_name("clientCommitNodeCombinedDebugPark")
pub fn client_commit_node_combined_debug_park(
  saved : @publication_host.ClientLocalSavedRunOriginal,
  journal : @node_journal.Journal,
  boundary : @publication_host.ClientCombinedDebugBoundary,
  expected_revision : Int32,
  observe_current_time : (@node_journal.WriteRows) -> String,
  current : () -> Bool,
  fund_body : (Int64) -> Bool,
  fund_run : (Int32, Int32, Int32) -> Bool,
) -> Result[
  (
    Int32,
    @publication_host.ClientDebugPark,
    @publication_host.ClientCombinedDebugTaskBoundary?,
  ),
  @node_journal.HostError,
] {
  let denied = node_combined_debug_resume_error("ClientRunDebugEntryDenied")
  let unavailable = node_combined_debug_resume_error(
    "ClientRunDebugEntryOriginalUnavailable",
  )
  guard current() else { return Err(denied) }
  let target = @publication_host.client_combined_debug_deadline_point(saved)
  let mut committed = None
  let outcome = journal.commit_run_write(
    rows => {
      let read = client_bind_node_publication_read(
        rows.record_reader(),
        fund_body,
        None,
      )
      guard read.point(
          target.key.namespace_name,
          target.key.key,
          target.max_body_bytes,
        )
        is Ok(Some(deadline)) else {
        @node_journal.abort_write(unavailable)
        return None
      }
      match
        @publication_host.prepare_client_combined_debug_park(
          saved,
          deadline,
          boundary,
          observe_current_time(rows),
          expected_revision,
          current,
          (size, nodes, depth) => {
            if fund_run(size, nodes, depth) {
              Ok(())
            } else {
              Err(@publication_host.CapacityExceeded)
            }
          },
        ) {
        Ok((plan, park)) => {
          committed = plan.exact_replacement.map(row => {
            (
              row.revision.to_int(),
              park,
              @publication_host.client_combined_debug_task_boundary(
                boundary, row,
              ),
            )
          })
          Some(plan)
        }
        Err(issue) => {
          @node_journal.abort_write(node_combined_debug_resume_issue(issue))
          None
        }
      }
    },
    () => if !current() { @node_journal.abort_write(denied) },
  )
  match outcome {
    @publication_host.Committed(Some(_)) if committed is Some(park) => Ok(park)
    @publication_host.Committed(_) | @publication_host.OutcomeUnknown(_, _) =>
      Err(
        node_combined_debug_resume_error(
          "ClientRunDebugEntryReconciliationRequired",
        ),
      )
    @publication_host.Conflict(_) =>
      Err(
        node_combined_debug_resume_error("ClientRunDebugEntryRevisionConflict"),
      )
    @publication_host.Unavailable(cause)
    | @publication_host.DefinitelyNotCommitted(cause) => Err(cause)
  }
}

///|
#export_name("clientReadNodeCombinedDebugPark")
pub fn client_read_node_combined_debug_park(
  saved : @publication_host.ClientLocalSavedRunOriginal,
  observed_at : String,
  current : () -> Bool,
  refuse_expired : Bool,
) -> Result[
  (Int32, @publication_host.ClientDebugPark)?,
  @node_journal.HostError,
] {
  @publication_host.read_client_combined_debug_park(
    saved,
    observed_at,
    current,
    refuse_expired~,
  ).map_err(node_combined_debug_resume_issue)
}

///|
#export_name("clientSelectNodeColdDebugEntry")
pub fn client_select_node_cold_debug_entry(
  saved : @publication_host.ClientLocalSavedRunOriginal,
  at : String,
  current : () -> Bool,
) -> Result[
  (
    Int32,
    @publication_host.ClientDebugPark,
    String,
    @publication.PublicationContract,
    @publication_host.ClientSubmittedIntent,
    @publication_host.ClientRequestIdentity,
    String,
    String,
  )?,
  @node_journal.HostError,
] {
  guard @publication_host.client_local_saved_debug_entry_resume(saved)
    is Some((definition, retention, _, intent, request, reference)) else {
    return Ok(None)
  }
  @publication_host.read_client_combined_debug_park(
    saved,
    at,
    current,
    refuse_expired=true,
  )
  .map(value => {
    value.map(park => {
      let (revision, park) = park
      (
        revision,
        park,
        @publication.publication_contract_json(definition),
        retention,
        intent,
        request,
        @publication_host.client_request_caller_id(request),
        reference,
      )
    })
  })
  .map_err(node_combined_debug_resume_issue)
}

///|
#export_name("clientInspectNodeCombinedDebugPark")
pub fn client_inspect_node_combined_debug_park(
  saved : @publication_host.ClientLocalSavedRunOriginal,
  observe_clock : () -> Int64,
  clock_floor : () -> Int64,
  current : () -> Bool,
  fund : (Int32, Int32, Int32) -> Bool,
  can_resume : Bool,
  live_task : Bool,
) -> Result[String?, @node_journal.HostError] {
  @publication_host.inspect_client_combined_debug_park(
    saved,
    observe_clock,
    clock_floor,
    current,
    fund,
    can_resume~,
    live_task~,
  ).map_err(node_combined_debug_resume_issue)
}

///|
/// The caller can wake its continuation only after the live Write replies.
/// A recovered receipt is available through lookup after a lost response.
#export_name("clientCommitNodeCombinedDebugResume")
pub fn client_commit_node_combined_debug_resume(
  saved : @publication_host.ClientLocalSavedRunOriginal,
  journal : @node_journal.Journal,
  command_wire : String,
  observe_current_time : (@node_journal.WriteRows) -> String,
  current : () -> Bool,
  fund_receipt : (Int64) -> Bool,
  fund_run : (Int32, Int32, Int32) -> Bool,
) -> Result[NodeLocalDebugResumeDispatch, @node_journal.HostError] {
  let denied = node_combined_debug_resume_error("ClientRunDebugEntryDenied")
  guard current() else { return Err(denied) }
  let (bytes, nodes, depth) = @publication.local_debug_control_evidence_limits()
  guard @scalar.admit_utf8_length(command_wire, bytes) is Ok(command_bytes) &&
    command_bytes > 0 else {
    return Err(
      node_combined_debug_resume_error("ClientRunDebugEntryInvalidSelection"),
    )
  }
  let charge = client_program_local_debug_resume_receipt_construction_bytes(
    bytes, nodes, depth, true,
  )
  guard charge > 0L && fund_receipt(charge) else {
    return Err(node_combined_debug_resume_error("RunControlReadLimit"))
  }
  guard current() else { return Err(denied) }
  guard @publication.admit_run_evidence_value(
      "control_command", command_wire, bytes, nodes, depth,
    )
    is Ok(command) &&
    @identity.object_field(
      @publication.run_evidence_value_data(command),
      "interval",
    )
    is Some(interval) &&
    @identity.object_field(interval, "until") is Some(@identity.String(until)) else {
    return Err(
      node_combined_debug_resume_error("ClientRunDebugEntryInvalidSelection"),
    )
  }
  let mut accepted_revision = None
  let mut accepted_at = ""
  let mut accepted_entry = None
  let mut accepted_task = None
  let result = journal.commit_run_write(
    rows => {
      let at = observe_current_time(rows)
      match
        @publication_host.prepare_client_combined_debug_resume(
          saved,
          command,
          at,
          current,
          (size, nodes, depth) => {
            if fund_run(size, nodes, depth) {
              Ok(())
            } else {
              Err(@publication_host.CapacityExceeded)
            }
          },
        ) {
        Ok((write, entry)) => {
          accepted_revision = write.exact_replacement.map(row => {
            accepted_task = @publication_host.client_combined_debug_resumed_task(
              saved, row,
            )
            row.revision.to_int()
          })
          accepted_entry = entry
          accepted_at = at
          Some(write)
        }
        Err(issue) => {
          @node_journal.abort_write(node_combined_debug_resume_issue(issue))
          None
        }
      }
    },
    () => if !current() { @node_journal.abort_write(denied) },
  )
  match result {
    @publication_host.Committed(Some(_)) => {
      guard accepted_revision is Some(revision) else {
        return Err(
          node_combined_debug_resume_error(
            "ClientRunDebugEntryReconciliationRequired",
          ),
        )
      }
      Ok(
        node_combined_debug_resume_committed(
          @publication.run_evidence_value_identity(command),
          revision,
          until,
          accepted_at,
          accepted_entry,
          accepted_task,
        ),
      )
    }
    @publication_host.Committed(None)
    | @publication_host.OutcomeUnknown(_, _) =>
      Err(node_combined_debug_resume_unknown())
    @publication_host.Conflict(_) =>
      Err(
        node_combined_debug_resume_error("ClientRunDebugEntryRevisionConflict"),
      )
    @publication_host.Unavailable(cause)
    | @publication_host.DefinitelyNotCommitted(cause) => Err(cause)
  }
}

///|
#export_name("clientSelectNodeCombinedReconciliation")
pub fn client_select_node_combined_reconciliation(
  saved : @publication_host.ClientLocalSavedRunOriginal,
  wire : String,
  current : () -> Bool,
  construction : (Int64) -> Bool,
) -> Result[String, String] {
  guard current() else { return Err("RunStateAccessDenied") }
  guard @publication_host.client_saved_run_state_update_construction_capacity()
    is Some((retained, working)) &&
    construction(retained + working) else {
    return Err("RunStateObservationUnavailable")
  }
  let value = @json.parse(wire, reject_duplicate_keys=true) catch {
    _ => return Err("RunStateObservationUnavailable")
  }
  guard @publication.decode_run_state_wire(value) is Ok(state) else {
    return Err("RunStateObservationUnavailable")
  }
  match
    @publication_host.select_client_combined_reconciliation(
      saved, state, current,
    ) {
    Ok(@publication.NoReconciliationObservation) => Ok("none")
    Ok(@publication.ObserveOriginalPhysicalStop) => Ok("physical_stop")
    Ok(@publication.ObserveRecordedEffectOutcome) => Ok("recorded_effect")
    Err(@publication_host.CombinedReconciliationNotCurrent) =>
      Err("RunStateAccessDenied")
    Err(@publication_host.CombinedReconciliationRunState(_)) =>
      Err("RunStateObservationUnavailable")
  }
}

///|
/// Commit under the existing Publisher lease and Journal write order. Both
/// publication absence and every before-image are checked in this Write.
#export_name("clientReconcileNodeStoppedValues")
pub fn client_reconcile_node_stopped_values(
  journal : @node_journal.Journal,
  saved : @publication_host.ClientLocalSavedRunOriginal,
  result_names : FixedArray[String],
  at : String,
  fund_body : (Int64) -> Bool,
  assert_current : () -> Unit,
  prior_stopped : (String, String) -> Bool,
  fund_state : (Int64, Int64) -> Bool,
) -> Result[Unit, @node_journal.HostError] {
  let (_, run) = saved.run()
  guard @publication.run_definition_namespace(run.definition)
    is Some(namespace_id) &&
    @publication.publication_index_scope_storage_key(
      namespace_id,
      @publication_host.client_request_authority_scope_cid(run.request),
      @publication.publication_contract_identity(run.definition),
      262144,
      65536,
      64,
    )
    is Ok(storage_key) else {
    return Err(node_publication_coded_error("RunStateObservationUnavailable"))
  }
  let (key, extent) = @publication_host.client_local_node_values_execution_owner_point(
    run.request,
  )
  let result = journal.commit_run_write(
    rows => {
      let records = rows.record_reader()
      if !records.matches(
          @publication.PUBLICATION_STORE_INDEX_NAMESPACE,
          storage_key,
          None,
        ) ||
        !records.matches("metadata_deletion_fences", storage_key, None) {
        return None
      }
      let read = client_bind_node_publication_read(records, fund_body, None)
      let owner = match read.point(key.namespace_name, key.key, extent) {
        Ok(Some(row)) => row
        Ok(None) => return None
        Err(_) => {
          @node_journal.abort_write(
            node_publication_coded_error("RunStateObservationUnavailable"),
          )
          return None
        }
      }
      let stopped = @publication_host.prepare_client_recovered_values_stop(
        saved,
        owner,
        prior => prior_stopped(prior.token, prior.anchor_identity),
        at,
        Array::from_iter(result_names.iter()),
        fund_state,
      )
      match stopped {
        Ok(update) =>
          Some(@publication_host.client_run_state_storage_update_plan(update))
        Err(@publication_host.OriginalUnavailable) => None
        Err(_) => {
          @node_journal.abort_write(
            node_publication_coded_error("RunStateObservationUnavailable"),
          )
          None
        }
      }
    },
    assert_current,
  )
  match result {
    Committed(_) => Ok(())
    OutcomeUnknown(_, _) =>
      Err(node_publication_coded_error("RunStateOutcomeUnknown"))
    Unavailable(cause) | Conflict(cause) | DefinitelyNotCommitted(cause) =>
      Err(cause)
  }
}
