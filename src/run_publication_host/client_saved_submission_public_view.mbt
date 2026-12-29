///|
#derive(Eq, Debug)
pub(all) enum ClientSavedSubmissionViewIssue {
  NotAdmitted
  CustodyLost
  UnrepresentableRevision
  Encoding
}

///|
/// Project the original saved admission after the existing retained-Run
/// validator has accepted the same physical snapshot. This does no I/O and
/// grants no current authority, dispatch, retry or publication permission.
/// The installed Host authenticates epoch/scope and rechecks current
/// authority around transfer; this view is not a physical COMMIT ACK.
pub fn client_saved_submission_admission_wire(
  value : ClientSavedSubmissionSnapshot,
  durability~ : ClientJournalDurability,
) -> Result[String, ClientSavedSubmissionViewIssue] {
  guard value.record.run_admission is Some(admission) else {
    return Err(NotAdmitted)
  }
  guard value.run is Some(retained) && value.inspection is Some(run) else {
    return Err(CustodyLost)
  }
  if validate_client_submitted_retained_run(
      value.record.reference,
      admission,
      run.request,
      run.definition,
      retained.revision,
    )
    is Err(_) {
    return Err(CustodyLost)
  }
  client_saved_run_admission_wire(
    run.request,
    run.definition,
    admission.2,
    durability~,
  )
}

///|
fn client_saved_run_admission_wire(
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  revision : Int64,
  durability~ : ClientJournalDurability,
) -> Result[String, ClientSavedSubmissionViewIssue] {
  guard @publication.run_definition_namespace(definition) is Some(namespace_id) else {
    return Err(CustodyLost)
  }
  client_run_admission(
    namespace_id,
    client_request_authority_scope_cid(request),
    @publication.publication_contract_identity(definition),
    revision,
    durability~,
  ).map(value => value.stringify())
}

///|
/// Selected by the original Journal connection. This is a property of the
/// storage that accepted the Run, independent of any SDK request preference.
pub(all) enum ClientJournalDurability {
  Durable
  Volatile
}

///|
pub fn ClientJournalDurability::wire(self : Self) -> String {
  match self {
    Durable => "durable"
    Volatile => "volatile"
  }
}

///|
pub fn client_run_admission(
  namespace_id : String,
  scope : String,
  definition_cid : String,
  revision : Int64,
  durability~ : ClientJournalDurability,
) -> Result[Json, ClientSavedSubmissionViewIssue] {
  // The public JSON value domain must carry the exact journal revision.
  guard revision >= 0L && revision <= 9007199254740991L else {
    return Err(UnrepresentableRevision)
  }
  guard namespace_id.length() > 0 &&
    namespace_id.length() <= 256 &&
    @publication.valid_contract_cid(scope) &&
    @publication.valid_contract_cid(definition_cid) else {
    return Err(Encoding)
  }
  for character in namespace_id.iter() {
    if character.to_int() < 32 || character.to_int() == 127 {
      return Err(Encoding)
    }
  }
  Ok({
    "ref": {
      "namespaceId": namespace_id,
      "authorityScopeCid": scope,
      "runDefinitionCid": definition_cid,
    },
    "durability": Json::string(durability.wire()),
    "revision": Json::number(revision.to_double(), repr=revision.to_string()),
  })
}

///|
/// A problem on the first physical row is an outright refusal. Subsequent
/// problems retain the existing accepted preparation-failure disposition.
pub fn client_saved_submission_public_phase(
  value : ClientSavedSubmissionSnapshot,
) -> String {
  if value.record.run_admission is Some(_) {
    "ready"
  } else if value.record.preparation_checkpoint_cid is Some(_) {
    "held"
  } else if value.record.preparation_problem is Some(_) {
    client_saved_preparation_refusal_phase(value.submission.revision)
  } else {
    "preparing"
  }
}

///|
pub fn client_saved_preparation_refusal_phase(revision : Int64) -> String {
  if revision == 0L {
    "not_accepted"
  } else {
    "preparation_failed"
  }
}

///|
/// Verify the same attempt relationship for an initial problem before lending
/// it to a lookup caller. Existing positive and later failure rows do no read.
pub fn[E] confirm_client_saved_initial_problem_attempt(
  value : ClientSavedSubmissionSnapshot,
  namespace_id : String,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
) -> Result[Unit, E] {
  if value.record.preparation_problem is None || value.submission.revision != 0L {
    return Ok(())
  }
  read_client_submission_preparing_attempt(
    namespace_id,
    value.record.reference,
    value.record.intent,
    read,
    custody_lost,
  ).bind(attempt => if attempt is Some(_) { Ok(()) } else { Err(custody_lost) })
}

