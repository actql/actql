///|
/// First Effect acceptance candidates under one original Store observation.
/// The Host must insert the Run and locator and CAS both existing rows in one
/// transaction.
/// These bytes confer neither a COMMIT acknowledgement nor a start claim.
pub struct ClientEffectRunJournalAppend {
  request : ClientRequestIdentity
  definition : @publication.PublicationContract
  run : ClientRunJournalAppend
  preparing : ClientJournalPhysicalRow
  ready : ClientJournalPhysicalMutation
  locator : (String, Bytes)
  material_chunks : Array[(String, String)]
  explanation : ClientJournalPhysicalMutation?
  node_original : (
    ClientLocalNodeValuesPublicationBinding,
    ClientEffectRunMaterials,
  )?
}

///|
/// The checked originals and already funded bytes used by the first Write.
struct ClientEffectJournalMaterials {
  originals : ClientEffectRunMaterials
  wire : String
  cid : String
  explanation : ClientJournalPhysicalMutation?
}

///|
pub fn ClientEffectJournalMaterials::with_explanation(
  self : Self,
  wires : ClientEffectRunExplanationWires,
) -> Result[Self, ClientJournalEncodingIssue] {
  guard self.originals.request is Some(request) else { return Err(Encoding) }
  prepare_client_effect_run_explanation_record(
    request,
    self.originals.run_definition,
    wires,
  ).map(explanation => { ..self, explanation: Some(explanation), })
}

///|
pub fn ClientEffectJournalMaterials::cid(self : Self) -> String {
  self.cid
}

///|
pub fn ClientEffectJournalMaterials::originals(
  self : Self,
) -> ClientEffectRunMaterials {
  self.originals
}

///|
pub fn client_normalized_effect_journal_materials(
  originals : ClientEffectRunMaterials,
) -> ClientEffectJournalMaterials? {
  guard originals.normalization is Some(custody) &&
    custody.issued is Some(issued) &&
    client_effect_normalization_materials_cid(originals) is Some(cid) else {
    return None
  }
  Some({ originals, wire: issued.wire, cid, explanation: None, })
}

///|
/// Keep the installed compiler and its own material encoding. The caller
/// supplies the original Request's existing construction budget.
pub fn issue_client_effect_journal_materials(
  allowed : ClientEffectAllowedRun,
  definition : @publication.PublicationContract,
  request : ClientRequestIdentity,
  before_body : (String, Int32, Int32, Int32) -> Bool,
) -> Result[ClientEffectJournalMaterials, ClientEffectRunMaterialsIssue] {
  issue_prepared_client_effect_run_materials(
    allowed,
    definition,
    request=Some(request),
    before_body=Some(before_body),
  ).map(wire => {
    let compilation = allowed.compilation
    let cid = "sha256:" + @sha.hex(@utf8.encode(wire))
    {
      originals: {
        normalization: None,
        original_materials_cid: Some(cid),
        prepared: compilation.owner,
        compilation,
        allowed,
        run_definition: definition,
        request: Some(request),
      },
      wire,
      cid,
      explanation: None,
    }
  })
}

///|
pub fn client_effect_run_journal_append_rows(
  candidate : ClientEffectRunJournalAppend,
) -> (ClientRunJournalAppend, ClientJournalPhysicalRow, Bytes, (String, Bytes)) {
  (candidate.run, candidate.preparing, candidate.ready.body, candidate.locator)
}

///|
/// Apply the existing first Effect candidate and both Run locators in one
/// physical Write. The caller holds the same original Submission and Store.
pub fn ClientEffectRunJournalAppend::write_plan(
  self : ClientEffectRunJournalAppend,
  locators : ClientSavedRunLocatorsPlan,
) -> ClientJournalPhysicalWritePlan? {
  guard locators.first_insertions() is Some((_, by_id, by_definition)) &&
    by_definition.target.key == self.locator.0 &&
    by_definition.body == self.locator.1 else {
    return None
  }
  let (issued, run) = self.run.admission_writes()
  let mutations : Array[ClientJournalPhysicalMutation] = [
    issued.physical(),
    run.physical(),
    by_id,
    by_definition,
  ]
  for (key, body) in self.material_chunks {
    mutations.push({
      target: { namespace_name: CLIENT_TASK_MATERIAL_NAMESPACE, key, },
      expected_revision: None,
      body: @utf8.encode(body),
    })
  }
  if self.explanation is Some(explanation) {
    mutations.push(explanation)
  }
  mutations.push(self.ready)
  Some({
    guards: [
      { namespace_name: self.ready.target.namespace_name, row: self.preparing, },
    ],
    mutations: FixedArray::from_array(mutations),
    exact_replacement: None,
  })
}

///|
/// Project this exact candidate into the existing SDK ready-row transport.
/// The caller funds the wire constructor and owns the later Store transaction.
pub fn client_effect_run_journal_append_wire(
  candidate : ClientEffectRunJournalAppend,
) -> Result[String, ClientJournalEncodingIssue] {
  let (key, body, issued_revision, count) = client_run_journal_append_rows(
    candidate.run,
  )
  let before = candidate.preparing
  client_submitted_run_candidate_wire(
    (key, before.key, before.body, body, candidate.ready.body),
    issued=Some((issued_revision, count)),
    reference_locator=Some(candidate.locator),
    material_chunks=Some(candidate.material_chunks),
    preparing_revision=before.revision,
  )
}

