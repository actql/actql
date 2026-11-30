///|
pub(all) enum ClientSavedRunIdLocatorIssue[E] {
  Absent
  Ambiguous
  InvalidOriginal
  Observation(E)
}

///|
/// The exact preimage and optional mutation belong to one Run admission.
pub struct ClientSavedRunIdLocatorPlan {
  target : ClientJournalPhysicalKey
  request_key : String
  submission_key : String
  definition_cid : String
  reference_wire : String
  previous : ClientJournalPhysicalRow?
  mutation : ClientJournalPhysicalMutation?
}

///|
/// The existing by-ID Journal selector. An index hit supplies a reference to
/// authenticate on this same Reader, never Run authority by itself.
pub fn client_saved_run_id_locator_point(
  scope : String,
  run_id : String,
) -> ClientJournalPhysicalBodyTarget {
  {
    key: {
      namespace_name: CLIENT_LOCAL_RUN_ID_INDEX_NAMESPACE,
      key: @sha.hex(@utf8.encode(scope + "\u{0000}" + run_id)),
    },
    max_body_bytes: 4096L,
  }
}

///|
fn client_saved_run_id_locator_matches_run(
  reference : ClientSubmissionReferenceRecord,
  scope : String,
  run_id : String,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
) -> Bool {
  client_submission_reference_matches_request(reference, request) &&
  client_request_authority_scope_cid(request) == scope &&
  @publication.run_definition_run_id(definition) is Ok(id) &&
  id == run_id
}

///|
fn[E] decode_client_saved_run_id_locator(
  point : ClientJournalPhysicalBodyTarget,
  row : ClientJournalPhysicalRow,
) -> Result[ClientSubmissionReferenceRecord, ClientSavedRunIdLocatorIssue[E]] {
  guard row.key == point.key.key &&
    row.revision >= 0L &&
    row.body.length().to_int64() <= point.max_body_bytes else {
    return Err(InvalidOriginal)
  }
  if row.body == client_local_run_id_index_ambiguous_body() {
    return Err(Ambiguous)
  }
  let wire = @utf8.decode(row.body) catch { _ => return Err(InvalidOriginal) }
  guard admit_client_submission_reference_record(wire) is Ok(original) &&
    client_submission_reference_record_wire(original) == wire else {
    return Err(InvalidOriginal)
  }
  Ok(original)
}

///|
/// The existing Journal owner supplies the live epoch HMAC verification and
/// full retained Run inspection for the selected reference.
pub fn[E] read_client_saved_run_by_id(
  scope : String,
  run_id : String,
  point_read : (ClientJournalPhysicalBodyTarget) -> Result[
    ClientJournalPhysicalRow?,
    E,
  ],
  inspect_original : (ClientSubmissionReferenceRecord) -> Result[
    (ClientRequestIdentity, @publication.PublicationContract),
    E,
  ],
) -> Result[
  (
    ClientSubmissionReferenceRecord,
    ClientRequestIdentity,
    @publication.PublicationContract,
  ),
  ClientSavedRunIdLocatorIssue[E],
] {
  guard valid_client_request_cid(scope) && !run_id.is_empty() else {
    return Err(InvalidOriginal)
  }
  let point = client_saved_run_id_locator_point(scope, run_id)
  let row = match point_read(point) {
    Ok(Some(row)) => row
    Ok(None) => return Err(Absent)
    Err(issue) => return Err(Observation(issue))
  }
  let reference = match decode_client_saved_run_id_locator(point, row) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if reference.epoch.authority_scope_cid != scope {
    return Err(InvalidOriginal)
  }
  let (request, definition) = match inspect_original(reference) {
    Ok(value) => value
    Err(issue) => return Err(Observation(issue))
  }
  if !client_saved_run_id_locator_matches_run(
      reference, scope, run_id, request, definition,
    ) {
    return Err(InvalidOriginal)
  }
  Ok((reference, request, definition))
}

