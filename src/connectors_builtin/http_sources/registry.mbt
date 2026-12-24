///|
pub(all) enum InstalledHttpSourceBudgetLayout {
  PageAndRequestLimits
  PageAndTotalLimits
  CollectionWithDetails
  TypedPagesWithMetadata
}

///|
pub(all) enum InstalledHttpSourceOperationBudget {
  All
  Fixed(Int32)
  Pages
  Rows
}

///|
pub(all) enum InstalledHttpSourceMetadataField {
  Field(String)
  Member(String, String)
}

///|
pub(all) struct InstalledHttpSourceOperationPolicy {
  budget : InstalledHttpSourceOperationBudget
  metadata : InstalledHttpSourceMetadataField?
}

///|
pub(all) struct InstalledHttpSourceRegistration {
  name : String
  site_version : String
  site_fields : Array[String]
  budget : InstalledHttpSourceBudgetLayout
  operation_policy : Map[String, InstalledHttpSourceOperationPolicy]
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
        budget: PageAndRequestLimits,
        operation_policy: Map([]),
        selected_files: None,
        admit: @calendar.admit_calendar_source_definition,
      },
    ),
    (
      @gmail.gmail_source_profile_version,
      {
        name: "gmail",
        site_version: "actql-installed-gmail-site/0.1",
        site_fields: [],
        budget: CollectionWithDetails,
        operation_policy: Map([
          ("gmail:threads:list", { budget: Pages, metadata: None, }),
          ("gmail:threads:get", { budget: Rows, metadata: None, }),
        ]),
        selected_files: None,
        admit: @gmail.admit_gmail_source_definition,
      },
    ),
    (
      @hubspot.hubspot_source_profile_version,
      {
        name: "hubspot",
        site_version: "actql-installed-hubspot-site/0.1",
        site_fields: [],
        budget: TypedPagesWithMetadata,
        operation_policy: Map([
          (
            "hubspot:account:details",
            {
              budget: Fixed(1),
              metadata: Some(Member("metadataResources", "account")),
            },
          ),
          (
            "hubspot:properties:read",
            {
              budget: Fixed(2),
              metadata: Some(Member("metadataResources", "properties")),
            },
          ),
          ("hubspot:objects:list", { budget: Pages, metadata: None, }),
        ]),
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
        budget: TypedPagesWithMetadata,
        operation_policy: Map([
          (
            "kintone:form:read",
            { budget: All, metadata: Some(Field("formResource")), },
          ),
          ("kintone:records:read", { budget: Pages, metadata: None, }),
        ]),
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
        budget: PageAndTotalLimits,
        operation_policy: Map([]),
        selected_files: None,
        admit: @notion.admit_notion_source_definition,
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
