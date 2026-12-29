///|
const CLIENT_SUBMITTED_JOURNAL_BODY_BYTES : Int32 = 262144

///|
// The funded row codec takes Int32 byte counts and uses the existing
// writer's addressable extent. This is not a retained-intent budget.
const CLIENT_FUNDED_SUBMITTED_JOURNAL_BODY_BYTES : Int32 = 2147483518

///|
pub fn client_local_node_values_preparing_point(
  reference : ClientSubmissionReferenceRecord,
) -> (ClientJournalPhysicalKey, Int64) {
  (
    {
      namespace_name: "client_submitted_intents",
      key: client_submission_reference_record_request_id(reference),
    },
    CLIENT_SUBMITTED_JOURNAL_BODY_BYTES.to_int64(),
  )
}

///|
/// Decoded original row fields, not a committed admission or Run authority.
/// The retained Run, complete inventories, authenticated epoch and physical
/// transaction must still be checked by their existing Owners.
pub(all) struct ClientSubmittedJournalEncoding {
  reference : ClientSubmissionReferenceRecord
  intent : ClientSubmittedIntent
  run_admission : (ClientRequestIdentity, String, Int64)?
  run_state_original : String?
  // Original public observation counter/key, separate from SQL/control CAS.
  // None is historical absence, not a newly issued zero-counter row.
  run_state_observation : (Int64, String?)?
  // Pins a held Preparation to the original locator until the Ready CAS.
  preparation_checkpoint_cid : String?
  // An existing accepted preparation terminal; never a Run admission.
  preparation_problem : (String, String)?
  restart_cid : String?
}

///|
/// Existing row/intent/reference/admission/state retained geometry, shared
/// with the Native constructor. Quantities are DATA, never an admission;
/// callers bound extents and retain their original Ledger purpose.
pub fn client_submitted_journal_retained_inventory(
  bytes : Int32,
  text_units : Int64,
) -> @execution.PreparationRepresentationUnits {
  {
    record_headers: 32L,
    reference_slots: 64L,
    scalar_words: 32L,
    owned_utf16_units: text_units + 71L,
    owned_wire_bytes: bytes.to_int64(),
  }
}

///|
/// Construction observations only, not admission, a decoded value or authority.
/// Parse covers the outer row and the borrowed intent's lexical scan. Intent
/// funds the original grammar from that scan before building the nested tree.
/// Canonical uses observations from the completed preserving parse.
pub(all) enum ClientSubmittedJournalConstruction {
  SubmittedJournalParse(Int32)
  // Outer bytes, intent bytes, node upper bound and depth upper bound.
  SubmittedJournalIntent(Int32, Int32, Int32, Int32)
  SubmittedJournalCanonical(Int32, Int64, Int32, Int32)
  SubmittedJournalRetained(Int32, Int64, Int32, Int32)
  // Exact envelope bytes, Manifest bytes, longest text, nodes and depth.
  SubmittedJournalStateManifest(Int32, Int32, Int32, Int32, Int32)
}

