///|
// A read-only continuation of the selected saved Run observation. The
// stopped receiver has no settlement or Raw. Its sealed Entry nominates
// only the already completed producers on this exact Run and Store.
fn NativeLocalJournalCapture::restore_saved_dependent_model_unknown_in_snapshot(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  run : NativeClientRunRecord,
  submitted : NativeClientSubmittedIntentRecord,
  store : @publication_store.Store,
  namespace_id : String,
  operation : NativeLocalStoreOperation,
  locator : (String, String),
  operations : NativeClientJournalOperationAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let host = authority.host
  let reads = operations.reads
  let entry = operations.publication_read
  guard authority.purpose is ReadRunMaterials &&
    authority.capture is Some(capture) &&
    physical_equal(capture, self) &&
    physical_equal(operation.receiver.capture, self) &&
    operation.receiver.domain is StoreRunObservationDomain &&
    operation.sqlite_original() is Ok(bridge) &&
    store.matches_original_operation(bridge) &&
    self.original_resources is Some(resources) &&
    !namespace_id.is_empty() &&
    run.dispatch_reserved &&
    run.physical_start_claimed &&
    run.checkpoint is None &&
    run.run_observation_originals is Some(_) &&
    self.max_snapshot_bytes > 0L &&
    self.max_snapshot_bytes < 2147483519L else {
    return Err(ForeignRun)
  }
  match require_saved_model_read_current(authority, run, store, entry) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match run.effect_material_originals {
    Some(wire) =>
      match
        read_stopped_file_effect_materials(
          host.database,
          reads,
          wire,
          submitted,
          run,
        ) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
    None =>
      if run.publication_policy_originals is None {
        return Err(ForeignRun)
      }
  }
  let (binding, store_authority) = match
    prepare_saved_model_store_binding(
      store,
      namespace_id,
      reads,
      resources.read,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if run.publication_binding != Some(binding) {
    return Err(ForeignRun)
  }
  let dependency = match
    read_native_dependent_model_entry_in_snapshot(
      locator.0,
      locator.1,
      self.max_snapshot_bytes,
      reads,
    ).bind(body => {
      admit_native_saved_dependent_model_entry(reads, run, body, locator.0)
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let key = match self.read_saved_model_evidence_key(host, reads) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  for producer in dependency.producers {
    for slot in producer.slots {
      match require_saved_model_read_current(authority, run, store, entry) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      let original = match
        read_native_model_settlement_in_snapshot(
          run,
          binding,
          store_authority,
          ReferencedSuccess(producer.scope, slot),
          self.max_snapshot_bytes,
          reads,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      match
        with_saved_model_read(store, entry, read => {
          self.verify_saved_dependent_model_success(
            authority, resources, run, read, store_authority, original, key, reads,
          )
        }) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
    }
  }
  require_saved_model_read_current(authority, run, store, entry).bind(_ => {
    host.journal.recheck_model_run_cut(run.request, reads)
  })
}

///|
fn NativeLocalJournalCapture::verify_saved_dependent_model_success(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  resources : NativeLocalJournalOriginalResources,
  run : NativeClientRunRecord,
  read : @publication_store.NativePublicationRead,
  store_authority : String,
  original : NativeSavedModelSettlement,
  key : Bytes,
  reads : NativeClientJournalReadAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard original.success is Some(success) else { return Err(CustodyLost) }
  let leaves = match
    self.read_saved_model_leaves(
      resources,
      read,
      run.definition,
      original,
      key,
      reads,
      () => require_entered_model_read_current(authority, run, read),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let maximum = Int64::min(self.max_snapshot_bytes, 1048576L).to_int()
  let wire = match
    self.read_saved_model_store_leaf(
      resources,
      read,
      run.definition,
      original,
      @publication_store.CaptureBundle(maximum),
      success.bundle_cid,
      key,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let limits = @model.model_call_settlement_export_limits(maximum, maximum)
  let bundle = match
    read_native_saved_model_capture_bundle(
      reads,
      wire,
      success.bundle_cid,
      limits,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  defer @publication.release_model_capture_bundle_read(bundle) |> ignore
  guard @publication.model_capture_bundle_count(bundle) == 1 &&
    @publication.model_capture_bundle_record(bundle, 0) is Ok(record) &&
    @publication.bind_model_slot_capture(original.call, leaves[2])
    is Ok(captured) else {
    return Err(CustodyLost)
  }
  let observation = leaves[3]
  if @publication.run_evidence_value_identity(
      @publication.model_capture_record_evidence(record),
    ) !=
    @publication.run_evidence_value_identity(observation) {
    return Err(CustodyLost)
  }
  @publication.verify_retained_model_success(
    run.definition,
    original.scope_cid,
    store_authority,
    captured,
    original.attempt,
    leaves[0],
    leaves[1],
    original.authority,
    observation,
    leaves.get(4),
  ).map_err(_ => CustodyLost)
}
