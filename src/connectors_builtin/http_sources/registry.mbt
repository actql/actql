///|
type InlineHttpSourceAdmitter = (@decode.Cursor, @decode.Cursor) -> Result[
  @local.InstalledHttpSourceDefinition,
  @local.InstalledHttpSourceInstallationIssue,
]

///|
pub(all) struct InstalledHttpSourceRegistration {
  selected_files : ((@decode.Cursor) -> Result[
    Array[String],
    @local.InstalledHttpSourceInstallationIssue,
  ])?
  admit : (@local.InstalledHttpSourceAdoption) -> Result[
    @local.InstalledHttpSourceDefinition,
    @local.InstalledHttpSourceInstallationIssue,
  ]
}

///|
fn installed_inline_http_source(
  admit : InlineHttpSourceAdmitter,
) -> InstalledHttpSourceRegistration {
  {
    selected_files: None,
    admit: original => admit(original.profile, original.site),
  }
}

///|
let installed_http_sources : Map[String, InstalledHttpSourceRegistration] = Map([
    (
      @calendar.calendar_source_profile_version,
      installed_inline_http_source(@calendar.admit_calendar_source_definition),
    ),
    (
      @gmail.gmail_source_profile_version,
      installed_inline_http_source(@gmail.admit_gmail_source_definition),
    ),
    (
      @hubspot.hubspot_source_profile_version,
      {
        selected_files: Some(@hubspot.hubspot_source_selected_files),
        admit: @hubspot.admit_hubspot_source_definition,
      },
    ),
    (
      @kintone.kintone_source_profile_version,
      {
        selected_files: Some(@kintone.kintone_source_selected_files),
        admit: @kintone.admit_kintone_source_definition,
      },
    ),
    (
      @notion.notion_source_profile_version,
      installed_inline_http_source(@notion.admit_notion_source_definition),
    ),
  ],
)

///|
pub fn installed_http_source_registration(
  version : String,
) -> InstalledHttpSourceRegistration? {
  installed_http_sources.get(version)
}
