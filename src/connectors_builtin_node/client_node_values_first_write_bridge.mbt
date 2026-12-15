///|
pub type ClientNodeValuesPhysicalHeaderReply = Result[
  @publication_host.ClientJournalPhysicalHeader?,
  Int32,
]

///|
pub type ClientNodeValuesPhysicalHeaderRead = (
  String,
  String,
  (String, Double, Double, Double, Double) -> ClientNodeValuesPhysicalHeaderReply,
  ClientNodeValuesPhysicalHeaderReply,
) -> ClientNodeValuesPhysicalHeaderReply

///|
#export_name("clientSelectNodeValuesPublicationBinding")
pub fn client_select_node_values_publication_binding(
  definition : @publication.PublicationContract,
  namespace_id : String,
  store_authority_cid : String,
  device_low : Double,
  device_high : Double,
  inode_low : Double,
  inode_high : Double,
) -> Result[@publication_host.ClientLocalNodeValuesPublicationBinding, Unit] {
  guard client_journal_read_stamp_identity(
      device_low, device_high, inode_low, inode_high,
    )
    is Some(identity) &&
    @publication_host.select_client_local_node_values_publication_binding(
      definition,
      namespace_id,
      store_authority_cid,
      identity.device,
      identity.inode,
    )
    is Some(binding) else {
    return Err(())
  }
  Ok(binding)
}

///|
#export_name("clientPrepareNodeModelFirstWriteMaterials")
pub fn client_prepare_node_model_first_write_materials(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  material : @publication_host.ClientCapturedInferRunMaterials,
  current : () -> Bool,
) -> Result[
  @publication_host.ClientLocalNodeInferFirstWriteMaterials,
  @publication_host.ClientJournalEncodingIssue,
] {
  @client_local_host.prepare_installed_node_infer_journal_materials(
    owner, prepared, request, material, current,
  )
}

///|
#export_name("clientPrepareNodeCapturedTaskFirstWriteMaterials")
pub fn client_prepare_node_captured_task_first_write_materials(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  material : @publication_host.ClientCapturedTaskRunMaterials,
  current : () -> Bool,
) -> Result[
  @publication_host.ClientLocalNodeCapturedTaskFirstWriteMaterials,
  @publication_host.ClientJournalEncodingIssue,
] {
  @client_local_host.prepare_installed_node_captured_task_journal_materials(
    owner, prepared, request, material, current,
  )
}

///|
#export_name("clientPrepareNodeValuesFirstWrite")
pub fn client_prepare_node_values_first_write(
  admission : @publication_host.ClientLocalNodeValuesAdmission,
  selected_policy : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  retention : @publication.PublicationContract,
  publication : @publication_host.ClientLocalNodeValuesPublicationBinding,
  max_records : Int32,
  physical_read : ClientNodeSubmissionPhysicalRead,
  physical_header : ClientNodeValuesPhysicalHeaderRead,
  fund_construction : (Int32, Int32, Int32) -> Bool,
  current : () -> Bool,
  infer_materials : @publication_host.ClientLocalNodeInferFirstWriteMaterials?,
  captured_task_materials : @publication_host.ClientLocalNodeCapturedTaskFirstWriteMaterials?,
  explanation_facts : String?,
  source_originals : @publication_host.ClientSourceAcquisitionOriginals?,
  legacy_source_inventory : String?,
  preparation_refused : (String) -> Unit,
) -> Result[
  @publication_host.ClientLocalNodeValuesFirstWrite,
  @publication_host.ClientRunJournalAppendIssue[Int32],
] {
  if !current() {
    return Err(@publication_host.Observation(1))
  }
  let (_, _, request, _, _, _) = @publication_host.client_local_node_values_admission_originals(
    admission,
  )
  if @publication_host.client_request_authority_scope_cid(request) !=
    @publication_host.client_local_node_values_installed_scope_cid(
      selected_policy,
    ) {
    return Err(@publication_host.Observation(2))
  }
  let selected = @publication_host.prepare_client_local_node_values_first_write(
    admission,
    selected_policy,
    retention,
    publication,
    max_records,
    (namespace_name, key, extent) => {
      client_node_submission_read_point(
        physical_read, namespace_name, key, extent,
      )
    },
    (namespace_name, key) => {
      physical_header(
        namespace_name,
        key,
        (actual, low, high, body_low, body_high) => {
          guard actual == key &&
            client_node_submission_nonnegative_word64(low, high)
            is Some(revision) &&
            client_node_submission_nonnegative_word64(body_low, body_high)
            is Some(body_bytes) else {
            return Err(2)
          }
          Ok(Some({ key: actual, revision, body_bytes, }))
        },
        Ok(None),
      )
    },
    (bytes, nodes, depth) => {
      if fund_construction(bytes, nodes, depth) {
        Ok(())
      } else {
        Err(@publication_host.CapacityExceeded)
      }
    },
    2,
    infer_materials~,
    captured_task_materials~,
    explanation_facts~,
    source_originals~,
    legacy_source_inventory~,
  )
  if !current() {
    return Err(@publication_host.Observation(1))
  }
  if selected is Err(@publication_host.ObservationCapacityExceeded) {
    preparation_refused("ClientProgramRejected")
  }
  selected
}

