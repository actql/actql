///|
pub(all) struct InstalledHttpSourceRegistration {
  name : String
  fixed_origin : String?
  declared_list : (() -> Result[
    @list.RestListDefinition,
    @local.InstalledHttpSourceInstallationIssue,
  ])?
  site_version : String
  site_fields : Array[String]
  connection : @local.InstalledHttpSiteConnection
  keyless_resource : String?
  node_discovery : Bool
  selected_files : ((@local.InstalledHttpSourceProfile) -> Result[
    Array[String],
    @local.InstalledHttpSourceInstallationIssue,
  ])?
  admit : (
    @local.InstalledHttpSourceAdoption,
    @local.InstalledHttpSourceSiteRead,
  ) -> Result[
    @local.InstalledHttpSourceAdmission,
    @local.InstalledHttpSourceInstallationIssue,
  ]
}

///|
fn declared_rest_source_registration(
  name : String,
  read : () -> Result[
    @list.RestListDefinition,
    @local.InstalledHttpSourceInstallationIssue,
  ],
) -> InstalledHttpSourceRegistration {
  let definition = () => {
    match read() {
      Ok(value) if value.connector == name => Ok(value)
      _ => Err(@local.Profile)
    }
  }
  let id = name.replace_all(old="_", new="-")
  {
    name,
    fixed_origin: None,
    declared_list: Some(definition),
    site_version: "actql-installed-\{id}-site/0.1",
    site_fields: [],
    connection: ConnectorId,
    keyless_resource: None,
    node_discovery: false,
    selected_files: None,
    admit: (adoption, _) => {
      definition().bind(value => {
        @local.admit_installed_rest_list(adoption, value).map(
          @local.installed_http_source_admission,
        )
      })
    },
  }
}

///|
pub fn installed_http_source_profile_version(name : String) -> String {
  let id = name.replace_all(old="_", new="-")
  "actql-installed-\{id}-source/0.1"
}

///|
pub fn installed_http_source_registration(
  version : String,
) -> InstalledHttpSourceRegistration? {
  installed_http_sources.get(version)
}
