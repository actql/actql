///|
/// The Source owner supplies an admitted dispatch binding for each delegated
/// acquisition. The durable original carries evidence, never a dispatch handle.
struct ClientSourceDelegationOriginal {
  request : ClientRequestIdentity
  mutation : ClientJournalPhysicalMutation
  decisions : Array[@authorization.DispatchAuthorization]
  acquisitions : FixedArray[ClientSourceAcquisitionOriginal]
}

///|
/// Bind the decision subject to the exact checked acquisition, including its
/// logical selection, read tuple and installed physical binding.
pub fn client_source_acquisition_subject_cid(
  source : ClientSourceAcquisitionOriginal,
) -> String? {
  guard source_acquisition_original_json(source) is Some(json) else {
    return None
  }
  try {
    let bound = CLIENT_SOURCE_ADMISSION_EVIDENCE_BYTES
    let value = @canonical.from_json(json, 128, 5, bound, data_keys=true)
    Some(@canonical.cid_value(value, bound, 128, 5))
  } catch {
    _ => None
  }
}

///|
/// The acquisition original uses the same physical read-tuple fields as the
/// Source profile. The authenticated principal is separate in DecisionSubject.
pub fn client_source_acquisition_read_tuple_cid(
  tuple : @authorization.AccessTuple,
) -> String? {
  let json : Json = {
    "connection": Json::string(tuple.connection),
    "resource": Json::string(tuple.resource),
    "operation": Json::string(tuple.operation),
  }
  try {
    let bound = CLIENT_SOURCE_ADMISSION_EVIDENCE_BYTES
    Some(
      @canonical.cid_value(
        @canonical.from_json(json, 4, 2, bound, data_keys=true),
        bound,
        4,
        2,
      ),
    )
  } catch {
    _ => None
  }
}

///|
fn source_delegation_original_json(
  source : ClientSourceAcquisitionOriginal,
  decision : @authorization.DispatchAuthorization,
  request : ClientRequestIdentity,
  principal : String,
  connection : String,
) -> Json? {
  guard @authorization.dispatch_authorization_basis(decision)
    is HostPermit(subject, authority, claims) &&
    subject.boundary is Acquisition &&
    subject.tuple ==
    { principal, connection, resource: source.source_ref, operation: "read", } &&
    subject.context_cid == client_request_scope_cid(request) &&
    client_source_acquisition_read_tuple_cid(subject.tuple) ==
    Some(source.read_tuple_cid) &&
    client_source_acquisition_subject_cid(source) == Some(subject.subject_cid) else {
    return None
  }
  Some({
    "account_id": Json::string(subject.account_id),
    "configuration_cid": Json::string(subject.configuration_cid),
    "entry_id": Json::string(subject.entry_id),
    "principal": Json::string(subject.tuple.principal),
    "connection": Json::string(subject.tuple.connection),
    "resource": Json::string(subject.tuple.resource),
    "operation": Json::string(subject.tuple.operation),
    "boundary": Json::string("acquisition"),
    "subject_cid": Json::string(subject.subject_cid),
    "context_cid": Json::string(subject.context_cid),
    "authority": Json::string(authority),
    "claims": Json::array(claims.map(Json::string)),
  })
}

