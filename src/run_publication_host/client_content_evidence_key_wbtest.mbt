///|
test "Content reopens only the independent key of its original logical Store" {
  let original = client_publication_logical_store_binding(
    client_local_store_id_from_nonce("original"),
    "local",
    "authority",
  ).unwrap()
  let foreign = client_publication_logical_store_binding(
    client_local_store_id_from_nonce("foreign"),
    "local",
    "authority",
  ).unwrap()
  let material = b"0123456789abcdef0123456789abcdef"
  let binding : Ref[Bytes?] = Ref(None)
  let key : Ref[Bytes?] = Ref(None)
  fn file(selected : ClientContentKeyFile) {
    match selected {
      ContentKeyBinding => binding
      ContentKeyMaterial => key
    }
  }
  let created : Array[ClientContentKeyFile] = []
  let read : Array[ClientContentKeyFile] = []
  let interrupt_before_key = Ref(true)
  let generated = Ref(0)
  let files : ClientContentKeyFiles[Unit] = {
    random: () => {
      generated.val += 1
      Ok(material)
    },
    read: (selected, maximum) => {
      read.push(selected)
      match file(selected).val {
        Some(body) if body.length() <= maximum + 1 => Ok(body)
        _ => Err(())
      }
    },
    create: (selected, body) => {
      let file = file(selected)
      if file.val is Some(_) ||
        (selected is ContentKeyMaterial && interrupt_before_key.val) {
        return Err(())
      }
      file.val = Some(body)
      created.push(selected)
      Ok(())
    },
  }
  assert_true(
    select_client_content_evidence_key(original, CreateContentKey, files)
    is Err(ContentKeyFileFailure(_)),
  )
  assert_eq(created.length(), 1)
  assert_true(created[0] is ContentKeyBinding)
  let original_binding = binding.val.unwrap()
  assert_eq(original_binding.length(), 214)
  assert_eq(original_binding[142], b'A')
  assert_true(
    select_client_content_evidence_key(original, ReopenContentKey, files)
    is Err(ContentKeyFileFailure(_)),
  )
  assert_eq(generated.val, 1)
  assert_true(key.val is None)
  // Publishing the key is the final file commit.
  key.val = Some(material)
  binding.val = Some(original_binding[:142].to_owned())
  assert_true(
    select_client_content_evidence_key(original, ReopenContentKey, files)
    is Err(ContentKeyChanged),
  )
  binding.val = Some(original_binding)
  read.clear()
  assert_eq(
    select_client_content_evidence_key(original, ReopenContentKey, files).unwrap(),
    material,
  )
  assert_eq(read.length(), 2)
  assert_true(read[0] is ContentKeyBinding)
  assert_true(read[1] is ContentKeyMaterial)
  read.clear()
  assert_true(
    select_client_content_evidence_key(foreign, ReopenContentKey, files)
    is Err(ContentKeyChanged),
  )
  assert_eq(read.length(), 1)
  assert_true(read[0] is ContentKeyBinding)
  key.val = Some(Bytes::make(32, b'\x00'))
  assert_true(
    select_client_content_evidence_key(original, ReopenContentKey, files)
    is Err(ContentKeyMaterialChanged),
  )
  key.val = Some(Bytes::make(33, b'\x00'))
  assert_true(
    select_client_content_evidence_key(original, ReopenContentKey, files)
    is Err(ContentKeySize),
  )
  key.val = Some(b"")
  assert_true(
    select_client_content_evidence_key(original, ReopenContentKey, files)
    is Err(ContentKeySize),
  )
  key.val = Some(material)
  binding.val = Some(binding.val.unwrap()[:71].to_owned())
  read.clear()
  assert_true(
    select_client_content_evidence_key(original, ReopenContentKey, files)
    is Err(ContentKeyChanged),
  )
  assert_eq(read.length(), 1)
  assert_true(read[0] is ContentKeyBinding)
  binding.val = None
  assert_true(
    select_client_content_evidence_key(original, ReopenContentKey, files)
    is Err(ContentKeyFileFailure(_)),
  )
  assert_eq(
    select_client_content_evidence_key(
      original,
      SuppliedContentKey(material),
      files,
    ).unwrap(),
    material,
  )
  assert_eq((generated.val, created.length()), (1, 1))
  interrupt_before_key.val = false
  key.val = None
  assert_eq(
    select_client_content_evidence_key(original, CreateContentKey, files).unwrap(),
    material,
  )
  assert_eq((generated.val, created.length()), (2, 3))
  assert_true(created[1] is ContentKeyBinding)
  assert_true(created[2] is ContentKeyMaterial)
}

///|
test "key startup requires the pending original before first creation or recovery" {
  assert_eq(
    plan_client_content_evidence_startup("fresh", true, true),
    Some("fresh"),
  )
  assert_eq(plan_client_content_evidence_startup("fresh", false, true), None)
  assert_eq(
    plan_client_content_evidence_startup("retained", true, true),
    Some("recovering"),
  )
  assert_eq(plan_client_content_evidence_startup("retained", true, false), None)
  assert_eq(
    plan_client_content_evidence_startup("retained", false, false),
    Some("retained"),
  )
}

///|
test "key startup distinguishes directory presence from the original first installation" {
  assert_true(
    plan_client_content_key_directory("fresh", "", false, false, "")
    is CreateContentKeyDirectory,
  )
  assert_true(
    plan_client_content_key_directory("fresh", "", false, true, "")
    is ConflictingContentKeyDirectory,
  )
  assert_true(
    plan_client_content_key_directory("retained", "", false, false, "")
    is RefuseContentKeyDirectory,
  )
  assert_true(
    plan_client_content_key_directory("checkpoint", "new", true, false, "")
    is CreateContentKeyDirectory,
  )
  assert_true(
    plan_client_content_key_directory("checkpoint", "new", false, false, "")
    is RefuseContentKeyDirectory,
  )
  assert_true(
    plan_client_content_key_directory("checkpoint", "current", true, false, "")
    is RefuseContentKeyDirectory,
  )
  assert_true(
    plan_client_content_key_directory("checkpoint", "new", true, true, "")
    is ReadContentKeyDirectory,
  )
  assert_true(
    plan_client_content_key_directory(
      "publication", "current", false, false, "",
    )
    is NoContentKeyDirectory,
  )
  assert_true(
    plan_client_content_key_directory("publication", "new", false, false, "")
    is ObserveUnopenedContentKeyStore,
  )
  assert_true(
    plan_client_content_key_directory(
      "publication", "new", false, false, "occupied",
    )
    is NoContentKeyDirectory,
  )
  assert_true(
    plan_client_content_key_directory(
      "publication", "new", false, false, "unopened",
    )
    is CreateContentKeyDirectory,
  )
}
