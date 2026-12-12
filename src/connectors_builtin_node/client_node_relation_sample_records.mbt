///|
/// Both the retained Run and the Sample start are selected inside the
/// caller's authorized Journal Read.
#export_name("clientReadNodeCombinedRelationSampleStart")
pub fn client_read_node_combined_relation_sample_start(
  rows : @node_journal.ReadRows,
  saved : @publication_host.ClientLocalSavedRunOriginal,
  include_lookup_expiry : Bool,
  current : () -> Bool,
  fund : (Int64) -> Bool,
) -> Result[@publication_host.ClientRelationSampleStartFacts, String] {
  guard current() else { return Err("ClientRelationSampleDenied") }
  let records = client_bind_node_publication_read(
    rows.record_reader(),
    fund,
    None,
  )
  let original = @publication_host.read_client_relation_sample_start(
    saved,
    (namespace_name, key, limit) => {
      records
      .point(namespace_name, key, limit)
      .map_err(issue => {
        match issue {
          ReadRefused(@node_sqlite.PointUnfunded) =>
            "ClientRelationSampleCapacity"
          _ => "ClientRelationSampleOriginalChanged"
        }
      })
    },
    "ClientRelationSampleOriginalChanged",
    include_lookup_expiry,
  )
  if current() {
    original
  } else {
    Err("ClientRelationSampleDenied")
  }
}

///|
/// Observe the exact named Sample under the same retained Run.
#export_name("clientObserveNodeCombinedRelationSample")
pub fn client_observe_node_combined_relation_sample(
  rows : @node_journal.ReadRows,
  saved : @publication_host.ClientLocalSavedRunOriginal,
  sample_ref_cid : String,
  current : () -> Bool,
  fund : (Int64) -> Bool,
) -> Result[@node_journal.NodeRelationSampleOriginal?, String] {
  guard current() else { return Err("ClientRelationSampleDenied") }
  let (run_row, run) = saved.run()
  let original = rows
    .observe_relation_sample(
      run_row.key,
      @publication.publication_contract_identity(run.definition),
      sample_ref_cid,
      fund,
    )
    .map_err(node_relation_sample_point_issue)
  if current() {
    original
  } else {
    Err("ClientRelationSampleDenied")
  }
}

///|
/// Return only the first two original candidates for the selected port.
/// Their reference preimages still have to match the retained Map selection.
#export_name("clientObserveNodeCombinedRelationSamplesForPort")
pub fn client_observe_node_combined_relation_samples_for_port(
  rows : @node_journal.ReadRows,
  saved : @publication_host.ClientLocalSavedRunOriginal,
  output_port_id : String,
  current : () -> Bool,
  fund : (Int64) -> Bool,
) -> Result[FixedArray[@node_journal.NodeRelationSampleOriginal], String] {
  guard current() else { return Err("ClientRelationSampleDenied") }
  let (run_row, run) = saved.run()
  let definition = @publication.publication_contract_identity(run.definition)
  let keys = rows
    .record_reader()
    .relation_sample_keys_for_port(run_row.key, output_port_id)
  let prefix = run_row.key + "/"
  let result : Array[@node_journal.NodeRelationSampleOriginal] = []
  for key in keys {
    guard key.has_prefix(prefix) &&
      key.length() == prefix.length() + 71 &&
      current() else {
      return Err("ClientRelationSampleOriginalChanged")
    }
    let sample_cid = key[prefix.length():].to_owned()
    let observed = rows
      .observe_relation_sample(run_row.key, definition, sample_cid, fund)
      .map_err(node_relation_sample_point_issue)
    match observed {
      Ok(Some(original)) if original.header.adoption.output_port_id ==
        output_port_id => result.push(original)
      Ok(_) => return Err("ClientRelationSampleOriginalChanged")
      Err(issue) => return Err(issue)
    }
  }
  if current() {
    Ok(FixedArray::from_array(result))
  } else {
    Err("ClientRelationSampleDenied")
  }
}

///|
#export_name("clientNodeCombinedRelationSampleMetadata")
pub fn client_node_combined_relation_sample_metadata(
  selected : @node_journal.NodeRelationSampleOriginal,
) -> (String, String, String, String, Int64, Int32) {
  let { adoption, payload_bytes, .. } = selected.header
  (
    adoption.sample_ref_cid,
    adoption.source_generation_cid,
    adoption.original_capture_cid,
    adoption.emission_provenance_cid,
    adoption.expires_at,
    payload_bytes[4],
  )
}

///|
#export_name("clientNodeCombinedRelationSampleStartSelection")
pub fn client_node_combined_relation_sample_start_selection(
  selected : @publication_host.ClientRelationSampleStartFacts,
) -> (Int32, String, String, String) {
  let original = selected.original
  (
    original.start_revision,
    original.control_admission_cid,
    original.resolved_profile_cid,
    selected.compiled_plan_cid,
  )
}

