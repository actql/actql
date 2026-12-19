///|
pub(all) enum ClientCombinedControlHistoryIssue {
  ForeignControlHistoryRun
  CombinedControlHistoryReadUnavailable
  CombinedControlHistoryReceiptCorrupt
}

///|
const CLIENT_RUN_CONTROL_RECEIPTS_NAMESPACE = "client_run_control_receipts"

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
    Some(@canonical.Number(number)) => Some(number.to_int64())
    _ => None
  }
}

///|
fn combined_control_receipt_key(run_key : String, revision : Int64) -> String {
  run_key + "/" + revision.to_string()
}

///|
fn combined_control_reference_matches(
  reference : @canonical.CanonicalValue,
  definition : @publication.PublicationContract,
  authority_scope_cid : String,
) -> Bool {
  guard @canonical.object_field(reference, "run_ref") is Some(run) else {
    return false
  }
  combined_control_text(run, "namespaceId") ==
  @publication.run_definition_namespace(definition) &&
  combined_control_text(run, "authorityScopeCid") == Some(authority_scope_cid) &&
  combined_control_text(run, "runDefinitionCid") ==
  Some(@publication.publication_contract_identity(definition))
}

///|
fn combined_control_receipt_reference(
  receipt : @publication.RunEvidenceValue,
  definition : @publication.PublicationContract,
  authority_scope_cid : String,
  accepted_from : Int64,
) -> @canonical.CanonicalValue? {
  let value = @publication.run_evidence_value_data(receipt)
  guard @publication.run_evidence_value_name(receipt) ==
    "control_operation_receipt" &&
    @canonical.object_field(value, "operation_ref") is Some(reference) &&
    combined_control_reference_matches(
      reference, definition, authority_scope_cid,
    ) &&
    combined_control_revision(reference, "accepted_from_revision") ==
    Some(accepted_from) &&
    combined_control_text(value, "outcome") == Some("accepted") &&
    @canonical.object_field(value, "observed_state") is Some(state) &&
    @publication.run_definition_run_id(definition) is Ok(run_id) &&
    combined_control_text(state, "run_id") == Some(run_id) &&
    combined_control_text(state, "status") == Some("resuming") &&
    combined_control_revision(state, "control_revision") ==
    Some(accepted_from + 1L) &&
    @canonical.object_field(state, "resume_origin") is Some(origin) &&
    combined_control_text(origin, "kind") == Some("manual") &&
    combined_control_text(origin, "command_cid") ==
    combined_control_text(reference, "command_cid") else {
    return None
  }
  Some(reference)
}

///|
/// Prepare the unchanged original for inclusion in the winning acceptance Write.
fn client_combined_control_receipt_mutation(
  run_key : String,
  accepted_from : Int32,
  receipt : @publication.RunEvidenceValue,
) -> Result[ClientJournalPhysicalMutation, ClientJournalEncodingIssue] {
  let (bytes, nodes, depth) = @publication.local_debug_control_evidence_limits()
  guard valid_client_request_cid(run_key) && accepted_from > 0 else {
    return Err(Encoding)
  }
  guard @publication.run_evidence_value_fits(receipt, bytes, nodes, depth) else {
    return Err(CapacityExceeded)
  }
  Ok({
    target: {
      namespace_name: CLIENT_RUN_CONTROL_RECEIPTS_NAMESPACE,
      key: combined_control_receipt_key(run_key, accepted_from.to_int64()),
    },
    expected_revision: None,
    body: @utf8.encode(@publication.run_evidence_value_json(receipt)),
  })
}

