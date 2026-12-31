///|
priv enum NativeLookupEvidenceIssue {
  SourceBinding(String)
  SourceProof(String, @host.ClientKeyedRequestIssue)
}

///|
priv suberror NativeLookupPlanRefusal {
  RequestPlan(String, @host.ClientKeyedRequestIssue)
}

///|
priv enum NativeLookupSchedule {
  ObserveLookup(() -> String)
  ReconstructLookup
}

///|
/// Finish under the caller's original Read. The checked physical SourceView
/// and retained left relation supply the dependency originals.
fn finish_native_model_lookup_publication(
  lookup : @host.ClientKeyedLookupInput,
  clock : () -> String,
  physical_source : (String, String)?,
) -> Result[Unit, @host.ClientKeyedRequestIssue] {
  @host.finish_client_keyed_lookup_publication_input(
    lookup,
    16384,
    1024,
    20,
    retain_body=true,
    native_completion=Some({
      recorded_at: clock(),
      now_ms: native_file_monotonic_now(),
      physical_source,
    }),
  ).map(_ => ())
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
/// bound receiver. The caller already holds the original evidence Read.
fn NativeLookupPreparation::prepare_evidence(
  self : Self,
  source_count : Int32,
  source : (Int32) -> Result[
    (@host.ClientInferSourceOriginal, @host.ClientLookupSourceOrigin),
    NativeLookupEvidenceIssue,
  ],
) -> Result[@publication.PublicationContract, NativeLookupEvidenceIssue] {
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
  @host.prepare_client_keyed_native_left_relation(
    lookup,
    request,
    retention,
    issuer,
    record_bytes,
    limits.identity.wire.max_nodes,
    limits.identity.wire.max_depth,
  )
  .map(relation => relation.response_retention)
  .map_err(issue => {
    SourceProof("LocalOriginalLookupLeftArtifactUnavailable", issue)
  })
}

///|
/// Enter and return the original execution loan at the plan start, each row,
/// and finalization. A refusal to enter or return stops before the next phase.
fn NativeLookupPreparation::prepare_requests(
  self : Self,
  profile : @publication.PublicationContract,
  schedule : NativeLookupSchedule,
  rows : Int32,
  in_execution : (() -> Unit raise Error) -> Unit raise Error,
) -> Unit raise Error {
  let { lookup, issuer, .. } = self
  in_execution(() => {
    let native_start = match schedule {
      ObserveLookup(clock) =>
        Some((clock(), native_file_monotonic_now(), issuer))
      ReconstructLookup => None
    }
    if @host.start_client_keyed_lookup_request_plan(
        lookup,
        native_read_profile=Some(profile),
        native_start~,
      )
      is Err(issue) {
      raise NativeLookupPlanRefusal::RequestPlan(
        "LocalOriginalModelKeyedPlanUnavailable", issue,
      )
    }
  })
  for row in 0..<rows {
    in_execution(() => {
      if retain_native_model_lookup_request(lookup, row) is Err(issue) {
        raise NativeLookupPlanRefusal::RequestPlan(
          "LocalOriginalModelKeyedRequestUnavailable", issue,
        )
      }
    })
  }
  in_execution(() => {
    if @host.finish_client_keyed_lookup_request_plan(lookup, 16384, 1024, 20)
      is Err(issue) {
      raise NativeLookupPlanRefusal::RequestPlan(
        "LocalOriginalModelKeyedPlanUnavailable", issue,
      )
    }
    if @host.prepare_client_keyed_native_batch_plan(lookup, 16384, 1024, 20)
      is Err(issue) {
      raise NativeLookupPlanRefusal::RequestPlan(
        "LocalOriginalModelKeyedBatchPlanUnavailable", issue,
      )
    }
  })
}

///|
priv struct NativeSavedLookupReceipt {
  lookup : @host.ClientKeyedLookupInput
  work : NativeClientMockModelWork
  read_work : NativeClientMockModelWork
  connection : String
  store : @publication_store.Store
  namespace_id : String
  authority : String
  binding : String
  body : Bytes
  direct_completed : String
  clock : () -> String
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
type NativeSavedLookupPageRead = () -> Result[
  Array[@host.ClientLookupOriginalPage],
  NativeLocalAdoptionIssue,
]

///|
/// Reconstruct the same signed holding and read its Journal pages once. Local
/// preparation can hold a Business loan, but reading pages must use the
/// caller's original Journal Read between the two preparation operations.
fn NativeSavedLookupReceipt::restore(
  self : Self,
  in_execution : (() -> NativeSavedLookupStep raise Error) -> NativeSavedLookupStep raise Error,
  in_read : (NativeSavedLookupPageRead) -> Result[
    Array[@host.ClientLookupOriginalPage],
    NativeLocalAdoptionIssue,
  ],
  current : () -> Bool,
  resource : @values.ReferenceIssuer,
  fund_capacity : (@execution.ExecutionCapacity) -> Bool,
  retain : (() -> Bool) -> Unit,
) -> Unit raise Error {
  let {
    lookup,
    work,
    read_work,
    connection,
    store,
    namespace_id,
    authority,
    binding,
    body,
    direct_completed,
    clock,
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
        clock(),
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
  let pages = match
    in_read(() => {
      read_work.read_model_lookup_pages(connection, snapshot, limits)
    }) {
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