///|
#export_name("clientVisitNodeValuesFirstWriteStorage")
pub fn client_visit_node_values_first_write_storage(
  plan : @publication_host.ClientLocalNodeValuesFirstWrite,
  guard_row : (String, String, Double, Double, Bytes) -> Bool,
  mutation : (String, String, Bool, Double, Double, Bytes) -> Bool,
) -> Bool {
  let guards = @publication_host.client_local_node_values_first_write_guards(
    plan,
  )
  if !client_visit_node_submission_exact_rows(guards, guard_row) {
    return false
  }
  @publication_host.visit_client_local_node_values_first_writes(plan, (
    namespace_name,
    key,
    revision,
    body,
  ) => {
    client_visit_node_submission_mutation(
      namespace_name, key, revision, body, mutation,
    )
  })
}

///|
pub type ClientNodeValuesFirstWriteAuthenticate = (
  ((String, Bytes) -> Bool) -> Result[Unit, Int32],
) -> Result[Unit, Int32]

///|
/// The same pending caller supplies current authorization and its original
/// Store Read. Match the complete reference before acquiring its HMAC key.
#export_name("clientConfirmNodeValuesFirstWrite")
pub fn client_confirm_node_values_first_write(
  plan : @publication_host.ClientLocalNodeValuesFirstWrite,
  reference_wire : String,
  authority_scope_cid : String,
  with_authentication : ClientNodeValuesFirstWriteAuthenticate,
  physical_read : ClientNodeSubmissionPhysicalRead,
  current : () -> Bool,
) -> Result[Unit, Int32] {
  if !current() {
    return Err(1)
  }
  guard @publication_host.admit_client_submission_reference_record(
      reference_wire,
    )
    is Ok(reference) &&
    @publication_host.client_local_node_values_first_write_matches_reference(
      plan, reference,
    ) else {
    return Err(2)
  }
  let epoch = @publication_host.client_submission_reference_record_epoch(
    reference,
  )
  with_authentication(authenticate => {
    guard client_authenticate_node_submission_epoch(
        epoch, authority_scope_cid, authenticate,
      )
      is Ok(_) else {
      return Err(2)
    }
    let observed = @publication_host.confirm_client_local_node_values_first_write(
      plan,
      reference,
      (namespace_name, key, extent) => {
        client_node_submission_read_point(
          physical_read, namespace_name, key, extent,
        )
      },
      2,
    )
    if !current() {
      return Err(1)
    }
    observed
  })
}

///|
pub type ClientNodeValuesAdmissionReply = Result[
  @publication_host.ClientLocalNodeValuesAdmission,
  String,
]

///|
pub type ClientNodeValuesAdmissionAuthority = (
  (@publication_host.ClientSubmissionEpochCustody, (String, Bytes) -> Bool) -> ClientNodeValuesAdmissionReply,
) -> ClientNodeValuesAdmissionReply

