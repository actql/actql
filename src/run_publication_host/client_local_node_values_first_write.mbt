///|
/// The first internal acceptance owns Preparing, the Run and both Saved locators.
/// The public Submission owner still holds Preparing after this Write.
struct ClientLocalNodeValuesFirstWrite {
  original : ClientLocalNodeValuesAdmission
  publication : ClientLocalNodeValuesPublicationBinding
  account : ClientLocalNodePolicyAccount
  policy_digest : Bytes
  model_retention : @publication.PublicationContract?
  issued : ClientJournalPhysicalRow
  run : ClientRunJournalAppend
  locator : ClientJournalPhysicalMutation
  by_id : ClientJournalPhysicalMutation
  task_materials : Array[(String, Bytes)]
  explanation : ClientJournalPhysicalMutation?
  max_records : Int32
}

///|
pub let client_local_run_explanation_facts_limit : Int32 = 1000000

///|
/// The exact compiler Facts stored with the first confirmed Values Run.
pub fn client_local_run_explanation_facts_point(
  run_key : String,
) -> ClientJournalPhysicalKey {
  { namespace_name: "client_run_explanation_originals", key: run_key, }
}

///|
pub fn client_local_node_values_first_write_issued_point(
  max_records : Int32,
) -> (ClientJournalPhysicalKey, Int64)? {
  if max_records < 1 {
    None
  } else {
    Some(
      (
        { namespace_name: "client_run_custody", key: "issued", },
        max_records.to_string().length().to_int64(),
      ),
    )
  }
}