///|
/// Candidate bytes for the SAME accepted original after a known preparation
/// failure. This neither writes nor acknowledges a transaction. A terminal
/// outcome, foreign intent or existing Run cannot be rewritten by this view.
pub fn client_saved_submission_preparation_failure_body(
  value : ClientSavedSubmissionSnapshot,
  intent : ClientSubmittedIntent,
  problem : (String, String),
  approved_checkpoint~ : String? = None,
  before_construction~ : ((Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ])? = None,
) -> Result[Bytes, ClientSavedSubmissionViewIssue] {
  let original = value.record
  guard original.run_admission is None &&
    original.preparation_checkpoint_cid == approved_checkpoint &&
    original.preparation_problem is None &&
    client_submitted_intent_wire(original.intent) ==
    client_submitted_intent_wire(intent) &&
    client_submitted_intent_cid(original.intent) ==
    client_submitted_intent_cid(intent) &&
    client_submitted_intent_transition(
      if approved_checkpoint is Some(_) {
        "held"
      } else {
        "preparing"
      },
      "preparation_failed",
    ) else {
    return Err(CustodyLost)
  }
  client_submitted_intent_journal_row_body(
    client_submission_reference_record_wire(original.reference),
    original.intent,
    preparation_problem=Some(problem),
    restart_cid=original.restart_cid,
    before_construction~,
  ).map_err(_ => Encoding)
}

///|
/// An absent retained entry, or a loss of the custody required to read it,
/// leaves the original attempt unresolved. Other read failures keep their
/// prior error, including authorization and physical store failures.
pub fn client_submission_lookup_problem_code(read_error : String?) -> String? {
  match read_error {
    None
    | Some(
      "ClientSubmittedIntentCorrupt"
      | "ClientSubmissionEpochCustodyLost"
      | "ClientSubmissionRestartCorrupt"
      | "ClientSubmissionRestartCustodyLost",
    ) => Some("submission_history_unresolvable")
    Some(_) => None
  }
}

///|
pub(all) enum ClientSubmissionProblemEvidence {
  NoneRequired
  InvalidInput
  AnalysisBudget
  ImplementationLimit
}

///|
pub fn client_submit_problem_classification(code : String) -> String {
  match code {
    "ClientProgramInvalidInput" | "ClientParametersInvalid" => "invalid_input"
    "ClientProgramNeedsInputs" => "requirements"
    "ClientProgramUnsupported"
    | "ClientParametersTooLarge"
    | "ClientProgramAnalysisLimit"
    | "ClientProgramImplementationLimit" => "implementation_limit"
    _ => "operation_failed"
  }
}

///|
pub fn client_submission_problem_evidence(
  code : String,
) -> ClientSubmissionProblemEvidence {
  match code {
    "ClientProgramInvalidInput"
    | "ClientAuthoredQueryInputInvalid"
    | "ClientAuthoredProgramStructureInvalid"
    | "ClientAuthoredQueryParameterUndeclared"
    | "ClientProgramParameterUndeclared"
    | "ClientProgramTimestampPatternInvalid"
    | "ClientProgramAggregateOrderRequired"
    | "ClientProgramOrderUnresolved"
    | "ClientSuppliedParameterUndeclared" => InvalidInput
    "ClientProgramAnalysisLimit" => AnalysisBudget
    "ClientProgramImplementationLimit" => ImplementationLimit
    _ => NoneRequired
  }
}

///|
/// A confirmed presence violation in a request without installed input
/// sources. The saved code carries no field name or diagnostic document.
pub let client_authored_field_presence_problem : String = "ClientAuthoredFieldPresenceRequired"

///|
/// Authored query syntax and frame shape are independent of installed Sources.
pub let client_authored_query_input_problem : String = "ClientAuthoredQueryInputInvalid"

///|
/// Source-free star lowering is decided before any installed Source is resolved.
pub let client_authored_source_free_star_problem : String = "ClientAuthoredSourceFreeStarLimit"

///|
/// A partition expression without a row dependency is refused during lowering.
pub let client_authored_constant_analytic_partition_problem : String = "ClientAuthoredConstantAnalyticPartitionLimit"

