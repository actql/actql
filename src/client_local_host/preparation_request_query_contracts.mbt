///|
/// Project the Query writer's inventory from the actual admitted reads.
/// Model Source selection can retain a Whole original at a logical capture
/// position. Its already funded route, rather than a copied binding, owns
/// that distinction.
pub(all) enum ClientQueryConstructionReads {
  CheckedQueryReads
  SelectedSourceReads(ArrayView[@sourceviews.SourceAcquisitionRoute])
}

///|
fn ClientQueryConstructionReads::query_at(
  self : Self,
  direct : @publication_host.ClientDirectAcquisitionOccurrences,
  index : Int32,
) -> Bool? {
  guard @publication_host.client_direct_acquisition_binding_at(direct, index)
    is Some(binding) else {
    return None
  }
  match self {
    CheckedQueryReads => Some(binding is @publication_host.CaptureTask(_))
    SelectedSourceReads(routes) => {
      guard routes.length() ==
        @publication_host.client_direct_acquisition_occurrence_count(direct) &&
        routes.get(index) is Some(route) &&
        @publication_host.client_direct_acquisition_occurrence_subject(
          direct, index,
        )
        is Some(subject) &&
        @context.program_identity_stage_requests(subject.owner, subject.stage)
        is Some(requests) else {
        return None
      }
      match route {
        @sourceviews.QueryRoute(query) => {
          guard binding is @publication_host.CaptureTask(_) &&
            physical_equal(
              @sourceviews.query_acquisition_owner(query),
              requests,
            ) &&
            @sourceviews.query_acquisition_source_index(query) == subject.input else {
            return None
          }
          Some(true)
        }
        @sourceviews.WholeInputRoute(whole) => {
          guard physical_equal(
              @sourceviews.source_acquisition_owner(whole),
              requests,
            ) &&
            @sourceviews.source_acquisition_source_index(whole) == subject.input else {
            return None
          }
          Some(false)
        }
      }
    }
  }
}

///|
/// The SAME Request funds its complete finite direct Query construction before
/// the Host builds declarations/capture vectors. Query issuer/shape and writer
/// inventories are the existing Model/Content-shared Query domain recipes;
/// this entry creates no Model, Source reader, Plan, Run or grant.
pub fn[I] admit_request_query_acquisition_contracts(
  owner : ClientRequestPreparation[I],
  input : I,
  query : String,
  evidence : String,
) -> (
  @planning.QueryEvidenceContracts,
  @publication_host.ClientDirectAcquisitionOccurrences,
) raise ClientRequestProgramPlanIssue {
  guard owner.phase == ProgramPlanReserved &&
    owner.input is Some(original) &&
    physical_equal(original, input) &&
    owner.program_capacity is Some(_) &&
    owner.compiled_program is Some(prepared) &&
    !owner.program_body_attempted else {
    raise Preparation(WrongPhase)
  }
  // The original Plan quote already funds the typed direct-occurrence selector.
  // There is no caller-supplied skip count or opaque occurrence reconstruction.
  let direct = match installed_direct_occurrences_owned(Pure(prepared)) {
    Err(issue) => raise Installed(issue)
    Ok(value) => value
  }
  admit_request_query_acquisition_contracts_for_original(
    owner,
    input,
    prepared,
    direct,
    CheckedQueryReads,
    query,
    evidence,
  )
}

