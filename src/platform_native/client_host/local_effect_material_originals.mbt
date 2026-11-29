///|
// Private metadata inside the existing versioned Run row. The material wire
// remains the exact existing Owner projection, not a new transport credential.
type NativeClientEffectMaterialOriginalPacket = @host.ClientEffectMaterialJournalPacket

///|
/// A current-authorized read of original private-journal bytes. This is not a
/// normalization proof, work claim, restored compilation or Provider permit.
/// Explicit restoration must still use the existing material Owner with this
/// independently retained request and Run, never identities from candidate wire.
struct NativeClientRetainedEffectMaterials {
  request : @host.ClientRequestIdentity
  definition : @publication.PublicationContract
  materials_wire : String
  materials_cid : String
}

///|
pub fn native_client_retained_effect_materials_wire(
  original : NativeClientRetainedEffectMaterials,
) -> String {
  original.materials_wire
}

///|
pub fn native_client_retained_effect_materials_cid(
  original : NativeClientRetainedEffectMaterials,
) -> String {
  original.materials_cid
}

///|
pub fn native_client_retained_effect_materials_request(
  original : NativeClientRetainedEffectMaterials,
) -> @host.ClientRequestIdentity {
  original.request
}

///|
pub fn native_client_retained_effect_materials_run(
  original : NativeClientRetainedEffectMaterials,
) -> @publication.PublicationContract {
  original.definition
}

///|
fn effect_material_original_packet_wire(
  packet : NativeClientEffectMaterialOriginalPacket,
) -> Result[String, NativeClientRunJournalIssue] {
  @host.client_effect_material_journal_packet_wire(packet).map_err(issue => {
    match issue {
      Encoding => Encoding
      CapacityExceeded => CapacityExceeded
    }
  })
}

///|
fn read_effect_material_original_packet(
  wire : String,
) -> Result[
  NativeClientEffectMaterialOriginalPacket,
  NativeClientRunJournalIssue,
] {
  @host.read_client_effect_material_journal_packet(wire).map_err(_ => {
    CustodyLost
  })
}

///|
/// Effect material variants issued by the original Common preparation.
pub(all) enum NativeClientIssuedEffectMaterial {
  NormalizedEffectMaterial(@host.ClientEffectIssuedNormalizationMaterials)
  KeyedEffectMaterial(@host.ClientEffectIssuedKeyedMaterials)
}

///|
priv enum NativeClientBoundEffectMaterial {
  NormalizedEffectBody(String, String)
  KeyedEffectPacket(String)
}

///|
/// Accept the original Run and already-issued packet in the same transaction.
/// Material binding and current submit authorization are existing Owners.
/// An existing equal packet is reused; missing accepted custody is not backfilled
/// even before physical start. The existing record capacity is unchanged.
/// A source_free_run_file selects an authenticated installation original only
/// for first acceptance. Repeated accepted operations keep the saved policy;
/// the filename is never a read grant or a replacement policy on restoration.
pub fn NativeLocalHostConnection::accept_submitted_effect_material_original(
  self : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  reference : NativeClientSubmissionReference,
  preparation : NativeClientSubmittedPreparation,
  request : @host.ClientRequestIdentity,
  allowed : @host.ClientEffectAllowedRun,
  definition : @publication.PublicationContract,
  issued : @host.ClientEffectIssuedNormalizationMaterials,
  now : Double,
  source_free_run_file? : String? = None,
) -> Result[
  NativeClientSubmittedIntentRecord,
  NativeClientSubmittedEffectMaterialsIssue,
] {
  self.accept_submitted_effect_material_with_policy(
    crypto,
    principal,
    connection,
    reference,
    preparation,
    request,
    allowed,
    definition,
    NormalizedEffectMaterial(issued),
    now,
    source_free_run_file,
    None,
  )
}

