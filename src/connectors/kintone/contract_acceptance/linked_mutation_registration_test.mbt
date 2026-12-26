///|
fn read_linked_mutation_document(wire : Bytes) -> @decode.Cursor {
  let parsed = @source.parse_json_bytes_preserving(wire, {
    max_input_bytes: wire.length(),
    max_nodes: wire.length(),
    max_depth: 16,
  }).unwrap()
  @decode.admit(parsed, {
    max_nodes: wire.length(),
    max_depth: 16,
    max_string_bytes: wire.length(),
    max_total_string_bytes: wire.length(),
  }).unwrap()
}

///|
test "installed Kintone mutations select their adopted Source within the linked registration" {
  let effect = read_linked_mutation_document(
    b"{\"version\":\"actql-installed-kintone-effect/0.1\",\"connectorId\":\"customer\",\"sourceProfilePath\":\"/adopted/source.json\",\"writes\":[{\"resource\":\"inquiries\",\"fields\":[\"Subject\"]}]}",
  )
  let source = read_linked_mutation_document(
    b"{\"version\":\"actql-installed-kintone-source/0.1\",\"connectorId\":\"customer\",\"appId\":\"12\",\"resource\":\"inquiries\",\"metadataResources\":{\"kintone:form:read\":\"form\"},\"metadataPath\":\"/adopted/form.json\",\"siteProfilePath\":\"/adopted/site.json\"}",
  )
  for kind in ["update", "delete", "upsert"] {
    guard @http_effects.select_installed_http_effect_mapping(
        "kintone", kind, "connector://customer/inquiries",
      )
      is Some((operation, @http_effects.LinkedMutation(registration))) &&
      registration.original is @http_effects.Source(original) else {
      fail("missing Kintone linked operation")
    }
    assert_eq(operation, "record." + kind)
    let reference = (registration.select_source)(effect).unwrap()
    assert_eq(reference.source_path, "/adopted/source.json")
    let site = (registration.site_reference)(reference, source).unwrap()
    assert_eq(site.read_resources, ("form", "inquiries"))
    assert_eq(site.scope, "12")
    assert_eq((original.authentication)().header(), ("x-cybozu-api-token", ""))
  }
}
