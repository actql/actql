///|
#cfg(target="js")
extern "js" fn read_comment_effect_fixture(name : String) -> String =
  #|name => process.getBuiltinModule('node:fs').readFileSync(process.cwd() + '/src/connectors/github/' + name, 'utf8')

///|
#cfg(target="js")
test "GitHub comment Effect uses the installed bundle and existing write sidecar" {
  let bundle = @json.parse(read_comment_effect_fixture("connector-bundle.json"))
  guard bundle is Object(root) &&
    root.get("installation") is Some(Object(installation)) &&
    installation.get("registration") is Some(String(name)) &&
    installation.get("revision") is Some(String(revision)) &&
    root.get("effect") is Some(Object(effect)) &&
    effect.length() == 1 &&
    effect.get("moonbit") is Some(Object(implementation)) &&
    implementation.get("profileVersion") is Some(String(profile_version)) &&
    implementation.get("ports") is Some(String(ports)) else {
    fail("Expected the GitHub Effect installation")
  }
  assert_eq(profile_version, @catalog.installed_comment_profile_version)
  assert_eq(ports, "adapters/connectors/github/host/github-effect-ports.mjs")
  let registry = @connector.prepare_capability_registry(
    [{ name, acquisition: false, fixed_compute: false, effect: true, }],
    1,
    16,
  ).unwrap()
  let registration = @connector.capability_registration_at(registry, 0).unwrap()
  let installed = @connector.install_capability_implementations(
    registry,
    [(registration, @catalog.add_comment_request)],
    1,
  ).unwrap()
  let writes_json = read_comment_effect_fixture("writes.json")
  let declaration = project_comment_effect_declaration(
    installed, registration, revision, writes_json, "issue_comments",
  ).unwrap()
  assert_eq(
    @connector.capability_registration_selection_key(declaration.registration),
    name,
  )
  assert_eq(declaration.revision, revision)
  inspect(declaration.resource, content="issue_comments")
  assert_eq(declaration.operation, Create)
  assert_eq(declaration.route, SingleSerial)
  assert_eq(declaration.atomicity, PerItem)
  inspect(
    declaration.credential_operation,
    content="github:issues:comment:create",
  )
  assert_eq(
    (declaration.implementation)("issue-node", "same request"),
    @catalog.add_comment_request("issue-node", "same request"),
  )
  assert_true(
    project_comment_effect_declaration(
      installed, registration, revision, writes_json, "issues",
    )
    is Err(WriteSpec(NotWritable("issues"))),
  )
  assert_true(
    project_comment_effect_declaration(
      installed, registration, revision, "{\"writes\":[]}", "issue_comments",
    )
    is Err(WriteSpec(InvalidSpecification)),
  )
}

///|
#cfg(target="js")
extern "js" fn check_comment_profile_fixture(
  wire : String,
  check : (CommentProfileInput, (String) -> Bool) -> CommentProfileInput,
) -> String =
  #|(wire, check) => {
  #|  try {
  #|    const profile = check(JSON.parse(wire), path => path.startsWith('/'));
  #|    return JSON.stringify(profile);
  #|  } catch (issue) {
  #|    return issue.code;
  #|  }
  #|}

///|
test "GitHub Effect installation admits only the common exact field names" {
  let original =
    #|{"connectorId":"original","version":"actql-installed-github-effect/0.1","siteProfilePath":"/site.json","publicationPath":"/publication.json","accountConfigurationWire":"{}","writes":[{"resource":"issue_comments","sources":[{"field":"cafe\u0301","target":"body","null_behavior":"reject"}]}]}
  let admitted = check_comment_profile_fixture(
    original, github_check_effect_profile,
  )
  assert_eq(@json.parse(admitted), @json.parse(original))
  for
    invalid in [
      original.replace(old="\"connectorId\":", new="\"otherId\":"),
      original.replace(old="\"resource\":", new="\"otherResource\":"),
      original.replace(old="\"field\":", new="\"otherField\":"),
    ] {
    assert_eq(
      check_comment_profile_fixture(invalid, github_check_effect_profile),
      "InvalidInstalledEffectProfile",
    )
  }
}
