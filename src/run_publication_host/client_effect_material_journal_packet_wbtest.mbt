///|
// Independent locator fixture framed with Python json and hashlib.
fn effect_material_packet_test_original() -> ClientEffectMaterialJournalPacket {
  {
    intent_cid: "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
    materials_cid: "sha256:2b9a6c8e62f7c83dac93dd74a2cb70aa9094be81d98cc2d7cd45e019ed515ee0",
    request_scope_cid: "sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc",
    run_definition_cid: "sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd",
    submission_reference: "original-é\r\n-reference",
    materials_wire: "{\"payload\":\"é\\r\\n\",\"raw\":[true,null]}",
  }
}

///|
let effect_material_packet_test_wire = "{\"intent_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"materials_byte_count\":\"39\",\"materials_cid\":\"sha256:2b9a6c8e62f7c83dac93dd74a2cb70aa9094be81d98cc2d7cd45e019ed515ee0\",\"materials_part_count\":\"1\",\"request_scope_cid\":\"sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc\",\"run_definition_cid\":\"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\",\"submission_reference\":\"original-é\\r\\n-reference\"}"

///|
test "portable Effect material locator restores the exact original fields" {
  let original = effect_material_packet_test_original()
  let (wire, chunks) = prepare_client_effect_material_journal_packet(original).unwrap()
  assert_eq(wire, effect_material_packet_test_wire)
  let decoded = read_client_effect_material_journal_packet(
    effect_material_packet_test_wire,
    (namespace_name, key) => {
      inventory_read(
        chunks.map(chunk => {
          (
            CLIENT_TASK_MATERIAL_NAMESPACE,
            inventory_row(chunk.0, @utf8.encode(chunk.1)),
          )
        }),
        namespace_name,
        key,
      )
    },
    "material custody lost",
  ).unwrap()
  assert_eq(decoded.intent_cid, original.intent_cid)
  assert_eq(decoded.materials_cid, original.materials_cid)
  assert_eq(decoded.materials_wire, original.materials_wire)
  assert_eq(decoded.request_scope_cid, original.request_scope_cid)
  assert_eq(decoded.run_definition_cid, original.run_definition_cid)
  assert_eq(decoded.submission_reference, original.submission_reference)
  assert_true(
    read_client_effect_material_journal_packet(
      wire,
      (_, _) => Ok(None),
      "material custody lost",
    )
    is Err("material custody lost"),
  )
}

///|
test "portable Effect material locator refuses duplicate noncanonical and missing fields" {
  let original = effect_material_packet_test_original()
  for
    wire in [
      effect_material_packet_test_wire + " ",
      effect_material_packet_test_wire.replace_all(old="{", new="{ "),
      effect_material_packet_test_wire.replace_all(
        old="\"intent_cid\":",
        new="\"unknown_field\":",
      ),
      effect_material_packet_test_wire.replace_all(
        old="\"intent_cid\":",
        new="\"materials_cid\":",
      ),
      "{}",
    ] {
    assert_true(
      client_effect_material_journal_locator_cid(
        wire,
        original.request_scope_cid,
        original.run_definition_cid,
      )
      is None,
    )
  }
}

///|
test "portable Effect material uses existing physical and logical material bounds" {
  let original = effect_material_packet_test_original()
  let materials_wire = "x".repeat(@remote.REMOTE_RUN_MATERIALS_MAX_BYTES)
  let materials_cid = "sha256:" + @sha.hex(@utf8.encode(materials_wire))
  let (wire, chunks) = prepare_client_effect_material_journal_packet({
    ..original,
    materials_wire,
    materials_cid,
  }).unwrap()
  assert_eq(chunks.map(chunk => chunk.1.length()), [131072, 131072])
  assert_eq(
    read_client_effect_material_journal_packet(
      wire,
      (namespace_name, key) => {
        inventory_read(
          chunks.map(chunk => {
            (
              CLIENT_TASK_MATERIAL_NAMESPACE,
              inventory_row(chunk.0, @utf8.encode(chunk.1)),
            )
          }),
          namespace_name,
          key,
        )
      },
      "material custody lost",
    ).unwrap().materials_wire,
    materials_wire,
  )
  for body in ["", materials_wire + "x"] {
    assert_true(
      prepare_client_effect_material_journal_packet({
        ..original,
        materials_wire: body,
      })
      is Err(CapacityExceeded),
    )
  }
  assert_true(
    client_effect_material_journal_locator_cid(
      " ".repeat(131073),
      original.request_scope_cid,
      original.run_definition_cid,
    )
    is None,
  )
}
