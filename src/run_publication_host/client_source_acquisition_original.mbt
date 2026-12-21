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
fn client_source_admission_evidence_fits(
  prepared : String,
  authorization : String,
  inventory : String,
  intent : String,
) -> Bool {
  // Measure the old JSON.stringify object (four nonempty string fields).
  let mut bytes = "{\"prepared\":,\"authorization\":,\"sourceInventory\":,\"submittedIntentCid\":}"
    .length()
    .to_int64()
  for text in [prepared, authorization, inventory, intent] {
    guard @encode.quoted_string_construction_extent(text) is Some((length, _)) else {
      return false
    }
    bytes += length
  }
  bytes <= CLIENT_SOURCE_ADMISSION_EVIDENCE_BYTES.to_int64()
}

///|
fn matches_client_single_keyed_source_originals(
  original : ClientLocalNodeValuesAdmission,
  items : FixedArray[ClientSourceAcquisitionOriginal],
) -> Bool {
  guard items.length() == 2 &&
    select_client_single_keyed_acquisition(original.compiled.owner)
    is Ok(Some(keyed)) &&
    client_keyed_direct_acquisition_coordinates(keyed)
    is Some((direct_stage, direct_input, task)) &&
    client_keyed_acquisition_coordinates(keyed)
    is Some((stage, keyed_task, step)) &&
    client_keyed_acquisition_source_evidence_facts(keyed) is Some(facts) else {
    return false
  }
  let input = @checked.source_execution_subject(keyed.check).input
  let direct = items[0]
  let lookup = items[1]
  let program = client_request_program_cid(original.request)
  let parameters = client_request_parameters_cid(original.request)
  guard direct_stage == stage &&
    direct_input != input &&
    direct.coordinates == [stage, direct_input, task] &&
    lookup.coordinates == [stage, input, task] &&
    !lookup.whole_input &&
    lookup.source_ref == facts.source_ref &&
    lookup.source_contract_cid == facts.source_contract_cid &&
    lookup.carrier_schema_contract_cid == facts.carrier_schema_contract_cid &&
    lookup.source_data_policy_cid == facts.source_data_policy_cid &&
    lookup.data_classification == facts.data_classification &&
    lookup.source_view_contract_cid == facts.source_view_contract_cid else {
    return false
  }
  let bound = CLIENT_SOURCE_ADMISSION_EVIDENCE_BYTES
  try {
    let selection = @canonical.from_json(
      {
        "version": "actql-installed-keyed-selection/0.1",
        "programCid": program,
        "parametersCid": parameters,
        "coordinates": [stage, input, keyed_task, step],
        "sourceFacts": [
          facts.source_ref,
          facts.source_contract_cid,
          facts.carrier_schema_contract_cid,
          facts.source_data_policy_cid,
          facts.data_classification,
          facts.source_view_contract_cid,
        ],
      },
      32,
      3,
      bound,
      data_keys=true,
    )
    let selection_cid = @canonical.cid_value(selection, bound, 32, 3)
    lookup.selection_cids == [selection_cid, program, parameters]
  } catch {
    _ => false
  }
}

