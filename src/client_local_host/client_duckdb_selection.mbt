///|
/// Trusted Host estimates for one existing physical implementation. Quantities
/// are optional evidence, never authority, reservations, or latency weights.
pub(all) struct ClientDuckDBAcquisitionEstimate {
  estimates : Array[@cost.SerialEstimateLine]
  quantities : @connector.QueryQuantities
}

///|
/// Retains the exact proposed candidate and its configured physical payload.
/// A diagnostic name or canonical requirement CID cannot recreate this owner.
struct ClientDuckDBAcquisitionSelection {
  requirement : @planning.QueryRequirement
  candidates : Array[@planning.AcquisitionCandidate[@planning.QueryRequirement]]
  names : Array[String]
  outcome : @planning.AcquisitionSelection[@planning.QueryRequirement]
  native : @duckdb_host.NativeHostConfiguration?
  broad : @duckdb_host.BroadHostConfiguration?
  native_supported : Bool
  broad_supported : Bool
  estimates : Json
  selection_basis : String
  missing : Array[String]
}

///|
/// The exact connector offers and the data needed to configure the winning
/// implementation. Only the Planner turns the offers into a choice.
struct ClientDuckDBAcquisitionOffers {
  registry : @connector.CapabilityRegistry
  requirement : @planning.QueryRequirement
  contracts : @planning.QueryEvidenceContracts
  receipts : @planning.QueryTwoReceiptContract
  candidates : Array[@planning.AcquisitionCandidate[@planning.QueryRequirement]]
  names : Array[String]
  native : @planning.PreparedAcquisition[
    @planning.QueryRequirement,
    @duckdb_query.DuckDBNativePreparation,
  ]?
  broad : @planning.PreparedAcquisition[
    @planning.QueryRequirement,
    @duckdb_query.DuckDBQueryPreparation,
  ]?
  estimates : Json
  missing : Array[String]
}

