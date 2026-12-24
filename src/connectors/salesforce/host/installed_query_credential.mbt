///|
fn salesforce_cli_result(cursor : @decode.Cursor) -> @decode.ObjectView? {
  guard @decode.open_object(cursor) is Ok(reply) &&
    @decode.lookup(reply, "status").bind(value => {
      @decode.int32(value).to_option()
    })
    is Some(0) &&
    @decode.lookup(reply, "result") is Some(result) &&
    @decode.open_object(result) is Ok(fields) else {
    return None
  }
  Some(fields)
}

///|
fn salesforce_cli_optional_status(
  fields : @decode.ObjectView,
  name : String,
  expected : String,
) -> Bool {
  match @decode.field(fields, name) {
    Missing => true
    Present(value) => @decode.text(value) is Ok(actual) && actual == expected
    ExplicitNull => false
  }
}

///|
/// The Site supplies the enrolled connection and HTTPS authority. The
/// Salesforce command output only proves that the selected org_alias still
/// refers to that connection.
pub fn salesforce_query_command_credential(
  site : InstalledSalesforceSite,
  org_alias : String,
  username : String,
) -> @local.InstalledHttpSourceCommandCredential? {
  guard !username.is_empty() &&
    !org_alias.is_empty() &&
    org_alias.length() <= 256 &&
    (
      (org_alias[0] >= 'A' && org_alias[0] <= 'Z') ||
      (org_alias[0] >= 'a' && org_alias[0] <= 'z')
    ) &&
    org_alias
    .iter()
    .all(unit => {
      (unit >= 'A' && unit <= 'Z') ||
      (unit >= 'a' && unit <= 'z') ||
      (unit >= '0' && unit <= '9') ||
      unit == '_' ||
      unit == '.' ||
      unit == '-'
    }) else {
    return None
  }
  Some({
    executable: "sf",
    environment: Map([("SF_TEMP_SHOW_SECRETS", "false")]),
    inspect_arguments: ["org", "display", "--target-org", org_alias, "--json"],
    token_arguments: [
      "org", "auth", "show-access-token", "--target-org", username, "--json",
    ],
    matches_connection: output => {
      guard salesforce_cli_result(output) is Some(fields) &&
        @decode.nonempty_text_field(fields, "alias") == Some(org_alias) &&
        @decode.nonempty_text_field(fields, "id") == Some(site.org_id) &&
        @decode.nonempty_text_field(fields, "username") == Some(username) &&
        salesforce_cli_optional_status(fields, "connectedStatus", "Connected") &&
        salesforce_cli_optional_status(fields, "status", "Active") &&
        @decode.nonempty_text_field(fields, "instanceUrl") is Some(origin) else {
        return false
      }
      origin == site.resource_origin || origin == site.resource_origin + "/"
    },
    read_token: output => {
      salesforce_cli_result(output).bind(fields => {
        @decode.lookup(fields, "accessToken").bind(value => {
          @decode.text(value).to_option().filter(token => !token.is_empty())
        })
      })
    },
  })
}
