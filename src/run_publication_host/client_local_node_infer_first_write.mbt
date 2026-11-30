///|
/// Stage the original material chunks and policy packet on the funding of
/// this first Write. The compiled Source closure is kept with source-backed
/// runs. Source-free runs keep the original policy on their compilation.
fn prepare_node_infer_first_run_materials(
  material : ClientCapturedInferRunMaterials,
  key : String,
  fund : (Int64, Int64) -> Bool,
  current : () -> Bool,
) -> Result[
  (String, String, Array[(String, Bytes)]),
  ClientJournalEncodingIssue,
] {
  guard current() &&
    client_task_material_original_construction_capacity(material.wire)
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
  let compiled = material.compiled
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
      key,
      material.wire,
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
    material.wire,
    @remote.REMOTE_RUN_MATERIALS_MAX_BYTES,
  ).unwrap()
  guard @execution.preparation_representation_cost({
      record_headers: 2L + 2L * count,
      reference_slots: 8L + 2L * count,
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
  Ok((captured.publication_policy_originals, captured.cid, rows))
}
