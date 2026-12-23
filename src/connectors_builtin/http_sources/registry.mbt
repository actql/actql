///|
pub type InstalledHttpSourceAdmitter = (@decode.Cursor, @decode.Cursor) -> Result[
  @local.InstalledHttpSourceDefinition,
  @local.InstalledHttpSourceInstallationIssue,
]

///|
let installed_http_sources : Map[String, InstalledHttpSourceAdmitter] = Map([
  (
    @calendar.calendar_source_profile_version, @calendar.admit_calendar_source_definition,
  ),
  (@gmail.gmail_source_profile_version, @gmail.admit_gmail_source_definition),
])

///|
pub fn installed_http_source_admitter(
  version : String,
) -> InstalledHttpSourceAdmitter? {
  installed_http_sources.get(version)
}