///|
fn[I] admit_request_query_acquisition_contracts_for_original(
  owner : ClientRequestPreparation[I],
  input : I,
  prepared : @publication_host.PreparedClientProgram,
  direct : @publication_host.ClientDirectAcquisitionOccurrences,
  reads : ClientQueryConstructionReads,
  query : String,
  evidence : String,
) -> (
  @planning.QueryEvidenceContracts,
  @publication_host.ClientDirectAcquisitionOccurrences,
) raise ClientRequestProgramPlanIssue {
  // Both checked callers already selected this inventory under the SAME
  // working Request. Query still requires one exact occurrence for each
  // capture task; the Quote below checks this mapping before construction.
  guard request_query_acquisition_constructor_capacity(
      prepared, direct, reads, query, evidence,
    )
    is Some((quote, protocol_quote)) else {
    raise Preparation(Policy)
  }
  let phase = owner.phase
  owner.phase = Selecting
  let admitted : Result[
    @planning.QueryEvidenceContracts,
    ClientRequestProgramPlanIssue,
  ] = try {
    reserve_request_domain_graph_construction(
      owner,
      input,
      prepared,
      @execution.execution_capacity_execution_bytes(quote),
      retained_bytes=@execution.execution_capacity_retained_bytes(quote),
    )
    let (contracts, retained, execution) = admit_query_protocols_with_surplus(
      query, evidence, protocol_quote,
    )
    return_request_query_construction_workspace(
      owner,
      input,
      execution,
      retained_workspace=retained,
    )
    Ok(contracts)
  } catch {
    issue => Err(issue)
  }
  // A current callback may retire the original parent. Never revive it by
  // restoring a former phase after the checked grow refused that transition.
  if owner.phase == Selecting {
    owner.phase = phase
  }
  match admitted {
    Err(issue) => raise issue
    Ok(contracts) => (contracts, direct)
  }
}

///|
// Only the original protocol trees survive parsing. Query issuers and
// document backing stay funded until the matching capture is complete.
fn admit_query_protocols_with_surplus(
  query : String,
  evidence : String,
  quote : @execution.ExecutionCapacity,
) -> (@planning.QueryEvidenceContracts, Int64, Int64) raise ClientRequestProgramPlanIssue {
  let contracts = match
    @row_source_host.admit_row_acquisition_contracts(query, evidence) {
    Err(issue) => raise ModelSource(issue)
    Ok(value) => value
  }
  guard @row_source_host.row_acquisition_contracts_retained_capacity(
      query.length(),
      evidence.length(),
      contracts,
    )
    is Some(actual) &&
    actual <= @execution.execution_capacity_retained_bytes(quote) else {
    raise Preparation(Policy)
  }
  (
    contracts,
    @execution.execution_capacity_retained_bytes(quote) - actual,
    @execution.execution_capacity_execution_bytes(quote) - actual,
  )
}

///|
fn[I, P] reconcile_query_workspace(
  capacity : @resources.PreparationCapacity[I, P],
  input : I,
  extent : (Int64, Int64),
  retained : Int64,
  execution : Int64,
  peak : Int64,
) -> Unit raise ClientRequestProgramPlanIssue {
  let (r, e) = extent
  guard retained >= 0L &&
    retained < r &&
    execution >= retained &&
    execution <= e else {
    raise Preparation(ForeignOriginal)
  }
  match
    @resources.reconcile_current_working_preparation_phase(
      capacity,
      input,
      r - retained,
      Int64::max(peak, e - execution),
    ) {
    Err(issue) => raise Preparation(Capacity(issue))
    Ok(_) => ()
  }
}

///|
// Selection keeps the admitted Program in custody. The capacity reconciliation
// checks the original input and may invoke the currentness callback.
fn[I] return_request_query_construction_workspace(
  owner : ClientRequestPreparation[I],
  input : I,
  execution_workspace : Int64,
  retained_workspace~ : Int64,
) -> Unit raise ClientRequestProgramPlanIssue {
  guard owner.phase == Selecting &&
    owner.program_capacity is Some(capacity) &&
    owner.program_domain_quote is Some((r, e)) else {
    raise Preparation(ForeignOriginal)
  }
  let result = Ok(
    reconcile_query_workspace(
      capacity,
      input,
      (r, e),
      retained_workspace,
      execution_workspace,
      0L,
    ),
  ) catch {
    issue => Err(issue)
  }
  // The original current callback may end selection. While selection still
  // owns this quote, the Request cannot replace its input, program or capacity.
  guard owner.phase == Selecting && owner.program_domain_quote == Some((r, e)) else {
    raise Preparation(ForeignOriginal)
  }
  match result {
    Err(issue) => raise issue
    Ok(_) => owner.program_domain_quote = None
  }
}

