///|
/// A description of the existing records. Stage 1 does not use the role to
/// choose a store or to authorize an operation.
priv enum Role {
  Control
  Run
  ArtifactIndex
  BothByRow(String, String)
}

///|
priv struct Namespace {
  name : String
  role : Role
  key : String
  owner : String
  format_binding : String?
  prefix : Bool
  unify_formats : Bool
}

///|
fn namespace_row(
  name : String,
  role : Role,
  key : String,
  owner : String,
  format_binding? : String,
  prefix~ : Bool = false,
  unify_formats~ : Bool = false,
) -> Namespace {
  { name, role, key, owner, format_binding, prefix, unify_formats, }
}

///|
fn Namespace::to_json(row : Self) -> Json {
  let (role, control_rows, run_rows) = match row.role {
    Control => ("Control", None, None)
    Run => ("Run", None, None)
    ArtifactIndex => ("ArtifactIndex", None, None)
    BothByRow(control, run) => ("BothByRow", Some(control), Some(run))
  }
  let fields : Map[String, Json] = {
    "name": Json::string(row.name),
    "role": Json::string(role),
    "key": Json::string(row.key),
    "owner": Json::string(row.owner),
  }
  if row.prefix {
    fields["prefix"] = Json::boolean(true)
  }
  if row.unify_formats {
    fields["unifyFormats"] = Json::boolean(true)
  }
  if row.format_binding is Some(binding) {
    fields["formatBinding"] = Json::string(binding)
  }
  if control_rows is Some(rule) {
    fields["controlRows"] = Json::string(rule)
  }
  if run_rows is Some(rule) {
    fields["runRows"] = Json::string(rule)
  }
  Json::object(fields)
}

///|
/// The existing format generator consumes this declaration without loading a
/// Host or opening a database.
pub fn roster_json() -> Json {
  let rows = native_bootstrap()
  let bootstrap_names = rows.map(row => Json::string(row.name))
  rows.append(other_namespaces())
  Json::object({
    "namespaces": Json::array(rows.map(Namespace::to_json)),
    "nativeBootstrap": Json::array(bootstrap_names),
  })
}