///|
#export_name("clientNodeCombinedRelationSampleAdoptionWindow")
pub fn client_node_combined_relation_sample_adoption_window(
  selected : @publication_host.ClientRelationSampleStartFacts,
) -> (Bool, String?, String) {
  (
    !selected.cancellation_requested && !selected.terminal,
    selected.lookup_expires_at,
    selected.valid_until,
  )
}

///|
/// The same scoped Write supplies both read and write operations over its
/// physical loan. Keep the existing authority and exact Run throughout.
#export_name("clientInsertNodeCombinedRelationSample")
pub fn client_insert_node_combined_relation_sample(
  rows : @node_journal.WriteRows,
  saved : @publication_host.ClientLocalSavedRunOriginal,
  selection : (String, String, String, String, String, Int64),
  wires : (String, String, String, String, String, String),
  max_records : Int64,
  max_artifacts : Int32,
  current : () -> Bool,
  fund : (Int64) -> Bool,
) -> Result[Unit, String] {
  guard current() else { return Err("ClientRelationSampleDenied") }
  let (row, run) = saved.run()
  let (
    reference_cid,
    generation_cid,
    capture_cid,
    emission_cid,
    port_cid,
    expires_at,
  ) = selection
  let (receipt, generation, capture, emission, reference, relation) = wires
  let candidate : @publication_host.ClientRelationSampleAdoption = {
    run_definition_cid: @publication.publication_contract_identity(
      run.definition,
    ),
    sample_ref_cid: reference_cid,
    source_generation_cid: generation_cid,
    original_capture_cid: capture_cid,
    emission_provenance_cid: emission_cid,
    output_port_id: port_cid,
    expires_at,
    journal_receipt_ordinal: 0L,
    run_receipt_ordinal: 0L,
  }
  let payload : @publication_host.ClientRelationSamplePayload = {
    source_generation: @utf8.encode(generation),
    capture: @utf8.encode(capture),
    emission: @utf8.encode(emission),
    reference: @utf8.encode(reference),
    relation: @utf8.encode(relation),
  }
  let inserted = rows.insert_relation_sample(
    row.key,
    candidate,
    @utf8.encode(receipt),
    payload,
    max_records,
    max_artifacts.to_int64(),
    current,
    fund,
  )
  if current() {
    inserted.map_err(node_relation_sample_point_issue)
  } else {
    Err("ClientRelationSampleDenied")
  }
}

///|
#export_name("clientReadNodeCombinedRelationSampleWires")
pub fn client_read_node_combined_relation_sample_wires(
  rows : @node_journal.ReadRows,
  selected : @node_journal.NodeRelationSampleOriginal,
  observed_at : Int64,
  max_receipt_or_proof_bytes : Int32,
  max_relation_bytes : Int32,
  current : () -> Bool,
  fund : (Int64) -> Bool,
) -> Result[FixedArray[String], String] {
  guard current() else { return Err("ClientRelationSampleDenied") }
  let header = selected.header
  let live = header.adoption.expires_at > observed_at
  guard !live || header.payload_bytes[0] > 0 else {
    return Err("ClientRelationSampleInvalidOriginal")
  }
  guard header.receipt_bytes <= max_receipt_or_proof_bytes &&
    (
      !live ||
      (
        header.payload_bytes[:4]
        .iter()
        .all(bytes => bytes <= max_receipt_or_proof_bytes) &&
        header.payload_bytes[4] <= max_relation_bytes
      )
    ) else {
    return Err("ClientRelationSampleCapacity")
  }
  let wires = match
    rows
    .read_relation_sample_wires(selected, live, fund)
    .map_err(node_relation_sample_point_issue) {
    Ok(wires) => wires
    Err(issue) => return Err(issue)
  }
  let result = Array(capacity=if live { 6 } else { 1 })
  let mut length = header.receipt_bytes
  let mut offset = 0
  for index in 0..<(if live { 6 } else { 1 }) {
    let original = @utf8.decode(wires[offset:offset + length]) catch {
      _ => return Err("ClientRelationSampleInvalidOriginal")
    }
    result.push(original)
    offset += length
    if index < 5 {
      length = header.payload_bytes[index]
    }
  }
  if current() {
    Ok(FixedArray::from_array(result))
  } else {
    Err("ClientRelationSampleDenied")
  }
}

///|
fn node_relation_sample_point_issue(
  issue : @node_sqlite.SqlitePointIssue,
) -> String {
  match issue {
    @node_sqlite.PointUnfunded => "ClientRelationSampleCapacity"
    @node_sqlite.PointHeaderInvalid | @node_sqlite.PointChanged =>
      "ClientRelationSampleOriginalChanged"
  }
}
