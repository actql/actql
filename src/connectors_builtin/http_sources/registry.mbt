///|
pub(all) struct InstalledHttpSourceRegistration {
  name : String
  fixed_origin : String?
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
