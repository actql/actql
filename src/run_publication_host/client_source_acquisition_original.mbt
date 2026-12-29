///|
const CLIENT_SOURCE_ADMISSION_EVIDENCE_BYTES : Int32 = 65536

///|
/// The connector target is represented by its existing canonical CID.
/// Only checked acquisition facts and identifiers cross into the stored row.
#derive(Eq)
pub(all) struct ClientSourceAcquisitionOriginal {
  coordinates : FixedArray[Int32]
  source_ref : String
  source_contract_cid : String
  carrier_schema_contract_cid : String
  source_data_policy_cid : String
  data_classification : String
  source_view_contract_cid : String
  whole_input : Bool
  selection_cids : FixedArray[String]
  read_tuple_cid : String
  physical_binding_cid : String
  connector_id : String
  connector_registration : String
  connector_revision : String
  binding_cid : String
}

///|
pub(all) struct ClientSourceAcquisitionOriginals {
  environment_cid : String
  acquisitions : FixedArray[ClientSourceAcquisitionOriginal]
}

///|
fn client_source_acquisition_original_point(
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
) -> ClientJournalPhysicalKey {
  {
    namespace_name: "client_source_acquisition_originals",
    key: client_request_scope_cid(request) +
    ":" +
    @publication.publication_contract_identity(definition),
  }
}

///|
fn source_acquisition_original_json(
  value : ClientSourceAcquisitionOriginal,
) -> Json? {
  guard (value.coordinates.length() == 3 || value.coordinates.length() == 4) &&
    value.coordinates.all(index => index >= 0) &&
    value.selection_cids.length() == (if value.whole_input { 2 } else { 3 }) &&
    value.selection_cids.all(valid_client_request_cid) &&
    [
      value.source_contract_cid,
      value.carrier_schema_contract_cid,
      value.source_data_policy_cid,
      value.source_view_contract_cid,
      value.read_tuple_cid,
      value.physical_binding_cid,
      value.binding_cid,
    ].all(valid_client_request_cid) &&
    [
      value.source_ref,
      value.connector_id,
      value.connector_registration,
      value.connector_revision,
    ].all(text => !text.is_empty()) else {
    return None
  }
  match value.data_classification {
    "public" | "internal" | "confidential" | "restricted" | "unknown" => ()
    _ => return None
  }
  Some({
    "coordinates": Json::array(
      value.coordinates
      .iter()
      .map(index => Json::number(index.to_double()))
      .collect(),
    ),
    "source_ref": Json::string(value.source_ref),
    "source_contract_cid": Json::string(value.source_contract_cid),
    "carrier_schema_contract_cid": Json::string(
      value.carrier_schema_contract_cid,
    ),
    "source_data_policy_cid": Json::string(value.source_data_policy_cid),
    "data_classification": Json::string(value.data_classification),
    "source_view_contract_cid": Json::string(value.source_view_contract_cid),
    "whole_input": Json::boolean(value.whole_input),
    "selection_cids": Json::array(
      value.selection_cids.iter().map(cid => Json::string(cid)).collect(),
    ),
    "read_tuple_cid": Json::string(value.read_tuple_cid),
    "physical_binding_cid": Json::string(value.physical_binding_cid),
    "installation_binding": {
      "connector_id": Json::string(value.connector_id),
      "connector_registration": Json::string(value.connector_registration),
      "connector_revision": Json::string(value.connector_revision),
      "binding_cid": Json::string(value.binding_cid),
    },
  })
}

///|
fn encode_client_source_acquisition_originals(
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  source : ClientSourceAcquisitionOriginals,
  before_construction : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
  delegated_reads~ : FixedArray[Json?]? = None,
) -> Result[Bytes, ClientJournalEncodingIssue] {
  let items : Array[Json] = []
  // The two inputs of a checked keyed join share an authored task. The first
  // Write verifies that pair against the checked graph. A cold read still
  // requires the exact same bytes for both originals.
  let keyed_pair = source.acquisitions.length() == 2 &&
    source.acquisitions[0].coordinates.length() == 3 &&
    source.acquisitions[1].coordinates.length() == 3 &&
    source.acquisitions[0].coordinates[0] ==
    source.acquisitions[1].coordinates[0] &&
    source.acquisitions[0].coordinates[1] !=
    source.acquisitions[1].coordinates[1] &&
    source.acquisitions[0].coordinates[2] == 0 &&
    source.acquisitions[1].coordinates[2] == 0
  for index, item in source.acquisitions {
    guard source_acquisition_original_json(item) is Some(json) &&
      (keyed_pair || item.coordinates[2] == index) else {
      return Err(Encoding)
    }
    if delegated_reads.bind(reads => reads[index]) is Some(permit) {
      guard json is Object(fields) else { return Err(Encoding) }
      fields["delegated_read"] = permit
    }
    items.push(json)
  }
  let document : Json = {
    "authority_scope_cid": Json::string(
      client_request_authority_scope_cid(request),
    ),
    "run_definition_cid": Json::string(
      @publication.publication_contract_identity(definition),
    ),
    "environment_cid": Json::string(source.environment_cid),
    "acquisitions": Json::array(items),
  }
  // Legacy rows retain their existing geometry. Adopted rows use the same
  // byte ceiling: every JSON node needs at least one wire byte.
  let nodes = if delegated_reads is Some(_) {
    CLIENT_SOURCE_ADMISSION_EVIDENCE_BYTES
  } else {
    128
  }
  let depth = 5
  try {
    let measure = @encode.measuring_writer(
      CLIENT_SOURCE_ADMISSION_EVIDENCE_BYTES,
      nodes,
      depth,
    )
    @encode.emit_json(document, measure)
    let (size, used_nodes, used_depth) = @encode.finish_measurement_usage(
      measure,
    )
    guard before_construction(size, used_nodes, used_depth) is Ok(_) else {
      return Err(CapacityExceeded)
    }
    let writer = @encode.writer(size, used_nodes, used_depth)
    @encode.emit_json(document, writer)
    Ok(@utf8.encode(@encode.finish(writer)))
  } catch {
    @encode.OutputLimit => Err(CapacityExceeded)
    _ => Err(Encoding)
  }
}
