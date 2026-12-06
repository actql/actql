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
  let intent = Ref(b"")
  let key = Ref(b"")
  let adoption = Ref(b"")
  fn file(selected : ClientContentKeyFile) {
    match selected {
      ContentKeyIntent => intent
      ContentKeyMaterial => key
      ContentKeyAdoption => adoption
    }
  }
  let created = Ref(0)
  let generated = Ref(0)
  let files : ClientContentKeyFiles[Unit] = {
    random: () => {
      generated.val += 1
      Ok(material)
    },
    read: (selected, maximum) => {
      let body = file(selected).val
      if body.length() > 0 && body.length() <= maximum {
        Ok(body)
      } else {
        Err(())
      }
    },
    create: (selected, body) => {
      let file = file(selected)
      if file.val.length() != 0 {
        return Err(())
      }
      file.val = body
      created.val += 1
      Ok(())
    },
  }
  assert_eq(
    select_client_content_evidence_key(original, CreateContentKey, files).unwrap(),
    material,
  )
  assert_eq(
    select_client_content_evidence_key(original, ReopenContentKey, files).unwrap(),
    material,
  )
  assert_true(
    select_client_content_evidence_key(foreign, ReopenContentKey, files)
    is Err(ContentKeyChanged),
  )
  key.val = b""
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
  assert_eq((generated.val, created.val), (1, 3))
}
