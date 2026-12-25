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
let installed_http_sources : Map[String, InstalledHttpSourceRegistration] = Map([
    (
      @bigquery.bigquery_source_profile_version,
      {
        name: "bigquery",
        fixed_origin: None,
        site_version: "actql-installed-bigquery-site/0.1",
        site_fields: [],
        connection: ConnectorId,
        keyless_resource: None,
        node_discovery: false,
        selected_files: Some(@bigquery.bigquery_source_selected_files),
        admit: @bigquery.admit_bigquery_http_source,
      },
    ),
    (
      @calendar.calendar_source_profile_version,
      {
        name: "calendar",
        fixed_origin: None,
        site_version: "actql-installed-calendar-site/0.1",
        site_fields: [],
        connection: ConnectorId,
        keyless_resource: None,
        node_discovery: false,
        selected_files: None,
        admit: (adoption, _) => {
          @local.admit_installed_declared_http_list(
            adoption,
            @calendar.calendar_http_list(),
            (),
          ).map(@local.installed_http_source_admission)
        },
      },
    ),
    (
      @gmail.gmail_source_profile_version,
      {
        name: "gmail",
        fixed_origin: None,
        site_version: "actql-installed-gmail-site/0.1",
        site_fields: [],
        connection: ConnectorId,
        keyless_resource: None,
        node_discovery: false,
        selected_files: None,
        admit: (adoption, _) => {
          @gmail.admit_gmail_source_definition(adoption).map(
            @local.installed_http_source_admission,
          )
        },
      },
    ),
    (
      @gcs.gcs_source_profile_version,
      {
        name: "gcs",
        fixed_origin: Some(@gcs.gcs_source_origin),
        site_version: "actql-installed-gcs-site/0.1",
        site_fields: [],
        connection: ProfilePair("project", "bucket"),
        keyless_resource: None,
        node_discovery: false,
        selected_files: None,
        admit: @gcs.admit_gcs_registered_http_source,
      },
    ),
    (
      @github.github_source_profile_version,
      {
        name: "github",
        fixed_origin: None,
        site_version: @github_catalog.installed_site_version,
        site_fields: ["owner", "repo"],
        connection: ConnectorId,
        keyless_resource: None,
        node_discovery: false,
        selected_files: Some(@github.github_source_selected_files),
        admit: (adoption, _) => {
          @github.admit_github_source_definition(adoption).map(
            @local.installed_http_source_admission,
          )
        },
      },
    ),
    (
      @hubspot.hubspot_source_profile_version,
      {
        name: "hubspot",
        fixed_origin: None,
        site_version: "actql-installed-hubspot-site/0.1",
        site_fields: [],
        connection: ConnectorId,
        keyless_resource: None,
        node_discovery: false,
        selected_files: Some(@hubspot.hubspot_source_selected_files),
        admit: (adoption, _) => {
          @hubspot.admit_hubspot_source_definition(adoption).map(
            @local.installed_http_source_admission,
          )
        },
      },
    ),
    (
      @kintone.kintone_source_profile_version,
      {
        name: "kintone",
        fixed_origin: None,
        site_version: "actql-installed-kintone-site/0.1",
        site_fields: ["guestSpaceId"],
        connection: ConnectorId,
        keyless_resource: None,
        node_discovery: false,
        selected_files: Some(@kintone.kintone_source_selected_files),
        admit: (adoption, _) => {
          @kintone.admit_kintone_source_definition(adoption).map(
            @local.installed_http_source_admission,
          )
        },
      },
    ),
    (
      @notion.notion_source_profile_version,
      {
        name: "notion",
        fixed_origin: None,
        site_version: "actql-installed-notion-site/0.1",
        site_fields: [],
        connection: ConnectorId,
        keyless_resource: None,
        node_discovery: false,
        selected_files: None,
        admit: (adoption, _) => {
          @local.admit_installed_declared_http_list(
            adoption,
            @notion.notion_users_http_list(),
            (),
          ).map(@local.installed_http_source_admission)
        },
      },
    ),
    (
      @salesforce.salesforce_source_profile_version,
      {
        name: "salesforce",
        fixed_origin: None,
        site_version: "actql-installed-salesforce-site/0.1",
        site_fields: [
          "apiVersion", "cliAlias", "cliUsername", "connectionRevision", "orgId",
        ],
        connection: SiteField("orgId"),
        keyless_resource: None,
        node_discovery: true,
        selected_files: Some(@salesforce.salesforce_source_selected_files),
        admit: @salesforce.admit_installed_salesforce_http_source,
      },
    ),
    (
      @sheets.sheets_source_profile_version,
      {
        name: "sheets",
        fixed_origin: None,
        site_version: "actql-installed-sheets-site/0.1",
        site_fields: ["spreadsheetId", "gridRange", "appendSheetId", "columns"],
        connection: HttpsAuthorityAndSiteFields(["spreadsheetId"]),
        keyless_resource: Some("rows"),
        node_discovery: false,
        selected_files: Some(@sheets.sheets_source_selected_files),
        admit: @sheets.admit_sheets_source,
      },
    ),
    (
      @slack.slack_source_profile_version,
      {
        name: "slack",
        fixed_origin: None,
        site_version: "actql-installed-slack-site/0.1",
        site_fields: [],
        connection: ConnectorId,
        keyless_resource: None,
        node_discovery: false,
        selected_files: None,
        admit: (adoption, _) => {
          @slack.admit_slack_source_definition(adoption).map(
            @local.installed_http_source_admission,
          )
        },
      },
    ),
    (
      @snowflake.snowflake_source_profile_version,
      {
        name: "snowflake",
        fixed_origin: None,
        site_version: "actql-installed-snowflake-site/0.1",
        site_fields: ["warehouse", "role", "authenticationType", "keyPair"],
        connection: ConnectorId,
        keyless_resource: None,
        node_discovery: false,
        selected_files: Some(@snowflake.snowflake_source_selected_files),
        admit: @snowflake.admit_snowflake_http_source,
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
