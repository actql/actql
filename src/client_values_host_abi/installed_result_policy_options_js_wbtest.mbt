///|
test "installed Local refuses caller overrides for Result policy and retained Relation output" {
  let ordinary =
    #|{"mode":"local","installation":{"directory":"state"}}
  assert_true(
    client_admit_installed_local_options(local_options_fixture(ordinary))
    is Ok(_),
  )
  let policy = Json::object(
    Map([
      ("kind", Json::string("data_policy")),
      (
        "cid",
        Json::string(
          "sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563",
        ),
      ),
      ("wire", Json::string(@host.client_local_product_assets().result_policy)),
    ]),
  )
  for
    (field, value) in [
      ("resultDataPolicy", policy),
      ("retainedRelationOutput", Json::boolean(true)),
    ] {
    let installation = Json::object(
      Map([("directory", Json::string("state")), (field, value)]),
    )
    let input = Json::object(
      Map([("mode", Json::string("local")), ("installation", installation)]),
    )
    assert_eq(
      client_admit_installed_local_options(
        local_options_fixture(input.stringify()),
      ).unwrap_err(),
      ("ClientExecutionProfileUnsupported", "installation." + field),
    )
  }
}