///|
/// Preserve the existing Native empty-state checks in their original order.
fn native_bootstrap() -> Array[Namespace] {
  [
    namespace_row(
      "client_local_adoption",
      Control,
      "Literal adoption",
      "Local Journal genesis",
      format_binding="LocalAdoption",
    ),
    namespace_row(
      "client_local_settings",
      Control,
      "Manifest, file:<name>, retained product setting, or an installation/worker capacity reservation key",
      "Local configuration and Native installation",
      format_binding="LocalSettings",
    ),
    namespace_row(
      "client_submission_epoch",
      Control,
      "Literal authority",
      "Local Journal genesis and submission epoch",
    ),
    namespace_row(
      "client_run_custody",
      Control,
      "Literal issued",
      "Local Run admission",
    ),
    namespace_row(
      "client_runs",
      Run,
      "Logical request scope CID",
      "Local Run Journal",
      format_binding="Runs",
    ),
    namespace_row(
      "client_submitted_intent_usage",
      Control,
      "Literal retained",
      "Submission Journal",
    ),
    namespace_row(
      "client_submitted_intent_retirement",
      Control,
      "Literal retired",
      "Submission retirement in the original Journal Write",
    ),
    namespace_row(
      "client_submission_restarts",
      Control,
      "Literal issued, or the fresh Submission ID",
      "Explicit Submission restart in the original Journal Write",
    ),
    namespace_row(
      "client_checkpoint_id_index",
      BothByRow(
        "Checkpoint ID locator or Run archive reference for cross-Run routing", "Legacy inline archive read from an existing Journal",
      ),
      "SHA-256 hex of authority scope CID + NUL + Checkpoint ID",
      "Checkpoint locator writer",
    ),
    namespace_row(
      "client_run_checkpoint_archives",
      Run,
      "Original request-scope CID, colon, and the exact Checkpoint locator key",
      "Immutable original Checkpoint wire from the replacement Write",
    ),
    namespace_row(
      "client_run_id_index",
      Control,
      "SHA-256 hex of authority scope CID + NUL + public Run ID",
      "Saved Run ID locator",
      format_binding="RunIdIndex",
    ),
    namespace_row(
      "client_task_run_materials",
      Run,
      "Logical request scope CID, with :<zero-based chunk> for split originals",
      "Task material Journal",
    ),
    namespace_row(
      "client_run_id_index_coverage",
      Control,
      "Authority scope CID",
      "Native Run ID index coverage",
    ),
    namespace_row(
      "client_run_reference_index",
      Control,
      "SHA-256 hex of namespace ID + NUL + authority scope CID + NUL + Run Definition CID",
      "Saved Run Reference locator",
      format_binding="RunReferenceIndex",
    ),
    namespace_row(
      "client_effect_custody",
      Run,
      "Logical request scope CID",
      "Effect Checkpoint and ledger",
    ),
    namespace_row(
      "client_effect_ledger_entries",
      Run,
      "Logical request scope CID / Effect owner CID / previous ledger head CID (initially the owner CID)",
      "Effect ledger companion",
      format_binding="EffectLedgerEntries",
    ),
    namespace_row(
      "client_effect_response_meta",
      Run,
      "Dispatch entry CID",
      "Effect response writer",
    ),
    namespace_row(
      "client_effect_response_bytes",
      Run,
      "Logical request scope CID / response SHA-256 for HTTP; dispatch entry CID for File",
      "Effect response writer",
    ),
    namespace_row(
      "client_effect_row_receipt",
      Run,
      "Effect receipt CID",
      "Effect dispatch outcome writer",
    ),
    namespace_row(
      "client_cancellations",
      Run,
      "SHA-256 hex of canonical JSON [namespace ID, authority scope CID, cancel ID]",
      "Run cancellation Journal",
    ),
    namespace_row(
      "client_cancel_custody",
      Control,
      "Literal issued",
      "Run cancellation Journal",
    ),
    namespace_row(
      "client_cancel_originals",
      Run,
      "Same physical key as client_cancellations",
      "Run cancellation Journal",
    ),
    namespace_row(
      "client_submitted_intent_custody",
      Control,
      "Literal issued",
      "Submission Journal",
    ),
    namespace_row(
      "client_submitted_intents",
      BothByRow(
        "Intake row or the retained admission and deduplication fields at the Submission ID",
        "Run state original and observation written through Run state update storage at the same Submission ID",
      ),
      "Original Submission ID",
      "Submission intake and Run state writer",
    ),
    namespace_row(
      "client_submission_names",
      Control,
      "SHA-256 hex of canonical JSON [namespace ID, actor, name]",
      "Submitted name Journal",
      format_binding="SubmissionNames",
    ),
    namespace_row(
      "client_submission_name_custody",
      Control,
      "Literals issued and retained",
      "Submitted name Journal and SQL triggers",
      format_binding="SubmissionNameCustody",
    ),
    namespace_row(
      "client_local_read_custody",
      Control,
      "Literals host and issued",
      "Local read evidence Journal",
    ),
    namespace_row(
      "client_local_read_evidence",
      BothByRow(
        "Local acquisition evidence indexed by egress CID", "Delivery evidence written at the attempt key with the original Run's Delivery",
      ),
      "Read egress CID or Delivery attempt key; actql_capacity separately reserves by request scope CID",
      "Local read evidence and Delivery writers",
      format_binding="LocalReadEvidence",
    ),
    namespace_row(
      "client_local_grant_custody",
      Control,
      "Literals host and issued",
      "Native local grant Journal",
    ),
    namespace_row(
      "client_local_grant_accounting",
      Control,
      "Literal total or logical request scope CID",
      "Native local grant Journal",
    ),
    namespace_row(
      "client_local_grant_originals",
      BothByRow(
        "Preparation grant issued before Run admission at the grant operation key",
        "Run-bound grant issued for the original Run at the same key shape",
      ),
      "Domain digest of logical request scope CID and caller operation ID",
      "Native local grant Journal",
    ),
    namespace_row(
      "client_local_preparation_target_originals",
      Control,
      "Same grant operation key as client_local_grant_originals",
      "Native local grant Journal",
    ),
    namespace_row(
      "client_local_signing_result_originals",
      Run,
      "Signing operation CID",
      "Native local resolution signature writer",
    ),
    namespace_row(
      "client_local_signing_candidate_originals",
      Run,
      "Original Run resolution signing operation CID",
      "Native local resolution candidate writer",
    ),
    namespace_row(
      "client_local_host_attestation_prepared_originals",
      Control,
      "Host attestation signing operation CID + /host-prepared",
      "Native local grant Journal",
    ),
    namespace_row(
      "client_local_installation_custody",
      Control,
      "Literals host and issued",
      "Native installation original Journal",
    ),
    namespace_row(
      "client_local_installation_originals",
      Control,
      "Original installation file name",
      "Native installation original Journal",
    ),
    namespace_row(
      "client_worker_provisioning_custody",
      Control,
      "Literals parent and selected",
      "Native worker provisioning Journal",
    ),
    namespace_row(
      "client_worker_provisioning",
      Control,
      "worker/<nonce hex> or resource/<provisioning key>",
      "Native worker provisioning and resource Journals",
    ),
    namespace_row(
      "client_model_call_originals",
      Run,
      "Model attempt CID",
      "Model Entry Journal",
    ),
    namespace_row(
      "client_model_call_settlements",
      Run,
      "Model attempt CID",
      "Model settlement Journal",
    ),
  ]
}