///|
/// Project the first Saved admission of the original Effect Run. The caller
/// supplies the issued candidate, predecessor and the fully inspected current
/// snapshot and locator from the same protected physical Read. Exact body
/// equality is part of this check; a matching Run identity alone cannot
/// acknowledge a different successor or an already started Run.
pub fn client_first_effect_saved_admission_wire(
  preparing : ClientSavedSubmissionSnapshot,
  saved : ClientSavedSubmissionSnapshot,
  materials : ClientEffectRunMaterials,
  candidate : ClientEffectRunJournalAppend,
  locator : ClientJournalPhysicalRow,
  durability~ : ClientJournalDurability,
) -> Result[String, ClientSavedSubmissionViewIssue] {
  let (key, body, _, _) = client_run_journal_append_rows(candidate.run)
  guard client_first_effect_saved_original_matches(
      preparing, saved, materials, candidate, locator,
    ) &&
    saved.run is Some({ key: run_key, revision: 0L, body: run_body, }) &&
    run_key == key &&
    run_body == body else {
    return Err(CustodyLost)
  }
  client_saved_submission_admission_wire(saved, durability~)
}

///|
fn client_first_effect_saved_original_matches(
  preparing : ClientSavedSubmissionSnapshot,
  saved : ClientSavedSubmissionSnapshot,
  materials : ClientEffectRunMaterials,
  candidate : ClientEffectRunJournalAppend,
  locator : ClientJournalPhysicalRow,
) -> Bool {
  candidate.preparing.key == preparing.submission.key &&
  candidate.preparing.revision == preparing.submission.revision &&
  candidate.preparing.body == preparing.submission.body &&
  saved.submission.body == candidate.ready.body &&
  locator.key == candidate.locator.0 &&
  locator.revision == 0L &&
  locator.body == candidate.locator.1 &&
  client_first_effect_saved_submission_matches(preparing, saved, materials)
}

///|
fn client_first_effect_saved_submission_matches(
  preparing : ClientSavedSubmissionSnapshot,
  saved : ClientSavedSubmissionSnapshot,
  materials : ClientEffectRunMaterials,
) -> Bool {
  let before = preparing.record
  let after = saved.record
  guard before.run_admission is None &&
    before.preparation_problem is None &&
    before.run_state_original is None &&
    before.run_state_observation is None &&
    preparing.run is None &&
    preparing.submission.revision >= 0L &&
    preparing.submission.revision < 9223372036854775807L &&
    saved.submission.key == preparing.submission.key &&
    saved.submission.revision == preparing.submission.revision + 1L &&
    client_submission_reference_record_wire(after.reference) ==
    client_submission_reference_record_wire(before.reference) &&
    client_submitted_intent_wire(after.intent) ==
    client_submitted_intent_wire(before.intent) &&
    after.preparation_problem is None &&
    after.run_state_original is None &&
    after.run_state_observation is Some((0L, None)) &&
    materials.request is Some(request) &&
    after.run_admission is Some((selected, definition, 0L)) &&
    client_request_identity_relation(selected, request) is SameRequest &&
    definition ==
    @publication.publication_contract_identity(materials.run_definition) &&
    saved.run is Some(run) &&
    run.key == client_request_scope_cid(request) &&
    saved.inspection is Some(inspection) &&
    inspection.checkpoint is None &&
    inspection.task_materials_cid is None else {
    return false
  }
  true
}