///|
/// On the selected original Write, the Host has read the exact Preparing
/// and current epoch before binding Values. The new Run point is observed
/// before encoding, and the physical Store enforces custody and uniqueness.
pub fn[E] prepare_client_local_node_values_first_write(
  original : ClientLocalNodeValuesAdmission,
  selected_policy : ClientLocalNodeValuesInstalledPolicy,
  retention : @publication.PublicationContract,
  publication : ClientLocalNodeValuesPublicationBinding,
  max_records : Int32,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  observe_header : (String, String) -> Result[ClientJournalPhysicalHeader?, E],
  before_construction : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
  custody_lost : E,
  infer_materials~ : ClientLocalNodeInferFirstWriteMaterials? = None,
  captured_task_materials~ : ClientLocalNodeCapturedTaskFirstWriteMaterials? = None,
  explanation_facts~ : String? = None,
) -> Result[ClientLocalNodeValuesFirstWrite, ClientRunJournalAppendIssue[E]] {
  if !physical_equal(publication.definition, original.definition) {
    return Err(InvalidOriginal)
  }
  if original.result_policy is Some(compiled_policy) &&
    @publication.captured_effect_dependency_body_cid(compiled_policy) !=
    selected_policy.profile.result_policy_cid {
    return Err(InvalidOriginal)
  }
  match
    observe_node_request_cancellation(
      original.request,
      original.definition,
      original.reference,
      original.intent,
      read,
      custody_lost,
    ) {
    Ok(false) => ()
    Ok(true) => return Err(RequestCancelled)
    Err(issue) => return Err(Observation(issue))
  }
  guard client_local_node_values_first_write_issued_point(max_records)
    is Some((target, bound)) else {
    return Err(CapacityExceeded)
  }
  let issued = match read(target.namespace_name, target.key, bound) {
    Ok(Some(row)) if row.key == target.key &&
      row.revision >= 0L &&
      row.body.length().to_int64() <= bound => row
    Err(issue) => return Err(Observation(issue))
    _ => return Err(Observation(custody_lost))
  }
  guard client_journal_issuance_count(issued.body, max_records) is Ok(count) else {
    return Err(Observation(custody_lost))
  }
  if count == max_records || issued.revision == 9223372036854775807L {
    return Err(CapacityExceeded)
  }
  let key = client_request_scope_cid(original.request)
  match observe_header("client_runs", key) {
    Ok(None) => ()
    Ok(Some(header)) if header.key == key &&
      header.revision >= 0L &&
      header.body_bytes >= 0L &&
      header.body_bytes <= CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64() =>
      return Err(ForeignRun)
    Ok(Some(_)) => return Err(Observation(custody_lost))
    Err(issue) => return Err(Observation(issue))
  }
  let locators = match
    prepare_client_saved_run_locators(
      original.reference,
      original.request,
      original.definition,
      point => {
        read(point.key.namespace_name, point.key.key, point.max_body_bytes)
      },
      _ => Err(custody_lost),
    ) {
    Ok(value) => value
    Err(Observation(issue)) => return Err(Observation(issue))
    Err(_) => return Err(InvalidOriginal)
  }
  guard locators.first_insertions() is Some((_, by_id, locator)) else {
    return Err(ForeignRun)
  }
  let policy = match
    bind_client_local_node_values_policy(original, selected_policy, retention) {
    Ok(value) => value
    Err(_) => return Err(InvalidOriginal)
  }
  let policy_wire = @utf8.decode(client_local_run_policy_original_body(policy)) catch {
    _ => return Err(InvalidOriginal)
  }
  let task_rows = match
    (
      original.infer_materials,
      infer_materials,
      original.captured_task_materials,
      captured_task_materials,
    ) {
    (None, None, None, None) => None
    (Some(material), Some(selected), None, None) if physical_equal(
        material,
        selected.original,
      ) => Some((selected.publication_policy, selected.cid, selected.rows))
    (None, None, Some(material), Some(selected)) if physical_equal(
        material,
        selected.original,
      ) => Some((selected.publication_policy, selected.cid, selected.rows))
    _ => return Err(InvalidOriginal)
  }
  let (publication_policy, materials_cid, task_materials) = match task_rows {
    None =>
      match
        encode_client_source_free_policy_originals(
          selected_policy.result_policy,
          before_wire=Some((bytes, nodes, depth) => {
            before_construction(bytes, nodes, depth) is Ok(_)
          }),
        ) {
        Ok(value) => (value, None, [])
        Err(CapacityExceeded) => return Err(Encoding(CapacityExceeded))
        Err(_) => return Err(InvalidOriginal)
      }
    Some((policy, cid, rows)) => {
      for chunk_key in client_task_material_read_keys(key) {
        match observe_header("client_task_run_materials", chunk_key) {
          Ok(None) => ()
          Ok(Some(_)) => return Err(Observation(custody_lost))
          Err(issue) => return Err(Observation(issue))
        }
      }
      (policy, Some(cid), rows)
    }
  }
  let run = match
    encode_client_run_journal_append_with_policy(
      original.request,
      original.definition,
      (count, issued.revision),
      Some(policy_wire),
      Some(original.observation),
      materials_cid,
      Some(publication_policy),
      None,
      None,
      publication_binding=Some(publication.body),
      before_construction=Some(before_construction),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if run.body.length() > CLIENT_RUN_JOURNAL_BODY_BYTES {
    return Err(CapacityExceeded)
  }
  let explanation = match explanation_facts {
    None => None
    Some(wire) => {
      guard original.observation.plan() is Some(_) &&
        @scalar.admit_utf8_length(
          wire, client_local_run_explanation_facts_limit,
        )
        is Ok(bytes) &&
        bytes > 0 &&
        before_construction(bytes, 1, 1) is Ok(_) else {
        return Err(Encoding(CapacityExceeded))
      }
      Some({
        target: client_local_run_explanation_facts_point(key),
        expected_revision: None,
        body: @utf8.encode(wire),
      })
    }
  }
  Ok({
    original,
    publication,
    account: selected_policy.account,
    policy_digest: policy.body_digest,
    model_retention: original.infer_materials.map(_ => retention),
    issued,
    run,
    locator,
    by_id,
    task_materials,
    explanation,
    max_records,
  })
}

///|
pub fn client_local_node_values_first_write_guards(
  value : ClientLocalNodeValuesFirstWrite,
) -> Array[ClientJournalPhysicalExactRow] {
  let (preparing, _) = client_local_node_values_preparing_point(
    value.original.reference,
  )
  [
    { namespace_name: preparing.namespace_name, row: value.original.preparing, },
    { namespace_name: "client_run_custody", row: value.issued, },
  ]
}

///|
pub fn visit_client_local_node_values_first_writes(
  value : ClientLocalNodeValuesFirstWrite,
  write : (String, String, Int64?, Bytes) -> Bool,
) -> Bool {
  let (issued, run) = value.run.mutations()
  let write_mutation = (row : ClientJournalPhysicalMutation) => {
    write(
      row.target.namespace_name,
      row.target.key,
      row.expected_revision,
      row.body,
    )
  }
  write_mutation(issued) &&
  write_mutation(run) &&
  write_mutation(value.locator) &&
  write_mutation(value.by_id) &&
  (
    value.explanation is None ||
    (value.explanation is Some(row) && write_mutation(row))
  ) &&
  value.task_materials.all(row => {
    write("client_task_run_materials", row.0, None, row.1)
  })
}

///|
pub fn client_local_node_values_first_write_matches_reference(
  value : ClientLocalNodeValuesFirstWrite,
  reference : ClientSubmissionReferenceRecord,
) -> Bool {
  client_submission_reference_record_wire(value.original.reference) ==
  client_submission_reference_record_wire(reference)
}

///|
/// Read back the original candidate after an ambiguous physical return. The
/// same pending caller may use this observation only under its existing
/// dispatch guard. An advanced Submission or Run is handled by ordinary
/// refresh and cannot satisfy this original Preparing continuation.
pub fn[E] confirm_client_local_node_values_first_write(
  value : ClientLocalNodeValuesFirstWrite,
  reference : ClientSubmissionReferenceRecord,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
) -> Result[Unit, E] {
  if !client_local_node_values_first_write_matches_reference(value, reference) {
    return Err(custody_lost)
  }
  let preparing = value.original.preparing
  let (target, _) = client_local_node_values_preparing_point(
    value.original.reference,
  )
  confirm_node_values_exact_row(
    read,
    target.namespace_name,
    preparing.key,
    preparing.revision,
    preparing.body,
    custody_lost,
  ).bind(_ => confirm_node_values_first_run_rows(value, read, custody_lost))
}

///|
fn[E] confirm_node_values_exact_row(
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  namespace_name : String,
  key : String,
  revision : Int64,
  expected : Bytes,
  custody_lost : E,
) -> Result[ClientJournalPhysicalRow, E] {
  match read(namespace_name, key, expected.length().to_int64()) {
    Ok(Some(row)) if row.key == key &&
      row.revision == revision &&
      row.body == expected => Ok(row)
    Err(issue) => Err(issue)
    _ => Err(custody_lost)
  }
}

///|
/// The live dispatch may separately observe its outer Ready transition.
/// The exact first Run, locator and issuance keep their original checks.
fn[E] confirm_node_values_first_run_rows(
  value : ClientLocalNodeValuesFirstWrite,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
) -> Result[Unit, E] {
  let (key, body, revision, issued) = client_run_journal_append_rows(value.run)
  match
    confirm_node_values_exact_row(
      read, "client_runs", key, 0L, body, custody_lost,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match
    confirm_node_values_exact_row(
      read,
      value.locator.target.namespace_name,
      value.locator.target.key,
      0L,
      value.locator.body,
      custody_lost,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match
    confirm_node_values_exact_row(
      read,
      value.by_id.target.namespace_name,
      value.by_id.target.key,
      0L,
      value.by_id.body,
      custody_lost,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if value.explanation is Some(row) {
    match
      confirm_node_values_exact_row(
        read,
        row.target.namespace_name,
        row.target.key,
        0L,
        row.body,
        custody_lost,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  if !value.task_materials.is_empty() {
    for index, chunk_key in client_task_material_read_keys(key) {
      if index < value.task_materials.length() {
        let (expected_key, expected_body) = value.task_materials[index]
        if expected_key != chunk_key {
          return Err(custody_lost)
        }
        match
          confirm_node_values_exact_row(
            read, "client_task_run_materials", chunk_key, 0L, expected_body, custody_lost,
          ) {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
      } else {
        match read("client_task_run_materials", chunk_key, 0L) {
          Ok(None) => ()
          Ok(Some(_)) => return Err(custody_lost)
          Err(issue) => return Err(issue)
        }
      }
    }
  }
  let (target, bound) = client_local_node_values_first_write_issued_point(
    value.max_records,
  ).unwrap()
  let observed = match read(target.namespace_name, target.key, bound) {
    Ok(Some(row)) if row.key == target.key &&
      row.revision > revision &&
      row.body.length().to_int64() <= bound => row
    Err(issue) => return Err(issue)
    _ => return Err(custody_lost)
  }
  if observed.revision == revision + 1L {
    return if observed.body == issued { Ok(()) } else { Err(custody_lost) }
  }
  guard client_journal_issuance_count(issued, value.max_records) is Ok(expected) &&
    client_journal_issuance_count(observed.body, value.max_records) is Ok(count) &&
    (count - expected).to_int64() == observed.revision - (revision + 1L) else {
    return Err(custody_lost)
  }
  Ok(())
}