///|
fn other_namespaces() -> Array[Namespace] {
  [
    namespace_row(
      "client_content_evidence_startup",
      Control,
      "Literal pending",
      "Node Local Journal genesis and content evidence initialization",
      format_binding="ContentEvidenceStartup",
    ),
    namespace_row(
      "client_run_control_receipts",
      Run,
      "Original Run record key and accepted-from control revision",
      "Local Debug resume acceptance in the original Journal Write",
    ),
    namespace_row(
      "client_relation_sample_starts",
      Run,
      "Original Run record key",
      "Physical start of a Run with an admitted Relation Sample profile",
    ),
    namespace_row(
      "client_relation_sample_adoptions",
      Run,
      "Original Run record key and Sample Reference CID",
      "Relation Sample adoption receipt and retained original payload",
    ),
    namespace_row(
      "client_mock_seed_revisions",
      Control,
      "CID of the Mock installation, connection, and resource",
      "Mock seed revision writer",
    ),
    namespace_row(
      "client_submission_preparing_attempt",
      Control,
      "Logical request scope CID",
      "Submission preparation writer",
    ),
    namespace_row(
      "client_request_lookup_deadlines",
      Control,
      "Logical request scope CID",
      "Request lookup deadline writer",
    ),
    namespace_row(
      "client_request_cancellations",
      Control,
      "Logical request scope CID",
      "Preparing Submission cancellation writer",
    ),
    namespace_row(
      "client_run_cancellation_transfers",
      Run,
      "SHA-256 hex of the transfer body",
      "Run cancellation transfer writer",
    ),
    namespace_row(
      "trusted_clock",
      Control,
      "Clock contract CID",
      "Trusted publication clock",
    ),
    namespace_row(
      "client_pending_checkpoints/",
      Control,
      "Hex of the UTF-8 persisted timestamp + ! + Checkpoint CID; namespace suffix is authority scope CID",
      "Pending Checkpoint ordered index",
      prefix=true,
    ),
    namespace_row(
      "client_local_execution_owners",
      Run,
      "Logical request scope CID",
      "Local execution owner Journal",
    ),
    namespace_row(
      "client_source_acquisition_originals",
      Run,
      "Logical request scope CID : Run Definition CID",
      "Configured Source first write and resumed Run",
    ),
    namespace_row(
      "client_http_async_query_originals",
      Run,
      "Logical request scope CID : Run Definition CID : Source acquisition CID",
      "Adopted HTTP Source query Journal",
    ),
    namespace_row(
      "client_run_explanation_originals",
      Run,
      "Logical request scope CID",
      "Values first write",
    ),
    namespace_row(
      "client_run_execution_decisions",
      Run,
      "Logical request scope CID : physical task ordinal : attempt number",
      "Local Run Journal execution decisions",
    ),
    namespace_row(
      "client_effect_run_explanation",
      Run,
      "Logical request scope CID",
      "Effect explanation writer",
      format_binding="EffectRunExplanation",
    ),
    namespace_row(
      "client_effect_publication",
      Run,
      "Logical request scope CID",
      "Effect publication state writer",
    ),
    namespace_row(
      "client_captured_result_retention",
      Run,
      "Logical request scope CID",
      "Captured result retention writer",
    ),
    namespace_row(
      "client_lookup_activation_originals",
      Run,
      "Run Definition CID : call slot CID; reservation uses Run Definition CID : batch CID",
      "Keyed Run Journal",
    ),
    namespace_row(
      "client_lookup_page_originals",
      Run,
      "Run Definition CID : call slot CID; reservation uses Run Definition CID : batch CID",
      "Keyed Run Journal",
    ),
    namespace_row(
      "client_model_call_ordinals",
      Run,
      "Model scope CID : decimal slot ordinal",
      "Model Entry Journal",
    ),
    namespace_row(
      "client_model_call_scopes",
      Run,
      "Run Definition CID",
      "Node Model captured input writer",
    ),
    namespace_row(
      "client_model_resource_cut",
      Run,
      "Logical request scope CID : Model scope CID; encrypted original state references append the holding CID",
      "Model Resource cut journal and original state Store",
      format_binding="ModelResourceCut",
    ),
    namespace_row(
      "client_source_capture_reservations",
      Run,
      "Run ID",
      "Source capture custody",
      format_binding="SourceCaptureReservations",
    ),
    namespace_row(
      "client_local_signing",
      Run,
      "Checkpoint CID",
      "Node Checkpoint signing writer",
    ),
    namespace_row(
      "effect_continuation_custody",
      Run,
      "Checkpoint CID",
      "Node Effect Checkpoint first write",
    ),
    namespace_row(
      "effect_review_custody",
      Run,
      "Checkpoint CID",
      "Node Effect Checkpoint first write",
    ),
    namespace_row(
      "expired_checkpoint_review",
      Run,
      "Checkpoint CID",
      "Checkpoint expiry Write",
    ),
    namespace_row(
      "native_expired_review_cursor",
      Control,
      "Store authority CID",
      "Native Store Review recovery",
    ),
    namespace_row(
      "client_cancellable_save",
      Run,
      "Run CID",
      "Native Save recovery",
    ),
    namespace_row(
      "public_index",
      Run,
      "Scoped publication key from namespace ID, authority scope CID, and Run Definition CID",
      "Publication commit",
      format_binding="PublicationIndex",
    ),
    namespace_row(
      "committed_result",
      ArtifactIndex,
      "SHA-256 hex of canonical JSON [publication index entry CID, exact Result name]",
      "Committed publication plan",
      format_binding="CommittedResult",
    ),
    namespace_row(
      "publication_contract",
      ArtifactIndex,
      "Contract semantic CID",
      "Publication and Delivery contract writers",
      format_binding="PublicationContract",
    ),
    namespace_row(
      "result_schema",
      ArtifactIndex,
      "Result schema CID",
      "Publication Store rows",
    ),
    namespace_row(
      "captured_content",
      ArtifactIndex,
      "Content holding CID",
      "Captured Content Store",
      format_binding="CapturedContent",
    ),
    namespace_row(
      "publication_payload",
      ArtifactIndex,
      "Material or holding identity, also used for capacity reservations",
      "Publication payload Store",
    ),
    namespace_row(
      "publication_payload_allocation",
      ArtifactIndex,
      "Same material identity as publication_payload",
      "Node payload allocation writer",
    ),
    namespace_row(
      "publication_result_staging",
      ArtifactIndex,
      "Result material generation CID",
      "Result staging and publication recovery",
    ),
    namespace_row(
      "metadata_deletion_fences",
      Run,
      "Scoped publication key",
      "Publication deletion writer",
    ),
    namespace_row(
      "prepared_publication_index",
      Run,
      "Scoped publication key",
      "Native prepared publication writer",
    ),
    namespace_row(
      "delivery_attempt",
      Run,
      "SHA-256 hex of the caller's UTF-8 Delivery attempt ID",
      "Delivery attempt writer",
    ),
    namespace_row(
      "delivery_record_head",
      Run,
      "Delivery attempt CID",
      "Delivery head writer",
    ),
    namespace_row(
      "result_read_grant_usage",
      Run,
      "Result Read grant CID",
      "Delivery grant usage writer",
    ),
    namespace_row(
      "manifest_read_grant_use",
      Run,
      "Manifest grant CID / attempt ID digest",
      "Manifest Read usage writer",
    ),
    namespace_row(
      "model_evidence_custody",
      ArtifactIndex,
      "Evidence holding; captured input uses captured-input:<Run Definition CID>:<input CID>",
      "Node Model evidence writer",
    ),
    namespace_row(
      "effect_capture_custody",
      ArtifactIndex,
      "Capture holding CID",
      "Native publication Store",
      unify_formats=true,
    ),
    namespace_row(
      "effect_capture_custody",
      Run,
      "Run ID:Checkpoint CID",
      "Node Effect Checkpoint first write",
      unify_formats=true,
    ),
    namespace_row(
      "effect_source_custody",
      ArtifactIndex,
      "Captured source material CID",
      "Effect source custody writer",
      format_binding="EffectSourceCustody",
    ),
    namespace_row(
      "effect_preview_custody",
      ArtifactIndex,
      "Effect preview private holding CID",
      "Native Effect preview Store",
    ),
    namespace_row(
      "effect_catalog_custody",
      ArtifactIndex,
      "Effect catalog holding CID",
      "Native Effect catalog Store",
    ),
    namespace_row(
      "credential_raw_preparation",
      ArtifactIndex,
      "Credential Raw holding",
      "Native Credential Raw Store",
    ),
    namespace_row(
      "credential_raw_observation",
      ArtifactIndex,
      "Same Credential Raw holding as the preparation",
      "Native Credential Raw Store",
    ),
    namespace_row(
      "site_metadata",
      Control,
      "Literal binding",
      "Native Site Journal",
    ),
    namespace_row(
      "site_dispatch",
      Run,
      "Dispatch attempt identity",
      "Native Site Journal",
    ),
    namespace_row(
      "site_dispatch_envelope",
      Run,
      "Dispatch attempt identity",
      "Native Site Journal",
    ),
    namespace_row(
      "site_cancel_request",
      Run,
      "Dispatch attempt identity",
      "Native Site Journal",
    ),
    namespace_row(
      "site_start_claim",
      Run,
      "Dispatch attempt identity",
      "Native Site Journal",
    ),
    namespace_row(
      "site_managed_observation",
      Run,
      "Dispatch attempt identity",
      "Native Site Journal",
    ),
    namespace_row(
      "site_output_file",
      ArtifactIndex,
      "Dispatch attempt identity",
      "Native Site output file custody",
    ),
    namespace_row(
      "site_output_intent",
      Run,
      "Remote output intent identity",
      "Native Site Journal",
    ),
    namespace_row(
      "site_output_intent_done",
      Run,
      "Same output intent identity as site_output_intent",
      "Native Site Journal",
    ),
    namespace_row(
      "site_output_report",
      Run,
      "Remote output report custody key",
      "Native Site output report Journal",
    ),
    namespace_row(
      "site_output_report_reply",
      Run,
      "Same output report custody key as site_output_report",
      "Native Site output report Journal",
    ),
    namespace_row(
      "site_output_report_slot",
      Run,
      "Output intent identity from the poll response",
      "Native Site output report Journal",
    ),
    namespace_row(
      "site_effect_checkpoint_report",
      Run,
      "Dispatch request identity",
      "Native Site Effect Checkpoint report Journal",
    ),
    namespace_row(
      "site_effect_checkpoint_reply",
      Run,
      "Dispatch request identity",
      "Native Site Effect Checkpoint report Journal",
    ),
    namespace_row(
      "site_initial_catalog_use",
      Run,
      "Dispatch CID",
      "Native Site initial catalog use Journal",
    ),
    namespace_row(
      "site_effect_catalog_use",
      Run,
      "Dispatch request identity",
      "Native Site Effect catalog use Journal",
    ),
    namespace_row(
      "site_effect_ledger_binding",
      Run,
      "Effect item locator CID",
      "Native Site Effect ledger",
    ),
    namespace_row(
      "site_effect_ledger_head",
      Run,
      "Effect item locator CID",
      "Native Site Effect ledger",
    ),
    namespace_row(
      "site_effect_ledger_entry",
      Run,
      "Effect Ledger Entry CID",
      "Native Site Effect ledger",
    ),
    namespace_row(
      "site_effect_response_meta",
      Run,
      "Effect response CID",
      "Native Site Effect ledger",
    ),
    namespace_row(
      "site_effect_response_bytes",
      Run,
      "Same Effect response CID as site_effect_response_meta",
      "Native Site Effect ledger",
    ),
    namespace_row(
      "site_effect_row_receipt",
      Run,
      "Effect receipt CID",
      "Native Site Effect ledger",
    ),
    namespace_row(
      "coordinator_dispatch",
      Run,
      "Dispatch attempt identity",
      "Native Coordinator Journal",
    ),
    namespace_row(
      "coordinator_dispatch_delivery",
      Run,
      "Same original attempt as coordinator_dispatch",
      "Native Coordinator Journal",
    ),
    namespace_row(
      "native_coordinator_output",
      Run,
      "Dispatch and Result occurrence in the original Run database, or literal plan or result in the standalone output database",
      "Coordinator output Journal",
    ),
    namespace_row(
      "remote_transfer",
      BothByRow(
        "Independent transfer admitted by its request identity, with no owning Run",
        "Run output transfer linked to the original dispatch by its request",
      ),
      "Transfer request Journal identity",
      "Native Remote Transfer Journal",
    ),
    namespace_row(
      "remote_transfer_store_use",
      BothByRow(
        "Store use issued for an independent transfer, linked by its request", "Store use linked to a Run's output transfer, at the same key shape",
      ),
      "Store-use CID",
      "Native Remote Transfer Journal",
    ),
    namespace_row(
      "remote_transfer_destination_use",
      BothByRow(
        "Destination use for an independent transfer, joined to remote_transfer by the request key",
        "Destination use joined by the same key to the original Run's transfer",
      ),
      "Transfer request Journal identity",
      "Native Remote Transfer Journal",
    ),
    namespace_row(
      "remote_transfer_destination_allocation",
      ArtifactIndex,
      "Transfer occurrence + -direct- + index, or Store-use CID + - + index",
      "Native Remote Transfer Journal",
    ),
    namespace_row(
      "remote_transfer_destination_receipt",
      ArtifactIndex,
      "Transfer request Journal identity",
      "Native Remote Transfer Journal",
    ),
    namespace_row(
      "remote_transfer_destination_material",
      ArtifactIndex,
      "Transfer request Journal identity bound to the retained destination receipt",
      "Native Remote Transfer Journal",
    ),
    namespace_row(
      "remote_transfer_destination_reader",
      ArtifactIndex,
      "Destination reader key derived from the request and reader identity",
      "Native Remote Transfer Journal",
    ),
    namespace_row(
      "remote_transfer_destination",
      Control,
      "Transfer request CID in the capacity table",
      "Native Remote Transfer capacity",
    ),
    namespace_row(
      "remote_transfer_reader_",
      ArtifactIndex,
      "Destination reader key in the claims table; namespace suffix is transfer request CID",
      "Native Remote Transfer Journal",
      prefix=true,
    ),
    namespace_row(
      "runtime_bundle",
      Control,
      "Literal catalog",
      "Native Runtime Bundle Store",
    ),
    namespace_row(
      "native-credential-revocation",
      Control,
      "Credential grant CID",
      "Native Credential Journal",
    ),
    namespace_row(
      "native-credential-use:",
      BothByRow(
        "Grant-wide ordinal in actql_claims, or an actql_records use for an operation without a Run owner",
        "Original actql_records use linked by its grant to an identified Run operation",
      ),
      "Credential use ID; namespace suffix is grant CID",
      "Native Credential claim and use writers",
      prefix=true,
    ),
    namespace_row(
      "native-credential-outcome:",
      BothByRow(
        "Outcome of a Host or pre-Run operation under the issuing grant", "HTTP or resolution signing outcome linked to the original Run through its grant and use",
      ),
      "Credential use ID; namespace suffix is grant CID",
      "Native Credential HTTP and signing outcome writers",
      prefix=true,
    ),
  ]
}
