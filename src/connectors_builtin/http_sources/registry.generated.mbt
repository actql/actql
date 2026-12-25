// Generated from connector-bundle.json HTTP Source registrations.

///|
let installed_http_sources : Map[String, InstalledHttpSourceRegistration] = Map([
    (
      installed_http_source_profile_version("bigquery"),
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
      installed_http_source_profile_version("calendar"),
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
      installed_http_source_profile_version("gcs"),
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
      installed_http_source_profile_version("github"),
      {
        name: "github",
        fixed_origin: None,
        site_version: "actql-installed-github-site/0.1",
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
      installed_http_source_profile_version("gmail"),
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
      installed_http_source_profile_version("hubspot"),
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
      installed_http_source_profile_version("kintone"),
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
      installed_http_source_profile_version("notion"),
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
      installed_http_source_profile_version("salesforce"),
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
      installed_http_source_profile_version("sheets"),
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
      installed_http_source_profile_version("slack"),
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
      installed_http_source_profile_version("snowflake"),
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
