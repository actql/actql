///|
pub(all) struct NativeFileEffectRowTerminal {
  member_index : Int32
  ordinal : Int32
  locator : @effect.LogicalItemLocator
  key : @effect.EffectDispatchKey
  basis : @effect.EffectLedgerBasis
  head : @effect.EffectLedgerEntry
  receipt : @publication.PublicationContract
}

///|
pub(all) enum NativeFileEffectEvidenceIssue {
  Order
  Member(@effect.EffectMemberReceiptEvidenceIssue)
  Set(@publication.EffectSetApplyReceiptIssuanceIssue)
  Final(@publication.EffectfulFinalReceiptIssuanceIssue)
  Admission(@publication.EffectfulPublicationCommitIssue)
}

///|
/// Build public evidence for the acknowledged rows of the original File Effect.
/// The caller retains the same Store publication owner through failed staging.
pub fn NativeFileEffectPublication::prepare_file_effect_evidence(
  saved : Self,
  original : NativeLocalSavedEffectApprovalOriginal,
  terminals : Array[NativeFileEffectRowTerminal],
) -> Result[
  @native_publication.NativeEffectfulPublicationEvidence,
  NativeFileEffectEvidenceIssue,
] {
  let preview = original.preview
  let limits = original.wire_limits
  for member_index in 0..<@publication.effect_preview_member_count(preview) {
    let scopes = []
    let locators = []
    let keys = []
    let bases = []
    let heads = []
    let active = []
    let receipts = []
    for terminal in terminals {
      if terminal.member_index == member_index {
        if terminal.ordinal != heads.length() {
          return Err(Order)
        }
        scopes.push(original.request_scope())
        locators.push(terminal.locator)
        keys.push(terminal.key)
        bases.push(terminal.basis)
        heads.push(Some(terminal.head))
        // Each retained terminal is appended ONLY after its SAME child close
        // acknowledged and its attempt reservation settled. A pending child
        // or unrecorded response above prevents this publication boundary.
        active.push(false)
        receipts.push(Some(terminal.receipt))
      }
    }
    let member_receipt = match
      @effect.issue_effect_member_receipt_from_row_partition(
        preview,
        member_index,
        scopes,
        locators,
        keys,
        bases,
        heads,
        active,
        receipts,
        heads.length(),
        limits.max_wire_bytes,
        limits.max_nodes,
        limits.max_depth,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Member(issue))
    }
    saved.members.push(member_receipt)
  }

  saved.prepare_file_effect_members_evidence(original)
}

///|
/// The immutable computation and Preview used by both authorized paths. The
/// caller retains its own claim or witness and the original publication owner.
priv struct NativeFileEffectFinalMaterials {
  run_definition : @publication.PublicationContract
  invocation : @publication.PublicationContract
  definitions : Array[@publication.PublicationContract]
  artifacts : Array[@publication.PublicationContract]
  derivations : Array[@publication.PublicationContract]
  orderings : Array[@publication.PublicationContract]
  retentions : Array[@publication.PublicationContract]
  manifest : @publication.PublicationContract
  computation_receipt : @publication.PublicationContract
  captured : @publication.PublicationContract
  preview : @publication.EffectPreviewIdentity
  computation : @publication.RetainedEffectfulComputation
  limits : @checkpoint.WireLimits
}

///|
fn NativeLocalSavedEffectApprovalOriginal::final_materials(
  self : Self,
) -> NativeFileEffectFinalMaterials {
  {
    run_definition: self.materials.run_definition,
    invocation: self.invocation,
    definitions: self.definitions,
    artifacts: self.artifacts,
    derivations: self.derivations,
    orderings: self.orderings,
    retentions: self.retentions,
    manifest: self.manifest,
    computation_receipt: self.receipt,
    captured: self.captured,
    preview: self.preview,
    computation: self.computation,
    limits: self.wire_limits,
  }
}

///|
fn NativeFileEffectPublication::prepare_file_effect_members_evidence(
  saved : Self,
  original : NativeLocalSavedEffectApprovalOriginal,
) -> Result[
  @native_publication.NativeEffectfulPublicationEvidence,
  NativeFileEffectEvidenceIssue,
] {
  saved.prepare_effect_final_evidence(original.final_materials())
}

///|
fn NativeFileEffectPublication::prepare_effect_final_evidence(
  saved : Self,
  material : NativeFileEffectFinalMaterials,
) -> Result[
  @native_publication.NativeEffectfulPublicationEvidence,
  NativeFileEffectEvidenceIssue,
] {
  let limits = material.limits
  let set_receipt = match
    material.issue_applied_file_effect_set(saved.members) {
    Ok(value) => value
    Err(issue) => return Err(Set(issue))
  }
  let set_wire = @publication.publication_contract_json(set_receipt)
  let member_wires = saved.members.map(@publication.publication_contract_json)
  let receipt = match
    @publication.issue_effectful_final_run_receipt(
      material.run_definition,
      material.computation_receipt,
      material.captured,
      material.preview,
      set_wire,
      member_wires,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Final(issue))
  }
  let final_evidence = match
    material.admit_file_effect_final(set_wire, member_wires, receipt) {
    Ok(value) => value
    Err(issue) => return Err(Admission(issue))
  }
  Ok({
    final_evidence,
    run_definition: material.run_definition,
    invocation: material.invocation,
    definitions: material.definitions,
    artifacts: material.artifacts,
    derivations: material.derivations,
    orderings: material.orderings,
    retentions: material.retentions,
    bindings: saved.bindings,
    binding_schema_wires: saved.schemas,
    manifest: material.manifest,
    receipt,
    captured_run: material.captured,
  })
}

///|
fn NativeFileEffectFinalMaterials::issue_applied_file_effect_set(
  self : Self,
  members : Array[@publication.PublicationContract],
) -> Result[
  @publication.PublicationContract,
  @publication.EffectSetApplyReceiptIssuanceIssue,
] {
  let limits = self.limits
  @publication.issue_effect_set_apply_receipt_from_members(
    self.preview,
    members,
    Array::make(members.length(), false),
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  )
}

///|
fn NativeFileEffectFinalMaterials::admit_file_effect_final(
  self : Self,
  set_wire : String,
  member_wires : Array[String],
  receipt : @publication.PublicationContract,
) -> Result[
  @publication.EffectfulFinalRunEvidence,
  @publication.EffectfulPublicationCommitIssue,
] {
  let limits = self.limits
  @publication.admit_retained_effectful_final_run_evidence(
    self.run_definition,
    self.invocation,
    self.definitions,
    self.artifacts,
    self.derivations,
    self.orderings,
    self.retentions,
    self.manifest,
    self.computation_receipt,
    self.captured,
    self.preview,
    set_wire,
    member_wires,
    @publication.publication_contract_json(receipt),
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
    computation=Some(self.computation),
  )
}
