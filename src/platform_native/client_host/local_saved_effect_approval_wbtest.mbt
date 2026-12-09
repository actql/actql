///|
fn saved_effect_review_fields(
  wire : String,
  limits : @checkpoint.WireLimits,
) -> Result[@decode.ObjectView, NativeClientRunJournalIssue] {
  let source = match
    @source.parse_json_bytes_preserving(@utf8.encode(wire), {
      max_input_bytes: limits.max_wire_bytes,
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
    }) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  let cursor = match
    @decode.admit(source, {
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
      max_string_bytes: limits.max_wire_bytes,
      max_total_string_bytes: limits.max_wire_bytes,
    }) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  saved_effect_review_fields_from_cursor(cursor)
}

///|
fn saved_effect_review_codec_fixture() -> String {
  (
    // Codec DATA only: these deliberately are not admitted computation bodies,
    // a persisted Checkpoint, a current approval scope or a signing authority.
    #|{"version":"actql-native-local-effect-review/0.1","provider":"native-local-project-mock","request_scope_cid":"request-scope","authority_scope_cid":"authority","request_id":"request","run_definition_wire":"run original","invocation_wire":"invocation original","result_manifest_wire":"manifest original","computation_receipt_wire":"receipt original","captured_run_wire":"capture original","review_wire":"preview original","authoring_context_cid":"authoring original","result_definition_wires":["definition one","definition two"],"result_artifact_wires":["artifact one","artifact two"]}
  )
}

///|
test "Native saved review wire retains the authored ordered original DATA" {
  let limits : @checkpoint.WireLimits = {
    max_wire_bytes: 4096,
    max_nodes: 64,
    max_depth: 4,
  }
  let original = saved_effect_review_codec_fixture()
  let fields = saved_effect_review_fields(original, limits).unwrap()
  assert_eq(epoch_text(fields, "run_definition_wire"), Some("run original"))
  assert_eq(epoch_text(fields, "review_wire"), Some("preview original"))
  let array = @decode.lookup(fields, "result_definition_wires").unwrap()
  let elements = @decode.elements(array).unwrap()
  assert_eq(elements.length(), 2)
  assert_eq(@decode.text(elements[0]).unwrap(), "definition one")
  assert_eq(@decode.text(elements[1]).unwrap(), "definition two")
  // Shape admission never promotes those strings to a PublicationContract.
  assert_true(
    saved_effect_review_contract(
      fields, "invocation_wire", "run_invocation", limits,
    )
    is Err(CustodyLost),
  )
}

///|
test "Native saved review wire refuses missing duplicate foreign and malformed fields" {
  let limits : @checkpoint.WireLimits = {
    max_wire_bytes: 4096,
    max_nodes: 64,
    max_depth: 4,
  }
  let original = saved_effect_review_codec_fixture()
  for
    (old, replacement) in [
      ("\"version\":\"actql-native-local-effect-review/0.1\",", ""),
      (
        "\"request_id\":\"request\"", "\"request_id\":\"request\",\"request_id\":\"other\"",
      ),
      (
        "\"request_id\":\"request\"", "\"request_id\":\"request\",\"extra\":true",
      ),
      ("native-local-project-mock", "foreign-provider"),
      ("[\"definition one\",\"definition two\"]", "[1]"),
      ("[\"artifact one\",\"artifact two\"]", "null"),
    ] {
    assert_true(
      saved_effect_review_fields(
        original.replace_all(old~, new=replacement),
        limits,
      )
      is Err(CustodyLost),
    )
  }
  assert_true(
    saved_effect_review_fields(original, { ..limits, max_wire_bytes: 8, })
    is Err(CustodyLost),
  )
}

///|
test "Native saved review preserves complete original publication metadata without upgrading legacy DATA" {
  let limits : @checkpoint.WireLimits = {
    max_wire_bytes: 4096,
    max_nodes: 128,
    max_depth: 4,
  }
  let legacy = saved_effect_review_codec_fixture()
  let suffix =
    #|,"result_derivation_wires":["derivation one","derivation two"],"result_ordering_wires":["ordering one","ordering two"],"result_retention_wires":["retention one","retention two"],"result_schema_wires":["schema one","schema two"],"result_codec_cids":["codec one","codec two"]}
  let current = legacy[0:legacy.length() - 1].to_owned() + suffix
  let fields = saved_effect_review_fields(current, limits).unwrap()
  assert_eq(saved_effect_review_texts(fields, "result_schema_wires").unwrap(), [
    "schema one", "schema two",
  ])
  assert_true(
    saved_effect_review_contracts(
      fields, "result_derivation_wires", "derivation_evidence", limits,
    )
    is Err(CustodyLost),
  )
  let old_fields = saved_effect_review_fields(legacy, limits).unwrap()
  assert_true(
    saved_effect_review_texts(old_fields, "result_schema_wires")
    is Err(CustodyLost),
  )
  for
    (old, replacement) in [
      (
        (
          #|,"result_codec_cids":["codec one","codec two"]
        ),
        "",
      ),
      (
        (
          #|["schema one","schema two"]
        ),
        (
          #|["schema one"]
        ),
      ),
      (
        (
          #|["retention one","retention two"]
        ),
        (
          #|["retention one",null]
        ),
      ),
    ] {
    assert_true(
      saved_effect_review_fields(
        current.replace_all(old~, new=replacement),
        limits,
      )
      is Err(CustodyLost),
    )
  }
}