///|
/// Keep the original compiled Values and paid Preparing from this Write.
/// This operation authenticates and observes the epoch without advancing it.
#export_name("clientAdmitNodeValuesOriginal")
pub fn client_admit_node_values_original(
  prepared : @publication_host.PreparedClientProgram,
  compiled : @publication_host.ClientCompiledRun,
  compilation : @publication_host.ClientRunCompilation?,
  definition : @publication.PublicationContract,
  request : @publication_host.ClientRequestIdentity,
  intent : @publication_host.ClientSubmittedIntent,
  reference_wire : String,
  authority_scope_cid : String,
  run_started_at : String,
  now_low : Double,
  now_high : Double,
  with_authority : ClientNodeValuesAdmissionAuthority,
  physical_read : ClientNodeSubmissionPhysicalRead,
  fund_decode : ClientNodeJournalDecodeFunding,
  current : () -> Bool,
  infer_materials : @publication_host.ClientCapturedInferRunMaterials?,
  compiled_plan_view : String?,
  terminal_run : @client_local_host.ClientInstalledManagedRun?,
  captured_task_materials : @publication_host.ClientCapturedTaskRunMaterials?,
) -> ClientNodeValuesAdmissionReply {
  if !current() {
    return Err("ClientNodeValuesCurrentRefused")
  }
  let terminal_content = match terminal_run {
    None => None
    Some(owner) => {
      guard @client_local_host.installed_managed_serialization_run_matches(
          owner, request, prepared, compiled, definition,
        ) &&
        @publication_host.client_compiled_run_serialization(compiled)
        is Some(content) else {
        return Err("ClientNodeValuesOriginalMismatch")
      }
      Some(content)
    }
  }
  guard @publication_host.admit_client_submission_reference_record(
      reference_wire,
    )
    is Ok(reference) else {
    return Err("ClientSubmissionEpochUnverifiable")
  }
  guard client_node_submission_nonnegative_word64(now_low, now_high)
    is Some(now) else {
    return Err("ClientSubmissionEpochClockInvalid")
  }
  let epoch = @publication_host.client_submission_reference_record_epoch(
    reference,
  )
  with_authority((custody, authenticate) => {
    match
      client_authenticate_node_submission_epoch(
        epoch, authority_scope_cid, authenticate,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    let current_epoch = match
      @publication_host.select_client_node_submission_epoch_clock(
        custody,
        epoch,
        now,
        None,
      ) {
      Ok(value) => value
      Err(_) => return Err("ClientSubmissionEpochClockInvalid")
    }
    let (observed_at, _, _) = @publication_host.client_node_submission_epoch_clock_values(
      current_epoch,
    )
    let (point, extent) = @publication_host.client_local_node_values_preparing_point(
      reference,
    )
    let preparing = match
      client_node_submission_read_point(
        physical_read,
        point.namespace_name,
        point.key,
        extent,
      ) {
      Ok(Some(value)) => value
      _ => return Err("ClientSubmittedIntentCustodyLost")
    }
    let admitted = @publication_host.prepare_client_local_node_values_admission(
      prepared,
      compiled,
      compilation,
      definition,
      request,
      reference,
      intent,
      preparing,
      run_started_at,
      observed_at.to_double(),
      stage => client_fund_node_submitted_journal_decode(stage, fund_decode),
      infer_materials~,
      captured_task_materials~,
      terminal_content~,
      compiled_plan_view~,
    )
    if !current() {
      return Err("ClientNodeValuesCurrentRefused")
    }
    admitted.map_err(issue => {
      match issue {
        @publication_host.ForeignValues => "ClientNodeValuesOriginalMismatch"
        @publication_host.ForeignPreparation =>
          "ClientSubmittedIntentCustodyLost"
        @publication_host.InvalidRunClock => "ClientNodeValuesRunClockInvalid"
        @publication_host.InactiveSubmission =>
          "ClientNodeValuesSubmissionInactive"
      }
    })
  })
}

///|
pub type ClientNodeJournalDecodeFunding = (
  String,
  Int32,
  Double,
  Double,
  Int32,
  Int32,
) -> Bool

///|
fn client_fund_node_journal_decode(
  stage : String,
  bytes : Int32,
  retained : Int64,
  nodes : Int32,
  depth : Int32,
  fund : ClientNodeJournalDecodeFunding,
) -> Bool {
  let words = @publication_host.client_journal_physical_split_word64(
    retained.reinterpret_as_uint64(),
  )
  fund(
    stage,
    bytes,
    words.low.to_double(),
    words.high.to_double(),
    nodes,
    depth,
  )
}

///|
fn client_fund_node_submitted_journal_decode(
  value : @publication_host.ClientSubmittedJournalConstruction,
  fund : ClientNodeJournalDecodeFunding,
  current~ : (() -> Bool)? = None,
) -> Result[Unit, @publication_host.ClientJournalDecodingIssue] {
  let funded = match value {
    @publication_host.SubmittedJournalParse(bytes) =>
      fund("parse", bytes, 0.0, 0.0, 0, 0)
    @publication_host.SubmittedJournalIntent(bytes, intent_bytes, nodes, depth) =>
      client_fund_node_journal_decode(
        "intent",
        bytes,
        intent_bytes.to_int64(),
        nodes,
        depth,
        fund,
      )
    @publication_host.SubmittedJournalCanonical(bytes, retained, nodes, depth) =>
      client_fund_node_journal_decode(
        "canonical", bytes, retained, nodes, depth, fund,
      )
    @publication_host.SubmittedJournalRetained(bytes, retained, nodes, depth) =>
      match current {
        Some(check) =>
          check() &&
          client_fund_node_journal_decode(
            "retained", bytes, retained, nodes, depth, fund,
          )
        None => true
      }
  }
  if funded {
    Ok(())
  } else {
    Err(@publication_host.CustodyLost)
  }
}
