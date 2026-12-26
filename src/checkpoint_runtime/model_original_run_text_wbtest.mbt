///|
fn model_original_text_scope(
  expected : String,
  changed_cid : String,
) -> @publication.BoundModelInvocationScope raise {
  let (admission, definition) = read_model_original_run(expected)
  let scope = model_changed(
    model_evidence_of("model_invocation_scope"),
    "run_definition_cid",
    Some(Json::string(changed_cid)),
  ).unwrap()
  @publication.bind_model_invocation_scope(
    admission,
    definition,
    scope,
    model_evidence_of("model_provider_binding"),
    model_evidence_of("model_input_artifact"),
    [model_evidence_of("slot0"), model_evidence_of("slot1")],
    model_boundary_fixture(),
  ).unwrap()
}

///|
test "Model original Run preserves nested text and line endings through admission and readback" {
  // Node JSON.stringify and SHA-256 over the independent model-resolution-crypto
  // fixture pin the definition CIDs and the five-wire envelope sizes. The run
  // ID carries the plain scalar and the namespace carries its nested JSON.
  let original_run = model_fixture_wire("original_run")
  let definition = model_fixture_wire("run_definition")
  let original_cid = "sha256:c73f7bb651f7d489c0125dc8e6305beed9600a516a40e5437afdf6a85004b0a7"
  for
    (text, cid, bytes) in [
      (
        "é", "sha256:643c05b5a022c213518442aa3082d6b88086499db52523a247d09eb379184e43",
        3737,
      ),
      (
        "e\u0301", "sha256:5ea6ef2b480e825a35c99e9c2cf2948744b4a500bfc96d2a63781ec0f7e7db28",
        3742,
      ),
      (
        "\r", "sha256:18452c860209f369a06ae8f21952df3c0aef6cd46be3a3e894ea212a947e2c1d",
        3750,
      ),
      (
        "\n", "sha256:ecfce61ece9ec9f55365d32b7dc4394f88001fa80c689d8e265fe036509afd4e",
        3750,
      ),
      (
        "\r\n", "sha256:77456737eda11a644c6113732988f9899574a6dc8d5f52e606573a1fdb9d5ca9",
        3773,
      ),
      (
        "a\rb", "sha256:de66872214525efbcee884aded2fdb30f22faf8068042ba44f2f1c04d8a0f57d",
        3760,
      ),
      (
        "a\nb", "sha256:fb2692b68372b7d31117ee13b5639e717b09ee215ea71e8b872111724d7445d8",
        3760,
      ),
      (
        "a\r\nb", "sha256:05f0560b6aecde3fba5695d7952a208a3622bf4a8c44e2d49c85f55536b16e2a",
        3783,
      ),
      (
        "nested e\u0301 é\r\n\r\n", "sha256:08edf7fd36e7175f83ec3833ca3b68e3303b7bf44b1363a6c7feb11cd9f0eb13",
        3884,
      ),
    ] {
    let token = Json::string(text).stringify()
    let nested =
      $|{"text":\{token},"nested":[{"text":\{token}},{"child":{"text":\{token}}},{"values":[\{token}]}]}
    let selected = definition
      .replace(old="\"run-model\"", new=token)
      .replace(old="\"scope-model\"", new=Json::string(nested).stringify())
      .replace(old=original_cid, new=cid)
    let expected = original_run.replace(
      old=Json::string(definition).stringify(),
      new=Json::string(selected).stringify(),
    )
    let bound = model_original_text_scope(expected, cid)
    let (run_id, bound_cid, _) = @publication.model_invocation_scope_run(bound)
    assert_eq(run_id, text)
    assert_eq(bound_cid, cid)
    let wire = @publication.bound_model_scope_original_wire(bound, bytes, (
      _,
      _,
      _,
    ) => true).unwrap()
    assert_eq(wire, expected)
    assert_eq(@utf8.encode(wire).length(), bytes)
    let (_, restored) = read_model_original_run(wire)
    assert_eq(@publication.run_definition_namespace(restored), Some(nested))
  }
}

///|
test "Model original nested template text survives with the matching preparation and authorization" {
  // The original template keeps its infer contract. Pin the additional profile
  // and the four affected identities independently with Node JSON and SHA-256.
  let nested = "{\"text\":\"é e\u0301 a\\rb a\\nb a\\r\\nb\",\"nested\":{\"values\":[\"é\",\"e\u0301\",\"a\\rb\",\"a\\nb\",\"a\\r\\nb\"]}}"
  let profile =
    $|{"contract_cid":"sha256:cf6db25f4399095907eb990d33bd542dfedd460ddc1513fc42bdccab67267a7d","profile_id":\{Json::string(nested).stringify()}}
  let template = model_fixture_wire("bound_invocation_template")
  let selected = template.replace(old="}]", new="}," + profile + "]")
  let definition_cid = "sha256:1fb561d5b3b6db6733e2fd67090ee2657479d5a83a092902d65f50b2aafa680a"
  let expected = model_fixture_wire("original_run")
    .replace(
      old=Json::string(template).stringify(),
      new=Json::string(selected).stringify(),
    )
    .replace_all(
      old="sha256:4ffe26fb91a1c21b2ca0fcf16c4a36d3920dfa8d5d57c427ada53c4b3bc89177",
      new="sha256:fcfa2656a9fb7b86589a6dd0a94c77b14f9e12c87fb94c9701688f1a11b712f0",
    )
    .replace_all(
      old="sha256:c95d090f747e9cbc5f87dacfa182c3635d9d00871321c2fca56b64166c81dbdc",
      new="sha256:faafa60729a3c145e198949e757e48d006282f76cb7dbfe2d6b086a4813041f2",
    )
    .replace_all(
      old="sha256:1ccbdc19418209cfb978c23a935b365538aab29d224c6ca80e67bdd7414345b6",
      new="sha256:9cd2a0a2b06df6a56ef7280d464be48b87203bb6957d7416736be5950065a212",
    )
    .replace_all(
      old="sha256:c73f7bb651f7d489c0125dc8e6305beed9600a516a40e5437afdf6a85004b0a7",
      new=definition_cid,
    )
  let bound = model_original_text_scope(expected, definition_cid)
  let wire = @publication.bound_model_scope_original_wire(bound, 3898, (_, _, _) => {
    true
  }).unwrap()
  assert_eq(wire, expected)
  assert_eq(@utf8.encode(wire).length(), 3898)
}
