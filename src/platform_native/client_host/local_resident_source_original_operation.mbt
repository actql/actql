///|
/// The checked input and enrolled Store operation from the admitted Run Read.
/// The capture owner remains inactive until the original Business transition.
struct NativeLocalResidentSourceEntry {
  original : NativeLocalValuesOriginalAccess
  sources : Array[String]
  prepared : @host.PreparedClientProgram
  normalization : @host.ClientLocalNormalization
  compiled : @host.ClientCompiledRun
  definition : @publication.PublicationContract
  configuration : @resident.ResidentSourceComputeConfiguration
  inputs : @resident.ResidentPreparedSourceInputs
}

///|
/// Retain the same checked acquisitions while the existing Local Run Read is
/// current. This selection does not reserve a dispatch or open the Source.
pub fn NativeLocalHostConnection::prepare_original_resident_source_work(
  self : NativeLocalHostConnection,
  operation : NativeLocalStoreOperation,
  principal : String,
  connection : String,
  request : @host.ClientRequestIdentity,
  prepared : @host.PreparedClientProgram,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  configuration : @resident.ResidentSourceComputeConfiguration,
  sources : Array[@resident.ResidentSourceConfiguration],
) -> Result[NativeLocalResidentSourceEntry, NativeClientSourceWorkIssue] {
  guard self.source_work_original_read_matches(
    operation, request, prepared, compiled, definition,
  ) else {
    return Err(OriginalRunNotCurrent)
  }
  guard @host.prepared_client_local_normalization_original(prepared)
    is Some(normalization) else {
    return Err(Configuration)
  }
  let original : NativeLocalValuesOriginalAccess = {
    operation,
    host: self,
    principal,
    connection,
    request,
    primary: None,
  }
  let captured = operation.receiver.capture
  let diagnosis : Ref[NativeClientSourceWorkIssue?] = Ref(None)
  let selected = captured.with_current_adoption_material_in_original_read((
    host,
    material,
    _,
  ) => {
    guard physical_equal(host, self) else { return Err(CustodyLost) }
    let authorize_source = source_ref => {
      original.source_allowed_in_original_read(
        ResidentSourceRefs([source_ref]),
        captured,
        host,
        material,
      )
    }
    let prepared_inputs = prepare_native_local_source_requirements(
      prepared, configuration, sources, authorize_source,
    )
    match prepared_inputs {
      Err(issue) => {
        diagnosis.val = Some(issue)
        Err(CustodyLost)
      }
      Ok(value) => Ok(value)
    }
  })
  let (requirements, selected_sources) = match selected {
    Ok(value) => value
    Err(issue) =>
      return Err(
        diagnosis.val.unwrap_or(
          OriginalOperation(
            OriginalOperation(None, StoreOperationCapture(issue)),
          ),
        ),
      )
  }
  let inputs = match
    @resident.prepare_resident_source_inputs(
      prepared,
      configuration,
      sources,
      requirements~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Work(issue))
  }
  Ok({
    original,
    sources: selected_sources,
    prepared,
    normalization,
    compiled,
    definition,
    configuration,
    inputs,
  })
}

///|
/// Claim through the original Store operation. The same capture supplies each
/// Source's current authorization before its physical acquisition.
pub fn NativeLocalResidentSourceEntry::open(
  self : NativeLocalResidentSourceEntry,
  occurrence : String,
  now : () -> String,
) -> Result[NativeClientSourceWork, NativeClientSourceWorkIssue] {
  match self.original.require_execution_scope() {
    Err(issue) => return Err(OriginalOperation(issue))
    Ok(_) => ()
  }
  let captured_at = now()
  let journal = self.original.host.journal
  let request = self.original.request
  let all_sources = ResidentSourceRefs(self.sources)
  let start = match
    self.original.in_original_read(
      (operations, current) => {
        claim_native_client_retained_work_first_start_with_operations(
          journal,
          request,
          current,
          operations~,
        ).map_err(issue => Start(issue))
      },
      source=all_sources,
    ) {
    Ok(value) => value
    Err(issue) => return Err(OriginalOperation(issue))
  }
  let require_current = fn(
    source : NativeLocalWorkSourceOriginal,
  ) -> Result[Unit, NativeClientSourceWorkIssue] {
    self.original
    .in_original_read(
      (operations, current) => {
        start
        .require_current(
          journal,
          request,
          current,
          reads=Some(operations.reads),
        )
        .map_err(issue => Start(issue))
      },
      source~,
    )
    .map_err(issue => OriginalOperation(issue))
  }
  let current = () => require_current(all_sources)
  let authorize_source = source_ref => {
    self.sources.contains(source_ref) &&
    require_current(ResidentSourceRefs([source_ref])) is Ok(_)
  }
  let observe = (event : @resident.ResidentSourceComputeEvent) => {
    match event {
      @resident.AcquisitionEntered
      | @resident.CleanupPending
      | @resident.CleanupCompleted => true
      _ => current() is Ok(_)
    }
  }
  open_native_client_source_compute_owner(
    journal,
    request,
    self.prepared,
    self.compiled,
    self.definition,
    self.configuration,
    occurrence,
    captured_at,
    now,
    () => current() is Ok(_),
    observe,
    inputs=self.inputs,
    authorize_source~,
    original_current=Some(current),
  ).map(work => {
    ..work,
    original_entry: Some(self),
    local_normalization: Some((self.prepared, self.normalization)),
  })
}