///|
/// Prepare the original Source row for the same admission transaction. A
/// permit is admitted only against the selected checked occurrence, never
/// copied from another Source, request, or boundary.
pub fn prepare_client_source_delegation_original(
  prepared : PreparedClientProgram,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  source : ClientSourceAcquisitionOriginals,
  decisions : FixedArray[@authorization.DispatchAuthorization?],
  principal : String,
  connection : String,
  fund : (Int32, Int32, Int32) -> Result[Unit, ClientJournalEncodingIssue],
) -> Result[ClientSourceDelegationOriginal, ClientJournalEncodingIssue] {
  let count = source.acquisitions.length()
  guard count > 0 &&
    decisions.length() == count &&
    decisions.any(decision => decision is Some(_)) &&
    source.environment_cid == prepared_client_check_environment_cid(prepared) &&
    prepare_client_request_identity(
      prepared,
      client_request_authority_scope_cid(request),
      client_request_caller_id(request),
      client_request_input_cid(request),
    )
    is Ok(checked_request) &&
    client_request_identity_relation(request, checked_request) is SameRequest &&
    select_client_direct_acquisition_occurrences(prepared, 1000000)
    is Ok(occurrences) &&
    client_direct_acquisition_occurrence_count(occurrences) == count else {
    return Err(Encoding)
  }
  let retained : FixedArray[Json?] = FixedArray::make(count, None)
  for index, original in source.acquisitions {
    guard client_direct_acquisition_occurrence_at(occurrences, index)
      is Some((stage, input, _)) &&
      original.coordinates.get(0) == Some(stage) &&
      original.coordinates.get(1) == Some(input) &&
      client_direct_acquisition_occurrence_subject(occurrences, index)
      is Some(subject) &&
      @planning.selected_source_evidence_facts(subject.source) is Some(facts) &&
      facts.source_ref == original.source_ref &&
      facts.source_contract_cid == original.source_contract_cid &&
      facts.carrier_schema_contract_cid == original.carrier_schema_contract_cid &&
      facts.source_data_policy_cid == original.source_data_policy_cid &&
      facts.data_classification == original.data_classification &&
      facts.source_view_contract_cid == original.source_view_contract_cid else {
      return Err(Encoding)
    }
    if decisions[index] is Some(decision) {
      guard source_delegation_original_json(
          original, decision, request, principal, connection,
        )
        is Some(value) else {
        return Err(Encoding)
      }
      retained[index] = Some(value)
    }
  }
  encode_client_source_acquisition_originals(
    request,
    definition,
    source,
    fund,
    delegated_reads=Some(retained),
  ).map(body => {
    let target = client_source_acquisition_original_point(request, definition)
    {
      request,
      mutation: { target, expected_revision: None, body, },
      decisions: decisions.iter().filter_map(value => value).collect(),
      acquisitions: source.acquisitions,
    }
  })
}

///|
pub fn ClientSourceDelegationOriginal::mutation_for(
  self : Self,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
) -> ClientJournalPhysicalMutation? {
  let expected = client_source_acquisition_original_point(request, definition)
  if self.mutation.target == expected &&
    client_request_identity_relation(self.request, request) is SameRequest {
    Some(self.mutation)
  } else {
    None
  }
}

///|
/// Recheck the installed Account at the admission fence. This neither asks
/// the decider again nor constructs a permit from stored bytes.
pub fn ClientSourceDelegationOriginal::current_account(
  self : Self,
  account : @authorization.AdmittedAccountConfiguration,
) -> Bool {
  self.decisions.all(decision => {
    guard @authorization.dispatch_authorization_basis(decision)
      is HostPermit(subject, _, _) else {
      return false
    }
    @authorization.dispatch_authorization_matches(
      decision,
      account,
      subject.tuple,
      Acquisition,
      subject.subject_cid,
      subject.context_cid,
    )
  })
}

///|
/// Work reuses the same ordered physical Source inventory admitted with the Run.
pub fn ClientSourceDelegationOriginal::matches_acquisition(
  self : Self,
  index : Int32,
  source : ClientSourceAcquisitionOriginal,
) -> Bool {
  self.acquisitions.get(index) == Some(source)
}

///|
/// A physical acquisition uses the live typed decision for the same Run and
/// still requires the answering identity in the currently installed scope.
pub fn ClientSourceDelegationOriginal::permits_current_read(
  self : Self,
  request : ClientRequestIdentity,
  account : @authorization.AdmittedAccountConfiguration,
  tuple : @authorization.AccessTuple,
  authorities : Array[String],
) -> Bool {
  client_request_identity_relation(self.request, request) is SameRequest &&
  self.decisions.any(decision => {
    @authorization.dispatch_authorization_basis(decision)
    is HostPermit(subject, authority, _) &&
    authorities.contains(authority) &&
    @authorization.dispatch_authorization_matches(
      decision,
      account,
      tuple,
      Acquisition,
      subject.subject_cid,
      client_request_scope_cid(request),
    )
  })
}

///|
fn source_delegation_original_text(
  object : @canonical.CanonicalValue,
  field : String,
) -> String? {
  match @canonical.object_field(object, field) {
    Some(@canonical.String(text)) if !text.is_empty() => Some(text)
    _ => None
  }
}

