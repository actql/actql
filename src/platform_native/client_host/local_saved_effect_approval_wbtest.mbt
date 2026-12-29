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
    #|{"version":"actql-native-local-effect-review-reference/0.1","provider":"native-local-effect","request_scope_cid":"request-scope","authority_scope_cid":"authority","request_id":"request","run_definition_wire":"run original","invocation_wire":"invocation original","result_manifest_wire":"manifest original","computation_receipt_wire":"receipt original","captured_run_cid":"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee","review_projection_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","authoring_context_cid":"authoring original","preview_wire_cid":"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd","result_definition_wires":["definition one","definition two"],"result_artifact_wires":["artifact one","artifact two"]}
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
  assert_eq(
    epoch_text(fields, "review_projection_cid"),
    Some("sha256:" + "a".repeat(64)),
  )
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
      ("\"version\":\"actql-native-local-effect-review-reference/0.1\",", ""),
      (
        "\"request_id\":\"request\"", "\"request_id\":\"request\",\"request_id\":\"other\"",
      ),
      (
        "\"request_id\":\"request\"", "\"request_id\":\"request\",\"extra\":true",
      ),
      ("native-local-effect", "foreign-provider"),
      ("native-local-effect", "native-local-project-mock"),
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
test "Native saved review requires the whole publication group when present" {
  let limits : @checkpoint.WireLimits = {
    max_wire_bytes: 4096,
    max_nodes: 128,
    max_depth: 4,
  }
  let minimal = saved_effect_review_codec_fixture()
  let suffix =
    #|,"result_derivation_wires":["derivation one","derivation two"],"result_ordering_wires":["ordering one","ordering two"],"result_retention_wires":["retention one","retention two"],"result_schema_wires":["schema one","schema two"],"result_codec_cids":["codec one","codec two"]}
  let current = minimal[0:minimal.length() - 1].to_owned() + suffix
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
  let minimal_fields = saved_effect_review_fields(minimal, limits).unwrap()
  assert_true(
    saved_effect_review_texts(minimal_fields, "result_schema_wires")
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
  assert_eq(
    epoch_text(fields, "review_projection_cid"),
    Some("sha256:" + "a".repeat(64)),
  )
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
  let cid = "sha256:" + "e".repeat(64)
  let current = saved_effect_review_codec_fixture()
  let inline = "\"captured_run_wire\":\"capture original\","
  let reference = "\"captured_run_cid\":\"" + cid + "\","
  let inline_version = current.replace_all(
    old="actql-native-local-effect-review-reference/0.1",
    new="actql-native-local-effect-review/0.1",
  )
  let new_fields = saved_effect_review_fields(current, limits).unwrap()
  assert_eq(epoch_text(new_fields, "captured_run_cid"), Some(cid))
  assert_true(@decode.lookup(new_fields, "captured_run_wire") is None)
  assert_eq(
    epoch_text(new_fields, "review_projection_cid"),
    Some("sha256:" + "a".repeat(64)),
  )
  for
    wire in [
      inline_version,
      inline_version.replace_all(old=reference, new=inline),
      inline_version.replace_all(old=reference, new=inline + reference),
      inline_version.replace_all(old=reference, new=""),
      current.replace_all(old=reference, new=inline),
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
test "File and registered Effects use one measured capture reference with distinct Review authority" {
  // Keep the original codec inputs fixed across changes to the compiler.
  let request = @host.admit_source_free_client_request_identity_record(
    "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", "mock-review-wire-request",
    "sha256:df7cd69afb575ed9b04e2fdeae1488114efb9cd1a39a77545c47415c5b247103", "sha256:c183484727a250f184812053fce437f9b9c90ca889a7a7505a9f9791d84a7b52",
    "sha256:6ae68bff5e3ede5f6636cec5d87431d3a84b2c2b11af0698dd555a27e4c59d1f", "sha256:20ccdae11d8a223309f26fc7da8c86fc404b51872eb3b32f766bbc2f7e523857",
    "sha256:0fb59608a9bec7204203dc2d027ea8c01b1fb4d73c5d13582fa9481552bc2071",
  ).unwrap()
  let first_wire =
    #|{"authorization_context_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","compiled_plan_cid":"sha256:a564d4d1724c859ad6bd04afe377d34f89fdc615804c237773baeb2f7cbe847b","created_at":"2026-10-10T00:00:00.000Z","input_artifact_set_cid":"sha256:ca6f3f743acfb4611a89a9e85d33ba472bc0aad7acb37ac3821aedc1229d58df","invocation_template_cid":"sha256:d3e68e5ad2727704dc1f922ca8378a6d9b429fbfa76d5340e54f96723eef8681","run_definition_cid":"sha256:3816711473682c1d5af7d1b4321e81143190388fef5ba165b32ece7b6312911e","run_id":"mock-review-wire-first","scope_id":"local-test","valid_until":"2099-01-01T00:00:00.000Z","version":"actql-run-definition/0.1"}
  let first = @publication.admit_publication_contract(
    "run_definition", first_wire, 100000, 10000, 100,
  ).unwrap()
  let second_wire =
    #|{"authorization_context_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","compiled_plan_cid":"sha256:a564d4d1724c859ad6bd04afe377d34f89fdc615804c237773baeb2f7cbe847b","created_at":"2026-10-10T00:00:00.000Z","input_artifact_set_cid":"sha256:ca6f3f743acfb4611a89a9e85d33ba472bc0aad7acb37ac3821aedc1229d58df","invocation_template_cid":"sha256:d3e68e5ad2727704dc1f922ca8378a6d9b429fbfa76d5340e54f96723eef8681","run_definition_cid":"sha256:d844a08ad9c3d90863a49740f6febce51db0e2cc39feb9989744fe0b3394911f","run_id":"mock-review-wire-second","scope_id":"local-test","valid_until":"2099-01-01T00:00:00.000Z","version":"actql-run-definition/0.1"}
  let second = @publication.admit_publication_contract(
    "run_definition", second_wire, 100000, 10000, 100,
  ).unwrap()
  let review = "Preview \"雪\" \\\n"
  let projection_cid = "sha256:" + @sha.hex(@utf8.encode(review))
  let authoring = "sha256:" + "c".repeat(64)
  let recovery : @host.EffectConnectorRecovery = {
    kind: "original",
    observation_cid: "sha256:" + "b".repeat(64),
    wire: "observed data",
  }
  let emit = (writer, preview_wire_cid, review_projection_cid) => {
    @host.emit_client_effect_capture_reference(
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
      authoring,
      preview_wire_cid,
      connector_recovery=[recovery],
      review_projection_cid~,
    )
  }
  let preview_cid = "sha256:" + "d".repeat(64)
  let measure = @encode.measuring_writer(65536, 128, 4)
  emit(measure, preview_cid, Some(projection_cid))
  let (bytes, nodes, depth) = @encode.finish_measurement_usage(measure)
  let writer = @encode.writer(bytes, nodes, depth)
  emit(writer, preview_cid, Some(projection_cid))
  let wire = @encode.finish(writer)
  assert_eq(@utf8.encode(wire).length(), bytes)
  let fields = saved_effect_review_fields(wire, {
    max_wire_bytes: bytes,
    max_nodes: nodes,
    max_depth: depth,
  }).unwrap()
  assert_eq(epoch_text(fields, "request_id"), Some("mock-review-wire-request"))
  assert_eq(epoch_text(fields, "provider"), Some("native-local-effect"))
  let (_, preview, _) = native_application_projection_fixture()
  let restored = saved_effect_connector_recovery(fields, preview).unwrap()
  assert_eq(restored.length(), 1)
  assert_eq(restored[0].kind, recovery.kind)
  assert_eq(restored[0].observation_cid, recovery.observation_cid)
  assert_eq(restored[0].wire, recovery.wire)
  assert_false(
    saved_effect_has_only_registered_store_members(
      restored,
      @publication.effect_preview_member_count(preview),
    ),
  )
  assert_eq(
    epoch_text(fields, "captured_run_cid"),
    Some(@publication.publication_contract_identity(first)),
  )
  assert_eq(epoch_text(fields, "review_projection_cid"), Some(projection_cid))
  assert_eq(saved_effect_preview_wire_cid(fields).unwrap(), preview_cid)
  assert_false(wire.contains("\"review_wire\":"))
  let limits : @checkpoint.WireLimits = {
    max_wire_bytes: 65536,
    max_nodes: 128,
    max_depth: 4,
  }
  let direct = @encode.writer(65536, 128, 4)
  emit(direct, preview_cid, None)
  let direct_wire = @encode.finish(direct)
  assert_true(
    direct_wire.contains(
      "\"version\":\"actql-native-local-effect-capture-reference/0.1\"",
    ),
  )
  assert_true(direct_wire.contains("\"provider\":\"native-local-effect\""))
  assert_false(direct_wire.contains("\"review_projection_cid\":"))
  assert_true(
    saved_effect_review_fields(direct_wire, limits) is Err(CustodyLost),
  )
  let swapped = saved_effect_review_fields(
    wire.replace_all(old="\"member_index\":0", new="\"member_index\":1"),
    limits,
  ).unwrap()
  assert_true(
    saved_effect_connector_recovery(swapped, preview) is Err(CustodyLost),
  )
  let digest_entry = "\"preview_wire_cid\":\"" + preview_cid + "\","
  for
    candidate in [
      wire.replace_all(old=digest_entry, new=""),
      wire.replace_all(old=preview_cid, new="invalid"),
    ] {
    assert_true(
      saved_effect_review_fields(candidate, limits) is Err(CustodyLost),
    )
  }
  assert_eq(saved_effect_review_texts(fields, "result_schema_wires").unwrap(), [
    "schema 雪", "schema two",
  ])
}

///|
test "saved Project STORE selection requires a STORE original for every member" {
  let first : @host.EffectConnectorRecovery = {
    kind: "local_file_store",
    observation_cid: "sha256:" + "1".repeat(64),
    wire: "first recovered STORE",
  }
  let second = {
    ..first,
    observation_cid: "sha256:" + "2".repeat(64),
    wire: "second recovered STORE",
  }
  let foreign = { ..second, kind: "https_create", }
  assert_true(select_registered_store_operation(first) is Some(_))
  assert_true(select_registered_store_operation(foreign) is None)
  assert_true(
    select_registered_store_operation({
      ..first,
      kind: "local_file_store_extra",
    })
    is None,
  )
  assert_true(saved_effect_has_only_registered_store_members([first], 1))
  assert_true(
    saved_effect_has_only_registered_store_members([first, second], 2),
  )
  assert_false(saved_effect_has_only_registered_store_members([], 0))
  assert_false(saved_effect_has_only_registered_store_members([foreign], 1))
  assert_false(saved_effect_has_only_registered_store_members([first], 2))
  assert_false(
    saved_effect_has_only_registered_store_members([first, second], 1),
  )
  assert_false(
    saved_effect_has_only_registered_store_members([first, foreign], 2),
  )
}

///|
#cfg(target="js")
test "restoring STORE input cannot lend a replaced Project to a new dispatch" {
  let open = execution_site_fixture(
    execution_site_runtime_bundle_cid, "aarch64-apple-darwin", false,
  )
  let (capture, close) = open(@local_journal.open_host_journal)
  defer close()
  let install = (directory : String) => {
    let body = local_project_source_body(
      directory, "{\"version\":\"actql-connectors/0.1\",\"connections\":{}}",
    )
    capture
    .with_original_read(_ => {
      capture
      .with_current_adoption_material_in_original_read((host, _, operations) => {
        host.adopt_project_source_document(body, operations)
      })
      .unwrap()
    })
    .unwrap()
    NativeLocalFileStoreProjectOriginal::ProjectSelection(
      "sha256:" + @sha.hex(body),
    )
  }
  let original = install("/original")
  assert_true(
    capture
    .with_original_read(_ => original.current_in_original_read(capture))
    .unwrap()
    is Ok(true),
  )
  let replacement = install("/replacement")
  let attempts = Ref(0)
  let denied = capture
    .with_original_read(host => {
      let result = original.dispatch_in_original_read(capture, () => {
        attempts.val += 1
        Err(HostAttestationUnavailable)
      })
      result is Err(HostAttestationRow(ProjectChanged)) &&
      host.database.scan_after(effect_ledger_entry_table, "")
      is Err(@sqlite.NotFound)
    })
    .unwrap()
  assert_true(denied)
  assert_eq(attempts.val, 0)
  assert_true(
    capture
    .with_original_read(_ => replacement.current_in_original_read(capture))
    .unwrap()
    is Ok(true),
  )
}
