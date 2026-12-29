///|
// Private constructor-level fixture only, not an admitted public Run chain.
fn extent_metadata_fixture() -> PublicationContract {
  let wire = "{\"n\":1}"
  {
    name: "fixture",
    identity_field: "cid",
    replay_wire_digest: None,
    identity: "fixture",
    wire: Some(wire),
    value: parse_contract_wire(wire, 100, 10, 4).unwrap(),
    wire_usage: Some((7, 2, 1)),
  }
}

///|
test "captured context extent counts repeated snapshot occurrences and row-shaped work" {
  let metadata = extent_metadata_fixture()
  let authoring : RunEvidenceValue = {
    name: "authoring_context",
    identity: "fixture",
    wire: publication_contract_json(metadata),
    wire_usage: None, // This private fixture is not an admitted bound witness.
    value: metadata.value,
  }
  let mut prior_nodes = None
  for count in [0, 10001, 100000] {
    let wire = "[" + Array::make(count, "{\"n\":1}").join(",") + "]"
    let value = parse_contract_wire(wire, 2000000, 300001, 4).unwrap()
    let logical = @sha.text_hex(
      "{\"sort\":\"relation\",\"value\":" + wire + "}",
    ).unwrap()
    let artifact_wire = "{\"actual_row_count\":\{count},\"logical_result_cid\":\"sha256:\{logical}\"}"
    let artifact = {
      ..metadata,
      name: "result_artifact",
      wire: Some(artifact_wire),
      value: parse_contract_wire(artifact_wire, 256, 4, 2).unwrap(),
      wire_usage: Some((artifact_wire.length(), 3, 1)),
    }
    let snapshot : CapturedResultSnapshot = {
      name: "answer",
      definition: metadata,
      artifact,
      physical_sha256: Some(@sha.text_hex(wire).unwrap()),
      rows: Some(value),
      replay: None,
      row_count: count,
      fields: ["n"],
      row_wire_bytes: wire.length(),
      row_nodes: 1 + 2 * count,
      row_depth: if count == 0 {
        1
      } else {
        2
      },
    }
    assert_true(
      captured_plain_run_construction_extent(
        metadata,
        [{ ..snapshot, row_nodes: 0, }],
        authoring,
        [],
      )
      is None,
    )
    let one = captured_plain_run_construction_extent(
      metadata,
      [snapshot],
      authoring,
      [],
    ).unwrap()
    let repeated = { ..snapshot, name: "other", }
    let twice = captured_plain_run_construction_extent(
      metadata,
      [snapshot, repeated],
      authoring,
      [],
    ).unwrap()
    assert_true(
      twice.max_wire_bytes >=
      one.max_wire_bytes + captured_result_payload_wire_bound.to_int(),
    )
    assert_true(twice.max_nodes >= one.max_nodes + 5)
    let context = start_effect_context_preparation(
      [snapshot],
      [],
      [],
      { bodies: [], roots: [], wire: "[]", },
      [],
      authoring,
      [],
      None,
      [],
      one.max_wire_bytes,
      one.max_nodes,
      one.max_depth,
      publication_evidence_workspace(one.max_nodes),
    ).unwrap()
    let mut done = false
    for _ in 0..<100000 {
      if context.advance(256).unwrap().0 {
        done = true
        break
      }
    }
    assert_true(done)
    let body = context.finish().unwrap()
    let writer = @encode.measuring_writer(
      one.max_wire_bytes,
      one.max_nodes,
      one.max_depth,
    ) catch {
      _ => abort("invalid extent")
    }
    @json.emit_value(body, writer) catch {
      _ => abort("context exceeded extent")
    }
    let (bytes, nodes, depth) = @encode.finish_measurement_usage(writer) catch {
      _ => abort("measurement failed")
    }
    assert_true(
      bytes <= one.max_wire_bytes &&
      nodes <= one.max_nodes &&
      depth <= one.max_depth,
    )
    if prior_nodes is Some(prior) {
      assert_eq(nodes, prior)
    }
    prior_nodes = Some(nodes)
  }
}