///|
// Existing Query/Row recipes plus the exact caller frontier, before entry.
// Retain the canonical protocols and bounded issuer outputs. Raw protocol
// parsing and Query writer traversal are simultaneous execution workspace.
fn request_query_acquisition_constructor_capacity(
  prepared : @publication_host.PreparedClientProgram,
  direct : @publication_host.ClientDirectAcquisitionOccurrences,
  reads : ClientQueryConstructionReads,
  query : String,
  evidence : String,
) -> (@execution.ExecutionCapacity, @execution.ExecutionCapacity)? {
  let count = @publication_host.client_direct_acquisition_occurrence_count(
    direct,
  )
  guard count > 0 &&
    @publication_host.client_direct_acquisition_occurrences_match_program(
      direct, prepared,
    ) &&
    @row_source_host.row_acquisition_contracts_construction_capacity(
      query.length(),
      evidence.length(),
    )
    is Some(protocols) &&
    request_local_query_finished_writer_bytes() is Some(writer_workspace) &&
    @execution.preparation_array_representation(5L, 5L * count.to_int64(), true)
    is Some(arrays) &&
    @execution.preparation_representation_cost(arrays) is Some(array_bytes) &&
    @execution.preparation_representation_cost({
      // Fixed quote/grow/refusal/return products. Per Source: declared-source,
      // capability/candidate/choice, evidence context and limits, capacity and
      // Host locator products, including the selected row tuple H1/R2/W2.
      // Borrowed schema/Program/Provider are not copied.
      record_headers: 12L + 65L * count.to_int64(),
      reference_slots: 8L + 130L * count.to_int64(),
      scalar_words: 20L + 130L * count.to_int64(),
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(controls) &&
    @execution.checked_preparation_add_product(array_bytes, controls, 1L)
    is Some(fixed) &&
    @execution.checked_preparation_add_product(
      @execution.execution_capacity_retained_bytes(protocols),
      fixed,
      1L,
    )
    is Some(protocol_retained) &&
    @execution.checked_preparation_add_product(
      @execution.execution_capacity_execution_bytes(protocols),
      fixed,
      1L,
    )
    is Some(protocol_execution) else {
    return None
  }
  let mut retained = protocol_retained
  let mut execution = protocol_execution
  let mut queries = 0
  for index in 0..<count {
    guard reads.query_at(direct, index) is Some(query) else { return None }
    if !query {
      continue
    }
    queries += 1
    guard @publication_host.client_direct_acquisition_occurrence_at(
        direct, index,
      )
      is Some((stage, source, _)) &&
      request_local_original_query_construction_bytes(prepared, stage, source)
      is Some(query_bytes) &&
      query_bytes >= writer_workspace &&
      @execution.checked_preparation_add_product(
        retained,
        query_bytes - writer_workspace,
        1L,
      )
      is Some(next_retained) &&
      @execution.checked_preparation_add_product(execution, query_bytes, 1L)
      is Some(next_execution) else {
      return None
    }
    retained = next_retained
    execution = next_execution
  }
  if queries == 0 {
    return None
  }

  @execution.execution_capacity(retained, execution).map(quote => {
    (quote, protocols)
  })
}

///|
/// Run the installed Native/Node Query capture constructor under the same
/// original Request. Its returned requirements own the completed documents.
/// This scope returns writer backing before any physical RowRun can reserve.
pub fn[I, T, E] collect_request_native_query_capture_inputs(
  owner : ClientRequestPreparation[I],
  input : I,
  prepared : @publication_host.PreparedClientProgram,
  direct : @publication_host.ClientDirectAcquisitionOccurrences,
  reads : ClientQueryConstructionReads,
  query : String,
  evidence : String,
  collect : (@planning.QueryEvidenceContracts) -> Result[
    (T, Array[ClientInstalledCaptureCapacity]),
    E,
  ],
  refuse_file : (ClientRequestNativeFileSourceIssue) -> E,
) -> Result[T, E] {
  let refuse = issue => refuse_file(NativeFileQueryContracts(issue))
  let phase = owner.phase
  preparation_module_call(
    () => {
      guard (phase == ProgramPlanReserved || phase == ModelPlanReserved) &&
        owner.input is Some(original) &&
        physical_equal(original, input) &&
        owner.compiled_program is Some(body) &&
        physical_equal(body, prepared) &&
        owner.program_capacity is Some(capacity) &&
        owner.program_domain_quote is None &&
        !owner.program_body_attempted &&
        installed_direct_occurrences_match_owner(direct, Pure(prepared)) else {
        return Err(refuse(Preparation(ForeignOriginal)))
      }
      let (protocols, _) = admit_request_query_acquisition_contracts_for_original(
        owner, input, prepared, direct, reads, query, evidence,
      ) catch {
        issue => return Err(refuse(issue))
      }
      let extent = match
        @resources.preparation_capacity_working_extents(capacity, input) {
        Err(issue) => return Err(refuse(Preparation(Capacity(issue))))
        Ok(extent) => extent
      }
      owner.program_domain_quote = Some(extent)
      owner.phase = Selecting
      let (inputs, captures) = match collect(protocols) {
        Err(issue) => return Err(issue)
        Ok(value) => value
      }
      guard owner.program_domain_quote == Some(extent) &&
        request_query_finished_capture_capacity(
          prepared, direct, reads, captures,
        )
        is Some((retained, execution)) else {
        return Err(refuse(Preparation(ForeignOriginal)))
      }
      return_request_query_construction_workspace(
        owner,
        input,
        execution,
        retained_workspace=retained,
      ) catch {
        issue => return Err(refuse(issue))
      }
      owner.phase = phase
      Ok(inputs)
    },
    () => if owner.phase == Selecting { owner.phase = ProgramBodyFailed },
  )
}

///|
/// Lend the same Query constructor to recovery with its original Request's
/// custody. The returned provider data carries no physical acquisition.
pub fn[I, T, E] collect_recovered_request_native_query_inputs(
  owner : ClientRequestPreparation[I],
  input : I,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  prepared : @publication_host.PreparedClientProgram,
  direct : @publication_host.ClientDirectAcquisitionOccurrences,
  reads : ClientQueryConstructionReads,
  query : String,
  evidence : String,
  collect : (@planning.QueryEvidenceContracts) -> Result[
    (T, ClientInstalledCapturePlanSources),
    E,
  ],
  refuse : (ClientRequestProgramPlanIssue) -> E,
) -> Result[(T, ClientInstalledCapturePlanSources), E] {
  // The recovery token has a sequential working peak shared with earlier
  // constructors. Returning Query scratch must never lower that prior peak.
  let (_, peak) = match
    @resources.preparation_capacity_working_extents(owner.capacity, input) {
    Ok(value) => value
    Err(issue) => return Err(refuse(Preparation(Capacity(issue))))
  }
  let protocol = Ref(None)
  match
    reserve_request_model_recovery_construction(
      owner,
      input,
      request,
      definition,
      () => {
        request_query_acquisition_constructor_capacity(
          prepared, direct, reads, query, evidence,
        ).map(pair => {
          protocol.val = Some(pair.1)
          pair.0
        })
      },
    ) {
    Err(issue) => return Err(refuse(Preparation(issue)))
    Ok(_) => ()
  }
  guard protocol.val is Some(quote) else {
    return Err(refuse(Preparation(Policy)))
  }
  let (contracts, r, e) = admit_query_protocols_with_surplus(
    query, evidence, quote,
  ) catch {
    issue => return Err(refuse(issue))
  }
  guard owner.phase == ModelRecovery else {
    return Err(refuse(Preparation(ForeignOriginal)))
  }
  owner.phase = Selecting
  defer (if owner.phase == Selecting { owner.phase = ModelRecovery })
  let release = (retained, execution) => {
    let extent = match
      @resources.preparation_capacity_working_extents(owner.capacity, input) {
      Ok(value) => value
      Err(issue) => return Err(refuse(Preparation(Capacity(issue))))
    }
    guard owner.phase == Selecting else {
      return Err(refuse(Preparation(ForeignOriginal)))
    }
    let result = Ok(
      reconcile_query_workspace(
        owner.capacity,
        input,
        extent,
        retained,
        execution,
        peak,
      ),
    ) catch {
      issue => Err(issue)
    }
    guard owner.phase == Selecting else {
      return Err(refuse(Preparation(ForeignOriginal)))
    }
    result.map_err(refuse)
  }
  if release(r, e) is Err(issue) {
    return Err(issue)
  }
  let collected = match collect(contracts) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  guard request_query_finished_capture_capacity(
      prepared,
      direct,
      reads,
      collected.1.queries,
    )
    is Some((r, e)) else {
    return Err(refuse(Preparation(ForeignOriginal)))
  }
  release(r, e).map(_ => collected)
}

///|
// The only variable backing returned here belongs to the two finished writer
// bodies. Keep the original protocols, CIDs, schema and collection backing.
fn request_query_finished_capture_capacity(
  prepared : @publication_host.PreparedClientProgram,
  direct : @publication_host.ClientDirectAcquisitionOccurrences,
  reads : ClientQueryConstructionReads,
  captures : Array[ClientInstalledCaptureCapacity],
) -> (Int64, Int64)? {
  guard !captures.is_empty() &&
    request_local_query_finished_writer_bytes() is Some(writer_workspace) else {
    return None
  }
  let mut unused_documents = 0L
  let mut packed = 0
  for
    index in 0..<@publication_host.client_direct_acquisition_occurrence_count(
      direct,
    ) {
    guard reads.query_at(direct, index) is Some(query) else { return None }
    if !query {
      continue
    }
    guard captures.get(packed) is Some(capture) else { return None }
    packed += 1
    let selected = match capture.acquisition {
      Some(acquisition) =>
        physical_equal(
          @row_source_host.row_acquisition_requirement(acquisition),
          capture.requirement,
        )
      None => capture.query_selected
    }
    let same_original = match reads {
      CheckedQueryReads => true
      SelectedSourceReads(originals) =>
        originals.get(index) is Some(@sourceviews.QueryRoute(query)) &&
        physical_equal(
          query,
          @query.query_sequence_requirement(
            @planning.query_material_owner(
              @planning.query_requirement_material(capture.requirement),
            ),
          ),
        )
    }
    guard selected &&
      same_original &&
      @publication_host.client_direct_acquisition_occurrence_at(direct, index)
      is Some((stage, source, _)) &&
      @publication_host.client_query_requirement_matches_program(
        prepared,
        stage,
        source,
        capture.requirement,
      ) else {
      return None
    }
    let request = @planning.query_material_request(
      @planning.query_requirement_material(capture.requirement),
    )
    let requirement = @planning.query_requirement_document(capture.requirement)
    guard request_query_completed_document_surplus(request) is Some(request) &&
      request_query_completed_document_surplus(requirement) is Some(requirement) &&
      @execution.checked_preparation_add_product(unused_documents, request, 1L)
      is Some(retained) &&
      @execution.checked_preparation_add_product(retained, requirement, 1L)
      is Some(next) else {
      return None
    }
    unused_documents = next
  }
  guard packed == captures.length() &&
    @execution.checked_preparation_add_product(
      unused_documents,
      writer_workspace,
      captures.length().to_int64(),
    )
    is Some(execution) else {
    return None
  }
  Some((unused_documents, execution))
}

///|
// Same writer inventory, now bounded by the actual immutable UTF-8 document
// size. Keep its text (including conservative string backing), exact wire
// bound, and all fixed controls. No re-encoding or provider work is needed.
fn request_query_completed_document_surplus(
  document : @encode.EncodedDocument,
) -> Int64? {
  let limit = installed_local_query_material_limits().max_bytes
  let emitted = @encode.document_bytes(document)
  guard emitted <= limit &&
    @encode.text_writer_construction_inventory(limit, 1, 0) is Some(quoted) &&
    @encode.text_writer_construction_inventory(emitted, 1, 0) is Some(actual) else {
    return None
  }
  @execution.preparation_representation_cost({
    record_headers: 0L,
    reference_slots: 0L,
    scalar_words: 0L,
    owned_utf16_units: quoted.owned_utf16_units - actual.owned_utf16_units,
    owned_wire_bytes: (limit - emitted).to_int64(),
  })
}
