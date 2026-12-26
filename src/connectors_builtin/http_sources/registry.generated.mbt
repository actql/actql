// Generated from HTTP Source declarations.

///|
let installed_http_sources : Map[String, InstalledHttpSourceRegistration] = Map([
    (
      installed_http_source_profile_version("bigquery"),
      {
        name: "bigquery",
        site_version: "actql-installed-bigquery-site/0.1",
        site_fields: [],
        connection: ConnectorId,
        keyless_resource: None,
        selected_files: Some(@bigquery.bigquery_source_selected_files),
        project_profile_parameters: [],
        reader: Custom(Configured, @bigquery.admit_bigquery_http_source),
        publication_profile_fields: [],
        publication: None,
      },
    ),
    (
      installed_http_source_profile_version("calendar"),
      declared_rest_source_registration("calendar", () => {
        Ok(@calendar.calendar_rest_list())
      }),
    ),
    (
      installed_http_source_profile_version("gcs"),
      {
        name: "gcs",
        site_version: "actql-installed-gcs-site/0.1",
        site_fields: [],
        connection: ProfilePair("project", "bucket"),
        keyless_resource: None,
        selected_files: None,
        project_profile_parameters: [],
        reader: Custom(
          Fixed(@gcs.gcs_source_origin),
          @gcs.admit_gcs_registered_http_source,
        ),
        publication_profile_fields: [],
        publication: None,
      },
    ),
    (
      installed_http_source_profile_version("github"),
      {
        name: "github",
        site_version: "actql-installed-github-site/0.1",
        site_fields: ["owner", "repo"],
        connection: ConnectorId,
        keyless_resource: None,
        selected_files: Some(@github.github_source_selected_files),
        project_profile_parameters: [],
        reader: Custom(Configured, (adoption, _) => {
          @github.admit_github_source_definition(adoption).map(
            @local.installed_http_source_admission,
          )
        }),
        publication_profile_fields: [],
        publication: Some(
          @local.Static(@github.prepare_github_repository_publication),
        ),
      },
    ),
    (
      installed_http_source_profile_version("gmail"),
      {
        name: "gmail",
        site_version: "actql-installed-gmail-site/0.1",
        site_fields: [],
        connection: ConnectorId,
        keyless_resource: None,
        selected_files: None,
        project_profile_parameters: [],
        reader: Custom(Configured, (adoption, _) => {
          @gmail.admit_gmail_source_definition(adoption).map(
            @local.installed_http_source_admission,
          )
        }),
        publication_profile_fields: [],
        publication: None,
      },
    ),
    (
      installed_http_source_profile_version("hubspot"),
      {
        name: "hubspot",
        site_version: "actql-installed-hubspot-site/0.1",
        site_fields: [],
        connection: ConnectorId,
        keyless_resource: None,
        selected_files: Some(@hubspot.hubspot_source_selected_files),
        project_profile_parameters: [],
        reader: Custom(Configured, (adoption, _) => {
          @hubspot.admit_hubspot_source_definition(adoption).map(
            @local.installed_http_source_admission,
          )
        }),
        publication_profile_fields: [],
        publication: None,
      },
    ),
    (
      installed_http_source_profile_version("kintone"),
      {
        name: "kintone",
        site_version: "actql-installed-kintone-site/0.1",
        site_fields: ["guestSpaceId"],
        connection: ConnectorId,
        keyless_resource: None,
        selected_files: Some(@kintone.kintone_source_selected_files),
        project_profile_parameters: [],
        reader: Custom(Configured, (adoption, _) => {
          @kintone.admit_kintone_source_definition(adoption).map(
            @local.installed_http_source_admission,
          )
        }),
        publication_profile_fields: [],
        publication: None,
      },
    ),
    (
      installed_http_source_profile_version("notion"),
      declared_rest_source_registration("notion", () => {
        Ok(@notion.notion_users_rest_list())
      }),
    ),
    (
      installed_http_source_profile_version("salesforce"),
      {
        name: "salesforce",
        site_version: "actql-installed-salesforce-site/0.1",
        site_fields: [
          "apiVersion", "cliAlias", "cliUsername", "connectionRevision", "orgId",
        ],
        connection: SiteField("orgId"),
        keyless_resource: None,
        selected_files: Some(@salesforce.salesforce_source_selected_files),
        project_profile_parameters: [],
        reader: Custom(
          Configured,
          @salesforce.admit_installed_salesforce_http_source,
        ),
        publication_profile_fields: [],
        publication: Some(
          @local.Observed(@salesforce.publish_installed_salesforce_profile),
        ),
      },
    ),
    (
      installed_http_source_profile_version("sheets"),
      {
        name: "sheets",
        site_version: "actql-installed-sheets-site/0.1",
        site_fields: ["spreadsheetId", "gridRange", "appendSheetId", "columns"],
        connection: HttpsAuthorityAndSiteFields(["spreadsheetId"]),
        keyless_resource: Some("rows"),
        selected_files: Some(@sheets.sheets_source_selected_files),
        project_profile_parameters: [],
        reader: Custom(Configured, @sheets.admit_sheets_source),
        publication_profile_fields: ["rangeCommand"],
        publication: Some(
          @local.Observed(@sheets.publish_installed_sheets_profile),
        ),
      },
    ),
    (
      installed_http_source_profile_version("slack"),
      {
        name: "slack",
        site_version: "actql-installed-slack-site/0.1",
        site_fields: [],
        connection: ConnectorId,
        keyless_resource: None,
        selected_files: None,
        project_profile_parameters: @slack.slack_project_profile_parameters,
        reader: Custom(Default(@slack.slack_source_origin), (adoption, _) => {
          @slack.admit_slack_source_definition(adoption).map(
            @local.installed_http_source_admission,
          )
        }),
        publication_profile_fields: [],
        publication: None,
      },
    ),
    (
      installed_http_source_profile_version("snowflake"),
      {
        name: "snowflake",
        site_version: "actql-installed-snowflake-site/0.1",
        site_fields: ["warehouse", "role", "authenticationType", "keyPair"],
        connection: ConnectorId,
        keyless_resource: None,
        selected_files: Some(@snowflake.snowflake_source_selected_files),
        project_profile_parameters: [],
        reader: Custom(Configured, @snowflake.admit_snowflake_http_source),
        publication_profile_fields: [],
        publication: None,
      },
    ),
  ],
)
