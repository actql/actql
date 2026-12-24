///|
/// The checked installation inputs that selected one acquisition before a Run
/// was started. Retaining them lets execution use that exact configuration.
#derive(Eq)
pub(all) struct ClientInstalledDuckDBProfile {
  database_schema : String
  table : String
  query_contract_body : String
  evidence_contract_body : String
}

///|
priv enum InstalledDuckDBCandidate {
  NativeQuery
  BroadQuery
}

///|
fn InstalledDuckDBCandidate::name(self : Self) -> String {
  match self {
    NativeQuery => "nativeQuery"
    BroadQuery => "broadQuery"
  }
}

///|
fn InstalledDuckDBCandidate::slots(self : Self) -> Int32 {
  match self {
    NativeQuery => 7
    BroadQuery => 8
  }
}

///|
priv struct InstalledDuckDBEstimate {
  requirement_cid : String
  source : (String, String, String, String)
  estimate : ClientDuckDBAcquisitionEstimate
  original : Json
}

///|
struct InstalledDuckDBPlanning {
  priority : Array[String]?
  native : InstalledDuckDBEstimate?
  broad : InstalledDuckDBEstimate?
}

///|
priv suberror InvalidInstalledDuckDBPlanning {
  InvalidInstalledDuckDBPlanning
}

///|
fn installed_duckdb_fields(
  value : Json,
  required : ArrayView[String],
) -> Map[String, Json] raise InvalidInstalledDuckDBPlanning {
  guard value is Object(fields) &&
    fields.length() == required.length() &&
    required.iter().all(name => fields.contains(name)) else {
    raise InvalidInstalledDuckDBPlanning
  }
  fields
}

///|
fn installed_duckdb_quantity(
  value : Json,
) -> Int64? raise InvalidInstalledDuckDBPlanning {
  match value {
    Null => None
    Number(number, ..) if number >= 0.0 &&
      number <= 9007199254740991.0 &&
      number.trunc() == number &&
      !(number == 0.0 && 1.0 / number < 0.0) => Some(number.to_int64())
    _ => raise InvalidInstalledDuckDBPlanning
  }
}

///|
fn installed_duckdb_text(
  value : Json,
  maximum : Int32,
) -> String raise InvalidInstalledDuckDBPlanning {
  guard value is String(text) && !text.is_empty() && text.length() <= maximum else {
    raise InvalidInstalledDuckDBPlanning
  }
  text
}

