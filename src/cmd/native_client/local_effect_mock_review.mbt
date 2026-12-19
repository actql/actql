///|
// The accepted Request and original complete computation chain.
// The Host owns key derivation, paired Store custody and Journal waiting;
// this thin caller neither substitutes a Source owner nor issues approval.
fn LocalCommandBusinessPreparation::persist_mock_effect_review(
  self : LocalCommandBusinessPreparation,
  installation : LocalRunInstallation,
) -> Unit raise ClientStop {
  guard self.original.business is Some(business) &&
    business.store is Some(store) &&
    business.effect_model is Some(state) &&
    state.proposals is Some(proposals) &&
    proposals.materials is Some(materials) &&
    state.preview is Some(preview) &&
    state.computation is Some(computation) &&
    computation._retained_manifest is Some(manifest) &&
    computation._retained_receipt is Some(receipt) &&
    computation._retained_captured is Some(captured) else {
    stop("LocalOriginalEffectReviewUnavailable")
  }
  let borrow_materials = fn() -> @local_host.NativeLocalEffectReviewMaterials {
    {
      materials,
      invocation: preview._retained_invocation,
      definitions: computation.definitions,
      artifacts: computation.artifacts,
      derivations: computation.derivations,
      orderings: computation.orderings,
      retentions: computation.retentions,
      schema_wires: computation.schema_wires,
      codec_cids: computation.codec_cids,
      manifest,
      receipt,
      captured,
      preview_identity: @strategy.captured_effect_preview_ledger_identity(
        preview.inputs,
      ),
      review_wire: preview._retained_wire,
      authoring_cid: @publication.run_evidence_value_identity(
        preview._retained_authoring,
      ),
      store_authority: installation.store_authority_cid,
      snapshots: computation.snapshots,
    }
  }
  let direct = fn() -> @local_host.NativeLocalDirectEffectReviewOwner? {
    guard state.source_start is Some(first) &&
      state.source_review is None &&
      (
        proposals._retained_combined_source_unit is Some(_) ||
        (
          state.first.is_mock_values_create() &&
          state.direct_sources is Some(direct) &&
          direct._retained_values_publication is Some(_)
        )
      ) &&
      business.request_run is Some(run) else {
      return None
    }
    Some({
      first,
      namespace_id: installation.namespace_id,
      principal: self.principal,
      current_time: local_utc_now,
      owner_current: () => self.mock_effect_source_current(state, run),
      retain: saved => state.source_review = Some(saved),
    })
  }
  match
    self.capture.save_effect_review_in_original_read(
      store,
      borrow_materials,
      business.model_work,
      direct,
      self.connection,
      native_mock_effect_record_bytes(installation),
    ) {
    Ok(_) => ()
    Err(Unavailable) => stop("LocalOriginalEffectReviewUnavailable")
    Err(Persistence(issue)) => {
      self.original.retain_primary(CommandBusinessModel(issue))
      stop("LocalOriginalEffectReviewPersistenceUnavailable")
    }
  }
}
