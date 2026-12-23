///|
let installed_kintone_profile : String =
  #| {"version":"actql-installed-kintone-source/0.1","connectorId":"kintone","appId":"12","resource":"inquiries","formResource":"form","fieldCodes":["Subject"],"metadataPath":"/adopted/form.json","siteProfilePath":"/adopted/site.json","accountConfigurationWire":"{}","limits":{"maxResponseBytes":8192,"maxNodes":2000,"maxDepth":20,"maxFields":16,"maxNameUnits":512,"maxColumns":8,"maxCells":64,"maxTableRows":16,"maxValueNodes":1000,"maxValueDepth":16,"maxValueTextBytes":8192,"maxContractPairs":100,"maxRequestBytes":4096,"maxRequests":5,"maxPages":2,"perPage":2,"maxSecretBytes":128,"maxRows":3,"maxDeclarationBytes":200000,"maxDeclarationNodes":20000}}

///|
let installed_kintone_site : String =
  #| {"version":"actql-installed-kintone-site/0.1","apiOrigin":"https://kintone.invalid","credentialAuthorityId":"authority","credentialKeyId":"key","credentialPrivateKeyPath":"/adopted/key.pem","environment":"test","journalRoot":"/adopted/journal","namespaceId":"kintone","siteGeneration":1,"siteKey":"site","tokenEnvironment":"ACTQL_KINTONE_TOKEN","guestSpaceId":"5"}

///|
fn installed_kintone_cursor(wire : String) -> @decode.Cursor {
  let parsed = @source.parse_json_bytes(@utf8.encode(wire), {
    max_input_bytes: 8192,
    max_nodes: 256,
    max_depth: 20,
  }).unwrap()
  @decode.admit(parsed, {
    max_nodes: 256,
    max_depth: 20,
    max_string_bytes: 8192,
    max_total_string_bytes: 8192,
  }).unwrap()
}

///|
fn installed_kintone_adoption(
  app : String,
  fund : (Int64, Int64) -> Bool,
  profile~ : String = installed_kintone_profile,
) -> @local.InstalledHttpSourceAdoption {
  let form =
    #| {"revision":"7","properties":{"Subject":{"code":"Subject","type":"SINGLE_LINE_TEXT"}}}
  let encoded = @base64.encode(@utf8.encode(form).exact_view())
  let wire =
    $| {"version":"actql-kintone-record-metadata/0.1","connectorId":"kintone","appId":"\{app}","apiOrigin":"https://kintone.invalid","formBody":"\{encoded}"}
  {
    profile: installed_kintone_cursor(profile),
    site: installed_kintone_cursor(installed_kintone_site),
    files: Map([
      ("/adopted/form.json", { wire, cursor: installed_kintone_cursor(wire), }),
    ]),
    fund,
  }
}

///|
test "installed Kintone keeps the declared request count and Int64 transfer bound" {
  let profile = installed_kintone_profile.replace(
    old="\"maxRequests\":5",
    new="\"maxRequests\":300000",
  )
  let adoption = installed_kintone_adoption("12", (_, _) => true, profile~)
  let definition = admit_kintone_source_definition(adoption).unwrap()
  assert_eq(definition.bounds.max_responses, 300000)
  assert_eq(definition.bounds.transfer_bytes, 2457600000L)

  let above_page_limit = installed_kintone_profile
    .replace(old="\"perPage\":2", new="\"perPage\":501")
    .replace(old="\"maxRows\":3", new="\"maxRows\":501")
  let adoption = installed_kintone_adoption(
    "12",
    (_, _) => true,
    profile=above_page_limit,
  )
  assert_true(admit_kintone_source_definition(adoption) is Err(Limits))
}

///|
test "installed Kintone adopts the same Form, guest routes, and independent read limits" {
  let funded = []
  let adoption = installed_kintone_adoption("12", (retained, execution) => {
    funded.push((retained, execution))
    true
  })
  assert_eq(kintone_source_selected_files(adoption.profile).unwrap(), [
    "/adopted/form.json",
  ])
  let definition = admit_kintone_source_definition(adoption).unwrap()
  assert_eq(definition.declaration.views[0].fields, ["$id", "Subject"])
  assert_eq(definition.authentication.header(), ("x-cybozu-api-token", ""))
  assert_true(definition.secret is Environment("ACTQL_KINTONE_TOKEN"))
  let form = definition.operations[0]
  let records = definition.operations[1]
  assert_true(
    form.route is FixedPath("/k/guest/5/v1/app/form/fields.json", ExactPath),
  )
  assert_true(
    records.route is FixedPath("/k/guest/5/v1/records.json", ExactPath),
  )
  assert_eq(form.metadata_resource, Some("form"))
  assert_eq(records.metadata_resource, None)
  for operation in definition.operations {
    assert_true(operation.verb is JsonPost(4096))
    assert_true(operation.retry is NoRetry)
    assert_eq(operation.request_headers, [("x-http-method-override", "GET")])
  }
  assert_eq(form.max_responses, 5)
  assert_eq(records.max_responses, 2)
  assert_eq(definition.bounds.max_rows, 3)
  assert_eq(definition.bounds.max_pages, 2)
  assert_eq(definition.bounds.max_responses, 5)
  assert_eq(definition.bounds.transfer_bytes, 40960L)
  assert_eq(funded.length(), 1)
  assert_true(funded[0].0 > 0L && funded[0].1 > 0L)
}

///|
test "installed Kintone accepts the common file and resolver credential declarations" {
  let adoption = installed_kintone_adoption("12", (_, _) => true)
  let file = installed_kintone_site.replace(
    old="\"tokenEnvironment\":\"ACTQL_KINTONE_TOKEN\"",
    new="\"credentialSecretPath\":\"/adopted/token\"",
  )
  let definition = admit_kintone_source_definition({
    ..adoption,
    site: installed_kintone_cursor(file),
  }).unwrap()
  assert_true(definition.secret is File("/adopted/token"))

  let resolver = installed_kintone_site.replace(
    old="\"tokenEnvironment\":\"ACTQL_KINTONE_TOKEN\",",
    new="",
  )
  let definition = admit_kintone_source_definition({
    ..adoption,
    site: installed_kintone_cursor(resolver),
  }).unwrap()
  assert_true(definition.secret is Resolver)
}

///|
test "installed Kintone never decodes unbudgeted or foreign Form metadata" {
  assert_true(
    admit_kintone_source_definition(
      installed_kintone_adoption("12", (_, _) => false),
    )
    is Err(Limits),
  )
  let counted = Ref(0)
  let foreign = installed_kintone_adoption("13", (_, _) => {
    counted.val += 1
    true
  })
  assert_true(admit_kintone_source_definition(foreign) is Err(Profile))
  assert_eq(counted.val, 0)
}
