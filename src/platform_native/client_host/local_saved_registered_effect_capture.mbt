///|
/// Address the registered Capture through the restored Review's original
/// Read. The locator selects ciphertext; it is not authenticated Capture data.
pub fn NativeLocalSavedEffectReview::read_registered_capture_locator_in_original_read(
  self : Self,
  definition : @publication.PublicationContract,
  now : Double,
) -> Result[@host.ClientEffectCaptureLocator, NativeLocalAdoptionIssue] {
  guard self.retained_persisted is Some(persisted) &&
    self._retained_store_location is Some((authority, _, _)) else {
    return Err(Journal(CustodyLost))
  }
  let checkpoint = persisted.artifact
  guard checkpoint.checkpoint.run_definition_cid() ==
    Some(@publication.publication_contract_identity(definition)) &&
    @publication.effect_computation_record_holding_cid(definition, authority)
    is Some(holding) else {
    return Err(Journal(ChangedEffectMaterialOriginal))
  }
  self.capture.with_current_adoption_material_in_original_read((
    host,
    material,
    operations,
  ) => {
    self
    .require_saved_capture_current(host, material, operations, now)
    .bind(_ => {
      host.journal
      .read_registered_effect_capture_locator(
        checkpoint,
        holding,
        operations.reads,
      )
      .map_err(issue => Journal(issue))
    })
  })
}

///|
fn NativeClientRunJournal::read_registered_effect_capture_locator(
  self : Self,
  checkpoint : @checkpoint.SealedCheckpoint,
  holding : String,
  reads : NativeClientJournalReadAccess,
) -> Result[@host.ClientEffectCaptureLocator, NativeClientRunJournalIssue] {
  guard checkpoint.checkpoint.run_id() is Some(run_id) else {
    return Err(ChangedEffectMaterialOriginal)
  }
  let key = @host.client_effect_checkpoint_capture_point(
    run_id,
    checkpoint.checkpoint_cid,
  )
  let row = match
    self.read_bounded_journal_point(
      {
        key,
        max_body_bytes: @host.CLIENT_EFFECT_CAPTURE_LOCATOR_BYTES.to_int64(),
      },
      Some(reads),
    ) {
    Ok(Some(row)) if row.revision != 0L => row
    Ok(_) => return Err(MissingEffectMaterialOriginal)
    Err(issue) => return Err(issue)
  }
  guard @host.read_client_confirmed_effect_capture_locator(key, row)
    is Some(locator) &&
    locator.holding_cid == holding else {
    return Err(ChangedEffectMaterialOriginal)
  }
  Ok(locator)
}