///|
/// Prepare both real paths before choosing once. Unsupported Native work is
/// excluded before comparison; malformed estimates fail instead of silently
/// becoming capability absence. No I/O or execution-time fallback occurs here.
pub fn prepare_client_duckdb_acquisition_offers(
  requirement : @planning.QueryRequirement,
  database_schema : String,
  table : String,
  query_contract_body : String,
  evidence_contract_body : String,
  two_receipt_contract_body : String,
  native_estimate : ClientDuckDBAcquisitionEstimate,
  broad_estimate : ClientDuckDBAcquisitionEstimate,
) -> Result[ClientDuckDBAcquisitionOffers, ClientDuckDBAcquisitionIssue] {
  let (contracts, receipts, preparation, registry) = match
    prepare_client_duckdb_acquisition_parts(
      requirement, database_schema, table, query_contract_body, evidence_contract_body,
      two_receipt_contract_body,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @connector.capability_registration_at(registry, 0) is Some(registration) else {
    return Err(Registration)
  }
  guard validate_client_duckdb_estimate(native_estimate, 11) &&
    validate_client_duckdb_estimate(broad_estimate, 8) else {
    return Err(Candidate)
  }
  let context = match
    @duckdb_host.prepare_native_source_evidence_context(requirement) {
    Ok(value) => value
    Err(_) => return Err(InvalidContracts)
  }
  let native_candidate = if @duckdb_host.source_evidence_context_supports(
      context,
      @planning.query_two_receipt_contract_cid(receipts),
    ) {
    match
      @duckdb_query.duckdb_native_candidate(
        registration,
        preparation,
        native_estimate.estimates,
        native_estimate.quantities,
        100,
      ) {
      Ok(value) => Some(value)
      Err(Unsupported(_)) => None
      Err(Planning(_)) => return Err(Candidate)
    }
  } else {
    None
  }
  let broad_candidate = if @duckdb_host.source_evidence_context_supports(
      context,
      @planning.query_evidence_contract_identity(),
    ) {
    match
      @duckdb_query.duckdb_broad_candidate(
        registration,
        preparation,
        broad_estimate.estimates,
        broad_estimate.quantities,
        100,
      ) {
      Ok(value) => Some(value)
      Err(_) => return Err(Candidate)
    }
  } else {
    None
  }
  let candidates = []
  let names = []
  if native_candidate is Some(candidate) {
    candidates.push(@planning.prepared_acquisition_candidate(candidate))
    names.push("nativeQuery")
  }
  if broad_candidate is Some(candidate) {
    candidates.push(@planning.prepared_acquisition_candidate(candidate))
    names.push("broadQuery")
  }
  let missing = []
  for index in 0..<candidates.length() {
    let estimate = if names[index] == "nativeQuery" {
      native_estimate
    } else {
      broad_estimate
    }
    let slots = if names[index] == "nativeQuery" { 11 } else { 8 }
    for slot in 0..<slots {
      let mut known = false
      for line in estimate.estimates {
        if line.work_slots.contains(slot) && line.milliseconds is Some(_) {
          known = true
        }
      }
      if !known {
        missing.push(
          names[index] + ".workSlots[" + slot.to_string() + "].milliseconds",
        )
      }
    }
  }
  Ok({
    registry,
    requirement,
    contracts,
    receipts,
    candidates,
    names,
    native: native_candidate,
    broad: broad_candidate,
    missing,
    estimates: {
      "nativeQuery": client_duckdb_estimate_json(native_estimate),
      "broadQuery": client_duckdb_estimate_json(broad_estimate),
    },
  })
}

///|
pub fn client_duckdb_acquisition_inventory(
  offers : ClientDuckDBAcquisitionOffers,
) -> (
  @connector.CapabilityRegistry,
  @planning.QueryRequirement,
  Array[@planning.AcquisitionCandidate[@planning.QueryRequirement]],
  Array[String],
) {
  (
    offers.registry,
    offers.requirement,
    offers.candidates.copy(),
    offers.names.copy(),
  )
}

///|
pub fn bind_client_duckdb_acquisition_choice(
  offers : ClientDuckDBAcquisitionOffers,
  outcome : @planning.AcquisitionSelection[@planning.QueryRequirement],
  explicit_priority : Bool,
) -> Result[ClientDuckDBAcquisitionSelection, ClientDuckDBAcquisitionIssue] {
  let requirement = offers.requirement
  let mut native = None
  let mut broad = None
  if outcome is Proposed(choice) {
    if offers.native is Some(candidate) &&
      @planning.acquisition_choice_payload(choice, candidate) is Some(_) {
      native = Some(
        configure_client_duckdb_native(
          requirement,
          offers.receipts,
          choice,
          candidate,
        ),
      )
    } else if offers.broad is Some(candidate) &&
      @planning.acquisition_choice_payload(choice, candidate) is Some(_) {
      broad = Some(
        configure_client_duckdb_broad(
          requirement,
          offers.contracts,
          choice,
          candidate,
        ),
      )
    } else {
      return Err(Selection)
    }
  }
  Ok({
    requirement,
    candidates: offers.candidates,
    names: offers.names,
    outcome,
    native,
    broad,
    native_supported: offers.native is Some(_),
    broad_supported: offers.broad is Some(_),
    selection_basis: if offers.candidates.length() == 1 {
      "onlyEligible"
    } else if explicit_priority {
      "explicitPriority"
    } else {
      "estimatedLatency"
    },
    missing: offers.missing,
    estimates: offers.estimates,
  })
}

///|
pub fn client_duckdb_selection_native(
  selected : ClientDuckDBAcquisitionSelection,
) -> @duckdb_host.NativeHostConfiguration? {
  selected.native
}

///|
pub fn client_duckdb_selection_broad(
  selected : ClientDuckDBAcquisitionSelection,
) -> @duckdb_host.BroadHostConfiguration? {
  selected.broad
}

///|
/// Bounded diagnostic projection of the actual common choice. Candidate names
/// identify physical realizations; positions are local comparison addresses.
/// Neither is a canonical identity or a substitute for the live typed owner.
pub fn client_duckdb_selection_document(
  selected : ClientDuckDBAcquisitionSelection,
) -> String {
  let candidates : Array[Json] = []
  for index in 0..<selected.candidates.length() {
    let candidate = selected.candidates[index]
    let duration = match @planning.acquisition_candidate_duration(candidate) {
      Complete(value) => Json::string(value.to_string())
      Unknown => Json::null()
    }
    let quantities = @planning.acquisition_candidate_quantities(candidate)
    let quantity = fn(value : Int64?) -> Json {
      match value {
        Some(value) => Json::string(value.to_string())
        None => Json::null()
      }
    }
    candidates.push({
      "candidate": selected.names[index],
      "index": index,
      "registration": @connector.capability_registration_selection_key(
        @planning.acquisition_candidate_registration(candidate),
      ),
      "milliseconds": duration,
      "transferBytes": quantity(quantities.transfer_bytes),
      "retainedBytes": quantity(quantities.retained_bytes),
      "moneyUnits": quantity(quantities.money_units),
    })
  }
  let (status, reason, index) = match selected.outcome {
    Deferred => ("deferred", "Deferred", None)
    NoCandidates => ("no_candidates", "NoCandidates", None)
    Proposed(choice) =>
      match @planning.acquisition_choice_reason(choice) {
        EstimatedFastest(index, _) =>
          ("selected", "EstimatedFastest", Some(index))
        HostPreferred(index) => ("selected", "HostPreferred", Some(index))
        _ => ("invalid", "Invalid", None)
      }
  }
  let document : Json = {
    "requirementCid": @planning.query_requirement_cid(selected.requirement),
    "status": status,
    "reason": reason,
    "selectionBasis": selected.selection_basis,
    "missing": selected.missing,
    "selectedIndex": match index {
      Some(value) => Json::number(value.to_double())
      None => Json::null()
    },
    "selectedCandidate": match index {
      Some(value) => Json::string(selected.names[value])
      None => Json::null()
    },
    "nativeSupported": selected.native_supported,
    "broadSupported": selected.broad_supported,
    "estimates": selected.estimates,
    "candidates": candidates,
  }
  document.stringify()
}

///|
fn validate_client_duckdb_estimate(
  estimate : ClientDuckDBAcquisitionEstimate,
  slots : Int32,
) -> Bool {
  @cost.assess_serial(slots, estimate.estimates, 100) is Ok(_) &&
  @connector.valid_quantity(estimate.quantities.transfer_bytes) &&
  @connector.valid_quantity(estimate.quantities.retained_bytes) &&
  @connector.valid_quantity(estimate.quantities.money_units)
}

///|
fn client_duckdb_estimate_json(
  estimate : ClientDuckDBAcquisitionEstimate,
) -> Json {
  let lines : Array[Json] = []
  for line in estimate.estimates {
    lines.push({
      "workSlots": line.work_slots,
      "milliseconds": client_duckdb_quantity_json(line.milliseconds),
    })
  }
  {
    "estimates": lines,
    "quantities": {
      "transferBytes": client_duckdb_quantity_json(
        estimate.quantities.transfer_bytes,
      ),
      "retainedBytes": client_duckdb_quantity_json(
        estimate.quantities.retained_bytes,
      ),
      "moneyUnits": client_duckdb_quantity_json(estimate.quantities.money_units),
    },
  }
}

///|
/// Bounded structural ABI for the trusted Host. The common estimator validates
/// slot coverage; this constructor only preserves the supplied typed inputs.
pub fn client_duckdb_acquisition_estimate(
  work_slots : Array[Array[Int32]],
  milliseconds : Array[Int64?],
  quantities : Array[Int64?],
) -> Result[ClientDuckDBAcquisitionEstimate, ClientDuckDBAcquisitionIssue] {
  if work_slots.length() != milliseconds.length() ||
    work_slots.length() > 100 ||
    quantities.length() != 3 {
    return Err(Candidate)
  }
  let estimates : Array[@cost.SerialEstimateLine] = []
  for index in 0..<work_slots.length() {
    if work_slots[index].length() > 11 {
      return Err(Candidate)
    }
    estimates.push({
      work_slots: work_slots[index].copy(),
      milliseconds: milliseconds[index],
    })
  }
  Ok({
    estimates,
    quantities: {
      transfer_bytes: quantities[0],
      retained_bytes: quantities[1],
      money_units: quantities[2],
    },
  })
}

///|
fn client_duckdb_quantity_json(value : Int64?) -> Json {
  match value {
    Some(value) => Json::string(value.to_string())
    None => Json::null()
  }
}
