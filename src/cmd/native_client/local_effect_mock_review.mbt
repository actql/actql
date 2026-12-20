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
    business.effect_model is Some(state) else {
    stop("LocalOriginalEffectReviewUnavailable")
  }
  match
    state.save_review_in_original_read(
      self.capture,
      store,
      installation,
      business.model_work,
      self.principal,
      self.connection,
      local_utc_now,
      business.request_run.map(run => {
        () => self.mock_effect_source_current(state, run)
      }),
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