///|
/// Join the original checked input, live normalized Effect material and exact
/// preparing bytes. The caller owns authenticated Submit/current, the actual
/// clock, the finite profile selection and the transaction/construction
/// backing. The retained intent must come from the same checked Request.
/// Saved or existing Runs must take the original lookup route.
pub fn[E] prepare_client_effect_run_journal_append(
  snapshot : ClientSavedSubmissionSnapshot,
  intent : ClientSubmittedIntent,
  material : ClientEffectJournalMaterials,
  profile : ClientLocalRunPolicyProfile,
  retention : @publication.PublicationContract,
  host_adoption_cid : String,
  read_selection_cid : String,
  now : Double,
  max_records : Int32,
  scan : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  validate_run : (ClientJournalPhysicalRow) -> Result[
    ClientRunJournalInspection,
    E,
  ],
  confirm_cancellation : () -> Result[Unit, E],
  custody_lost : E,
  indexed_store~ : Bool = false,
  publication_store~ : ClientLocalNodeValuesPublicationBinding? = None,
  source_free_policy~ : @publication.CapturedEffectDependencyBody? = None,
  before_ready_construction~ : ((Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ])? = None,
) -> Result[ClientEffectRunJournalAppend, ClientRunJournalAppendIssue[E]] {
  let materials = material.originals
  let record = snapshot.record
  guard record.run_admission is None &&
    record.preparation_problem is None &&
    record.run_state_original is None &&
    record.run_state_observation is None &&
    snapshot.run is None &&
    snapshot.submission.revision < 9223372036854775807L &&
    materials.request is Some(request) &&
    client_submission_reference_matches_request(record.reference, request) else {
    return Err(InvalidOriginal)
  }
  if materials.prepared.source_intent is Some(original) &&
    !physical_equal(original, intent) {
    return Err(InvalidOriginal)
  }
  if client_submitted_intent_wire(intent) !=
    client_submitted_intent_wire(record.intent) {
    return Err(ChangedIntent)
  }
  let definition = materials.run_definition
  let publication_binding = match publication_store {
    None => None
    Some(store) =>
      match
        client_local_node_values_publication_binding_originals(
          store, definition,
        ) {
        Some((_, body)) => Some(body)
        None => return Err(InvalidOriginal)
      }
  }
  let preparing = snapshot.submission
  match read("client_submitted_intents", preparing.key) {
    Ok(Some(row)) if row.key == preparing.key &&
      row.revision == preparing.revision &&
      row.body == preparing.body => ()
    Ok(_) => return Err(Observation(custody_lost))
    Err(issue) => return Err(Observation(issue))
  }
  match
    read_client_retained_run_journal(request, read, validate_run, custody_lost) {
    Ok(None) => ()
    Ok(Some(_)) => return Err(ForeignRun)
    Err(issue) => return Err(issue)
  }
  if publication_store is Some(_) {
    match
      observe_client_request_cancellation(
        request,
        definition,
        record.reference,
        intent,
        (namespace_name, key, extent) => {
          read(namespace_name, key).bind(row => {
            match row {
              Some(value) if value.body.length().to_int64() > extent =>
                Err(custody_lost)
              _ => Ok(row)
            }
          })
        },
        custody_lost,
      ) {
      Ok(false) => ()
      Ok(true) => return Err(RequestCancelled)
      Err(issue) => return Err(Observation(issue))
    }
  }
  let epoch = client_submission_epoch_token_body(
    client_submission_reference_record_epoch(record.reference),
  )
  guard now >= 0.0 &&
    now <= 9007199254740991.0 &&
    now.floor() == now &&
    @values.epoch_milliseconds_timestamp(now.to_int64()) is Some(at) &&
    submission_epoch_validity(epoch, now) is Ok(Admissible) &&
    bind_client_local_run_policy_original(
      profile,
      record.reference,
      request,
      definition,
      retention,
      at,
      host_adoption_cid,
      read_selection_cid,
    )
    is Ok(policy) &&
    capture_client_effect_run_observation_originals(
      materials.prepared,
      materials.allowed,
      definition,
    )
    is Ok(observation) else {
    return Err(InvalidOriginal)
  }
  let publication_policy = if prepared_client_effect_publication_data_policy_cid(
      materials.prepared,
    )
    is Some(_) {
    guard issue_client_effect_run_policy_originals(materials.prepared)
      is Ok(wire) else {
      return Err(InvalidOriginal)
    }
    Some(wire)
  } else if source_free_policy is Some(policy) &&
    select_client_effect_direct_acquisition_occurrences(
      materials.prepared,
      1000000,
    )
    is Ok(sources) &&
    client_direct_acquisition_occurrence_count(sources) == 0 {
    guard @publication.captured_effect_dependency_body_cid(policy) ==
      profile.result_policy_cid &&
      encode_client_source_free_policy_originals(policy) is Ok(wire) else {
      return Err(InvalidOriginal)
    }
    Some(wire)
  } else {
    None
  }
  let definition_cid = @publication.publication_contract_identity(definition)
  let reference = client_submission_reference_record_wire(record.reference)
  let (packet, material_chunks) = match
    prepare_client_effect_material_journal_packet({
      intent_cid: client_submitted_intent_cid(intent),
      materials_cid: material.cid,
      materials_wire: material.wire,
      request_scope_cid: client_request_scope_cid(request),
      run_definition_cid: definition_cid,
      submission_reference: reference,
    }) {
    Ok(wire) => wire
    Err(issue) => return Err(Encoding(issue))
  }
  let run = match
    project_client_run_journal_append(
      request,
      definition,
      max_records,
      scan,
      read,
      validate_run,
      confirm_cancellation,
      custody_lost,
      Some(policy),
      Some(observation),
      None,
      publication_policy,
      Some(packet),
      indexed_store~,
      publication_binding~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let ready = match
    prepare_client_first_run_ready_mutation(
      record.reference,
      intent,
      (request, definition_cid, 0L),
      preparing.revision,
      InitializeSavedObservation,
      restart_cid=record.restart_cid,
      before_construction=before_ready_construction,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Encoding(issue))
  }
  let locator = match
    client_saved_run_reference_locator(record.reference, request, definition) {
    Ok(value) => value
    Err(issue) => return Err(Encoding(issue))
  }
  Ok({
    request,
    definition,
    run,
    preparing,
    ready,
    locator,
    material_chunks,
    explanation: material.explanation,
    node_original: publication_store.map(binding => (binding, materials)),
  })
}
