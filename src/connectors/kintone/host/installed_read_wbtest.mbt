///|
let installed_kintone_profile : String =
  #| {"version":"actql-installed-kintone-source/0.1","connectorId":"kintone","appId":"12","resource":"inquiries","metadataResources":{"kintone:form:read":"form"},"fieldCodes":["Subject"],"metadataPath":"/adopted/form.json","siteProfilePath":"/adopted/site.json","accountConfigurationWire":"{}","limits":{"maxResponseBytes":8192,"maxTotalResponseBytes":40960,"maxNodes":2000,"maxDepth":20,"maxFields":16,"maxNameUnits":512,"maxColumns":8,"maxCells":64,"maxTableRows":16,"maxValueNodes":1000,"maxValueDepth":16,"maxValueTextBytes":8192,"maxContractPairs":100,"maxCursorBytes":4096,"maxIdentityBytes":8192,"maxTargetBytes":4096,"maxRouteComponentBytes":256,"maxRowsWireBytes":65536,"maxRowsWireNodes":2048,"maxRowsWireDepth":20,"maxRequestBytes":4096,"maxRequests":5,"maxPages":2,"perPage":2,"maxSecretBytes":128,"maxRows":3,"maxDeclarationBytes":200000,"maxDeclarationNodes":20000}}

///|
let installed_kintone_form : String =
  #| {"revision":"7","properties":{"Subject":{"code":"Subject","type":"SINGLE_LINE_TEXT"}}}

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
  let encoded = @base64.encode(@utf8.encode(installed_kintone_form).exact_view())
  let wire =
    $| {"version":"actql-kintone-record-metadata/0.1","connectorId":"kintone","appId":"\{app}","apiOrigin":"https://kintone.invalid","formBody":"\{encoded}"}
  {
    profile: @local.installed_http_source_profile(
      installed_kintone_cursor(profile),
    ),
    origin: "https://kintone.invalid",
    site_fields: Map([("guestSpaceId", installed_kintone_cursor("\"5\""))]),
    files: Map([
      ("/adopted/form.json", { wire, cursor: installed_kintone_cursor(wire), }),
    ]),
    fund,
  }
}

///|
test "installed Kintone enforces the provider page-size limit" {
  let profile = installed_kintone_profile.replace(
    old="\"maxRequests\":5",
    new="\"maxRequests\":300000",
  )
  let adoption = installed_kintone_adoption("12", (_, _) => true, profile~)
  assert_true(admit_kintone_source_definition(adoption) is Ok(_))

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
  let form = definition.operations[0]
  let records = definition.operations[1]
  assert_true(
    form.route is FixedPath("/k/guest/5/v1/app/form/fields.json", ExactPath),
  )
  assert_true(
    records.route is FixedPath("/k/guest/5/v1/records.json", ExactPath),
  )
  for operation in definition.operations {
    assert_true(operation.verb is JsonPost)
    assert_eq(operation.request_headers, [("x-http-method-override", "GET")])
  }
  assert_eq(funded.length(), 1)
  assert_true(funded[0].0 > 0L && funded[0].1 > 0L)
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

///|
test "Kintone Records POST preserves the original numeric seek and byte limit" {
  let cursor = "9007199254740993"
  let expected =
    #|{"app":"12","fields":["$id","$revision","Subject"],"query":"$id > 9007199254740993 order by $id asc limit 2"}
  let byte_count = @utf8.encode(expected).length()
  assert_eq(
    record_page_body("12", ["Subject"], Some(cursor), 2, byte_count).unwrap(),
    expected,
  )
  assert_true(
    record_page_body("12", ["Subject"], Some(cursor), 2, byte_count - 1)
    is Err(RequestEncoding(_)),
  )
}

///|
test "Kintone Form verification preserves a seek and also follows a terminal page" {
  let cursor = "9007199254740993"
  let body = record_form_body("12", 12).unwrap()
  assert_eq(body, "{\"app\":\"12\"}")
  let form : @local.InstalledHttpSourceRequest = {
    operation: "kintone:form:read",
    path: "/k/guest/5/v1/app/form/fields.json",
    body: @utf8.encode(body),
  }
  let next = @local.InstalledHttpSourcePosition::Cursor(cursor)
  guard next.verify_after_page(form) is Verify(request, NextAfterVerification(Some(checked))) else {
    fail("expected Form verification with a continuation")
  }
  assert_eq(checked, cursor)
  assert_eq(request.path, form.path)
  assert_eq(request.body, form.body)
  let done = @local.InstalledHttpSourcePosition::Done
  guard done.verify_after_page(form) is Verify(terminal_request, FinishAfterVerification) else {
    fail("expected terminal Form verification")
  }
  assert_eq(terminal_request.operation, form.operation)
  assert_eq(terminal_request.body, form.body)
}

///|
test "Kintone prepares the original Records POST and Form on the shared ordered reader" {
  let adoption = installed_kintone_adoption("12", (_, _) => true)
  let profile = kintone_source_read_profile(adoption.profile).unwrap()
  let original = kintone_source_declaration(adoption, profile, adoption.origin).unwrap()
  let prepared = installed_kintone_read(
    profile,
    original,
    [("Subject", @contract.primitive(StringType, nullable=false))],
    kintone_http_target(FormRead, Some("5")),
    kintone_http_target(RecordsRead, Some("5")),
  ).unwrap()
  assert_eq(prepared.request.body, b"{\"app\":\"12\"}")
  assert_eq(prepared.request.path, "/k/guest/5/v1/app/form/fields.json")
  guard prepared.binding is AdoptedColumns(list, observe) &&
    prepared.pagination is OrderedJsonBody(recipe, compare, ..) &&
    prepared.verification is Some(AfterEveryPage(_)) &&
    prepared.keys is PreserveKeys else {
    fail("expected shared ordered Records and Form")
  }
  assert_eq(list.request.path, "/k/guest/5/v1/records.json")
  let body = @local.installed_http_list_json_body(
    recipe(Some("9007199254740993"), 2).unwrap(), 4096,
  )
  let expected =
    #|{"app":"12","fields":["$id","$revision","Subject"],"query":"$id > 9007199254740993 order by $id asc limit 2"}
  assert_eq(body, expected)
  assert_true(compare("9007199254740994", "9007199254740993"))
  assert_false(compare("09007199254740993", "9007199254740993"))
  let form = @list.admit_response(@utf8.encode(installed_kintone_form), 4096, 128, 16, keys=PreserveKeys).unwrap()
  assert_true(observe(form) is Ok(_))
  let drift = installed_kintone_form.replace(old="SINGLE_LINE_TEXT", new="MULTI_LINE_TEXT")
  let drift = @list.admit_response(@utf8.encode(drift), 4096, 128, 16, keys=PreserveKeys).unwrap()
  assert_true(observe(drift) is Err(InvalidResponse))
}