///|
fn prepare_client_source_acquisition_originals(
  original : ClientLocalNodeValuesAdmission,
  source : ClientSourceAcquisitionOriginals,
  legacy_inventory : String,
  before_construction : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[ClientJournalPhysicalMutation, ClientJournalEncodingIssue] {
  let count = source.acquisitions.length()
  let direct_count = prepared_client_acquisition_count(original.compiled.owner)
  let keyed_pair = count == 2 && direct_count == 1
  guard count > 0 &&
    count <= 2 &&
    (if keyed_pair {
      matches_client_single_keyed_source_originals(
        original,
        source.acquisitions,
      )
    } else {
      count == direct_count
    }) &&
    valid_client_request_cid(source.environment_cid) else {
    return Err(Encoding)
  }
  // A keyed JOIN can place its Direct input after the lookup input. Only
  // the checked Program can identify that original source occurrence.
  if !keyed_pair &&
    source.acquisitions.any(item => {
      !item.whole_input &&
      item.coordinates.length() > 1 &&
      item.coordinates[1] != 0
    }) {
    guard select_client_direct_acquisition_occurrences(
        original.compiled.owner,
        1000000,
      )
      is Ok(occurrences) &&
      client_direct_acquisition_occurrence_count(occurrences) == count else {
      return Err(Encoding)
    }
    for index, item in source.acquisitions {
      if !item.whole_input {
        guard client_direct_acquisition_occurrence_at(occurrences, index)
          is Some((stage, input, _)) &&
          item.coordinates == [stage, input, index] else {
          return Err(Encoding)
        }
      }
    }
  }
  if !client_source_admission_evidence_fits(
      @publication.run_evidence_value_json(original.observation.prepared()),
      @publication.run_evidence_value_json(original.observation.authorization()),
      legacy_inventory,
      client_submitted_intent_cid(original.intent),
    ) {
    return Err(CapacityExceeded)
  }
  let target = client_source_acquisition_original_point(
    original.request,
    original.definition,
  )
  encode_client_source_acquisition_originals(
    original.request,
    original.definition,
    source,
    before_construction,
  ).map(body => { target, expected_revision: None, body, })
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

///|
fn[E] read_client_saved_source_acquisition_original(
  saved : ClientLocalSavedRunOriginal,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
) -> Result[ClientJournalPhysicalExactRow, E] {
  let (_, run) = saved.run()
  let point = client_source_acquisition_original_point(
    run.request,
    run.definition,
  )
  match
    read(
      point.namespace_name,
      point.key,
      CLIENT_SOURCE_ADMISSION_EVIDENCE_BYTES.to_int64(),
    ) {
    Ok(Some(row)) if row.key == point.key &&
      row.revision == 0L &&
      !row.body.is_empty() &&
      row.body.length() <= CLIENT_SOURCE_ADMISSION_EVIDENCE_BYTES =>
      Ok({ namespace_name: point.namespace_name, row, })
    Err(issue) => Err(issue)
    _ => Err(custody_lost)
  }
}

///|
/// Confirm the exact admitted Source inventory against the selected Run's
/// immutable row. The same Read supplies that Run and this inventory.
fn[E] confirm_client_saved_source_acquisition_original(
  saved : ClientLocalSavedRunOriginal,
  source : ClientSourceAcquisitionOriginals,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  before_construction : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
  custody_lost : E,
) -> Result[ClientJournalPhysicalExactRow, ClientLocalNodeValuesStartIssue[E]] {
  let (_, run) = saved.run()
  let original = match
    read_client_saved_source_acquisition_original(saved, read, custody_lost) {
    Ok(value) => value
    Err(issue) => return Err(Observation(issue))
  }
  match
    encode_client_source_acquisition_originals(
      run.request,
      run.definition,
      source,
      before_construction,
    ) {
    Ok(body) if body == original.row.body => Ok(original)
    Ok(_) => Err(ChangedOriginal)
    Err(issue) => Err(Encoding(issue))
  }
}

///|
/// A restored Model may consume materialized Content only after verifying the
/// same checked acquisition, physical read tuple and installed connector.
pub fn[E] check_client_saved_model_source_acquisition(
  saved : ClientLocalSavedRunOriginal,
  source : ClientSourceAcquisitionOriginals,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  fund : (Int32, Int32, Int32) -> Bool,
  custody_lost : E,
) -> Bool {
  confirm_client_saved_source_acquisition_original(
    saved,
    source,
    read,
    (bytes, nodes, depth) => {
      if fund(bytes, nodes, depth) {
        Ok(())
      } else {
        Err(CapacityExceeded)
      }
    },
    custody_lost,
  )
  is Ok(_)
}

///|
/// Observation uses the same authenticated Run and immutable Source row.
/// Neither the Source's preparation nor its private binding is exposed.
pub fn[E] inspect_client_saved_source_physical_start(
  saved : ClientLocalSavedRunOriginal,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  fund : (Int32, Int32, Int32) -> Bool,
  custody_lost : E,
) -> Result[Bool, E] {
  let (_, run) = saved.run()
  if client_request_input_cid(run.request) ==
    source_free_caller_input_intent_cid() {
    return Ok(false)
  }
  let row = match
    read_client_saved_source_acquisition_original(saved, read, custody_lost) {
    Ok(original) => original.row
    Err(issue) => return Err(issue)
  }
  let maximum = CLIENT_SOURCE_ADMISSION_EVIDENCE_BYTES
  guard fund(row.body.length(), 128, 5) &&
    @source.parse_json_bytes_preserving(row.body, {
      max_input_bytes: maximum,
      max_nodes: 128,
      max_depth: 5,
    })
    is Ok(value) &&
    @decode.admit(value, {
      max_nodes: 128,
      max_depth: 5,
      max_string_bytes: maximum,
      max_total_string_bytes: maximum,
    })
    is Ok(cursor) &&
    @decode.closed_object(cursor, [
      "authority_scope_cid", "run_definition_cid", "environment_cid", "acquisitions",
    ])
    is Ok(document) &&
    @decode.lookup(document, "authority_scope_cid") is Some(scope) &&
    @decode.text(scope) is Ok(scope_cid) &&
    scope_cid == client_request_authority_scope_cid(run.request) &&
    @decode.lookup(document, "run_definition_cid") is Some(definition) &&
    @decode.text(definition) is Ok(definition_cid) &&
    definition_cid == @publication.publication_contract_identity(run.definition) &&
    @decode.lookup(document, "environment_cid") is Some(environment) &&
    @decode.text(environment) is Ok(cid) &&
    valid_client_request_cid(cid) &&
    @decode.lookup(document, "acquisitions") is Some(acquisitions) &&
    @decode.array_length(acquisitions) is Some(count) &&
    count > 0 &&
    count <= 2 else {
    return Err(custody_lost)
  }
  Ok(run.physical_start_claimed)
}