///|
/// An ordinary range in a JOIN key denotes its entire row.
pub let client_authored_ordinary_range_join_key_problem : String = "ClientAuthoredOrdinaryRangeJoinKeyLimit"

///|
/// An anonymous projection cannot supply a required authored column name.
pub let client_authored_anonymous_projection_problem : String = "ClientAuthoredAnonymousProjectionLimit"

///|
pub let client_authored_graph_endpoint_label_problem : String = "ClientAuthoredGraphEndpointLabelLimit"

///|
/// Graph occurrence slots need an authored projection before becoming rows.
pub let client_authored_graph_element_projection_problem : String = "ClientAuthoredGraphElementProjectionLimit"

///|
/// An authored envelope rejected before a Program or any Source was selected.
pub let client_authored_program_structure_problem : String = "ClientAuthoredProgramStructureInvalid"

///|
/// Report an undeclared authored Parameter without disclosing its name.
pub let client_authored_query_parameter_problem : String = "ClientAuthoredQueryParameterUndeclared"

///|
let authored_query_refusal_codes : ReadOnlyArray[(String, String, String)] = [
  (
    "ClientAuthoredTimestampPatternInvalid", "ClientProgramTimestampPatternInvalid",
    "invalid_input",
  ),
  (
    "ClientAuthoredAggregateOrderRequired", "ClientProgramAggregateOrderRequired",
    "invalid_input",
  ),
  (
    "ClientAuthoredOrderUnresolved", "ClientProgramOrderUnresolved", "operation_failed",
  ),
  (
    "ClientAuthoredSuppliedParameterUndeclared", "ClientSuppliedParameterUndeclared",
    "invalid_input",
  ),
]

///|
/// Preserve the source-free authored category independently of a Check report.
/// Only the confirmed authored refusal can issue these stored codes.
pub fn client_authored_query_refusal_code(code : String) -> String {
  for (stored, public_code, _) in authored_query_refusal_codes {
    if code == public_code {
      return stored
    }
  }
  code
}

///|
let client_visible_query_implementation_limit_problem : String = "ClientVisibleQueryImplementationLimit"

///|
/// A source-dependent category may survive lookup after the Host admits its
/// Check report and proves current visibility of the retained source aliases.
pub fn client_submission_problem_after_source_visibility(
  problem : (String, String),
) -> (String, String)? {
  match problem {
    ("ClientProgramInvalidInput", "invalid_input") =>
      Some((client_authored_query_input_problem, "invalid_input"))
    ("ClientProgramOrderUnresolved", "operation_failed") =>
      Some((client_authored_query_refusal_code(problem.0), problem.1))
    ("ClientProgramImplementationLimit", "implementation_limit") =>
      Some(
        (
          client_visible_query_implementation_limit_problem, "implementation_limit",
        ),
      )
    _ => None
  }
}

///|
pub fn client_submission_problem_view(
  code : String,
  classification : String,
  report_admitted~ : Bool = false,
) -> (String, String) {
  if code == client_authored_source_free_star_problem ||
    code == client_authored_constant_analytic_partition_problem ||
    code == client_authored_ordinary_range_join_key_problem ||
    code == client_authored_anonymous_projection_problem ||
    code == client_authored_graph_endpoint_label_problem ||
    code == client_authored_graph_element_projection_problem ||
    code == client_visible_query_implementation_limit_problem {
    return if classification == "implementation_limit" {
      ("ClientProgramImplementationLimit", classification)
    } else {
      ("ClientProgramRejected", "operation_failed")
    }
  }
  for
    (stored, public_code, required_classification) in authored_query_refusal_codes {
    if code == stored {
      return if classification == required_classification {
        (public_code, classification)
      } else {
        ("ClientProgramRejected", "operation_failed")
      }
    }
  }
  if code == client_authored_field_presence_problem ||
    code == client_authored_query_input_problem ||
    code == client_authored_program_structure_problem ||
    code == client_authored_query_parameter_problem {
    if classification == "invalid_input" {
      (
        if code == client_authored_query_parameter_problem {
          "ClientProgramParameterUndeclared"
        } else {
          "ClientProgramInvalidInput"
        },
        classification,
      )
    } else {
      ("ClientProgramRejected", "operation_failed")
    }
  } else if report_admitted ||
    client_submission_problem_evidence(code) is NoneRequired {
    (code, classification)
  } else {
    ("ClientProgramRejected", "operation_failed")
  }
}
