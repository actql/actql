///|
pub(all) struct InstalledHttpSourceRegistration {
  name : String
  site_version : String
  site_fields : Array[String]
  site_origin_field : String
  site_connection_id_field : String?
  selected_files : ((@local.InstalledHttpSourceProfile) -> Result[
    Array[String],
    @local.InstalledHttpSourceInstallationIssue,
  ])?
  admit : (@local.InstalledHttpSourceAdoption) -> Result[
    @local.InstalledHttpSourceDefinition,
    @local.InstalledHttpSourceInstallationIssue,
  ]
}

///|
let installed_http_sources : Map[String, InstalledHttpSourceRegistration] = Map([
    (
      @calendar.calendar_source_profile_version,
      {
        name: "calendar",
        site_version: "actql-installed-calendar-site/0.1",
        site_fields: [],
        site_origin_field: "apiOrigin",
        site_connection_id_field: None,
        selected_files: None,
        admit: adoption => {
          @local.admit_installed_declared_http_list(
            adoption,
            @calendar.calendar_http_list(),
            (),
          )
        },
      },
    ),
    (
      @gmail.gmail_source_profile_version,
      {
        name: "gmail",
        site_version: "actql-installed-gmail-site/0.1",
        site_fields: [],
        site_origin_field: "apiOrigin",
        site_connection_id_field: None,
        selected_files: None,
        admit: @gmail.admit_gmail_source_definition,
      },
    ),
    (
      @github.github_source_profile_version,
      {
        name: "github",
        site_version: "actql-installed-github-site/0.1",
        site_fields: ["owner", "repo"],
        site_origin_field: "apiOrigin",
        site_connection_id_field: None,
        selected_files: Some(@github.github_source_selected_files),
        admit: @github.admit_github_source_definition,
      },
    ),
    (
      @hubspot.hubspot_source_profile_version,
      {
        name: "hubspot",
        site_version: "actql-installed-hubspot-site/0.1",
        site_fields: [],
        site_origin_field: "apiOrigin",
        site_connection_id_field: None,
        selected_files: Some(@hubspot.hubspot_source_selected_files),
        admit: @hubspot.admit_hubspot_source_definition,
      },
    ),
    (
      @kintone.kintone_source_profile_version,
      {
        name: "kintone",
        site_version: "actql-installed-kintone-site/0.1",
        site_fields: ["guestSpaceId"],
        site_origin_field: "apiOrigin",
        site_connection_id_field: None,
        selected_files: Some(@kintone.kintone_source_selected_files),
        admit: @kintone.admit_kintone_source_definition,
      },
    ),
    (
      @notion.notion_source_profile_version,
      {
        name: "notion",
        site_version: "actql-installed-notion-site/0.1",
        site_fields: [],
        site_origin_field: "apiOrigin",
        site_connection_id_field: None,
        selected_files: None,
        admit: adoption => {
          @local.admit_installed_declared_http_list(
            adoption,
            @notion.notion_users_http_list(),
            (),
          )
        },
      },
    ),
  ],
)

///|
pub fn installed_http_source_registration(
  version : String,
) -> InstalledHttpSourceRegistration? {
  installed_http_sources.get(version)
}
