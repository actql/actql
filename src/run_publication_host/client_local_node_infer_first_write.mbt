///|
/// Paid material bodies that the same Request can use in its first Write.
struct ClientLocalNodeInferFirstWriteMaterials {
  original : ClientCapturedInferRunMaterials
  publication_policy : String
  cid : String
  rows : Array[(String, Bytes)]
}

///|
/// The Source admission carries its original Task into the first local Write.
struct ClientLocalNodeCapturedTaskFirstWriteMaterials {
  original : ClientCapturedTaskRunMaterials
  publication_policy : String
  cid : String
  rows : Array[(String, Bytes)]
}

///|
/// Keep the funded task original after the first Write returns. Journal
/// chunks and the write-only policy need not be retained with this view.
pub fn ClientLocalNodeCapturedTaskFirstWriteMaterials::task_original(
  self : Self,
) -> ClientCapturedTaskRunMaterials {
  self.original
}

///|
pub fn client_local_node_infer_first_write_matches_run(
  material : ClientCapturedInferRunMaterials,
  prepared : PreparedClientProgram,
  request : ClientRequestIdentity,
  compilation : ClientRunCompilation,
) -> Bool {
  physical_equal(material.request, request) &&
  compilation is Tasks(_) &&
  client_compiled_run_matches_pure_compilation(
    material.compiled,
    prepared,
    compilation,
  )
}

///|
/// Construct paid bytes from the accepted compiler and material before
/// opening the Write. Later storage observation joins the same original.
pub fn prepare_client_local_node_infer_first_write_materials(
  material : ClientCapturedInferRunMaterials,
  fund : (Int64, Int64) -> Bool,
  current : () -> Bool,
) -> Result[ClientLocalNodeInferFirstWriteMaterials, ClientJournalEncodingIssue] {
  prepare_client_local_node_task_material_rows(
    material,
    material.request,
    material.compiled,
    material.wire,
    fund,
    current,
  ).map(result => {
    let (captured, rows) = result
    {
      original: material,
      publication_policy: captured.publication_policy_originals,
      cid: captured.cid,
      rows,
    }
  })
}

///|
/// The same construction owns the captured Task policy and material chunks.
pub fn prepare_client_local_node_captured_task_first_write_materials(
  material : ClientCapturedTaskRunMaterials,
  fund : (Int64, Int64) -> Bool,
  current : () -> Bool,
) -> Result[
  ClientLocalNodeCapturedTaskFirstWriteMaterials,
  ClientJournalEncodingIssue,
] {
  prepare_client_local_node_task_material_rows(
    material,
    material.request,
    material.compiled,
    material.wire,
    fund,
    current,
  ).map(result => {
    let (captured, rows) = result
    {
      original: material,
      publication_policy: captured.publication_policy_originals,
      cid: captured.cid,
      rows,
    }
  })
}

///|
fn[Material] prepare_client_local_node_task_material_rows(
  material : Material,
  request : ClientRequestIdentity,
  compiled : ClientCompiledRun,
  wire : String,
  fund : (Int64, Int64) -> Bool,
  current : () -> Bool,
) -> Result[
  (ClientTaskMaterialsOriginal[Material], Array[(String, Bytes)]),
  ClientJournalEncodingIssue,
] {
  guard current() &&
    client_task_material_original_construction_capacity(wire)
    is Some((retained, scratch)) &&
    fund(retained, scratch) &&
    current() else {
    return Err(CapacityExceeded)
  }
  fn fund_policy(stage : ClientTaskPolicyConstructionStage) -> Bool {
    guard current() &&
      client_task_policy_construction_capacity(stage)
      is Some((retained, scratch)) else {
      return false
    }
    fund(retained, scratch) && current()
  }
  let collection : ClientRunPolicyCollectionFunding? = if prepared_client_acquisition_count(
      compiled.owner,
    ) ==
    0 {
    None
  } else {
    Some({
      before_collection: () => fund_policy(Collection),
      before_measure: (keys, depth) => fund_policy(Measure(keys, depth)),
      before_emit: (bytes, nodes, depth) => {
        fund_policy(Emit(bytes, nodes, depth))
      },
      before_admit: (bytes, nodes, depth) => {
        fund_policy(Admit(bytes, nodes, depth))
      },
      before_validate: (entries, refs) => fund_policy(Validate(entries, refs)),
      current,
    })
  }
  let captured = match
    capture_client_task_materials_original(
      material,
      client_request_scope_cid(request),
      wire,
      () => {
        // Fund the source-free checked policy admission before packet encoding.
        if collection is None {
          // Use the same parser geometry as the funded Model policy input.
          guard compiled.source_free_result_policy is Some(policy) &&
            fund_policy(
              Admit(
                @publication.captured_effect_dependency_body_bytes(policy),
                16,
                4,
              ),
            ) else {
            return Err(ClientJournalEncodingIssue::CapacityExceeded)
          }
        }
        issue_client_run_policy_originals(
          compiled.owner,
          compiled~,
          before_packet=Some((owned, work) => {
            current() && fund(owned, work) && current()
          }),
          collection_funding=collection,
        ).map_err(issue => {
          match issue {
            ClientRunPolicyOriginalsIssue::CapacityExceeded
            | PublicationPolicy(@checked.BudgetExceeded) =>
              ClientJournalEncodingIssue::CapacityExceeded
            _ => ClientJournalEncodingIssue::Encoding
          }
        })
      },
      issue => issue,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let chunks = captured.chunks
  // Keep the exact byte bodies for both staging and readback. Their retained
  // byte arrays and row carriers coexist with the funded original chunk text.
  let count = chunks.length().to_int64()
  let bytes = @scalar.admit_utf8_length(
    wire,
    @remote.REMOTE_RUN_MATERIALS_MAX_BYTES,
  ).unwrap()
  guard @execution.preparation_representation_cost({
      record_headers: 2L + 2L * count,
      reference_slots: 9L + 2L * count,
      scalar_words: 0L,
      owned_utf16_units: 0L,
      owned_wire_bytes: bytes.to_int64(),
    })
    is Some(retained) &&
    fund(retained, retained) &&
    current() else {
    return Err(CapacityExceeded)
  }
  let rows = chunks.map(chunk => (chunk.0, @utf8.encode(chunk.1)))
  Ok((captured, rows))
}

///|
/// Lend the paid bytes to the original Run's acceptance Write. Both Local
/// backends stage these same Task material chunks and the same policy/CID.
/// The journal receiver still owns the absence checks and the Run CAS.
pub fn ClientLocalNodeInferFirstWriteMaterials::journal_inputs(
  self : Self,
  request : ClientRequestIdentity,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
) -> (String, String, ArrayView[(String, Bytes)])? {
  guard physical_equal(self.original.request, request) &&
    physical_equal(self.original.compiled, compiled) &&
    physical_equal(self.original.definition, definition) else {
    return None
  }
  Some((self.publication_policy, self.cid, self.rows[:]))
}

///|
/// Lend the existing paid Source material to the original Run acceptance.
pub fn ClientLocalNodeCapturedTaskFirstWriteMaterials::journal_inputs(
  self : Self,
  request : ClientRequestIdentity,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
) -> (String, String, ArrayView[(String, Bytes)])? {
  guard client_captured_task_run_materials_match_request(
      self.original,
      request,
      definition,
    ) &&
    physical_equal(self.original.compiled, compiled) else {
    return None
  }
  Some((self.publication_policy, self.cid, self.rows[:]))
}
