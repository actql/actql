///|
pub(all) struct InstalledHttpSourceRegistration {
  name : String
  site_version : String
  site_fields : Array[String]
  connection : @local.InstalledHttpSiteConnection
  keyless_resource : String?
  selected_files : ((@local.InstalledHttpSourceProfile) -> Result[
    Array[String],
    @local.InstalledHttpSourceInstallationIssue,
  ])?
  project_profile_parameters : Array[@http.ProjectHttpProfileParameter]
  reader : InstalledHttpSourceReader
  publication_profile_fields : Array[String]
  publication : @local.InstalledHttpPublication?
}

///|
pub type InstalledHttpSourceAdmitter = (
  @local.InstalledHttpSourceAdoption,
  @local.InstalledHttpSourceSiteRead,
) -> Result[
  @local.InstalledHttpSourceAdmission,
  @local.InstalledHttpSourceInstallationIssue,
]

///|
pub(all) enum InstalledHttpSourceReader {
  Custom(@http.RestHttpsOriginPolicy, InstalledHttpSourceAdmitter)
  Rest(
    () -> Result[
      @list.RestListDefinition,
      @local.InstalledHttpSourceInstallationIssue,
    ],
  )
  RestSources(Array[@list.RestListDefinition])
}

///|
pub struct PreparedHttpSourceReader {
  origin : @http.RestHttpsOriginPolicy
  admit : InstalledHttpSourceAdmitter
}

///|
pub fn InstalledHttpSourceReader::prepare(
  self : Self,
  transform~ : @list.RestPageTransform? = None,
  missing_decode_page~ : String? = None,
) -> Result[
  PreparedHttpSourceReader,
  @local.InstalledHttpSourceInstallationIssue,
] {
  let prepared = match self {
    Custom(origin, admit) => Ok({ origin, admit, })
    Rest(read) =>
      read().map(definition => {
        let admit = (adoption, _) => {
          @local.admit_installed_rest_list(
            adoption,
            definition,
            transform~,
            missing_decode_page~,
          ).map(@local.installed_http_source_admission)
        }
        { origin: Default(definition.origin), admit, }
      })
    RestSources(definitions) => {
      guard definitions is [first, ..] else { return Err(@local.Profile) }
      let admit = (adoption, _) => {
        @local.admit_installed_rest_lists(
          adoption,
          definitions,
          transform~,
          missing_decode_page~,
        )
      }
      Ok({ origin: Default(first.origin), admit, })
    }
  }
  prepared.map(reader => {
    let admit : InstalledHttpSourceAdmitter = (adoption, original) => {
      original.site.admit_classified_source(adoption, classified => {
        (reader.admit)(classified, original)
      })
    }
    { origin: reader.origin, admit, }
  })
}

///|
fn declared_rest_source_registration(
  name : String,
  read : () -> Result[
    @list.RestListDefinition,
    @local.InstalledHttpSourceInstallationIssue,
  ],
) -> InstalledHttpSourceRegistration {
  let definition = () => {
    match read() {
      Ok(value) if value.connector == name => Ok(value)
      _ => Err(@local.Profile)
    }
  }
  rest_source_registration(name, Rest(definition))
}

///|
fn rest_source_registration(
  name : String,
  reader : InstalledHttpSourceReader,
) -> InstalledHttpSourceRegistration {
  let id = name.replace_all(old="_", new="-")
  {
    name,
    site_version: "actql-installed-\{id}-site/0.1",
    site_fields: [],
    connection: ConnectorId,
    keyless_resource: None,
    selected_files: None,
    project_profile_parameters: [],
    reader,
    publication_profile_fields: [],
    publication: None,
  }
}

///|
/// A Project-supplied definition uses the same reader and Site factory as
/// a declaration packaged with the Host. The definition must name its connector.
pub fn external_rest_source_registration(
  name : String,
  wire : Bytes,
) -> Result[
  (InstalledHttpSourceRegistration, Bool),
  @list.RestListDefinitionIssue,
] {
  @list.admit_external_rest_list_definitions(wire).bind(definitions => {
    guard definitions is [first, ..] && first.connector == name else {
      return Err(InvalidConnector)
    }
    let registration = match definitions {
      [definition] =>
        declared_rest_source_registration(name, () => Ok(definition))
      _ => rest_source_registration(name, RestSources(definitions))
    }
    Ok((registration, first.transform is Some(_)))
  })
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
