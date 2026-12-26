// Generated from HTTP Effect declarations.

///|
let gcs_effect_0 : InstalledHttpEffectRegistration = SavedMutation({
  source_profile: @http_sources.installed_http_source_profile_version("gcs"),
  profile_fields: @gcs_catalog.gcs_saved_effect_profile_fields,
  admit: @gcs_catalog.admit_installed_gcs_saved_effect,
  declaration: @gcs_catalog.declare_gcs_installed_delete_codec,
  delivery: @gcs_catalog.admit_gcs_installed_delete_codec,
})

///|
let github_effect_0 : InstalledHttpEffectRegistration = Create({
  site_fields: ["owner", "repo"],
  connection: HttpsAuthorityAndSiteFields(["owner", "repo"]),
  site_version: @github_catalog.installed_site_version,
  originals: @github_catalog.admit_installed_comment_originals,
  target: @github_catalog.admit_installed_comment_target,
  admit: @github_catalog.admit_installed_comment_create,
  declaration: @github_catalog.installed_comment_declaration,
  publish_mappings: @github_catalog.publish_installed_comment_mappings,
})

///|
let hubspot_effect_0 : InstalledHttpEffectRegistration = LinkedMutation({
  select_source: @hubspot_catalog.installed_update_source_reference,
  site_reference: @hubspot_catalog.read_installed_update_site_reference,
  check_publication: @hubspot_catalog.check_installed_update_publication,
  original: Publication({
    mapping: @hubspot_catalog.registered_update_mapping_original,
    declaration: @hubspot_host.installed_hubspot_update_declaration,
    delivery: @hubspot_host.installed_hubspot_update_delivery_codec,
  }),
})

///|
let kintone_effect_1 : InstalledHttpEffectRegistration = LinkedMutation({
  select_source: @kintone_host.kintone_effect_source_reference,
  site_reference: @kintone_host.kintone_effect_site_reference,
  check_publication: @kintone_host.kintone_effect_check_publication,
  original: Source({
    authentication: @kintone_host.kintone_rest_authentication,
    declaration: @kintone_host.declare_kintone_installed_mutation,
    delivery: @kintone_host.admit_kintone_installed_mutation_codec,
  }),
})

///|
let salesforce_effect_0 : InstalledHttpEffectRegistration = PublishedMutation({
  source_profile: @http_sources.installed_http_source_profile_version(
    "salesforce",
  ),
  admits_writes: @salesforce_host.salesforce_catalog_effect_writes,
  declaration: @salesforce_host.installed_salesforce_effect_declaration,
  delivery: @salesforce_host.installed_salesforce_effect_mutation,
  write_fields: ["writes"],
  supports_kind: None,
  credential_command: Some(@salesforce_host.installed_salesforce_effect_command),
  catalog: Some({
    admit_target: @salesforce_host.admit_installed_salesforce_effect_target,
    catalog_connection: @salesforce_host.installed_effect_catalog_connection,
    project_catalog: @salesforce_host.project_installed_effect_catalog,
  }),
})

///|
let sheets_effect_1 : InstalledHttpEffectRegistration = PublishedMutation({
  source_profile: @http_sources.installed_http_source_profile_version("sheets"),
  admits_writes: @sheets_host.admits_installed_sheets_effect,
  declaration: @sheets_host.installed_sheets_effect_declaration,
  delivery: @sheets_host.installed_sheets_effect_delivery,
  write_fields: ["sources", "rangeCommand"],
  supports_kind: Some(@sheets_host.installed_sheets_effect_supports_kind),
  credential_command: None,
  catalog: None,
})

///|
let installed_http_effect_operations : Map[
  String,
  Array[InstalledHttpEffectOperation],
] = Map([
  (
    "gcs",
    [
      {
        name: "object.delete",
        mapping_kind: "delete",
        resource: Some("objects"),
        implementation: "object.delete",
        handler: gcs_effect_0,
      },
    ],
  ),
  (
    "github",
    [
      {
        name: "issue_comment.create",
        mapping_kind: "create",
        resource: Some("issue_comments"),
        implementation: "issue_comment.create",
        handler: github_effect_0,
      },
    ],
  ),
  (
    "hubspot",
    [
      {
        name: "record.update",
        mapping_kind: "update",
        resource: None,
        implementation: "record.update",
        handler: hubspot_effect_0,
      },
    ],
  ),
  (
    "kintone",
    [
      {
        name: "record.delete",
        mapping_kind: "delete",
        resource: None,
        implementation: "record.update",
        handler: kintone_effect_1,
      },
      {
        name: "record.update",
        mapping_kind: "update",
        resource: None,
        implementation: "record.update",
        handler: kintone_effect_1,
      },
      {
        name: "record.upsert",
        mapping_kind: "upsert",
        resource: None,
        implementation: "record.update",
        handler: kintone_effect_1,
      },
    ],
  ),
  (
    "salesforce",
    [
      {
        name: "record.create",
        mapping_kind: "create",
        resource: None,
        implementation: "record.create",
        handler: salesforce_effect_0,
      },
      {
        name: "record.update",
        mapping_kind: "update",
        resource: None,
        implementation: "record.create",
        handler: salesforce_effect_0,
      },
      {
        name: "record.upsert",
        mapping_kind: "upsert",
        resource: None,
        implementation: "record.create",
        handler: salesforce_effect_0,
      },
    ],
  ),
  (
    "sheets",
    [
      {
        name: "range.command",
        mapping_kind: "command",
        resource: Some("sheet_range"),
        implementation: "row.append",
        handler: sheets_effect_1,
      },
      {
        name: "row.append",
        mapping_kind: "create",
        resource: Some("append_rows"),
        implementation: "row.append",
        handler: sheets_effect_1,
      },
    ],
  ),
])