///|
/// Prepare a subordinate locator with the real Run candidate. Only an already
/// authenticated competing original for this exact scope and ID can cause CAS
/// to ambiguous. Existing exact and ambiguous rows remain guarded preimages.
pub fn[E] prepare_client_saved_run_id_locator(
  reference : ClientSubmissionReferenceRecord,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  point_read : (ClientJournalPhysicalBodyTarget) -> Result[
    ClientJournalPhysicalRow?,
    E,
  ],
  inspect_original : (ClientSubmissionReferenceRecord) -> Result[
    (ClientRequestIdentity, @publication.PublicationContract),
    E,
  ],
) -> Result[ClientSavedRunIdLocatorPlan, ClientSavedRunIdLocatorIssue[E]] {
  guard client_submission_reference_matches_request(reference, request) &&
    @publication.run_definition_run_id(definition) is Ok(run_id) else {
    return Err(InvalidOriginal)
  }
  let scope = client_request_authority_scope_cid(request)
  let point = client_saved_run_id_locator_point(scope, run_id)
  let target = point.key
  let reference_wire = client_submission_reference_record_wire(reference)
  let body = @utf8.encode(reference_wire)
  let previous = match point_read(point) {
    Ok(value) => value
    Err(issue) => return Err(Observation(issue))
  }
  let mutation = match previous {
    None => Some({ target, expected_revision: None, body, })
    Some(row) =>
      match decode_client_saved_run_id_locator(point, row) {
        Err(Ambiguous) => None
        Err(issue) => return Err(issue)
        Ok(_) if row.body == body => None
        Ok(original) => {
          guard row.revision < 9223372036854775807L &&
            original.epoch.authority_scope_cid == scope else {
            return Err(InvalidOriginal)
          }
          let (old_request, old_definition) = match inspect_original(original) {
            Ok(value) => value
            Err(issue) => return Err(Observation(issue))
          }
          guard client_saved_run_id_locator_matches_run(
            original, scope, run_id, old_request, old_definition,
          ) else {
            return Err(InvalidOriginal)
          }
          Some({
            target,
            expected_revision: Some(row.revision),
            body: client_local_run_id_index_ambiguous_body(),
          })
        }
      }
  }
  Ok({
    target,
    request_key: client_request_scope_cid(request),
    submission_key: client_submission_reference_record_request_id(reference),
    definition_cid: @publication.publication_contract_identity(definition),
    reference_wire,
    previous,
    mutation,
  })
}

///|
/// Compare the exact original preimage on the physical admission Write.
pub fn client_saved_run_id_locator_matches_preimage(
  plan : ClientSavedRunIdLocatorPlan,
  observed : ClientJournalPhysicalRow?,
) -> Bool {
  match (plan.previous, observed) {
    (None, None) => true
    (Some(original), Some(row)) =>
      row.key == original.key &&
      row.revision == original.revision &&
      row.body == original.body
    _ => false
  }
}

///|
/// Compare a successor from an independent authorized Read. This cannot turn
/// an unknown physical COMMIT or return into an execution right.
pub fn client_saved_run_id_locator_matches_successor(
  plan : ClientSavedRunIdLocatorPlan,
  observed : ClientJournalPhysicalRow?,
) -> Bool {
  match (plan.mutation, observed) {
    (None, _) => client_saved_run_id_locator_matches_preimage(plan, observed)
    (Some(mutation), Some(row)) =>
      row.key == mutation.target.key &&
      row.body == mutation.body &&
      row.revision ==
      mutation.expected_revision.map(revision => revision + 1L).unwrap_or(0L)
    _ => false
  }
}

///|
pub fn client_saved_run_id_locator_mutation(
  plan : ClientSavedRunIdLocatorPlan,
) -> ClientJournalPhysicalMutation? {
  plan.mutation
}

///|
/// Bind the physical candidate to the same original before transport.
pub fn client_saved_run_id_locator_matches_candidate(
  plan : ClientSavedRunIdLocatorPlan,
  reference : ClientSubmissionReferenceRecord,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
) -> Bool {
  plan.request_key == client_request_scope_cid(request) &&
  plan.submission_key ==
  client_submission_reference_record_request_id(reference) &&
  plan.definition_cid == @publication.publication_contract_identity(definition) &&
  plan.reference_wire == client_submission_reference_record_wire(reference)
}
