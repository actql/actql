///|
const CLIENT_COMBINED_CONTROL_RECEIPT_NAMESPACE : String = "client_debug_control_receipts"

///|
/// Command and receipt are two bounded control documents in a string envelope.
fn combined_control_receipt_limit() -> Int32 {
  let (bytes, _, _) = @publication.local_debug_control_evidence_limits()
  2 * 6 * bytes + 32
}

///|
pub fn client_combined_control_receipt_point(
  definition_cid : String,
  accepted_from : Int64,
) -> ClientJournalPhysicalBodyTarget {
  {
    key: {
      namespace_name: CLIENT_COMBINED_CONTROL_RECEIPT_NAMESPACE,
      key: definition_cid + "/" + accepted_from.to_string(),
    },
    max_body_bytes: combined_control_receipt_limit().to_int64(),
  }
}

///|
pub(all) enum ClientCombinedControlHistoryIssue[E] {
  ForeignControlHistoryRun
  CombinedControlHistoryNotCurrent
  CorruptCombinedControlHistory
  CombinedControlHistoryReadRefused(E)
}

///|
fn combined_control_text(
  value : @canonical.CanonicalValue,
  field : String,
) -> String? {
  match @canonical.object_field(value, field) {
    Some(@canonical.String(text)) => Some(text)
    _ => None
  }
}

///|
fn combined_control_revision(
  value : @canonical.CanonicalValue,
  field : String,
) -> Int64? {
  match @canonical.object_field(value, field) {
    Some(@canonical.Number(value)) => @scalar.read_safe_integer(value)
    _ => None
  }
}

///|
fn combined_control_same_run(
  expected : @canonical.CanonicalValue,
  actual : @canonical.CanonicalValue,
) -> Bool {
  ["namespaceId", "authorityScopeCid", "runDefinitionCid"].all(field => {
    combined_control_text(expected, field) ==
    combined_control_text(actual, field)
  })
}

///|
fn[E] decode_combined_control_receipt(
  definition : @publication.PublicationContract,
  expected : @canonical.CanonicalValue,
  expected_run : @canonical.CanonicalValue,
  accepted_from : Int64,
  row : ClientJournalPhysicalRow,
  target : ClientJournalPhysicalBodyTarget,
) -> Result[
  @publication.ControlOperationHistory,
  ClientCombinedControlHistoryIssue[E],
] {
  let corrupt = CorruptCombinedControlHistory
  guard row.key == target.key.key &&
    row.revision == 0L &&
    row.body.length().to_int64() <= target.max_body_bytes else {
    return Err(corrupt)
  }
  let wire = @utf8.decode(row.body) catch { _ => return Err(corrupt) }
  guard client_run_observation_cursor(wire, combined_control_receipt_limit())
    is Ok(cursor) &&
    @decode.closed_object(cursor, ["command", "receipt"]) is Ok(fields) &&
    run_observation_text(fields, "command") is Some(command_wire) &&
    run_observation_text(fields, "receipt") is Some(receipt_wire) else {
    return Err(corrupt)
  }
  let (bytes, nodes, depth) = @publication.local_debug_control_evidence_limits()
  guard @publication.admit_run_evidence_value(
      "control_command", command_wire, bytes, nodes, depth,
    )
    is Ok(command) &&
    @publication.admit_run_evidence_value(
      "control_operation_receipt", receipt_wire, bytes, nodes, depth,
    )
    is Ok(receipt) else {
    return Err(corrupt)
  }
  let command_value = @publication.run_evidence_value_data(command)
  let receipt_value = @publication.run_evidence_value_data(receipt)
  let command_cid = @publication.run_evidence_value_identity(command)
  guard @canonical.object_field(command_value, "run_ref") is Some(command_run) &&
    combined_control_same_run(expected_run, command_run) &&
    @canonical.object_field(receipt_value, "operation_ref")
    is Some(original_ref) &&
    @canonical.object_field(original_ref, "run_ref") is Some(original_run) &&
    combined_control_same_run(command_run, original_run) &&
    combined_control_revision(command_value, "expected_control_revision") ==
    Some(accepted_from) &&
    combined_control_revision(original_ref, "accepted_from_revision") ==
    Some(accepted_from) &&
    combined_control_text(original_ref, "command_cid") == Some(command_cid) &&
    combined_control_text(original_ref, "operation_id") ==
    combined_control_text(command_value, "operation_id") &&
    @canonical.object_field(receipt_value, "observed_state") is Some(state) &&
    combined_control_text(state, "run_id") ==
    @publication.run_definition_run_id(definition).to_option() else {
    return Err(corrupt)
  }
  if combined_control_text(expected, "command_cid") != Some(command_cid) ||
    combined_control_text(expected, "operation_id") !=
    combined_control_text(original_ref, "operation_id") {
    // A different command was observed at this same revision.
    Ok(@publication.ControlOperationUnobserved)
  } else {
    Ok(@publication.ControlOperationReceiptRetained(receipt))
  }
}

///|
/// The selected Definition and scope come from the same authorized Saved Run
/// observation. The physical port reads only the one existing receipt slot.
pub fn[E] read_client_combined_control_history(
  definition : @publication.PublicationContract,
  authority_scope_cid : String,
  operation_wire : String,
  current : () -> Bool,
  read : (ClientJournalPhysicalBodyTarget) -> Result[
    ClientJournalPhysicalRow?,
    E,
  ],
  fund : (Int32) -> Result[Unit, E],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  String,
  @publication.ControlHistoryReadIssue[ClientCombinedControlHistoryIssue[E]],
] {
  let definition_cid = @publication.publication_contract_identity(definition)
  let observed = @publication.read_control_operation_history(
    operation_wire,
    current,
    expected => {
      guard @canonical.object_field(expected, "run_ref") is Some(expected_run) &&
        combined_control_text(expected_run, "namespaceId") ==
        @publication.run_definition_namespace(definition) &&
        combined_control_text(expected_run, "authorityScopeCid") ==
        Some(authority_scope_cid) &&
        combined_control_text(expected_run, "runDefinitionCid") ==
        Some(definition_cid) &&
        combined_control_revision(expected, "accepted_from_revision")
        is Some(accepted_from) else {
        return Err(ForeignControlHistoryRun)
      }
      let target = client_combined_control_receipt_point(
        definition_cid, accepted_from,
      )
      let selected = read(target)
      guard current() else { return Err(CombinedControlHistoryNotCurrent) }
      match selected {
        Ok(None) => Ok(@publication.ControlOperationUnobserved)
        Ok(Some(row)) =>
          fund(row.body.length())
          .map_err(issue => CombinedControlHistoryReadRefused(issue))
          .bind(_ => {
            decode_combined_control_receipt(
              definition, expected, expected_run, accepted_from, row, target,
            )
          })
        Err(issue) => Err(CombinedControlHistoryReadRefused(issue))
      }
    },
    max_bytes,
    max_nodes,
    max_depth,
  )
  guard !(observed
    is Err(
      @publication.ControlHistoryOriginalIssue(CombinedControlHistoryNotCurrent),
    )) &&
    current() else {
    return Err(@publication.ControlHistoryReadDenied)
  }
  observed
}