///|
/// Legacy callers retain their original finite profile. A physical caller
/// selecting observed extents must back every construction before it starts;
/// the observer can refuse resources but cannot replace any codec validation.
pub fn decode_client_submitted_journal_row(
  body : Bytes,
  before_construction~ : ((ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
) -> Result[ClientSubmittedJournalEncoding, ClientJournalDecodingIssue] {
  decode_client_submitted_journal_row_with_admission_observation(
    body,
    before_construction,
    None,
  )
}

///|
fn decode_client_submitted_journal_row_with_admission_observation(
  body : Bytes,
  before_construction : ((ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])?,
  unreadable_run_admission : Ref[Bool]?,
) -> Result[ClientSubmittedJournalEncoding, ClientJournalDecodingIssue] {
  if before_construction is Some(reserve) {
    match reserve(SubmittedJournalParse(body.length())) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
  }
  decode_client_submitted_journal_row_profile(
    body,
    before_construction is Some(_),
    before_construction~,
    unreadable_run_admission~,
  ).bind(result => {
    let (row, retained) = result
    match (before_construction, retained) {
      (Some(reserve), Some(stage)) => reserve(stage).map(_ => row)
      _ => Ok(row)
    }
  })
}

///|
// One codec implementation for the explicit finite profile and the observed
// row profile. The public observer is resource preparation, not validation:
// the enclosing Native caller backs parsing and then the measured canonical
// construction before each phase. Both routes keep the same full codec law.
fn decode_client_submitted_journal_row_profile(
  body : Bytes,
  observed : Bool,
  before_construction~ : ((ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
  unreadable_run_admission~ : Ref[Bool]? = None,
) -> Result[
  (ClientSubmittedJournalEncoding, ClientSubmittedJournalConstruction?),
  ClientJournalDecodingIssue,
] {
  let row_bytes = if observed {
    body.length()
  } else {
    CLIENT_SUBMITTED_JOURNAL_BODY_BYTES
  }
  let object = match
    open_client_submitted_journal_row(body, observed, row_bytes) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // Only the original intent's bound changes in the observed profile. Keep
  // every other original field's finite string obligation; a larger intent
  // must not silently widen the retained Run/control schema.
  let mut other_text_units = 0L
  if observed {
    for
      key in [
        "phase", "preparation_checkpoint_cid", "preparation_problem_classification",
        "preparation_problem_code", "reference", "restart_cid", "run_admission",
        "run_state_key", "run_state_original", "version",
      ] {
      if @decode.lookup(object, key) is Some(value) &&
        @decode.text(value) is Ok(text) {
        if @scalar.admit_utf8_length(text, 131072) is Err(_) {
          return Err(CustodyLost)
        }
        // Fixed closed-row fields, not a second input sizing traversal.
        other_text_units += text.length().to_int64()
      }
    }
  }
  let text = key => {
    @decode.lookup(object, key).bind(value => @decode.text(value).to_option())
  }
  guard text("version") == Some("actql-native-client-submitted-intent-row/0.1") &&
    text("phase") is Some(phase) &&
    text("reference") is Some(reference_wire) &&
    text("intent") is Some(intent_wire) else {
    return Err(CustodyLost)
  }
  let reference = match
    admit_client_submission_reference_record(reference_wire) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  let (intent, retained) = match before_construction {
    Some(reserve) =>
      match
        restore_observed_client_submitted_intent(
          intent_wire, row_bytes, other_text_units, reserve,
        ) {
        Ok((value, stage)) => (value, Some(stage))
        Err(issue) => return Err(issue)
      }
    None =>
      match
        prepare_client_submitted_intent(
          intent_wire,
          if observed {
            row_bytes
          } else {
            65536
          },
          65536,
          64,
        ) {
        Ok(value) => (value, None)
        Err(_) => return Err(CustodyLost)
      }
  }
  let run_admission = match @decode.lookup(object, "run_admission") {
    None => None
    Some(value) => {
      guard @decode.text(value) is Ok(wire) else { return Err(CustodyLost) }
      match admit_client_submitted_run_admission_wire(wire) {
        Ok(value) => Some(value)
        Err(_) => {
          if unreadable_run_admission is Some(observed) {
            observed.val = true
          }
          return Err(CustodyLost)
        }
      }
    }
  }
  let run_state_original = match @decode.lookup(object, "run_state_original") {
    None => None
    Some(value) =>
      match @decode.text(value) {
        Ok(wire) if run_admission is Some(_) => Some(wire)
        _ => return Err(CustodyLost)
      }
  }
  let run_state_observation = match
    (
      @decode.lookup(object, "run_state_revision"),
      @decode.lookup(object, "run_state_key"),
    ) {
    (None, None) => None
    (Some(counter), Some(key)) => {
      let revision = match @decode.safe_integer(counter) {
        Ok(value) if value >= 0L => value
        _ => return Err(CustodyLost)
      }
      let key = if @decode.is_null(key) {
        None
      } else {
        match @decode.text(key) {
          Ok(value) => Some(value)
          _ => return Err(CustodyLost)
        }
      }
      Some((revision, key))
    }
    _ => return Err(CustodyLost)
  }
  let preparation_checkpoint_cid = text("preparation_checkpoint_cid")
  let preparation_problem = match
    (
      @decode.lookup(object, "preparation_problem_code"),
      @decode.lookup(object, "preparation_problem_classification"),
    ) {
    (None, None) => None
    (Some(code), Some(classification)) => {
      guard @decode.text(code) is Ok(code) &&
        @decode.text(classification) is Ok(classification) else {
        return Err(CustodyLost)
      }
      Some((code, classification))
    }
    _ => return Err(CustodyLost)
  }
  let restart_cid = match client_submitted_journal_marker(object) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let expected_phase = if run_admission is Some(_) {
    "ready"
  } else if preparation_checkpoint_cid is Some(_) {
    "held"
  } else if preparation_problem is Some(_) {
    "preparation_failed"
  } else {
    "preparing"
  }
  if phase != expected_phase ||
    !client_submitted_intent_transition(phase, phase) {
    return Err(CustodyLost)
  }
  match
    client_submitted_intent_journal_row_body(
      client_submission_reference_record_wire(reference),
      intent,
      run_admission~,
      run_state_original~,
      run_state_observation~,
      preparation_checkpoint_cid~,
      preparation_problem~,
      restart_cid~,
      // Canonical comparison belongs to the SAME enclosing codec lifetime,
      // not a second independently admitted construction or current callback.
      before_construction=if observed {
        Some((_, _, _) => Ok(()))
      } else {
        None
      },
    ) {
    Ok(original) if original == body =>
      Ok(
        (
          {
            reference,
            intent,
            run_admission,
            run_state_original,
            run_state_observation,
            preparation_checkpoint_cid,
            preparation_problem,
            restart_cid,
          },
          retained,
        ),
      )
    _ => Err(CustodyLost)
  }
}

///|
/// The original retained-admission relationship used by Native and portable
/// Hosts. Actual rows and revisions come from the same physical snapshot.
/// This does not validate nested Run originals, a complete journal, current
/// authority, a COMMIT acknowledgement or permission to start/retry.
pub fn validate_client_submitted_retained_run(
  reference : ClientSubmissionReferenceRecord,
  admission : (ClientRequestIdentity, String, Int64),
  retained_request : ClientRequestIdentity,
  retained_definition : @publication.PublicationContract,
  retained_revision : Int64,
) -> Result[Unit, ClientJournalDecodingIssue] {
  let (request, definition_cid, admitted_revision) = admission
  if !client_submission_reference_matches_request(reference, request) ||
    client_request_identity_relation(request, retained_request) != SameRequest ||
    @publication.publication_contract_name(retained_definition) !=
    "run_definition" ||
    @publication.publication_contract_identity(retained_definition) !=
    definition_cid ||
    admitted_revision < 0L ||
    retained_revision < admitted_revision {
    return Err(CustodyLost)
  }
  Ok(())
}

///|
/// The original admission either opens the Saved observation sequence or,
/// for retained-capable legacy policies, owns no such observation.
pub(all) enum ClientFirstRunReadyObservation {
  InitializeSavedObservation
  WithoutSavedObservation
}

///|
/// Project the Ready CAS for an already selected original admission. The
/// caller has matched the preparing predecessor and entered its original
/// current-authority Write. The admission revision comes from that Run.
pub fn prepare_client_first_run_ready_mutation(
  reference : ClientSubmissionReferenceRecord,
  intent : ClientSubmittedIntent,
  admission : (ClientRequestIdentity, String, Int64),
  preparing_revision : Int64,
  observation : ClientFirstRunReadyObservation,
  restart_cid~ : String? = None,
  backed_extent~ : Int32? = None,
  before_construction~ : ((Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ])? = None,
) -> Result[ClientJournalPhysicalMutation, ClientJournalEncodingIssue] {
  let initial : (Int64, String?)? = match observation {
    InitializeSavedObservation => Some((0L, None))
    WithoutSavedObservation => None
  }
  client_submitted_intent_journal_row_body(
    client_submission_reference_record_wire(reference),
    intent,
    run_admission=Some(admission),
    run_state_observation=initial,
    restart_cid~,
    backed_extent~,
    before_construction~,
  ).map(body => {
    target: {
      namespace_name: "client_submitted_intents",
      key: client_submission_reference_record_request_id(reference),
    },
    expected_revision: Some(preparing_revision),
    body,
  })
}

///|
// Reuse the preserving parser's own completed measurements. Literal JSON has
// different number semantics, so it is deliberately not substituted here.
fn restore_observed_client_submitted_intent(
  wire : String,
  row_bytes : Int32,
  other_text_units : Int64,
  reserve : (ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
) -> Result[
  (ClientSubmittedIntent, ClientSubmittedJournalConstruction),
  ClientJournalDecodingIssue,
] {
  // Each JSON node occupies at least one original byte. The lexical scan
  // measures the actual grammar before the original Read funds the parser.
  guard client_journal_nested_json_preflight(
      wire,
      max_input_bytes=row_bytes,
      max_nodes=row_bytes,
      max_depth=64,
      data_keys=true,
    )
    is Some((intent_bytes, _, nodes, depth)) else {
    return Err(CustodyLost)
  }
  match reserve(SubmittedJournalIntent(row_bytes, intent_bytes, nodes, depth)) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let parser = match
    @source.start_json_parse(
      wire,
      { max_input_bytes: intent_bytes, max_nodes: nodes, max_depth: depth, },
      data_keys=true,
    ) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  let parsed = while true {
    match @source.advance_json_parse(parser, 65536) {
      Ok(@source.JsonParseContinue(_)) => continue
      Ok(@source.JsonParseComplete(value, ..)) => break value
      _ => return Err(CustodyLost)
    }
  } nobreak {
    return Err(CustodyLost)
  }
  // The complete parsed intent's canonical wire cannot exceed its original
  // byte count on an accepted exact-row comparison.
  let text_units = parsed.usage.input_bytes.to_int64() + 2L * other_text_units
  let nodes = parsed.usage.nodes
  let depth = parsed.usage.depth
  match
    reserve(SubmittedJournalCanonical(row_bytes, text_units, nodes, depth)) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let value = @canonical.from_source(
    parsed.node,
    nodes,
    64,
    row_bytes,
    data_keys=true,
  ) catch {
    _ => return Err(CustodyLost)
  }
  prepare_client_submitted_intent_value(value, row_bytes, nodes, 64)
  .map(intent => {
    (intent, SubmittedJournalRetained(row_bytes, text_units, nodes, depth))
  })
  .map_err(_ => CustodyLost)
}

///|
fn open_client_submitted_journal_row(
  body : Bytes,
  observed : Bool,
  row_bytes : Int32,
) -> Result[@decode.ObjectView, ClientJournalDecodingIssue] {
  if row_bytes <= 0 || row_bytes > CLIENT_FUNDED_SUBMITTED_JOURNAL_BODY_BYTES {
    return Err(CustodyLost)
  }
  let source = @source.parse_json_bytes_preserving(body, {
    max_input_bytes: row_bytes,
    max_nodes: 16,
    max_depth: 2,
  }).to_option()
  guard source is Some(source) &&
    @decode.admit(source, {
      max_nodes: 16,
      max_depth: 2,
      max_string_bytes: if observed {
        row_bytes
      } else {
        131072
      },
      max_total_string_bytes: row_bytes,
    })
    is Ok(cursor) &&
    @decode.closed_object(cursor, [
      "intent", "phase", "preparation_checkpoint_cid", "preparation_problem_classification",
      "preparation_problem_code", "reference", "restart_cid", "run_admission", "run_state_key",
      "run_state_original", "run_state_revision", "version",
    ])
    is Ok(object) else {
    return Err(CustodyLost)
  }
  Ok(object)
}

///|
fn client_submitted_journal_marker(
  object : @decode.ObjectView,
) -> Result[String?, ClientJournalDecodingIssue] {
  match @decode.lookup(object, "restart_cid") {
    None => Ok(None)
    Some(value) =>
      match @decode.text(value) {
        Ok(cid) if valid_client_request_cid(cid) => Ok(Some(cid))
        _ => Err(CustodyLost)
      }
  }
}
