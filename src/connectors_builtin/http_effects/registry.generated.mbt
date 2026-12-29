// Generated from HTTP Effect declarations.

///|
let gcs_effect_0 : InstalledHttpEffectRegistration = SavedMutation({
  source_profile: @http_sources.installed_http_source_profile_version("gcs"),
  profile_fields: @effect_binding_0.gcs_saved_effect_profile_fields,
  admit: @effect_binding_0.admit_installed_gcs_saved_effect,
  declaration: @effect_binding_0.declare_gcs_installed_delete_codec,
  delivery: @effect_binding_0.admit_gcs_installed_delete_codec,
})

///|
let github_effect_0 : InstalledHttpEffectRegistration = Create({
  site_fields: ["owner", "repo"],
  connection: HttpsAuthorityAndSiteFields(["owner", "repo"]),
  site_version: @effect_binding_1.installed_site_version,
  originals: @effect_binding_1.admit_installed_comment_originals,
  target: @effect_binding_1.admit_installed_comment_target,
  admit: @effect_binding_1.admit_installed_comment_create,
  declaration: @effect_binding_1.installed_comment_declaration,
  publish_mappings: @effect_binding_1.publish_installed_comment_mappings,
})

///|
let hubspot_effect_0 : InstalledHttpEffectRegistration = LinkedMutation({
  select_source: @effect_binding_2.installed_update_source_reference,
  site_reference: @effect_binding_2.read_installed_update_site_reference,
  check_publication: @effect_binding_2.check_installed_update_publication,
  original: Publication({
    mapping: @effect_binding_2.registered_update_mapping_original,
    declaration: @effect_binding_3.installed_hubspot_update_declaration,
    delivery: @effect_binding_3.installed_hubspot_update_delivery_codec,
  }),
})

///|
let kintone_effect_1 : InstalledHttpEffectRegistration = LinkedMutation({
  select_source: @effect_binding_4.kintone_effect_source_reference,
  site_reference: @effect_binding_4.kintone_effect_site_reference,
  check_publication: @effect_binding_4.kintone_effect_check_publication,
  original: Source({
    authentication: @effect_binding_4.kintone_rest_authentication,
    declaration: @effect_binding_4.declare_kintone_installed_mutation,
    delivery: @effect_binding_4.admit_kintone_installed_mutation_codec,
  }),
})

///|
let salesforce_effect_0 : InstalledHttpEffectRegistration = PublishedMutation({
  source_profile: @http_sources.installed_http_source_profile_version(
    "salesforce",
  ),
  admits_writes: @effect_binding_5.salesforce_catalog_effect_writes,
  declaration: @effect_binding_5.installed_salesforce_effect_declaration,
  delivery: @effect_binding_5.installed_salesforce_effect_mutation,
  write_fields: ["writes"],
  supports_kind: None,
  credential_command: Some(
    @effect_binding_5.installed_salesforce_effect_command,
  ),
  preparation_observation: Some(
    @effect_binding_6.target_observation_grant_operation,
  ),
  admit_target: Some(@effect_binding_5.admit_installed_salesforce_effect_target),
})

///|
let sheets_effect_0 : InstalledHttpEffectRegistration = PublishedMutation({
  source_profile: @http_sources.installed_http_source_profile_version("sheets"),
  admits_writes: @effect_binding_7.admits_installed_sheets_effect,
  declaration: @effect_binding_7.installed_sheets_effect_declaration,
  delivery: @effect_binding_7.installed_sheets_range_delivery,
  write_fields: ["sources", "rangeCommand"],
  supports_kind: Some(@effect_binding_7.installed_sheets_effect_supports_kind),
  credential_command: None,
  preparation_observation: None,
  admit_target: None,
})

///|
let sheets_effect_1 : InstalledHttpEffectRegistration = PublishedMutation({
  source_profile: @http_sources.installed_http_source_profile_version("sheets"),
  admits_writes: @effect_binding_7.admits_installed_sheets_effect,
  declaration: @effect_binding_7.installed_sheets_effect_declaration,
  delivery: @effect_binding_7.installed_sheets_append_delivery,
  write_fields: ["sources", "rangeCommand"],
  supports_kind: Some(@effect_binding_7.installed_sheets_effect_supports_kind),
  credential_command: None,
  preparation_observation: None,
  admit_target: None,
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
        handler: kintone_effect_1,
      },
      {
        name: "record.update",
        mapping_kind: "update",
        resource: None,
        handler: kintone_effect_1,
      },
      {
        name: "record.upsert",
        mapping_kind: "upsert",
        resource: None,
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
        handler: salesforce_effect_0,
      },
      {
        name: "record.update",
        mapping_kind: "update",
        resource: None,
        handler: salesforce_effect_0,
      },
      {
        name: "record.upsert",
        mapping_kind: "upsert",
        resource: None,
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
        handler: sheets_effect_0,
      },
      {
        name: "row.append",
        mapping_kind: "create",
        resource: Some("append_rows"),
        handler: sheets_effect_1,
      },
    ],
  ),
])