///|
test "Native saved review closed codec accepts same one-use observed cursor" {
  let limits : @checkpoint.WireLimits = {
    max_wire_bytes: 4096,
    max_nodes: 128,
    max_depth: 4,
  }
  let (preflight, _) = saved_effect_observed_fixture(
    saved_effect_review_codec_fixture(),
    limits,
  )
  defer @source.cancel_json_source_preflight(preflight)
  let cursor = saved_effect_admit_preflight(preflight, limits).unwrap()
  let fields = saved_effect_review_fields_from_cursor(cursor).unwrap()
  assert_eq(epoch_text(fields, "review_wire"), Some("preview original"))
  assert_eq(
    saved_effect_review_texts(fields, "result_definition_wires").unwrap(),
    ["definition one", "definition two"],
  )
  assert_true(saved_effect_admit_preflight(preflight, limits) is Err(_))
}

///|
test "Native saved review admits exactly one version-bound original Capture" {
  let limits : @checkpoint.WireLimits = {
    max_wire_bytes: 4096,
    max_nodes: 64,
    max_depth: 4,
  }
  let cid = "sha256:" + "a".repeat(64)
  let legacy = saved_effect_review_codec_fixture()
  let inline = "\"captured_run_wire\":\"capture original\","
  let reference = "\"captured_run_cid\":\"" + cid + "\","
  let reference_version = legacy.replace_all(
    old="actql-native-local-effect-review/0.1",
    new="actql-native-local-effect-review-reference/0.1",
  )
  let current = reference_version.replace_all(old=inline, new=reference)
  let old_fields = saved_effect_review_fields(legacy, limits).unwrap()
  assert_eq(
    epoch_text(old_fields, "captured_run_wire"),
    Some("capture original"),
  )
  assert_true(@decode.lookup(old_fields, "captured_run_cid") is None)
  let new_fields = saved_effect_review_fields(current, limits).unwrap()
  assert_eq(epoch_text(new_fields, "captured_run_cid"), Some(cid))
  assert_true(@decode.lookup(new_fields, "captured_run_wire") is None)
  assert_eq(epoch_text(new_fields, "review_wire"), Some("preview original"))
  for
    wire in [
      legacy.replace_all(old=inline, new=reference),
      legacy.replace_all(old=inline, new=inline + reference),
      legacy.replace_all(old=inline, new=""),
      reference_version,
      current.replace_all(old=reference, new=""),
      current.replace_all(
        old=reference,
        new=reference + "\"captured_run_wire\":null,",
      ),
      current.replace_all(old=reference, new="\"captured_run_cid\":null,"),
      current.replace_all(old=cid, new="sha256:" + "G".repeat(64)),
      current.replace_all(old=cid, new="sha256:" + "a".repeat(63)),
      current.replace_all(old=reference, new=reference + reference),
    ] {
    assert_true(saved_effect_review_fields(wire, limits) is Err(CustodyLost))
  }
}

///|
test "Native Mock review reference keeps the measured wire and saved reader shape" {
  // Nominal Request and contract originals serve as codec DATA here. The
  // saved reader still admits the Effect semantics under its separate owner.
  let (request, prepared, _, first) = journal_test_run(
    "mock-review-wire-request", "mock-review-wire-first",
  )
  let (_, _, _, second) = journal_test_prepared_run(
    prepared, "mock-review-wire-second-request", "mock-review-wire-second",
  )
  let review = "Preview \"雪\" \\\n"
  let authoring = "sha256:" + "c".repeat(64)
  let emit = writer => {
    @mock_review.emit_effect_review_reference(
      writer,
      request,
      first,
      second,
      [first, second],
      [second, first],
      [first, first],
      [second, second],
      [first, second],
      ["schema 雪", "schema two"],
      ["codec one", "codec two"],
      first,
      second,
      first,
      review,
      authoring,
    )
  }
  let measure = @encode.measuring_writer(65536, 128, 4)
  emit(measure)
  let (bytes, nodes, depth) = @encode.finish_measurement_usage(measure)
  let writer = @encode.writer(bytes, nodes, depth)
  emit(writer)
  let wire = @encode.finish(writer)
  assert_eq(@utf8.encode(wire).length(), bytes)
  // Recorded with the original Native emitter before moving the codec.
  assert_eq((bytes, nodes, depth), (10825, 34, 2))
  assert_eq(
    @sha.hex(@utf8.encode(wire)),
    "e2e31e0687d82518b827e207d560f187006f7243b39b485d46af3e0d92f4f5f1",
  )
  let fields = saved_effect_review_fields(wire, {
    max_wire_bytes: bytes,
    max_nodes: nodes,
    max_depth: depth,
  }).unwrap()
  assert_eq(epoch_text(fields, "request_id"), Some("mock-review-wire-request"))
  assert_eq(
    epoch_text(fields, "captured_run_cid"),
    Some(@publication.publication_contract_identity(first)),
  )
  assert_eq(epoch_text(fields, "review_wire"), Some(review))
  assert_eq(saved_effect_review_texts(fields, "result_schema_wires").unwrap(), [
    "schema 雪", "schema two",
  ])
}
