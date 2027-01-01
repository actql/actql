///|
/// Encoding fixtures are not issued Run/Receipt or Store proof. The production
/// caller supplies only original contracts from its admitted capture Owner.
fn original_computation_codec_fields() -> Array[(String, String)] {
  [
    ("run_definition_wire", "original Run"),
    ("invocation_wire", "original invocation"),
    ("result_definition_wire", "original definition"),
    ("result_artifact_wire", "original artifact"),
    ("result_manifest_wire", "original manifest"),
    ("computation_receipt_wire", "original Receipt"),
  ]
}

///|
test "original computation codec preserves all six original bodies without normalization" {
  let fields = original_computation_codec_fields()
  fields[3] = ("result_artifact_wire", "e\u0301\r\n\n\r\"\\")
  let wire = original_computation_evidence_wire(fields, {
    max_wire_bytes: 4096,
    max_nodes: 100,
    max_depth: 16,
  }).unwrap()
  let value = @canonical.from_json(
    @json.parse(wire),
    100,
    16,
    4096,
    data_keys=true,
  )
  assert_eq(@canonical.object_field_count(value), Some(6))
  for (name, original) in fields {
    guard @canonical.object_field(value, name) is Some(@canonical.String(text)) else {
      fail("The encoded computation evidence must preserve the string")
    }
    assert_eq(text, original)
  }
}

///|
test "original computation codec refuses incomplete foreign and oversized inventory" {
  let limits : @checkpoint.WireLimits = {
    max_wire_bytes: 4096,
    max_nodes: 100,
    max_depth: 16,
  }
  assert_true(
    original_computation_evidence_wire([], limits) is Err(ForeignCapture),
  )
  let foreign = original_computation_codec_fields()
  foreign[2] = ("candidate_definition_wire", "candidate")
  assert_true(
    original_computation_evidence_wire(foreign, limits) is Err(ForeignCapture),
  )
  let extra = original_computation_codec_fields()
  extra.push(("extra", "extra"))
  assert_true(
    original_computation_evidence_wire(extra, limits) is Err(ForeignCapture),
  )
  let too_large = original_computation_codec_fields()
  too_large[3] = ("result_artifact_wire", "x".repeat(5000))
  assert_true(
    original_computation_evidence_wire(too_large, limits) is Err(Encoding),
  )
}
