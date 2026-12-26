///|
test "installed Kintone mutations select their adopted Source within the linked registration" {
  let fund = (_, _) => true
  let effect = local_operator_http_effect_cursor(
    b"{\"version\":\"actql-installed-kintone-effect/0.1\",\"connectorId\":\"customer\",\"sourceProfilePath\":\"/adopted/source.json\",\"writes\":[{\"resource\":\"inquiries\",\"fields\":[\"Subject\"]}]}",
    fund,
  ).unwrap()
  let source = local_operator_http_effect_cursor(
    b"{\"version\":\"actql-installed-kintone-source/0.1\",\"connectorId\":\"customer\",\"appId\":\"12\",\"resource\":\"inquiries\",\"metadataResources\":{\"kintone:form:read\":\"form\"},\"metadataPath\":\"/adopted/form.json\",\"siteProfilePath\":\"/adopted/site.json\"}",
    fund,
  ).unwrap()
  for kind in ["update", "delete", "upsert"] {
    guard @http_effects.select_installed_http_effect_mapping(
        "kintone", kind, "connector://customer/inquiries",
      )
      is Some((operation, LinkedMutation(registration))) &&
      registration.original is Source(original) else {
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
