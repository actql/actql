///|
/// The Run, compiled inputs, and publication Store used to stage private
/// Effect payloads. This value never grants permission to send an Effect.
pub struct ClientEffectCaptureOriginal {
  priv request : ClientRequestIdentity
  priv materials : ClientEffectRunMaterials
  priv publication : ClientLocalNodeValuesPublicationBinding
  priv model_effect_packet_wire : String?
}

///|
pub fn ClientLocalNodeValuesStartStep::effect_capture_original(
  self : Self,
) -> ClientEffectCaptureOriginal? {
  let { request, companion, publication, .. } = self.pending
  guard self.physical && companion is Effect(materials) else { return None }
  Some({ request, materials, publication, model_effect_packet_wire: None, })
}

///|
/// Select the Effect capture owner from a live Model claim. The approved
/// Model scope permits Model calls only. The next Effect uses its own gate.
pub fn ClientClosedModelCheckpointOriginal::effect_capture_original(
  self : Self,
  lease : ClientModelResumeLease,
  clock : Int64,
  preparation : ClientModelResumePreparationOriginal,
  restored : ClientEffectRunMaterials,
  selected : ClientLocalNodeValuesPublicationBinding,
  installed : ClientLocalNodeValuesInstalledPolicy,
) -> ClientEffectCaptureOriginal? {
  self.select_model_effect_capture(
    lease,
    clock,
    preparation,
    restored,
    selected,
    installed.authority_scope_cid,
  )
}

///|
/// The native Local Read supplies its original configuration's authority
/// scope. The caller checks current submit/read authority before publication.
pub fn ClientClosedModelCheckpointOriginal::effect_capture_from_local_original(
  self : Self,
  lease : ClientModelResumeLease,
  clock : Int64,
  preparation : ClientModelResumePreparationOriginal,
  restored : ClientEffectRunMaterials,
  selected : ClientLocalNodeValuesPublicationBinding,
  authority_scope_cid : String,
) -> ClientEffectCaptureOriginal? {
  self.select_model_effect_capture(
    lease, clock, preparation, restored, selected, authority_scope_cid,
  )
}

///|
fn ClientClosedModelCheckpointOriginal::select_model_effect_capture(
  self : Self,
  lease : ClientModelResumeLease,
  clock : Int64,
  preparation : ClientModelResumePreparationOriginal,
  restored : ClientEffectRunMaterials,
  selected : ClientLocalNodeValuesPublicationBinding,
  authority_scope_cid : String,
) -> ClientEffectCaptureOriginal? {
  guard self.current is Some((_, (run, _, _))) &&
    self.approval is Some(approval) &&
    lease.matches_current_claim(
      self.checkpoint,
      approval,
      lease.scope_cid,
      clock,
    ) &&
    run.dispatch_reserved &&
    run.physical_start_claimed &&
    !run.cancellation_requested() &&
    preparation.effect is Some(retained) &&
    preparation.effect_packet_wire is Some(_) &&
    run.effect_material_originals == preparation.effect_packet_wire else {
    return None
  }
  bind_resumed_effect_capture(
    run,
    retained,
    restored,
    selected,
    authority_scope_cid,
    preparation.effect_packet_wire,
  )
}

///|
fn bind_resumed_effect_capture(
  run : ClientRunJournalEncoding,
  retained : ClientEffectResumeSubmission,
  restored : ClientEffectRunMaterials,
  selected : ClientLocalNodeValuesPublicationBinding,
  authority_scope_cid : String,
  model_effect_packet_wire : String?,
) -> ClientEffectCaptureOriginal? {
  guard run.publication_binding == Some(selected.body) &&
    authority_scope_cid == client_request_authority_scope_cid(run.request) &&
    client_request_identity_relation(run.request, retained.request) ==
    SameRequest &&
    restored.original_materials_cid == Some(retained.materials.materials_cid) &&
    restored.request is Some(request) &&
    client_request_identity_relation(request, run.request) == SameRequest &&
    physical_equal(restored.run_definition, selected.definition) &&
    @publication.publication_contract_identity(selected.definition) ==
    @publication.publication_contract_identity(run.definition) else {
    return None
  }
  Some({
    request: run.request,
    materials: restored,
    publication: selected,
    model_effect_packet_wire,
  })
}
