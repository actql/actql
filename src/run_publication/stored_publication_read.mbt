///|
pub(all) enum StoredPublicationReadIssue[E] {
  Read(E)
  Missing(String)
  Contract(PublicationContractIssue)
  References
  Bounds
}

///|
/// Admit the original wire and retain it only at its canonical address.
pub fn admit_stored_publication_contract(
  name : String,
  identity : String,
  wire : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[PublicationContract?, PublicationContractIssue] {
  admit_publication_contract(name, wire, max_wire_bytes, max_nodes, max_depth).map(contract => {
      if contract.identity == identity {
        Some(contract)
      } else {
        None
      }
    },
  )
}

///|
/// Read the complete dependency graph of one stored index into the existing
/// incremental commit validator. These admitted bodies are metadata, not a
/// grant, durability ACK or executable Run. The trusted Store caller keeps one
/// current snapshot and its original physical input loans through validation,
/// observed-commit confirmation and response transfer. Failure never writes or
/// substitutes a contract. All returned inputs remain owned by the preparation.
fn[E] load_stored_publication(
  index : PublicationContract,
  index_wire : String,
  index_bytes : Int32,
  namespace_id : String,
  authority_scope_cid : String,
  definition_cid : String,
  read : (String) -> Result[Bytes?, E],
  read_group : ((Array[String]) -> Result[Array[Result[Bytes?, E]], E])?,
  current : () -> Result[Unit, E],
  max_contracts : Int32,
  max_total_bytes : Int32,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_workspace : Int32,
  effect_preview : String?,
  read_captured_run : ((String, Int32) -> Result[Bytes?, E])?,
  fund_capture : (Int32, (EffectPreviewIdentityConstructionInventory) -> Bool)?,
  fund_inventory : (
    Int32,
    (PublicationContract, (Int64, Int64, Int64)) -> Result[Bool, E],
  )?,
  original_request_cid : String?,
  original_request : PublicationContract?,
) -> Result[PublicationCommitPreparation, StoredPublicationReadIssue[E]] {
  if max_contracts < 8 ||
    max_total_bytes <= 0 ||
    max_wire_bytes <= 0 ||
    max_nodes <= 0 ||
    max_depth <= 0 ||
    max_workspace <= 0 {
    return Err(Bounds)
  }
  let projected = match project_publication_index_audit(index) {
    Ok(value) => value
    Err(_) => return Err(References)
  }
  if (
      projected.durable_result_binding_cids.is_empty() && effect_preview is None
    ) ||
    projected.namespace_id != namespace_id ||
    projected.authority_scope_cid != authority_scope_cid ||
    projected.run_definition_cid != definition_cid ||
    (
      original_request_cid is Some(cid) &&
      projected.publication_request_cid != cid
    ) ||
    projected.durable_result_binding_cids.length() > max_contracts {
    return Err(References)
  }
  let retained : Map[String, PublicationContract] = Map([])
  let stored_index = match
    admit_stored_contract_original(
      "public_index_entry", index_wire, index, index_wire, max_wire_bytes, max_nodes,
      max_depth,
    ) {
    Ok(original) => original
    Err(issue) => return Err(Contract(issue))
  }
  retained[index.identity] = stored_index
  let mut used = index_bytes
  if original_request is Some(request) {
    guard publication_contract_wire_usage(request)
      is Some((bytes, nodes, depth)) &&
      bytes <= max_wire_bytes &&
      bytes <= max_total_bytes - used &&
      nodes <= max_nodes &&
      depth <= max_depth else {
      return Err(Bounds)
    }
    retained[request.identity] = request
    used += bytes
  }
  let mut chain_wire_bytes = max_wire_bytes
  let mut chain_nodes = max_nodes
  let mut contract_limit = max_contracts
  fn admit_original(
    name : String,
    cid : String,
    observed : Result[Bytes?, E],
    funded_capture : Bool,
  ) -> Result[Unit, StoredPublicationReadIssue[E]] {
    let body = match observed {
      Ok(Some(body)) => body
      Ok(None) => return Err(Missing(cid))
      Err(issue) => return Err(Read(issue))
    }
    let bytes = body.length()
    let capture = if funded_capture { fund_capture } else { None }
    let byte_limit = match capture {
      Some((limit, _)) => limit
      None => max_total_bytes - used
    }
    if bytes > byte_limit || (!funded_capture && bytes > max_wire_bytes) {
      return Err(Bounds)
    }
    // Each JSON value consumes at least one byte. The physical Read funds
    // this body before copying within the remaining graph extent.
    let wire_bound = if funded_capture {
      Int32::max(max_wire_bytes, bytes)
    } else {
      max_wire_bytes
    }
    let wire = @utf8.decode(body) catch { _ => return Err(References) }
    let node_bound = match capture {
      Some((_, reserve)) => {
        guard preflight_stored_capture(wire, bytes, bytes, max_depth)
          is Some((shape, largest_object)) &&
          stored_capture_capacity(
            { ..shape, input_bytes: bytes, },
            largest_object,
            wire_bound,
          )
          is Some(capacity) &&
          reserve(capacity.for_reservation()) else {
          return Err(Bounds)
        }
        shape.node_upper
      }
      None =>
        if funded_capture {
          Int32::max(max_nodes, bytes)
        } else {
          max_nodes
        }
    }
    let original = match
      admit_stored_publication_contract(
        name, cid, wire, wire_bound, node_bound, max_depth,
      ) {
      Ok(Some(value)) => value
      Ok(None) => return Err(References)
      Err(issue) => return Err(Contract(issue))
    }
    if funded_capture {
      guard publication_contract_wire_usage(original) is Some((bytes, nodes, _)) else {
        return Err(References)
      }
      chain_wire_bytes = Int32::max(max_wire_bytes, bytes)
      chain_nodes = Int32::max(max_nodes, nodes)
    }
    retained[cid] = original
    if capture is None {
      used += bytes
    }
    Ok(())
  }
  // Every target in a group comes from the already-admitted preceding phase.
  // Only immutable canonical bodies are retained between phases.
  fn load_group(
    targets : Array[(String, String)],
  ) -> Result[Array[PublicationContract], StoredPublicationReadIssue[E]] {
    let mut next = 0
    while next < targets.length() {
      let pending : Array[(String, String)] = []
      while next < targets.length() && pending.length() < 8 {
        let (name, cid) = targets[next]
        next += 1
        if retained.get(cid) is Some(original) {
          if original.name != name {
            return Err(References)
          }
          continue
        }
        if pending.iter().find_first(target => target.1 == cid)
          is Some(original) {
          if original.0 != name {
            return Err(References)
          }
          continue
        }
        if retained.length() + pending.length() >= contract_limit ||
          !valid_contract_cid(cid) {
          return Err(Bounds)
        }
        pending.push((name, cid))
      }
      if pending.is_empty() {
        continue
      }
      match read_group {
        Some(read_group) => {
          let mut admitted = 0
          while admitted < pending.length() {
            let keys = []
            for ordinal in admitted..<pending.length() {
              keys.push(pending[ordinal].1)
            }
            let observed = match read_group(keys) {
              Err(issue) => return Err(Read(issue))
              Ok(rows) if !rows.is_empty() && rows.length() <= keys.length() =>
                rows
              Ok(_) => return Err(References)
            }
            match current() {
              Err(issue) => return Err(Read(issue))
              Ok(_) => ()
            }
            for ordinal, row in observed {
              let (name, cid) = pending[admitted + ordinal]
              match admit_original(name, cid, row, false) {
                Err(issue) => return Err(issue)
                Ok(_) => ()
              }
            }
            admitted += observed.length()
          }
        }
        None =>
          for (name, cid) in pending {
            let selected = if name == "captured_run" {
              read_captured_run
            } else {
              None
            }
            let observed = match selected {
              Some(read_capture) => {
                let maximum = match fund_capture {
                  Some((limit, _)) => limit
                  None => max_total_bytes - used
                }
                read_capture(cid, maximum)
              }
              None => read(cid)
            }
            if observed is Ok(Some(_)) {
              match current() {
                Err(issue) => return Err(Read(issue))
                Ok(_) => ()
              }
            }
            match admit_original(name, cid, observed, selected is Some(_)) {
              Err(issue) => return Err(issue)
              Ok(_) => ()
            }
          }
      }
    }
    Ok(targets.map(target => retained.get(target.1).unwrap()))
  }
  let (receipt_cid, captured_cid) = match
    public_index_run_observation_cids(index) {
    Ok(value) => value
    Err(_) => return Err(References)
  }
  let root_names = [
    ("run_definition", definition_cid),
    ("run_invocation", projected.invocation_cid),
    ("result_manifest", projected.result_manifest_cid),
    ("publication_request", projected.publication_request_cid),
    ("publication_attempt", projected.publication_attempt_cid),
    ("run_receipt", receipt_cid),
    ("captured_run", captured_cid),
  ]
  let mut funded_results = None
  let count = projected.durable_result_binding_cids.length()
  if fund_inventory is Some((default_results, reserve)) &&
    count > default_results {
    let originals = match load_group(root_names) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let manifest = originals[2]
    let request = originals[3]
    guard validate_public_read_root(index, manifest) is Ok(_) &&
      contract_string(request, "namespace_id") == Some(namespace_id) &&
      contract_string(request, "authority_scope_cid") ==
      Some(authority_scope_cid) &&
      contract_string(request, "run_definition_cid") == Some(definition_cid) &&
      check_receipt_manifest_reference(originals[5].value, manifest) is Ok(_) &&
      @json.object_field(manifest.value, "results") is Some(results) &&
      @json.object_field_count(results) == Some(count) &&
      @json.object_field(request.value, "inventory")
      is Some(@json.Array(inventory)) &&
      @json.array_count(inventory) == count else {
      return Err(References)
    }
    let n = count.to_int64()
    // The index and seven roots precede six roles per admitted Result:
    // binding, Definition, Artifact, ordering, retention and derivation.
    let slots = 8L + 6L * n
    guard slots <= 2147483647L &&
      @shape.collection_construction_extent({
        // Each role contributes one target pair and one retained reference.
        // Also hold the projected names, the six checked inventories, and the
        // availability observations during the same Read.
        records: 7L * n,
        record_references: 13L * n,
        record_words: n,
        reference_arrays: 18L,
        reference_items: 23L * n,
        scalar_arrays: 0L,
        scalar_items: 0L,
        maps: 1L,
        map_entries: slots,
      })
      is Some(extent) else {
      return Err(Bounds)
    }
    match
      reserve(
        request,
        (extent.record_headers, extent.reference_slots, extent.scalar_words),
      ) {
      Err(issue) => return Err(Read(issue))
      Ok(false) => return Err(Bounds)
      Ok(true) => ()
    }
    contract_limit = slots.to_int()
    funded_results = Some(count)
  }
  for cid in projected.durable_result_binding_cids {
    root_names.push(("durable_result_binding", cid))
  }
  let roots = match load_group(root_names) {
    Ok(roots) => roots
    Err(issue) => return Err(issue)
  }
  let manifest = roots[2]
  let names = match manifest_result_names(manifest) {
    Ok(value) if value.length() <= max_contracts => value
    _ => return Err(Bounds)
  }
  let result_targets = []
  for name in names {
    guard result_read_definition_cid(manifest, name) is Ok(definition_cid) &&
      manifest_result_artifact_cid(manifest, name) is Some(artifact_cid) else {
      return Err(References)
    }
    result_targets.push(("result_definition", definition_cid))
    result_targets.push(("result_artifact", artifact_cid))
  }
  let results = match load_group(result_targets) {
    Ok(results) => results
    Err(issue) => return Err(issue)
  }
  let definitions = []
  let artifacts = []
  let result_evidence = []
  for i in 0..<names.length() {
    let artifact = results[2 * i + 1]
    guard contract_string(artifact, "ordering_evidence_cid") is Some(ordering) &&
      contract_string(artifact, "effective_retention_policy_cid")
      is Some(retention) else {
      return Err(References)
    }
    definitions.push(results[2 * i])
    artifacts.push(artifact)
    result_evidence.push(("ordering_evidence", ordering))
    result_evidence.push(("result_retention_policy", retention))
  }
  let evidence = match load_group(result_evidence) {
    Ok(evidence) => evidence
    Err(issue) => return Err(issue)
  }
  let orderings = []
  let retentions : Array[PublicationContract] = []
  let derivation_targets = []
  for i in 0..<names.length() {
    let ordering = evidence[2 * i]
    let retention = evidence[2 * i + 1]
    guard ordering_derivation_cid(ordering) is Some(derivation_cid) else {
      return Err(References)
    }
    orderings.push(ordering)
    if !retentions.any(original => original.identity == retention.identity) {
      retentions.push(retention)
    }
    derivation_targets.push(("derivation_evidence", derivation_cid))
  }
  let derivations = match load_group(derivation_targets) {
    Ok(derivations) => derivations
    Err(issue) => return Err(issue)
  }
  let bindings = []
  for i in 7..<roots.length() {
    bindings.push(roots[i])
  }
  match current() {
    Err(issue) => return Err(Read(issue))
    Ok(_) => ()
  }
  if effect_preview is Some(preview) &&
    !stored_file_effect_computation_matches(
      roots[5],
      roots[6],
      roots[0],
      roots[1],
      preview,
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) {
    return Err(References)
  }
  let preparation = start_effect_free_publication_commit_check(
    roots[0],
    roots[1],
    definitions,
    artifacts,
    derivations,
    orderings,
    retentions,
    bindings,
    manifest,
    roots[5],
    roots[6],
    roots[3],
    roots[4],
    stored_index,
    chain_wire_bytes,
    chain_nodes,
    max_depth,
    max_workspace,
  )
  // All six inventories were created here and never exposed as mutable arrays.
  // The first complete validation is still required before a read view exists.
  let inputs = preparation.inputs.unwrap()
  preparation.inputs = Some({ ..inputs, origin: StoredInputs(funded_results), })
  if effect_preview is Some(_) {
    preparation.checked_effectful_receipt = Some(roots[5])
    preparation.live += 1
    preparation.peak = Int32::max(preparation.peak, preparation.live)
  }
  Ok(preparation)
}

///|
/// Resolve the actual public-index key and stored contract bodies through one
/// trusted same-snapshot namespace reader. None is a confirmed absent index,
/// not a missing Run or proof of nonexecution. The caller authenticates the
/// retained Run and current scope first; this function cannot mint either.
/// The optional group port supplies a nonempty ordered prefix in that same
/// snapshot. Core admits those exact dependencies before requesting the rest.
/// In point mode the same physical Read can fund the Index-selected Capture
/// before copying it within the remaining graph bound.
pub fn[E] read_stored_effect_free_publication(
  namespace_id : String,
  authority_scope_cid : String,
  definition_cid : String,
  read : (String, String) -> Result[Bytes?, E],
  current : () -> Result[Unit, E],
  max_contracts : Int32,
  max_total_bytes : Int32,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_workspace : Int32,
  read_group~ : ((Array[String]) -> Result[Array[Result[Bytes?, E]], E])? = None,
  read_captured_run~ : ((String, Int32) -> Result[Bytes?, E])? = None,
  fund_capture~ : (Int32, (EffectPreviewIdentityConstructionInventory) -> Bool)? = None,
  fund_inventory~ : (
    Int32,
    (PublicationContract, (Int64, Int64, Int64)) -> Result[Bool, E],
  )? = None,
) -> Result[PublicationCommitPreparation?, StoredPublicationReadIssue[E]] {
  read_stored_publication(
    namespace_id,
    authority_scope_cid,
    definition_cid,
    read,
    current,
    max_contracts,
    max_total_bytes,
    max_wire_bytes,
    max_nodes,
    max_depth,
    max_workspace,
    None,
    read_group,
    read_captured_run,
    fund_capture,
    fund_inventory,
  )
}

///|
/// The trusted read owner first checks the completed journal and same Store.
/// Re-admit the index's actual final Receipt, captured computation and result
/// chain without reopening the private Preview or reissuing an operation.
pub fn[E] read_stored_effect_publication(
  namespace_id : String,
  authority_scope_cid : String,
  definition_cid : String,
  read : (String, String) -> Result[Bytes?, E],
  current : () -> Result[Unit, E],
  max_contracts : Int32,
  max_total_bytes : Int32,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_workspace : Int32,
  completed_preview : String,
  read_group~ : ((Array[String]) -> Result[Array[Result[Bytes?, E]], E])? = None,
) -> Result[PublicationCommitPreparation?, StoredPublicationReadIssue[E]] {
  if !valid_contract_cid(completed_preview) {
    return Err(References)
  }
  read_stored_publication(
    namespace_id,
    authority_scope_cid,
    definition_cid,
    read,
    current,
    max_contracts,
    max_total_bytes,
    max_wire_bytes,
    max_nodes,
    max_depth,
    max_workspace,
    Some(completed_preview),
    read_group,
    None,
    None,
    None,
  )
}

///|
fn[E] read_stored_publication(
  namespace_id : String,
  authority_scope_cid : String,
  definition_cid : String,
  read : (String, String) -> Result[Bytes?, E],
  current : () -> Result[Unit, E],
  max_contracts : Int32,
  max_total_bytes : Int32,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_workspace : Int32,
  effect_preview : String?,
  read_group : ((Array[String]) -> Result[Array[Result[Bytes?, E]], E])?,
  read_captured_run : ((String, Int32) -> Result[Bytes?, E])?,
  fund_capture : (Int32, (EffectPreviewIdentityConstructionInventory) -> Bool)?,
  fund_inventory : (
    Int32,
    (PublicationContract, (Int64, Int64, Int64)) -> Result[Bool, E],
  )?,
) -> Result[PublicationCommitPreparation?, StoredPublicationReadIssue[E]] {
  if max_contracts < 8 ||
    max_total_bytes <= PUBLICATION_STORE_CONTRACT_POINTER_BYTES ||
    max_wire_bytes <= 0 ||
    max_nodes <= 0 ||
    max_depth <= 0 ||
    max_workspace <= 0 {
    return Err(Bounds)
  }
  let key = match
    publication_index_scope_storage_key(
      namespace_id, authority_scope_cid, definition_cid, max_wire_bytes, max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(_) => return Err(References)
  }
  match current() {
    Err(issue) => return Err(Read(issue))
    Ok(_) => ()
  }
  let selected = match read(PUBLICATION_STORE_INDEX_NAMESPACE, key) {
    Ok(value) => value
    Err(issue) => return Err(Read(issue))
  }
  match current() {
    Err(issue) => return Err(Read(issue))
    Ok(_) => ()
  }
  guard selected is Some(bytes) else { return Ok(None) }
  guard admit_publication_store_contract_pointer(bytes) is Some(cid) else {
    return Err(References)
  }
  read_stored_publication_from_index(
    cid,
    namespace_id,
    authority_scope_cid,
    definition_cid,
    read,
    current,
    max_contracts,
    max_total_bytes - bytes.length(),
    { wire_bytes: max_wire_bytes, nodes: max_nodes, depth: max_depth, },
    max_workspace,
    effect_preview,
    read_group,
    read_captured_run,
    fund_capture,
    fund_inventory,
    None,
    None,
  ).map(owner => Some(owner))
}

///|
/// Read the head's original request before admitting it against the saved Run.
/// The same admitted contract can seed the subsequent audit load.
pub fn[E] read_committed_publication_request(
  head : CommittedPublicationHead,
  read : (String, String) -> Result[Bytes?, E],
  limits : CommittedPublicationLimits,
) -> Result[PublicationContract, StoredPublicationReadIssue[E]] {
  read_committed_publication_contract(
    "publication_request",
    head.request_cid,
    read,
    limits,
  )
}

///|
pub fn[E] read_committed_publication_contract(
  contract_name : String,
  key : String,
  read : (String, String) -> Result[Bytes?, E],
  limits : CommittedPublicationLimits,
) -> Result[PublicationContract, StoredPublicationReadIssue[E]] {
  let body = match read(PUBLICATION_STORE_CONTRACT_NAMESPACE, key) {
    Ok(Some(body)) => body
    Ok(None) => return Err(Missing(key))
    Err(issue) => return Err(Read(issue))
  }
  let wire = @utf8.decode(body) catch { _ => return Err(References) }
  match
    admit_stored_publication_contract(
      contract_name,
      key,
      wire,
      limits.wire_bytes,
      limits.nodes,
      limits.depth,
    ) {
    Ok(Some(request)) => Ok(request)
    Ok(None) => Err(References)
    Err(issue) => Err(Contract(issue))
  }
}

///|
pub fn[E] map_stored_committed_result_issue(
  issue : StoredPublicationReadIssue[E],
  invalid : (CommittedPublicationIssue) -> E,
) -> E {
  match issue {
    Read(cause) => cause
    Bounds => invalid(CommittedPublicationBounds)
    Contract(_) => invalid(CommittedPublicationWire)
    Missing(_) | References => invalid(CommittedPublicationOriginal)
  }
}

///|
/// The exact selected result and the original contracts used by its caller.
pub(all) struct StoredCommittedResult {
  public_index_entry : PublicationContract
  result_manifest : PublicationContract
  retention : PublicationContract
  binding : PublicationContract
  read : CommittedResultRead
}

///|
pub fn[E] read_stored_committed_result(
  head : CommittedPublicationHead,
  result_name : String,
  body : Bytes,
  read : (String, String) -> Result[Bytes?, E],
  limits : CommittedPublicationLimits,
  invalid : (CommittedPublicationIssue) -> E,
) -> Result[StoredCommittedResult, E] {
  decode_committed_result_record(body, limits)
  .map_err(invalid)
  .bind(record => {
    confirm_committed_result_record(
      head, result_name, record, body, read, limits,
    ).map_err(issue => map_stored_committed_result_issue(issue, invalid))
  })
}

///|
/// Validate and select the exact row within the borrowed Store Read.
pub fn[E] select_stored_committed_result(
  head : CommittedPublicationHead,
  request : PublicationRequestContext,
  context_cid : String,
  result_name : String,
  body : Bytes,
  read : (String, String) -> Result[Bytes?, E],
  read_schema : (String) -> Result[Bytes?, E],
  limits : CommittedPublicationLimits,
  invalid : (CommittedPublicationIssue) -> E,
) -> Result[CommittedResultSelection, E] {
  decode_committed_result_record(body, limits)
  .map_err(invalid)
  .bind(record => {
    confirm_committed_result_record(
      head, result_name, record, body, read, limits,
    )
    .map_err(issue => map_stored_committed_result_issue(issue, invalid))
    .bind(_ => {
      read_schema(record.schema_cid()).bind(schema => {
        head
        .select_result(
          request, context_cid, result_name, record, schema, limits,
        )
        .map_err(invalid)
      })
    })
  })
}

///|
fn[E] read_committed_result_root(
  head : CommittedPublicationHead,
  read : (String, String) -> Result[Bytes?, E],
  limits : CommittedPublicationLimits,
) -> Result[
  (PublicationContract, PublicationContract, PublicIndexRead),
  StoredPublicationReadIssue[E],
] {
  let root = head.root
  read_committed_publication_contract(
    "public_index_entry",
    root.index_cid,
    read,
    limits,
  ).bind(index => {
    read_committed_publication_contract(
      "result_manifest",
      root.manifest_cid,
      read,
      limits,
    ).bind(manifest => {
      guard project_public_index_read(index) is Ok(projected) &&
        validate_public_read_root(index, manifest) is Ok(_) &&
        projected.namespace_id == root.namespace_id &&
        projected.authority_scope_cid == root.authority_scope_cid &&
        projected.run_definition_cid == root.run_definition_cid &&
        projected.invocation_cid == root.invocation_cid &&
        projected.publication_request_cid == head.request_cid &&
        projected.publication_attempt_cid == head.attempt_cid &&
        contract_string(index, "committed_at") == Some(head.committed_at) &&
        public_index_run_observation_cids(index) is Ok((receipt, capture)) &&
        receipt == head.receipt_cid &&
        capture == head.capture_cid &&
        projected.durable_result_binding_cids.length() == head.result_count else {
        return Err(References)
      }
      Ok((index, manifest, projected))
    })
  })
}

///|
/// Enumerate only the results declared by the original published head.
/// Callers still have to admit each selected Result and its physical owner.
pub fn[E] read_committed_publication_result_names(
  head : CommittedPublicationHead,
  read : (String, String) -> Result[Bytes?, E],
  limits : CommittedPublicationLimits,
) -> Result[Array[String], StoredPublicationReadIssue[E]] {
  read_committed_result_root(head, read, limits).bind(original => {
    guard manifest_result_names(original.1) is Ok(names) &&
      names.length() == head.result_count else {
      return Err(References)
    }
    Ok(names)
  })
}

///|
/// Rebuild only the selected projection from its canonical originals. The
/// complete graph is still checked on publication, import and explicit audit.
fn[E] confirm_committed_result_record(
  head : CommittedPublicationHead,
  result_name : String,
  record : CommittedResultRecord,
  body : Bytes,
  read : (String, String) -> Result[Bytes?, E],
  limits : CommittedPublicationLimits,
) -> Result[StoredCommittedResult, StoredPublicationReadIssue[E]] {
  let root = head.root
  let result = record.result
  if result.result_name != result_name || record.root != root {
    return Err(References)
  }
  fn contract(name, cid) {
    read_committed_publication_contract(name, cid, read, limits)
  }
  fn contracts(
    targets : Array[(String, String)],
  ) -> Result[Array[PublicationContract], StoredPublicationReadIssue[E]] {
    let originals : Array[PublicationContract] = []
    for (name, cid) in targets {
      match contract(name, cid) {
        Ok(value) => originals.push(value)
        Err(issue) => return Err(issue)
      }
    }
    Ok(originals)
  }
  let (index, manifest, projected) = match
    read_committed_result_root(head, read, limits) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard projected.durable_result_binding_cids.contains(
      result.durable_result_binding_cid,
    ) &&
    manifest_result_artifact_cid(manifest, result_name) ==
    Some(result.result_artifact_cid) &&
    result_read_definition_cid(manifest, result_name) ==
    Ok(result.result_definition_cid) else {
    return Err(References)
  }
  let selected = match
    contracts([
      ("result_definition", result.result_definition_cid),
      ("result_artifact", result.result_artifact_cid),
      ("durable_result_binding", result.durable_result_binding_cid),
    ]) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let definition = selected[0]
  let artifact = selected[1]
  let binding = selected[2]
  guard contract_string(binding, "result_definition_cid") ==
    Some(definition.identity) &&
    contract_string(artifact, "ordering_evidence_cid") is Some(ordering_cid) &&
    contract_string(artifact, "effective_retention_policy_cid")
    is Some(retention_cid) else {
    return Err(References)
  }
  let evidence = match
    contracts([
      ("result_retention_policy", retention_cid),
      ("ordering_evidence", ordering_cid),
    ]) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let retention = evidence[0]
  let ordering = evidence[1]
  guard ordering_derivation_cid(ordering) is Some(derivation) else {
    return Err(References)
  }
  contract("derivation_evidence", derivation).bind(witness => {
    guard validate_result_occurrence_ordering_evidence(
        definition,
        witness,
        ordering,
        result.logical_result_cid,
        result.result_schema_cid,
        result.effective_data_policy_cid,
      )
      is Ok(order) &&
      validate_result_artifact_evidence(definition, artifact, order, retention)
      is Ok(_) else {
      return Err(References)
    }
    guard prepare_committed_result_record(
        head, definition, artifact, binding, retention,
      ).bind(expected => expected.encode(limits))
      is Ok(expected) &&
      expected == body else {
      return Err(References)
    }
    Ok({
      public_index_entry: index,
      result_manifest: manifest,
      retention,
      binding,
      read: result,
    })
  })
}

///|
/// Classify an absent projection after authorization and metadata retention
/// have been checked in the original Read. An admitted Manifest proves only
/// the absence of the requested name. It cannot reconstruct a missing row.
pub fn[E] confirm_undeclared_committed_result(
  head : CommittedPublicationHead,
  result_name : String,
  read : (String, String) -> Result[Bytes?, E],
  limits : CommittedPublicationLimits,
) -> Result[Unit, StoredPublicationReadIssue[E]] {
  let root = head.root
  read_committed_publication_contract(
    "result_manifest",
    root.manifest_cid,
    read,
    limits,
  ).bind(manifest => {
    guard contract_string(manifest, "run_definition_cid") ==
      Some(root.run_definition_cid) &&
      contract_string(manifest, "invocation_cid") == Some(root.invocation_cid) &&
      @json.object_field(manifest.value, "results") is Some(results) &&
      @json.object_field(results, result_name) is None else {
      return Err(References)
    }
    Ok(())
  })
}

///|
/// Re-admit a publication from the head observed in the original Store Read.
/// This reads its audit contracts without following an old index pointer.
pub fn[E] read_committed_publication(
  head : CommittedPublicationHead,
  head_bytes : Int32,
  scope : PublicationRequestContext,
  read : (String, String) -> Result[Bytes?, E],
  current : () -> Result[Unit, E],
  max_contracts : Int32,
  max_total_bytes : Int32,
  limits : CommittedPublicationLimits,
  max_workspace : Int32,
  effect_preview~ : String? = None,
  read_group~ : ((Array[String]) -> Result[Array[Result[Bytes?, E]], E])? = None,
  read_captured_run~ : ((String, Int32) -> Result[Bytes?, E])? = None,
  fund_capture~ : (Int32, (EffectPreviewIdentityConstructionInventory) -> Bool)? = None,
  fund_inventory~ : (
    Int32,
    (PublicationContract, (Int64, Int64, Int64)) -> Result[Bool, E],
  )? = None,
  original_request~ : PublicationContract? = None,
) -> Result[PublicationCommitPreparation, StoredPublicationReadIssue[E]] {
  let root = head.root
  if head.request_cid != scope.publication_request_cid ||
    root.namespace_id != scope.namespace_id ||
    root.authority_scope_cid != scope.authority_scope_cid ||
    root.run_definition_cid != scope.run_definition_cid ||
    (effect_preview is Some(cid) && !valid_contract_cid(cid)) ||
    (!head.has_results() && effect_preview is None) ||
    (
      original_request is Some(request) &&
      project_publication_request_context(request) != Ok(scope)
    ) {
    return Err(References)
  }
  if head_bytes <= 0 ||
    head_bytes > limits.wire_bytes ||
    head_bytes >= max_total_bytes {
    return Err(Bounds)
  }
  match current() {
    Err(issue) => return Err(Read(issue))
    Ok(_) => ()
  }
  read_stored_publication_from_index(
    root.index_cid,
    scope.namespace_id,
    scope.authority_scope_cid,
    scope.run_definition_cid,
    read,
    current,
    max_contracts,
    max_total_bytes - head_bytes,
    limits,
    max_workspace,
    effect_preview,
    read_group,
    read_captured_run,
    fund_capture,
    fund_inventory,
    Some(head.request_cid),
    original_request,
  ).bind(owner => {
    if head.has_results() {
      return Ok(owner)
    }
    guard owner.inputs is Some(inputs) &&
      owner.checked_effectful_receipt is Some(receipt) &&
      inputs.bindings.is_empty() &&
      inputs.computation.definitions.is_empty() &&
      inputs.computation.invocation.identity == root.invocation_cid &&
      inputs.computation.manifest.identity == root.manifest_cid &&
      receipt.identity == head.receipt_cid &&
      inputs.computation.captured_run.identity == head.capture_cid &&
      inputs.attempt.identity == head.attempt_cid &&
      public_index_committed_at(inputs.index_entry) == Some(head.committed_at) else {
      owner.cancel()
      return Err(References)
    }
    Ok(owner)
  })
}

///|
fn[E] read_stored_publication_from_index(
  cid : String,
  namespace_id : String,
  authority_scope_cid : String,
  definition_cid : String,
  read : (String, String) -> Result[Bytes?, E],
  current : () -> Result[Unit, E],
  max_contracts : Int32,
  max_total_bytes : Int32,
  limits : CommittedPublicationLimits,
  max_workspace : Int32,
  effect_preview : String?,
  read_group : ((Array[String]) -> Result[Array[Result[Bytes?, E]], E])?,
  read_captured_run : ((String, Int32) -> Result[Bytes?, E])?,
  fund_capture : (Int32, (EffectPreviewIdentityConstructionInventory) -> Bool)?,
  fund_inventory : (
    Int32,
    (PublicationContract, (Int64, Int64, Int64)) -> Result[Bool, E],
  )?,
  original_request_cid : String?,
  original_request : PublicationContract?,
) -> Result[PublicationCommitPreparation, StoredPublicationReadIssue[E]] {
  let { wire_bytes: max_wire_bytes, nodes: max_nodes, depth: max_depth, } = limits
  // Read the selected body's actual namespace once. The loader uses that same
  // immutable body at its index dependency, without another physical query.
  let index_bytes = match read(PUBLICATION_STORE_CONTRACT_NAMESPACE, cid) {
    Ok(Some(value)) => value
    Ok(None) => return Err(Missing(cid))
    Err(issue) => return Err(Read(issue))
  }
  match current() {
    Err(issue) => return Err(Read(issue))
    Ok(_) => ()
  }
  if index_bytes.length() > max_wire_bytes ||
    index_bytes.length() > max_total_bytes {
    return Err(Bounds)
  }
  let index_wire = @utf8.decode(index_bytes) catch {
    _ => return Err(References)
  }
  let index = match
    admit_publication_contract(
      "public_index_entry", index_wire, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Contract(issue))
  }
  if index.identity != cid {
    return Err(References)
  }
  load_stored_publication(
    index,
    index_wire,
    index_bytes.length(),
    namespace_id,
    authority_scope_cid,
    definition_cid,
    wanted => read(PUBLICATION_STORE_CONTRACT_NAMESPACE, wanted),
    read_group,
    current,
    max_contracts,
    max_total_bytes,
    max_wire_bytes,
    max_nodes,
    max_depth,
    max_workspace,
    effect_preview,
    read_captured_run,
    fund_capture,
    fund_inventory,
    original_request_cid,
    original_request,
  )
}

