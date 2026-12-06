///|
/// Use the ordinary journal's authenticated saved Run inside its Read loan.
#export_name("clientNodeReadOrdinaryControlHistory")
pub fn client_node_read_ordinary_control_history(
  journal : @node_journal.Journal,
  read_run : (@node_journal.ReadRows) -> @publication_host.ClientLocalSavedRunOriginal,
) -> Result[
  Result[@publication.ControlOperationHistory, String],
  @node_journal.HostError,
] {
  journal.read((rows, _) => {
    let original = read_run(rows)
    guard original.support() is None else {
      return Err("ClientOperationUnavailable")
    }
    Ok(@publication.ControlOperationUnobserved)
  })
}

///|
/// Both Node Local installations use the same response projection. The
/// installation lends its selected history only after current authorization.
#export_name("clientNodeLookupControlOperation")
pub fn client_node_lookup_control_operation(
  operation_wire : String,
  current : () -> Bool,
  select : (@identity.CanonicalValue) -> Result[
    @publication.ControlOperationHistory,
    String,
  ],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, String] {
  guard current() else { return Err("RunObservationAccessDenied") }
  let (bytes, nodes, depth) = @publication.local_debug_control_evidence_limits()
  guard @publication.parse_interactive_run_control_shape(
      "control_operation_ref", operation_wire, bytes, nodes, depth,
    )
    is Ok(reference) else {
    return Err("InvalidClientHostControlOperationLookup")
  }
  let history = match select(reference) {
    Ok(history) => history
    Err(issue) => return Err(issue)
  }
  @publication.project_control_operation_lookup(
    reference, history, max_wire_bytes, max_nodes, max_depth,
  ).map_err(issue => {
    match issue {
      @publication.ControlReadContract(Encoding) => "RunControlReadLimit"
      @publication.ControlReadContract(InvalidField(_)) =>
        if history is @publication.ControlOperationReceiptRetained(_) {
          "ClientRunDebugEntryCorrupt"
        } else {
          "InvalidClientHostControlOperationLookup"
        }
      @publication.ControlReadContract(
        UnknownContract
        | InvalidLimits
        | InvalidWire
        | InvalidObject
        | MissingField(_)
        | UnknownField(_)
        | IdentityAlreadyPresent
        | IdentityMissing
        | IdentityMismatch
        | ConditionalField(_),
      )
      | @publication.RunStateVersionUnsupported
      | @publication.LegacyProjectionMismatch(_) =>
        "InvalidClientHostControlOperationLookup"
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
#export_name("clientNodeReadConfiguredControlHistory")
pub fn client_node_read_configured_control_history(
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
