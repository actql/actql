///|
test "retained Sample input uses its original producer even with a second compatible output" {
  let cid = (digit : String) => "sha256:" + digit.repeat(64)
  let producer = cid("1")
  let consumer = cid("2")
  let output = cid("3")
  let input = cid("4")
  let other = cid("5")
  let carrier = cid("a")
  let port = (id : String) => {
    let result : Json = {
      "port_id": Json::string(id),
      "role": "output",
      "carrier": "relation",
      "carrier_contract_cid": Json::string(carrier),
    }
    result
  }
  let original : Json = {
    "kind": "logical_output",
    "step_id": Json::string(producer),
    "output_port_id": Json::string(output),
  }
  let plan : Json = {
    "logical_map": {
      "compiled_plan_cid": Json::string(cid("b")),
      "self_cid": Json::string(cid("c")),
      "steps": [
        {
          "step_id": Json::string(producer),
          "ports": [port(other), port(output)],
        },
        {
          "step_id": Json::string(consumer),
          "ports": [
            {
              "role": "input",
              "port_id": Json::string(input),
              "port_ordinal": 0,
              "carrier": "relation",
              "carrier_contract_cid": Json::string(carrier),
              "source": original,
            },
          ],
        },
      ],
    },
  }
  let selector : Json = {
    "step": { "by": "id", "step_id": Json::string(consumer) },
    "role": "input",
    "input_port_id": Json::string(input),
  }
  let selected = @publication.select_client_run_sample_port(
    plan.stringify(),
    selector.stringify(),
    false,
  ).unwrap()
  assert_false(selected.bind_producer(producer, other, carrier))
  assert_false(selected.bind_producer(producer, output, cid("d")))
  assert_true(selected.bind_producer(producer, output, carrier))
  assert_eq(selected.read_coordinates(), {
    "stepId": Json::string(consumer),
    "inputOrdinal": 0,
    "compiledPlanCid": Json::string(cid("b")),
    "logicalMapCid": Json::string(cid("c")),
    "producer": {
      "stepId": Json::string(producer),
      "outputPortId": Json::string(output),
      "carrierContractCid": Json::string(carrier),
    },
  })
  let run : Json = {
    "namespaceId": "saved",
    "authorityScopeCid": Json::string(cid("e")),
    "runDefinitionCid": Json::string(cid("f")),
  }
  let retained : Json = {
    "source": {
      "run_ref": run,
      "compiled_plan_cid": Json::string(cid("b")),
      "logical_map_cid": Json::string(cid("c")),
      "carrier": "relation",
      "carrier_contract_cid": Json::string(carrier),
      "self_cid": Json::string(cid("6")),
    },
    "capture": {
      "strategy": "execution_prefix",
      "self_cid": Json::string(cid("7")),
    },
    "emission": {
      "sampled_items": "1",
      "total": {
        "kind": "unknown",
        "unit": "rows",
        "reason": "count_not_observed",
      },
      "completeness": "partial",
      "truncation": "unknown",
      "self_cid": Json::string(cid("8")),
    },
    "reference": { "self_cid": Json::string(cid("9")) },
    "receipt": { "receiptCid": Json::string(cid("0")) },
  }
  guard selected.view_metadata(retained) is Some(Object(view)) &&
    view["source"] is Object(source) &&
    view["capture"] is Object(capture) else {
    fail("missing retained Sample")
  }
  assert_eq(view["state"], "available")
  assert_eq(source["run_ref"], run)
  assert_eq(source["step_id"], Json::string(consumer))
  assert_eq(source["port_id"], Json::string(input))
  assert_eq(source["role"], "input")
  assert_eq(source["producer"], original)
  assert_eq(source["source_generation_cid"], Json::string(cid("6")))
  assert_eq(source["original_capture_cid"], Json::string(cid("7")))
  assert_eq(capture["emission_provenance_cid"], Json::string(cid("8")))
  assert_eq(capture["sample_ref_cid"], Json::string(cid("9")))
  assert_eq(capture["receipt_cid"], Json::string(cid("0")))
}