///|
/// The private loader's sole caller supplies the index it just fully admitted
/// from this exact immutable wire. Physical reads/current and raw byte charging
/// remain in the loader; this carries no observation or permission result.
fn admit_stored_contract_original(
  name : String,
  wire : String,
  index : PublicationContract,
  index_wire : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[PublicationContract, PublicationContractIssue] {
  if name == "public_index_entry" &&
    index.name == name &&
    wire == index_wire &&
    publication_contract_check_limits(
      index, max_wire_bytes, max_nodes, max_depth,
    )
    is Ok(_) {
    return Ok(index)
  }
  admit_publication_contract(name, wire, max_wire_bytes, max_nodes, max_depth)
}

///|
fn stored_file_effect_computation_matches(
  receipt : PublicationContract,
  capture : PublicationContract,
  definition : PublicationContract,
  invocation : PublicationContract,
  preview : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Bool {
  guard saved_file_final_receipt_matches(receipt, preview, capture.identity) &&
    capture.name == "captured_run" &&
    evidence_string(receipt.value, "compiled_plan_cid") ==
    contract_string(definition, "compiled_plan_cid") &&
    evidence_string(receipt.value, "invocation_cid") ==
    Some(invocation.identity) &&
    evidence_object(capture.value, "effect_context") is Ok(context) &&
    publication_contract_wire_usage(capture)
    is Some((capture_bytes, capture_nodes, capture_depth)) &&
    evidence_identity_valid(
      context, "effect_context_cid", capture_bytes, capture_nodes, capture_depth,
    ) &&
    evidence_object(capture.value, "receipt") is Ok(original) &&
    @json.object_without_field(original, "receipt_identity_cid") is Some(before) &&
    @json.object_without_field(receipt.value, "receipt_identity_cid")
    is Some(final_body) &&
    @json.object_without_field(final_body, "effect_preview_cid")
    is Some(final_body) &&
    @json.object_without_field(final_body, "effect_set_apply_receipt_cid")
    is Some(final_body) &&
    @json.object_without_field(final_body, "captured_run_cid") is Some(after) else {
    return false
  }
  evidence_value_equal(before, after, max_bytes, max_nodes, max_depth)
}

///|
pub fn PublicationCommitPreparation::is_stored_effectful_read(
  self : PublicationCommitPreparation,
  view : PublicationCommitReadView,
) -> Bool {
  self.read_view_inputs(view)
  is Ok({ origin: StoredInputs(_), computation, .. }) &&
  self.checked_effectful_receipt is Some(receipt) &&
  physical_equal(receipt, computation.receipt)
}