///|
/// Select one receipt only after the current Saved Run and Scope match.
pub fn read_client_combined_control_history(
  run_key : String,
  definition : @publication.PublicationContract,
  authority_scope_cid : String,
  operation_wire : String,
  current : () -> Bool,
  read : (String, String, Int64) -> Result[
    ClientJournalPhysicalRow?,
    ClientCombinedControlHistoryIssue,
  ],
  fund : (Int32, Int32, Int32) -> Bool,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  String,
  @publication.ControlHistoryReadIssue[ClientCombinedControlHistoryIssue],
] {
  let observed = @publication.read_control_operation_history(
    operation_wire,
    current,
    expected => {
      guard valid_client_request_cid(run_key) &&
        combined_control_reference_matches(
          expected, definition, authority_scope_cid,
        ) else {
        return Err(ForeignControlHistoryRun)
      }
      guard combined_control_revision(expected, "accepted_from_revision")
        is Some(revision) &&
        revision > 0L &&
        revision < 2147483647L else {
        return Ok(@publication.ControlOperationUnobserved)
      }
      let key = combined_control_receipt_key(run_key, revision)
      let (bytes, nodes, depth) = @publication.local_debug_control_evidence_limits()
      let row = match
        read(CLIENT_RUN_CONTROL_RECEIPTS_NAMESPACE, key, bytes.to_int64()) {
        Err(issue) => return Err(issue)
        Ok(None) => return Ok(@publication.ControlOperationUnobserved)
        Ok(Some(row)) => row
      }
      let corrupt = CombinedControlHistoryReceiptCorrupt
      guard row.key == key &&
        row.revision == 0L &&
        row.body.length() > 0 &&
        row.body.length() <= bytes else {
        return Err(corrupt)
      }
      guard fund(row.body.length(), nodes, depth) && current() else {
        return Err(CombinedControlHistoryReadUnavailable)
      }
      let wire = @utf8.decode(row.body) catch { _ => return Err(corrupt) }
      guard @publication.admit_run_evidence_value(
          "control_operation_receipt", wire, bytes, nodes, depth,
        )
        is Ok(receipt) &&
        combined_control_receipt_reference(
          receipt, definition, authority_scope_cid, revision,
        )
        is Some(original) else {
        return Err(corrupt)
      }
      for field in ["operation_id", "command_cid"] {
        if combined_control_text(original, field) !=
          combined_control_text(expected, field) {
          return Ok(@publication.ControlOperationUnobserved)
        }
      }
      Ok(@publication.ControlOperationReceiptRetained(receipt))
    },
    max_bytes,
    max_nodes,
    max_depth,
  )
  guard current() else { return Err(@publication.ControlHistoryReadDenied) }
  observed
}

///|
/// Budget for the existing manual resume receipt constructor and reader.
pub fn client_control_receipt_construction_bytes(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  issuing : Bool,
) -> Int64 {
  guard @publication.run_evidence_admission_construction_inventory(
      max_bytes, max_nodes, max_depth,
    )
    is Some(codec) else {
    return 0L
  }
  // The command decode, park/boundary admission, two preimage hashes and
  // receipt seal execute synchronously in sequence. One complete constructor
  // peak plus held canonical views covers the overlap. The copy allowance
  // also covers the SQL/JS trees, intermediate text and read response.
  let held = if issuing { 3L } else { 0L }
  @execution.preparation_representation_cost({
    record_headers: codec.record_headers +
    held * codec.retained.record_headers +
    4L * max_nodes.to_int64() +
    64L,
    reference_slots: codec.reference_slots +
    held * codec.retained.reference_slots +
    8L * max_nodes.to_int64() +
    80L,
    scalar_words: codec.scalar_words +
    held * codec.retained.scalar_words +
    4L * max_nodes.to_int64() +
    64L,
    owned_utf16_units: codec.owned_utf16_units +
    held * codec.retained_utf16_units +
    16L * max_bytes.to_int64(),
    owned_wire_bytes: codec.owned_wire_bytes + 6L * max_bytes.to_int64(),
  }).unwrap_or(0L)
}

///|
pub fn client_control_history_issue_code(
  issue : @publication.ControlHistoryReadIssue[
    ClientCombinedControlHistoryIssue,
  ],
) -> String {
  match issue {
    @publication.ControlHistoryReadDenied => "RunObservationAccessDenied"
    @publication.InvalidControlHistoryLookup =>
      "InvalidClientHostControlOperationLookup"
    @publication.ControlHistoryReadLimit => "RunControlReadLimit"
    @publication.CorruptControlHistoryReceipt => "ClientRunDebugEntryCorrupt"
    @publication.ControlHistoryOriginalIssue(ForeignControlHistoryRun) =>
      "RunObservationAccessDenied"
    @publication.ControlHistoryOriginalIssue(
      CombinedControlHistoryReceiptCorrupt,
    ) => "ClientRunDebugEntryCorrupt"
    @publication.ControlHistoryOriginalIssue(
      CombinedControlHistoryReadUnavailable,
    ) => "RunControlReadLimit"
  }
}
