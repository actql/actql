///|
/// Bounded value encoding for existing Local read evidence. These values and
/// their canonical bytes are metadata, never an Account decision or a grant.
pub(all) enum ClientLocalReadEvidenceValue {
  Text(String)
  Quantity(Int64)
  Texts(Array[String])
  AllowedReads(String)
  AllowedReadResource(String)
}

///|
#derive(Eq, Debug)
pub(all) enum ClientLocalReadPreimageIssue {
  CapacityExceeded
  Encoding
}

///|
/// Preserve the original Native 16384/256/8 envelope and canonical UTF-16 key
/// order. Native retains its selected crypto/digest and failure mapping; the
/// portable caller supplies its own distinct, typed purpose/sink originals.
pub fn encode_client_local_read_preimage(
  fields : Array[(String, ClientLocalReadEvidenceValue)],
) -> Result[String, ClientLocalReadPreimageIssue] {
  try {
    let writer = @encode.writer(16384, 256, 8)
    @encode.begin_ordered_object(writer)
    for (name, value) in fields {
      @encode.ordered_key(writer, name)
      match value {
        Text(value) => @encode.string_value(writer, value)
        Quantity(value) => {
          if value < -9007199254740991L || value > 9007199254740991L {
            return Err(Encoding)
          }
          @encode.decimal_number_value(writer, value.to_string())
        }
        Texts(values) => {
          @encode.begin_array(writer)
          for value in values {
            @encode.string_value(writer, value)
          }
          @encode.end_array(writer)
        }
        AllowedReads(name) | AllowedReadResource(name) => {
          let resource = if value is AllowedReads(_) {
            "result/" + name
          } else {
            name
          }
          @encode.begin_array(writer)
          for resource in ["run", resource] {
            @encode.begin_object(writer)
            @encode.key(writer, "operation")
            @encode.string_value(writer, "read")
            @encode.key(writer, "outcome")
            @encode.string_value(writer, "allow")
            @encode.key(writer, "resource")
            @encode.string_value(writer, resource)
            @encode.end_object(writer)
          }
          @encode.end_array(writer)
        }
      }
    }
    @encode.end_object(writer)
    Ok(@encode.finish(writer))
  } catch {
    @encode.OutputLimit => Err(CapacityExceeded)
    _ => Err(Encoding)
  }
}

///|
/// Encode the closed evidence row from the four existing canonical source
/// wires. Its physical key and authorization remain with the original owners.
pub fn encode_client_local_read_evidence_body(
  request : String,
  authorization : String,
  ceiling : String,
  egress : String,
) -> Result[Bytes, ClientLocalReadPreimageIssue] {
  try {
    let limit = client_publication_read_evidence_limits()
    let writer = @encode.writer(limit.body_bytes.to_int(), 16, 4)
    @encode.begin_object(writer)
    for
      (name, body) in [
        ("authorization_context", authorization),
        ("data_ceiling", ceiling),
        ("egress_admission", egress),
        ("request", request),
      ] {
      @encode.key(writer, name)
      @encode.string_value(writer, body)
    }
    @encode.end_object(writer)
    Ok(@utf8.encode(@encode.finish(writer)))
  } catch {
    @encode.OutputLimit => Err(CapacityExceeded)
    _ => Err(Encoding)
  }
}

///|
/// Previously checked SDK read identities and effective Result data. This
/// defines the existing evidence wire only. The caller still owns current
/// authorization, observed retention, the physical receiver and Store ACK.
pub(all) struct ClientLocalSDKReadPreimageFacts {
  account_configuration_cid : String
  adoption_cid : String
  attempt_id : String
  authority_scope_cid : String
  resource : String
  original_request_scope_cid : String
  result_name : String
  run_definition_cid : String
  effective_data_policy_cid : String
  expires_at : String
  material_generation_cid : String
  public_index_entry_cid : String
  result_artifact_cid : String
  result_definition_cid : String
  result_manifest_cid : String
}

///|
pub struct ClientLocalSDKReadPreimages {
  authorization : (String, String)
  ceiling : (String, String)
  egress : (String, String)
}

///|
fn client_local_sdk_read_preimage(
  fields : Array[(String, ClientLocalReadEvidenceValue)],
) -> Result[(String, String), ClientLocalReadPreimageIssue] {
  encode_client_local_read_preimage(fields).map(wire => {
    (wire, "sha256:" + @sha.hex(@utf8.encode(wire)))
  })
}

///|
/// Emit the same three original SDK Rows preimages for every physical Host.
pub fn encode_client_local_sdk_read_preimages(
  selection : @publication.LocalSDKResultReadSelection,
  facts : ClientLocalSDKReadPreimageFacts,
) -> Result[ClientLocalSDKReadPreimages, ClientLocalReadPreimageIssue] {
  let (principal, connection, purpose, _, format, max_bytes, max_uses) = @publication.local_sdk_result_read_selection_parameters(
    selection,
  )
  let read_cid = @publication.local_sdk_result_read_selection_cid(selection)
  let authorization = match
    client_local_sdk_read_preimage([
      ("account_configuration_cid", Text(facts.account_configuration_cid)),
      ("adoption_cid", Text(facts.adoption_cid)),
      ("attempt_id", Text(facts.attempt_id)),
      ("authority_scope_cid", Text(facts.authority_scope_cid)),
      ("connection", Text(connection)),
      ("decisions", AllowedReadResource(facts.resource)),
      ("domain", Text("python_local_read.authorization_context")),
      ("format", Text(format)),
      ("original_request_scope_cid", Text(facts.original_request_scope_cid)),
      ("principal_id", Text(principal)),
      ("purpose", Text(purpose)),
      ("read_original_cid", Text(read_cid)),
      ("result_name", Text(facts.result_name)),
      ("run_definition_cid", Text(facts.run_definition_cid)),
    ]) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let ceiling = match
    client_local_sdk_read_preimage([
      ("data_policy_cids", Texts([facts.effective_data_policy_cid])),
      ("domain", Text("python_local_read.data_ceiling")),
      ("expires_at", Text(facts.expires_at)),
      ("max_bytes", Quantity(max_bytes)),
      ("max_uses", Quantity(max_uses.to_int64())),
      ("read_original_cid", Text(read_cid)),
    ]) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let egress = match
    client_local_sdk_read_preimage([
      ("attempt_id", Text(facts.attempt_id)),
      ("authority_scope_cid", Text(facts.authority_scope_cid)),
      ("authorization_context_cid", Text(authorization.1)),
      ("data_ceiling_cid", Text(ceiling.1)),
      ("domain", Text("python_local_read.egress_admission")),
      ("effective_data_policy_cid", Text(facts.effective_data_policy_cid)),
      ("expires_at", Text(facts.expires_at)),
      ("format", Text(format)),
      ("material_generation_cid", Text(facts.material_generation_cid)),
      ("max_bytes", Quantity(max_bytes)),
      ("max_uses", Quantity(max_uses.to_int64())),
      ("principal_id", Text(principal)),
      ("public_index_entry_cid", Text(facts.public_index_entry_cid)),
      ("purpose", Text(purpose)),
      ("read_original_cid", Text(read_cid)),
      ("result_artifact_cid", Text(facts.result_artifact_cid)),
      ("result_definition_cid", Text(facts.result_definition_cid)),
      ("result_manifest_cid", Text(facts.result_manifest_cid)),
      ("result_name", Text(facts.result_name)),
      ("run_definition_cid", Text(facts.run_definition_cid)),
      ("sink", Text("sdk-rows")),
    ]) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok({ authorization, ceiling, egress, })
}
