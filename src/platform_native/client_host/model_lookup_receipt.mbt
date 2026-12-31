///|
priv enum NativeLookupPreparationIssue {
  SourceProof(String, @host.ClientKeyedRequestIssue)
  RequestPlan(String, @host.ClientKeyedRequestIssue)
}

///|
priv enum NativeLookupSchedule {
  ObserveLookup(() -> String)
  ReconstructLookup
}

///|
priv struct NativeLookupPreparation {
  lookup : @host.ClientKeyedLookupInput
  request : @host.ClientRequestIdentity
  retention : @publication.PublicationContract
  issuer : String
  bounds : @infer.Limits
  record_bytes : Int32
  direct_completed : String
}

///|
/// The exact Direct Source and its live or saved receipt come from the caller's
/// bound receiver. This prepares one Lookup, without entering a physical Read.
fn NativeLookupPreparation::prepare(
  self : Self,
  profile : @publication.PublicationContract,
  schedule : NativeLookupSchedule,
  source_count : Int32,
  source : (Int32) -> Result[
    (@host.ClientInferSourceOriginal, @host.ClientLookupSourceOrigin),
    NativeLookupPreparationIssue,
  ],
  rows : Int32,
) -> Result[Unit, NativeLookupPreparationIssue] {
  let {
    lookup,
    request,
    retention,
    issuer,
    bounds: limits,
    record_bytes,
    direct_completed,
  } = self
  if @host.prepare_client_keyed_native_left_identity(
      lookup,
      limits.identity.rows,
      limits.output_values,
      limits.identity.wire,
      limits.identity.logical_wire,
      limits.identity.schema,
      limits.identity.work,
      limits.identity.workspace,
    )
    is Err(issue) {
    return Err(SourceProof("LocalOriginalLookupLeftIdentityUnavailable", issue))
  }
  for index in 0..<source_count {
    let (original, received) = match source(index) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if @host.prepare_client_keyed_native_source_evidence(
        lookup,
        index,
        original,
        received,
        request,
        retention,
        direct_completed,
        limits.output_values,
        limits.identity.wire,
        limits.identity.logical_wire,
        limits.identity.schema,
        limits.identity.work,
        limits.identity.workspace,
        record_bytes,
        limits.identity.wire.max_nodes,
        limits.identity.wire.max_depth,
      )
      is Err(issue) {
      return Err(
        SourceProof("LocalOriginalLookupSourceEvidenceUnavailable", issue),
      )
    }
  }
  if @host.prepare_client_keyed_native_left_relation(
      lookup,
      request,
      retention,
      issuer,
      record_bytes,
      limits.identity.wire.max_nodes,
      limits.identity.wire.max_depth,
    )
    is Err(issue) {
    return Err(SourceProof("LocalOriginalLookupLeftArtifactUnavailable", issue))
  }
  let native_start = match schedule {
    ObserveLookup(clock) => Some((clock(), native_file_monotonic_now(), issuer))
    ReconstructLookup => None
  }
  if @host.start_client_keyed_lookup_request_plan(
      lookup,
      native_read_profile=Some(profile),
      native_start~,
    )
    is Err(issue) {
    return Err(RequestPlan("LocalOriginalModelKeyedPlanUnavailable", issue))
  }
  for row in 0..<rows {
    if retain_native_model_lookup_request(lookup, row) is Err(issue) {
      return Err(
        RequestPlan("LocalOriginalModelKeyedRequestUnavailable", issue),
      )
    }
  }
  if @host.finish_client_keyed_lookup_request_plan(lookup, 16384, 1024, 20)
    is Err(issue) {
    return Err(RequestPlan("LocalOriginalModelKeyedPlanUnavailable", issue))
  }
  @host.prepare_client_keyed_native_batch_plan(lookup, 16384, 1024, 20)
  .map(_ => ())
  .map_err(issue => {
    RequestPlan("LocalOriginalModelKeyedBatchPlanUnavailable", issue)
  })
}

///|
priv struct NativeSavedLookupReceipt {
  lookup : @host.ClientKeyedLookupInput
  work : NativeClientMockModelWork
  connection : String
  store : @publication_store.Store
  namespace_id : String
  authority : String
  binding : String
  body : Bytes
  direct_completed : String
}

///|
priv suberror NativeSavedLookupRefusal {
  LookupBinding
  LookupCapacity
  LookupMetadata(@host.ClientKeyedRequestIssue)
  LookupJournal(NativeLocalAdoptionIssue)
  LookupAssembly(@host.ClientKeyedRequestIssue)
}

///|
priv enum NativeSavedLookupStep {
  PreparedLookup(@host.ClientLookupReconstruction)
  RestoredLookup
}

///|
/// Reconstruct the same signed holding and read its Journal pages once. Local
/// preparation can hold a Business loan, but reading pages must use the
/// caller's original Journal Read between the two preparation operations.
fn NativeSavedLookupReceipt::restore(
  self : Self,
  in_execution : (() -> NativeSavedLookupStep raise Error) -> NativeSavedLookupStep raise Error,
  current : () -> Bool,
  resource : @values.ReferenceIssuer,
  fund_capacity : (@execution.ExecutionCapacity) -> Bool,
  retain : (() -> Bool) -> Unit,
) -> Unit raise Error {
  let {
    lookup,
    work,
    connection,
    store,
    namespace_id,
    authority,
    binding,
    body,
    direct_completed,
  } = self
  let limit = @publication.SourceCapture.limit()
  let limits : @execution.RetainedRowDecodeLimits = {
    max_bytes: limit,
    max_nodes: limit,
    max_text_bytes: limit,
    max_depth: work._retained_limits.identity.wire.max_depth,
  }
  let fund = (bytes, nodes, height) => {
    @local.model_recovery_snapshot_capacity(bytes, nodes, height) is Some(quote) &&
    fund_capacity(quote)
  }
  guard body.length() <= limit else {
    raise NativeSavedLookupRefusal::LookupBinding
  }
  let prepared = in_execution(() => {
    guard fund(body.length(), 1, 1) else {
      raise NativeSavedLookupRefusal::LookupCapacity
    }
    let wire = @utf8.decode(body) catch {
      _ => raise NativeSavedLookupRefusal::LookupBinding
    }
    match
      @host.prepare_client_model_lookup_reconstruction(
        lookup,
        binding,
        wire,
        work.request,
        direct_completed,
        (work.current_time)(),
        limits,
        current,
        fund,
      ) {
      Ok(snapshot) => PreparedLookup(snapshot)
      Err(issue) => raise NativeSavedLookupRefusal::LookupMetadata(issue)
    }
  })
  guard prepared is PreparedLookup(snapshot) else {
    raise NativeSavedLookupRefusal::LookupBinding
  }
  let pages = match work.read_model_lookup_pages(connection, snapshot, limits) {
    Ok(originals) => originals
    Err(issue) => raise NativeSavedLookupRefusal::LookupJournal(issue)
  }
  guard in_execution(() => {
      let scope = @host.client_request_authority_scope_cid(work.request)
      let content = native_recovered_lookup_content_issuer(
        store,
        work.definition,
        namespace_id,
        authority,
        scope,
        limits,
        current,
        fund_capacity,
        retain,
      )
      match
        @host.restore_client_model_lookup_capture(
          snapshot,
          pages,
          limits,
          @values.bind_reference_domains(resource, content),
          current,
          fund,
        ) {
        Ok(_) => RestoredLookup
        Err(issue) => raise NativeSavedLookupRefusal::LookupAssembly(issue)
      }
    })
    is RestoredLookup else {
    raise NativeSavedLookupRefusal::LookupBinding
  }
}