///|
fn installed_duckdb_estimate(
  original : Json,
  candidate : InstalledDuckDBCandidate,
) -> InstalledDuckDBEstimate raise InvalidInstalledDuckDBPlanning {
  let fields = installed_duckdb_fields(
    original,
    ["inputConditions", "unit", "basis", "estimates", "quantities"][:],
  )
  let conditions = installed_duckdb_fields(
    fields["inputConditions"],
    ["requirementCid", "source"][:],
  )
  let requirement_cid = installed_duckdb_text(conditions["requirementCid"], 71)
  let source = installed_duckdb_fields(
    conditions["source"],
    ["database", "schema", "sourceRef", "table"][:],
  )
  let basis = installed_duckdb_text(fields["basis"], 1024)
  guard requirement_cid.length() == 71 &&
    requirement_cid.has_prefix("sha256:") &&
    requirement_cid[7:]
    .iter()
    .all(c => (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f')) &&
    fields["unit"] is String("milliseconds") &&
    !basis.trim().is_empty() &&
    fields["estimates"] is Array(entries) &&
    entries.length() <= 11 else {
    raise InvalidInstalledDuckDBPlanning
  }
  let quantities = installed_duckdb_fields(
    fields["quantities"],
    ["moneyUnits", "retainedBytes", "transferBytes"][:],
  )
  let estimates : Array[@cost.SerialEstimateLine] = []
  for entry in entries {
    let line = installed_duckdb_fields(entry, ["workSlots", "milliseconds"][:])
    guard line["workSlots"] is Array(slots) && slots.length() <= 11 else {
      raise InvalidInstalledDuckDBPlanning
    }
    let work_slots : Array[Int32] = []
    for slot in slots {
      guard slot is Number(number, ..) &&
        number >= 0.0 &&
        number < candidate.slots().to_double() &&
        number.trunc() == number else {
        raise InvalidInstalledDuckDBPlanning
      }
      work_slots.push(number.to_int())
    }
    estimates.push({
      work_slots,
      milliseconds: installed_duckdb_quantity(line["milliseconds"]),
    })
  }
  {
    requirement_cid,
    source: (
      installed_duckdb_text(source["database"], 4096),
      installed_duckdb_text(source["schema"], 4096),
      installed_duckdb_text(source["sourceRef"], 4096),
      installed_duckdb_text(source["table"], 4096),
    ),
    estimate: {
      estimates,
      quantities: {
        transfer_bytes: installed_duckdb_quantity(quantities["transferBytes"]),
        retained_bytes: installed_duckdb_quantity(quantities["retainedBytes"]),
        money_units: installed_duckdb_quantity(quantities["moneyUnits"]),
      },
    },
    original,
  }
}

///|
/// Admit the installation's optional cost evidence before a checked Source is
/// selected. A checked policy owns typed estimates and their diagnostic DATA.
pub fn check_installed_duckdb_planning(
  original : Json,
) -> InstalledDuckDBPlanning? {
  try {
    guard original is Object(fields) && fields.length() == 2 else {
      raise InvalidInstalledDuckDBPlanning
    }
    match fields.get("policy") {
      Some(String("priority")) => {
        guard fields.get("priority")
          is Some(Array([String(first), String(second)])) &&
          (
            (first == "nativeQuery" && second == "broadQuery") ||
            (first == "broadQuery" && second == "nativeQuery")
          ) else {
          raise InvalidInstalledDuckDBPlanning
        }
        Some({ priority: Some([first, second]), native: None, broad: None, })
      }
      Some(String("estimatedLatency")) => {
        guard fields.get("candidates") is Some(Object(candidates)) &&
          candidates
          .keys()
          .all(name => name == "nativeQuery" || name == "broadQuery") else {
          raise InvalidInstalledDuckDBPlanning
        }
        let native = match candidates.get("nativeQuery") {
          Some(value) => Some(installed_duckdb_estimate(value, NativeQuery))
          None => None
        }
        let broad = match candidates.get("broadQuery") {
          Some(value) => Some(installed_duckdb_estimate(value, BroadQuery))
          None => None
        }
        Some({ priority: None, native, broad, })
      }
      _ => None
    }
  } catch {
    InvalidInstalledDuckDBPlanning => None
  }
}

///|
fn installed_duckdb_unknown_estimate() -> ClientDuckDBAcquisitionEstimate {
  {
    estimates: [],
    quantities: {
      transfer_bytes: None,
      retained_bytes: None,
      money_units: None,
    },
  }
}

///|
fn installed_duckdb_evidence(
  candidate : InstalledDuckDBCandidate,
  evidence : InstalledDuckDBEstimate?,
  requirement_cid : String,
  source : (String, String, String, String),
  missing : Array[(String, String)],
  admitted : Map[String, Json],
) -> ClientDuckDBAcquisitionEstimate {
  let name = candidate.name()
  guard evidence is Some(evidence) else {
    missing.push((name, name + ".evidence"))
    return installed_duckdb_unknown_estimate()
  }
  let before = missing.length()
  if requirement_cid != evidence.requirement_cid {
    missing.push((name, name + ".inputConditions.requirementCid"))
  }
  let (database, schema, source_ref, table) = source
  let (given_database, given_schema, given_ref, given_table) = evidence.source
  for
    (key, given, actual) in [
      ("database", given_database, database),
      ("schema", given_schema, schema),
      ("sourceRef", given_ref, source_ref),
      ("table", given_table, table),
    ] {
    if given != actual {
      missing.push((name, name + ".inputConditions.source." + key))
    }
  }
  if missing.length() != before {
    return installed_duckdb_unknown_estimate()
  }
  admitted[name] = evidence.original
  evidence.estimate
}

///|
struct InstalledDuckDBAcquisition {
  selection : ClientDuckDBAcquisitionSelection
  document : String
}

///|
fn select_installed_duckdb_offers(
  offers : ClientDuckDBAcquisitionOffers,
  priority : Array[String]?,
) -> Result[ClientDuckDBAcquisitionSelection, ClientDuckDBAcquisitionIssue] {
  let (registry, original, candidates, keys) = client_duckdb_acquisition_inventory(
    offers,
  )
  match
    @planning.plan_named_acquisition(
      registry,
      original,
      candidates,
      keys,
      ["nativeQuery", "broadQuery"],
      priority,
      100,
    ) {
    Ok(outcome) =>
      bind_client_duckdb_acquisition_choice(
        offers,
        outcome,
        priority is Some(_),
      )
    Err(_) => Err(Selection)
  }
}

///|
/// Keep the resident exact-first preference, with the same installed planner
/// excluding an unsupported candidate before binding a physical choice.
pub fn prepare_client_resident_duckdb_acquisition(
  declared : @connector.CapabilityDescription,
  requirement : @planning.QueryRequirement,
  profile : ClientInstalledDuckDBProfile,
  installed_planning? : (String, InstalledDuckDBPlanning),
  admitted? : @planning.QueryEvidenceContracts,
) -> Result[CaptureConfiguration, ClientDuckDBAcquisitionIssue] {
  if installed_planning is Some((database, planning)) {
    let (source_ref, _) = @planning.query_requirement_source(requirement)
    return select_installed_duckdb_acquisition(
      declared,
      requirement,
      database,
      profile.database_schema,
      profile.table,
      source_ref,
      profile.query_contract_body,
      profile.evidence_contract_body,
      Some(planning),
      admitted?,
    ).bind(acquisition => {
      configured_resident_duckdb_capture(acquisition.selection)
    })
  }
  let unknown = installed_duckdb_unknown_estimate()
  prepare_client_duckdb_acquisition_offers(
    declared,
    requirement,
    profile.database_schema,
    profile.table,
    profile.query_contract_body,
    profile.evidence_contract_body,
    unknown,
    unknown,
    admitted?,
  )
  .bind(offers => {
    select_installed_duckdb_offers(offers, Some(["nativeQuery", "broadQuery"]))
  })
  .bind(configured_resident_duckdb_capture)
}

///|
fn configured_resident_duckdb_capture(
  selected : ClientDuckDBAcquisitionSelection,
) -> Result[CaptureConfiguration, ClientDuckDBAcquisitionIssue] {
  match (selected.native, selected.broad, selected.outcome) {
    (Some(native), None, _) => Ok(native_capture_configuration(native))
    (None, Some(broad), _) => Ok(broad_capture_configuration(broad))
    (None, None, @planning.Deferred) => Err(Deferred)
    (None, None, @planning.NoCandidates) => Err(NoCandidates)
    _ => Err(Selection)
  }
}

///|
/// Resolve the exact Source against its Site-owned planning policy. Missing
/// evidence remains unknown and cannot make an unsupported acquisition eligible.
pub fn select_installed_duckdb_acquisition(
  declared : @connector.CapabilityDescription,
  requirement : @planning.QueryRequirement,
  database : String,
  schema : String,
  table : String,
  source_ref : String,
  query_contract : String,
  evidence_contract : String,
  planning : InstalledDuckDBPlanning?,
  admitted? : @planning.QueryEvidenceContracts,
) -> Result[InstalledDuckDBAcquisition, ClientDuckDBAcquisitionIssue] {
  let priority = planning.bind(value => value.priority)
  let missing : Array[(String, String)] = []
  let evidence : Map[String, Json] = Map([])
  let requirement_cid = @planning.query_requirement_cid(requirement)
  let source = (database, schema, source_ref, table)
  let (native, broad) = if priority is Some(_) {
    (installed_duckdb_unknown_estimate(), installed_duckdb_unknown_estimate())
  } else {
    (
      installed_duckdb_evidence(
        NativeQuery,
        planning.bind(value => value.native),
        requirement_cid,
        source,
        missing,
        evidence,
      ),
      installed_duckdb_evidence(
        BroadQuery,
        planning.bind(value => value.broad),
        requirement_cid,
        source,
        missing,
        evidence,
      ),
    )
  }
  let offers = match
    prepare_client_duckdb_acquisition_offers(
      declared,
      requirement,
      schema,
      table,
      query_contract,
      evidence_contract,
      native,
      broad,
      admitted?,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  select_installed_duckdb_offers(offers, priority).map(selection => {
    let document = client_duckdb_selection_fields(selection)
    let fields : Array[String] = selection.missing.copy()
    for (candidate, field) in missing {
      if selection.names.contains(candidate) {
        fields.push(field)
      }
    }
    document["missing"] = Json(fields)
    if priority is Some(order) {
      document["policy"] = Json::string("priority")
      document["priority"] = Json(order)
    } else {
      document["policy"] = Json::string("estimatedLatency")
    }
    document["evidence"] = Json::object(evidence)
    { selection, document: Json::object(document).stringify(), }
  })
}

///|
pub(all) enum InstalledDuckDBDispatch {
  Native(NativeHostConfiguration)
  Broad(BroadHostConfiguration)
  Deferred
  Unavailable
}

///|
pub fn installed_duckdb_dispatch(
  acquisition : InstalledDuckDBAcquisition,
) -> InstalledDuckDBDispatch {
  let selected = acquisition.selection
  match (selected.native, selected.broad, selected.outcome) {
    (Some(configuration), _, _) => Native(configuration)
    (_, Some(configuration), _) => Broad(configuration)
    (_, _, @planning.Deferred) => Deferred
    _ => Unavailable
  }
}

///|
pub fn installed_duckdb_selection_document(
  acquisition : InstalledDuckDBAcquisition,
) -> String {
  acquisition.document
}