///|
// All entry points retain the same existing acceptance transaction.
// The optional finite original can only enter with its current selected Host
// binding; Common metadata by itself never supplies that physical authority.
fn NativeLocalHostConnection::accept_submitted_effect_material_with_policy(
  self : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  reference : NativeClientSubmissionReference,
  preparation : NativeClientSubmittedPreparation,
  request : @host.ClientRequestIdentity,
  allowed : @host.ClientEffectAllowedRun,
  definition : @publication.PublicationContract,
  issued : NativeClientIssuedEffectMaterial,
  now : Double,
  source_free_run_file : String?,
  local_policy : (
    NativeLocalRunPolicyBinding,
    @host.ClientLocalRunPolicyOriginal,
  )?,
  capture? : NativeLocalJournalCapture? = None,
  operations? : NativeClientJournalOperationAccess? = None,
) -> Result[
  NativeClientSubmittedIntentRecord,
  NativeClientSubmittedEffectMaterialsIssue,
] {
  let authority = match
    native_local_policy_authority_for(
      self,
      crypto,
      principal,
      connection,
      request,
      SubmitOriginals,
      capture~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  match
    self.journal.authorize_submitted_run(
      self.epoch,
      reference,
      request,
      authority.scope,
      authority.current_for(self.journal, request),
      now,
      operations~,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Journal(issue))
  }
  guard preparation.preparation is EffectComputation(prepared) &&
    physical_equal(
      prepared,
      @host.client_effect_compilation_owner(allowed.compilation),
    ) else {
    return Err(ForeignPreparation)
  }
  let original_keyed_material_current = fn(
    value : @host.ClientEffectIssuedKeyedMaterials,
  ) {
    @host.client_effect_issued_keyed_materials_match(
      value,
      allowed,
      definition,
      request,
      intent_cid=preparation.intent_cid,
      submission_reference=reference.wire,
    )
  }
  let materials : NativeClientBoundEffectMaterial = match issued {
    NormalizedEffectMaterial(value) => {
      let bound = match
        @host.bind_prepared_client_effect_original_materials(
          allowed,
          definition,
          value,
          request=Some(request),
        ) {
        Ok(value) => value
        Err(issue) => return Err(Materials(issue))
      }
      guard @host.client_effect_normalization_materials_cid(bound) is Some(cid) else {
        return Err(Materials(Normalization(UnverifiedOriginalMaterials)))
      }
      NormalizedEffectBody(
        cid,
        @host.client_effect_issued_normalization_materials_wire(value),
      )
    }
    KeyedEffectMaterial(value) => {
      guard capture is Some(_) &&
        operations is Some(_) &&
        local_policy is Some(_) &&
        source_free_run_file is None &&
        original_keyed_material_current(value) else {
        return Err(Materials(RunMismatch))
      }
      // This Native issuer is the real File STORE route. Verify its same
      // live normalization before entering acceptance or starting Source.
      match @host.client_effect_issued_keyed_live_materials(value) {
        Err(issue) => return Err(Materials(issue))
        Ok(_) => ()
      }
      KeyedEffectPacket(
        @host.client_effect_issued_keyed_materials_journal_wire(value),
      )
    }
  }
  let observation = match
    @host.capture_client_effect_run_observation_originals(
      prepared, allowed, definition,
    ) {
    Ok(value) => value
    Err(_) => return Err(Journal(ForeignRun))
  }
  let plan = match
    capture_native_effect_run_plan_original(
      prepared,
      allowed,
      definition,
      observation,
      before_construction=run_metadata_construction(
        self.journal.database,
        operations.map(value => value.reads),
      ),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  let wire = match materials {
    // The Request already funded and encoded this exact body. Keep the
    // normalized route's existing construction order relative to Plan evidence.
    KeyedEffectPacket(value) => value
    NormalizedEffectBody(materials_cid, materials_wire) =>
      match
        effect_material_original_packet_wire({
          intent_cid: preparation.intent_cid,
          materials_cid,
          materials_wire,
          request_scope_cid: @host.client_request_scope_cid(request),
          run_definition_cid: @publication.publication_contract_identity(
            definition,
          ),
          submission_reference: reference.wire,
        }) {
        Ok(value) => value
        Err(issue) => return Err(Journal(issue))
      }
  }
  let (policy_wire, policy_selection) = match source_free_run_file {
    None =>
      if @host.prepared_client_effect_publication_data_policy_cid(prepared)
        is Some(_) {
        // The checked Source/Result closure is immutable compiler DATA. Keep
        // its existing original bodies with first acceptance, not a current
        // installation policy or a replacement inferred during Saved read.
        match @host.issue_client_effect_run_policy_originals(prepared) {
          Ok(wire) => (Some(wire), None)
          Err(issue) => return Err(Journal(policy_originals_issue(issue)))
        }
      } else {
        (None, None)
      }
    Some(file) => {
      let graph = @strategy.checked_effect_computation_graph(
        @host.prepared_client_effect_computation_graph(prepared),
      )
      // The existing Work retains Values-family admission and actual funding.
      // This finite metadata connection does not claim that those are present.
      if !@strategy.graph_source_free_inputs_complete(graph) ||
        @strategy.graph_captured_prefix(graph) != 0 ||
        @strategy.graph_task_count(graph) != 1 ||
        @strategy.graph_task_input_count(graph, 0) != Some(0) ||
        @host.prepared_client_effect_infer_occurrence(prepared) is Some(_) {
        return Err(ForeignPreparation)
      }
      match
        self.select_effect_values_policy_originals(
          reference,
          request,
          definition,
          file,
          reads=operations.map(value => value.reads),
          capture~,
        ) {
        Ok((wire, selection)) => (Some(wire), selection)
        Err(issue) => return Err(Journal(issue))
      }
    }
  }
  let local_run_policy_original = match local_policy {
    None => None
    Some((binding, original)) => {
      if !physical_equal(binding.host, self) ||
        binding.principal != principal ||
        binding.connection != connection ||
        binding.scope != authority.scope {
        return Err(Journal(AuthorizationDenied))
      }
      let ref_record = reference.original
      if @host.admit_client_local_run_policy_original(
          @host.client_local_run_policy_original_body(original),
          binding.profile,
          ref_record,
          request,
          definition,
          self.adoption_cid(),
          binding.read_selection_cid,
        )
        is Err(_) {
        return Err(Journal(CustodyLost))
      }
      Some(original)
    }
  }
  let current = () => {
    authority.current_for(self.journal, request) &&
    (match issued {
      NormalizedEffectMaterial(_) => true
      KeyedEffectMaterial(value) => original_keyed_material_current(value)
    }) &&
    (match policy_selection {
      None => true
      Some(selection) => selection.current(capture~)
    }) &&
    (match local_policy {
      None => true
      Some((binding, _)) =>
        match capture {
          None => binding.current_for(self.journal, Some(request), true)
          Some(original) =>
            binding.current_in_original_read(original, Some(request), true)
        }
    })
  }
  self.journal
  .accept_original_submitted_run(
    self.epoch,
    reference,
    preparation.intent_cid,
    request,
    definition,
    authority.scope,
    authority.current_for(self.journal, request),
    effect_material_originals=Some(wire),
    publication_policy_originals=policy_wire,
    local_run_policy_original~,
    run_observation_originals=Some(observation),
    run_plan_original=Some(plan),
    current_fence=Some(current),
    operations~,
  )
  .map_err(issue => Journal(issue))
}

///|
/// Accept the SAME issued material and Run while the original captured Read
/// owns the operation. Every epoch/read/write uses that capture's existing
/// Read/SQLite exchange. Neither a new Host nor a standalone SQL entrance is
/// selected. The caller admits the packet's construction before entering here.
/// The outer result preserves Read/current/return failure independently of
/// the inner material/acceptance result, including a committed-but-lost return.
fn NativeLocalJournalCapture::accept_submitted_effect_material_original_in_original_read(
  self : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  expected_scope : String,
  reference : NativeClientSubmissionReference,
  preparation : NativeClientSubmittedPreparation,
  request : @host.ClientRequestIdentity,
  allowed : @host.ClientEffectAllowedRun,
  definition : @publication.PublicationContract,
  issued : NativeClientIssuedEffectMaterial,
  now : Double,
  local_policy? : (
    NativeLocalRunPolicyBinding,
    @host.ClientLocalRunPolicyOriginal,
  )? = None,
  source_free_run_file? : String? = None,
) -> Result[
  Result[
    NativeClientSubmittedIntentRecord,
    NativeClientSubmittedEffectMaterialsIssue,
  ],
  NativeLocalAdoptionIssue,
] {
  self.with_current_adoption_material_in_original_read((
    host,
    _material,
    operations,
  ) => {
    if @host.client_request_authority_scope_cid(request) != expected_scope {
      return Err(Epoch(ScopeMismatch))
    }
    Ok(
      host.accept_submitted_effect_material_with_policy(
        self.crypto,
        principal,
        connection,
        reference,
        preparation,
        request,
        allowed,
        definition,
        issued,
        now,
        source_free_run_file,
        local_policy,
        capture=Some(self),
        operations=Some(operations),
      ),
    )
  })
}

///|
/// Read the original packet through current Run read authority. No preparation,
/// compilation, normalization issuance, Source acquisition or send occurs.
/// Missing or inconsistent custody is a refusal, never a new material packet.
pub fn NativeLocalHostConnection::lookup_submitted_effect_material_original(
  self : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  reference : NativeClientSubmissionReference,
  request : @host.ClientRequestIdentity,
  now : Double,
) -> Result[
  NativeClientRetainedEffectMaterials,
  NativeClientSubmittedEffectMaterialsIssue,
] {
  self.read_submitted_effect_material_original(
    crypto,
    principal,
    connection,
    reference,
    request,
    now,
    (packet, _, _) => packet,
  )
}

///|
// Project a result after the same transaction finishes. The authenticated
// originals remain in this Read, and the ordinary reader returns the same
// packet Result. Its transaction callback does not retain the projector.
fn[R] NativeLocalHostConnection::read_submitted_effect_material_original(
  self : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  reference : NativeClientSubmissionReference,
  request : @host.ClientRequestIdentity,
  now : Double,
  project : (
    Result[NativeClientRetainedEffectMaterials, NativeClientRunJournalIssue],
    NativeClientSubmittedIntentRecord,
    NativeClientSubmittedRunAdmission,
  ) -> Result[R, NativeClientRunJournalIssue],
) -> Result[R, NativeClientSubmittedEffectMaterialsIssue] {
  let authority = match
    native_local_policy_authority_for(
      self,
      crypto,
      principal,
      connection,
      request,
      ReadRunMaterials,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  let original = match
    self.journal.lookup_submitted_intent(
      self.epoch,
      reference,
      authority.scope,
      authority.current_for(self.journal, request),
      now,
    ) {
    Ok(Submitted(value)) => value
    Ok(UnresolvedSubmissionHistory) => return Err(UnresolvedHistory)
    Err(issue) => return Err(Journal(issue))
  }
  guard original.run_admission is Some(admission) else {
    return Err(MissingRunAdmission)
  }
  if @host.client_request_identity_relation(admission.request, request) !=
    @host.SameRequest {
    return Err(ChangedIntent)
  }
  let observed = self.journal.transaction(() => {
    if !authority.current_for(self.journal, request) {
      return Err(AuthorizationDenied)
    }
    let record = match self.journal.retained(request) {
      Ok(Some(value)) => value
      Ok(None) => return Err(CustodyLost)
      Err(issue) => return Err(issue)
    }
    if @publication.publication_contract_identity(record.definition) !=
      admission.run_definition_cid {
      return Err(ForeignRun)
    }
    guard record.effect_material_originals is Some(wire) else {
      return Err(MissingEffectMaterialOriginal)
    }
    let packet = match read_effect_material_original_packet(wire) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if packet.intent_cid != @host.client_submitted_intent_cid(original.intent) ||
      packet.submission_reference != reference.wire ||
      packet.request_scope_cid != @host.client_request_scope_cid(request) ||
      packet.run_definition_cid != admission.run_definition_cid {
      return Err(CustodyLost)
    }
    // Hash the exact retained wire. Configuration canonicalization must never
    // normalize Program/parameter values or replace an absent original packet.
    guard local_adoption_digest(crypto, @utf8.encode(packet.materials_wire))
      is Ok(digest) &&
      digest == packet.materials_cid else {
      return Err(CustodyLost)
    }
    if !authority.current_for(self.journal, request) {
      return Err(AuthorizationDenied)
    }
    Ok({
      request: record.request,
      definition: record.definition,
      materials_wire: packet.materials_wire,
      materials_cid: packet.materials_cid,
    })
  })
  project(observed, original, admission).map_err(issue => Journal(issue))
}
