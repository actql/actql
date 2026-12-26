///|
test "Model Raw selection keeps the supplied policy bytes across Unicode and newline differences" {
  // Independent Node SHA-256 values over the literal canonical UTF-8 inputs.
  let wire = name => {
    "{\"name\":\"" +
    name +
    "\",\"version\":\"actql-installed-local-policy/0.1\"}"
  }
  let selected = wire("e\u0301\\r\\n\\u0000💡")
  let cid = "sha256:c25381534f5593673267e47b83ccaf040d942ed44b4dd71251cd80286ae2b086"
  let admit = (identity, body) => {
    admit_hashed_effect_dependency_body(
      "retention_contract", identity, body, 8192, 128, 8,
    )
  }
  let originals = raw_policy_test_originals()
  let policy = seal_run_evidence_value(
    "model_raw_capture_policy",
    raw_policy_test_body().replace(
      old=captured_effect_dependency_body_cid(originals[0]),
      new=cid,
    ),
    8192,
    128,
    8,
  ).unwrap()
  originals[0] = admit(cid, selected).unwrap()
  let bind = retention => {
    bind_model_raw_capture_policy(
      policy,
      retention,
      originals[1],
      originals[2],
      originals[3],
    )
  }
  let retained = model_raw_capture_policy_originals(bind(originals[0]).unwrap())
  assert_eq(captured_effect_dependency_body_bytes(retained[0]), 73)
  assert_eq(captured_effect_dependency_body_json(retained[0]), selected)
  assert_eq(retained.length(), originals.length())
  for i, original in originals {
    assert_true(physical_equal(retained[i], original))
  }
  for
    (name, changed_cid) in [
      (
        "é\\r\\n\\u0000💡", "sha256:6f771344c7c37de3cc468691a55e672033ae35da8f23871667684835e82b7d36",
      ),
      (
        "e\u0301\\n\\u0000💡", "sha256:2298585a0cc468eb87fe4f5ae1f0b30b0b5cfbefd46a8e7f5f648440a6678bef",
      ),
      (
        "different length", "sha256:dff6443d76e343b86e78efdfa48b049c4140f0501a46adc31bbb5287fb7de416",
      ),
    ] {
    let changed = wire(name)
    assert_true(admit(cid, changed) is Err(InvalidBody))
    let other = admit(changed_cid, changed).unwrap()
    assert_true(
      bind(other)
      is Err(
        RunEvidenceReferenceMismatch(
          "model_raw_capture_policy.retention_contract_cid",
        ),
      ),
    )
  }
}