///|
/// Preflight the stored bytes and fund the actual geometry before resuming the
/// same parser. The record's existing byte ceiling bounds the lexical work.
fn decode_client_source_delegation_original(
  body : Bytes,
  fund : (Int32, Int32, Int32) -> Bool,
) -> @canonical.CanonicalValue? {
  let bytes = body.length()
  guard bytes > 0 &&
    bytes <= CLIENT_SOURCE_ADMISSION_EVIDENCE_BYTES &&
    fund(bytes, 1, 1) else {
    return None
  }
  let wire = @utf8.decode(body) catch { _ => return None }
  guard @source.start_json_source_preflight(
      wire,
      { max_input_bytes: bytes, max_nodes: bytes, max_depth: 5, },
      data_keys=true,
    )
    is Ok(preflight) else {
    return None
  }
  defer @source.cancel_json_source_preflight(preflight)
  guard @source.advance_json_source_preflight(preflight, bytes + 1)
    is Ok(@source.JsonSourceReady(shape, ..)) &&
    fund(
      bytes,
      Int32::min(bytes, shape.node_upper),
      Int32::min(5, shape.depth_upper),
    ) &&
    @source.take_json_source_parser(preflight) is Ok(parser) else {
    return None
  }
  defer @source.cancel_json_parse(parser)
  while true {
    match @source.advance_json_parse(parser, bytes + 1) {
      Ok(@source.JsonParseContinue(_)) => ()
      Ok(@source.JsonParseComplete(parsed, ..)) =>
        return Some(
          @canonical.from_source(
            parsed.node,
            parsed.usage.nodes,
            parsed.usage.depth,
            bytes,
            data_keys=true,
          ),
        ) catch {
          _ => None
        }
      _ => return None
    }
  } nobreak {
    None
  }
}

///|
/// Return the original delegated Source row under the caller's current RunRead.
/// Missing delegation returns None. A present but foreign decision never permits replay.
pub fn[E] read_client_source_delegation_original(
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  fund : (Int32, Int32, Int32) -> Bool,
  custody_lost : E,
) -> Result[ClientJournalPhysicalExactRow?, E] {
  let point = client_source_acquisition_original_point(request, definition)
  let bound = CLIENT_SOURCE_ADMISSION_EVIDENCE_BYTES
  let row = match read(point.namespace_name, point.key, bound.to_int64()) {
    Ok(None) => return Ok(None)
    Ok(Some(row)) => row
    Err(issue) => return Err(issue)
  }
  guard row.key == point.key &&
    row.revision == 0L &&
    decode_client_source_delegation_original(row.body, fund) is Some(document) else {
    return Err(custody_lost)
  }
  try {
    guard @canonical.object_field_count(document) == Some(4) &&
      source_delegation_original_text(document, "authority_scope_cid") ==
      Some(client_request_authority_scope_cid(request)) &&
      source_delegation_original_text(document, "run_definition_cid") ==
      Some(@publication.publication_contract_identity(definition)) &&
      source_delegation_original_text(document, "environment_cid")
      is Some(environment) &&
      valid_client_request_cid(environment) &&
      @canonical.object_field(document, "acquisitions")
      is Some(@canonical.Array(items)) &&
      @canonical.array_count(items) > 0 else {
      return Err(custody_lost)
    }
    let mut delegated = false
    for index in 0..<@canonical.array_count(items) {
      let item = @canonical.array_at(items, index).unwrap()
      if @canonical.object_field(item, "delegated_read") is Some(permit) {
        guard @canonical.object_without_field(item, "delegated_read")
          is Some(source) &&
          @canonical.object_field_count(permit) == Some(12) &&
          source_delegation_original_text(permit, "account_id") is Some(_) &&
          source_delegation_original_text(permit, "configuration_cid")
          is Some(configuration) &&
          valid_client_request_cid(configuration) &&
          source_delegation_original_text(permit, "entry_id") is Some(_) &&
          source_delegation_original_text(permit, "principal") is Some(_) &&
          source_delegation_original_text(permit, "connection") is Some(_) &&
          source_delegation_original_text(permit, "resource") is Some(resource) &&
          source_delegation_original_text(source, "source_ref") ==
          Some(resource) &&
          source_delegation_original_text(permit, "operation") == Some("read") &&
          source_delegation_original_text(permit, "boundary") ==
          Some("acquisition") &&
          source_delegation_original_text(permit, "subject_cid") ==
          Some(@canonical.cid_value(source, bound, 128, 5)) &&
          source_delegation_original_text(permit, "context_cid") ==
          Some(client_request_scope_cid(request)) &&
          source_delegation_original_text(permit, "authority") is Some(_) &&
          @canonical.object_field(permit, "claims")
          is Some(@canonical.Array(claims)) &&
          @canonical.array_values(claims).all(claim => {
            claim is @canonical.String(_)
          }) else {
          return Err(custody_lost)
        }
        delegated = true
      }
    }
    Ok(
      if delegated {
        Some({ namespace_name: point.namespace_name, row, })
      } else {
        None
      },
    )
  } catch {
    _ => Err(custody_lost)
  }
}
