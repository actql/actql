///|
/// A selector against the checked logical map of the same saved Run.
/// Live inspection may bind an exact producer for a Stage input later.
struct ClientRunSamplePortSelection {
  map : Json
  step : Json
  port : Json
  mut producer : (Json, Json)?
}

///|
fn run_sample_field(value : Json, key : String) -> Json {
  match value {
    Object(fields) => fields.get(key).unwrap_or(Json::null())
    _ => Json::null()
  }
}

///|
fn run_sample_items(value : Json) -> Array[Json] {
  match value {
    Array(items) => items
    _ => []
  }
}

///|
fn run_sample_find_producer(
  map : Json,
  step_id : Json,
  port_id : Json,
) -> (Json, Json)? {
  guard run_sample_items(run_sample_field(map, "steps"))
    .iter()
    .find_first(step => run_sample_field(step, "step_id") == step_id)
    is Some(step) &&
    run_sample_items(run_sample_field(step, "ports"))
    .iter()
    .find_first(port => {
      run_sample_field(port, "role") == Json::string("output") &&
      run_sample_field(port, "port_id") == port_id
    })
    is Some(port) else {
    return None
  }
  Some((step, port))
}

///|
fn run_sample_same_carrier(input : Json, output : Json) -> Bool {
  run_sample_field(output, "carrier") == run_sample_field(input, "carrier") &&
  run_sample_field(output, "carrier_contract_cid") ==
  run_sample_field(input, "carrier_contract_cid")
}

///|
pub fn select_client_run_sample_port(
  plan_wire : String,
  selector_wire : String,
  next : Bool,
) -> Result[ClientRunSamplePortSelection, String] {
  let plan = @moonjson.parse(plan_wire) catch {
    _ => return Err("ForeignClientRunSampleOutput")
  }
  let selector = @moonjson.parse(selector_wire) catch {
    _ => return Err("ForeignClientRunSampleOutput")
  }
  let target = run_sample_field(selector, "step")
  let map = run_sample_field(plan, "logical_map")
  let steps = run_sample_items(run_sample_field(map, "steps")).filter(step => {
    match run_sample_field(target, "by") {
      String("id") =>
        run_sample_field(step, "step_id") == run_sample_field(target, "step_id")
      String("operator") =>
        run_sample_field(step, "operator") ==
        run_sample_field(target, "operator")
      _ =>
        run_sample_items(run_sample_field(step, "names")).contains(
          run_sample_field(target, "name"),
        )
    }
  })
  guard steps is [step] else { return Err("selection_required") }
  let role = run_sample_field(selector, "role")
  let input_port = run_sample_field(selector, "input_port_id")
  let ports = run_sample_items(run_sample_field(step, "ports")).filter(port => {
    run_sample_field(port, "role") == role &&
    (input_port is Null || run_sample_field(port, "port_id") == input_port)
  })
  guard ports is [port] else { return Err("selection_required") }
  guard run_sample_field(port, "carrier") == Json::string("relation") else {
    return Err("not_supported")
  }
  if role == Json::string("output") {
    return Ok({ map, step, port, producer: Some((step, port)), })
  }
  let source = run_sample_field(port, "source")
  match run_sample_field(source, "kind") {
    String("logical_output") => {
      let producer = run_sample_find_producer(
        map,
        run_sample_field(source, "step_id"),
        run_sample_field(source, "output_port_id"),
      )
      guard producer is Some((_, output)) &&
        run_sample_same_carrier(port, output) else {
        return Err("ForeignClientRunSampleOutput")
      }
      Ok({ map, step, port, producer, })
    }
    String("stage_input") if next => Ok({ map, step, port, producer: None, })
    _ => Err("not_retained")
  }
}

///|
pub fn ClientRunSamplePortSelection::bind_producer(
  self : Self,
  step_id : String,
  port_id : String,
  contract : String,
) -> Bool {
  let producer = run_sample_find_producer(
    self.map,
    Json::string(step_id),
    Json::string(port_id),
  )
  guard producer is Some((_, port)) &&
    run_sample_same_carrier(self.port, port) &&
    run_sample_field(port, "carrier_contract_cid") == Json::string(contract) &&
    (self.producer is None || self.producer == producer) else {
    return false
  }
  self.producer = producer
  true
}

///|
fn run_sample_producer_fields(step : Json, port : Json) -> Json {
  {
    "stepId": run_sample_field(step, "step_id"),
    "outputPortId": run_sample_field(port, "port_id"),
    "carrierContractCid": run_sample_field(port, "carrier_contract_cid"),
  }
}

///|
pub fn ClientRunSamplePortSelection::read_coordinates(self : Self) -> Json {
  {
    "stepId": run_sample_field(self.step, "step_id"),
    "inputOrdinal": run_sample_field(self.port, "port_ordinal"),
    "compiledPlanCid": run_sample_field(self.map, "compiled_plan_cid"),
    "logicalMapCid": run_sample_field(self.map, "self_cid"),
    "producer": match self.producer {
      Some((step, port)) => run_sample_producer_fields(step, port)
      None => Json::null()
    },
  }
}

///|
/// Compose the receipt metadata independently of the borrowed relation body.
pub fn ClientRunSamplePortSelection::view_metadata(
  self : Self,
  origin : Json,
) -> Json? {
  guard self.producer is Some((producer_step, producer_port)) else {
    return None
  }
  let source = run_sample_field(origin, "source")
  let capture = run_sample_field(origin, "capture")
  let emission = run_sample_field(origin, "emission")
  Some({
    "state": "available",
    "source": {
      "run_ref": run_sample_field(source, "run_ref"),
      "compiled_plan_cid": run_sample_field(source, "compiled_plan_cid"),
      "logical_map_cid": run_sample_field(source, "logical_map_cid"),
      "step_id": run_sample_field(self.step, "step_id"),
      "role": run_sample_field(self.port, "role"),
      "port_id": run_sample_field(self.port, "port_id"),
      "carrier": run_sample_field(source, "carrier"),
      "carrier_contract_cid": run_sample_field(source, "carrier_contract_cid"),
      "source_generation_cid": run_sample_field(source, "self_cid"),
      "original_capture_cid": run_sample_field(capture, "self_cid"),
      "producer": {
        "kind": "logical_output",
        "step_id": run_sample_field(producer_step, "step_id"),
        "output_port_id": run_sample_field(producer_port, "port_id"),
      },
    },
    "capture": {
      "strategy": run_sample_field(capture, "strategy"),
      "sampled_items": run_sample_field(emission, "sampled_items"),
      "total": run_sample_field(emission, "total"),
      "completeness": run_sample_field(emission, "completeness"),
      "truncation": run_sample_field(emission, "truncation"),
      "sample_ref_cid": run_sample_field(
        run_sample_field(origin, "reference"),
        "self_cid",
      ),
      "receipt_cid": run_sample_field(
        run_sample_field(origin, "receipt"),
        "receiptCid",
      ),
      "emission_provenance_cid": run_sample_field(emission, "self_cid"),
    },
  })
}
