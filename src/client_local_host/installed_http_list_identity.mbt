///|
/// A checked workspace observation preceding a list whose columns were adopted
/// with the original Source.
pub(all) struct InstalledHttpIdentityList {
  identity : String
  request : InstalledHttpSourceRequest
  list : @list.ListSpec[Unit]
  observe : (
    String,
    @list.PageInput,
    (String) -> Result[String, @list.ListIssue],
  ) -> Result[Bool, @list.ListIssue]
}

///|
pub fn installed_http_list_catalog(
  adoption : InstalledHttpSourceAdoption,
  connector_id : String,
  registration : String,
  revision : String,
  definitions : Array[@list.HttpListDefinition[Unit]],
) -> Result[InstalledProjectedHttpCatalog, InstalledHttpSourceInstallationIssue] {
  guard adoption.profile.dimensions is Some(size) else { return Err(Limits) }
  let views = []
  let mut max_fields = 0
  for definition in definitions {
    let list = definition.list
    let fields = list.columns.map(column => (column.name, column.contract))
    guard installed_declared_http_list_view(
        list,
        definition.resource_kind,
        fields,
        size,
      )
      is Ok(view) else {
      return Err(Profile)
    }
    views.push(view)
    max_fields = Int32::max(max_fields, fields.length())
  }
  @row_source_host.generate_relation_row_declaration(
    connector_id,
    registration,
    revision,
    views,
    {
      max_bytes: size.declaration_bytes,
      max_nodes: size.declaration_nodes,
      max_depth: size.response_depth,
      max_views: definitions.length(),
      max_fields,
    },
  )
  .map(declaration => AdoptedDeclaration(declaration))
  .map_err(_ => Profile)
}

///|
pub fn admit_installed_http_identity_list(
  adoption : InstalledHttpSourceAdoption,
  definition : InstalledProjectedHttpSource,
  setup : (InstalledHttpSourceReadSelection) -> Result[
    InstalledHttpIdentityList,
    InstalledHttpSourceCodecIssue,
  ],
) -> Result[InstalledHttpSourceDefinition, InstalledHttpSourceInstallationIssue] {
  admit_installed_projected_http_source_with_layout(adoption, definition, (
    selection,
    read,
  ) => {
    setup(selection).bind(preparation => {
      guard installed_projected_list_column_capacity(preparation.list.columns)
        is Some(layout) else {
        return Err(ResponseCapacity)
      }
      installed_http_identity_list_codec(read, preparation).map(codec => {
        (codec, Some(layout))
      })
    })
  })
}

///|
fn installed_http_identity_list_codec(
  read : InstalledProjectedHttpRead,
  preparation : InstalledHttpIdentityList,
) -> Result[
  InstalledHttpSourceCodec[InstalledHttpSourceCodecIssue],
  InstalledHttpSourceCodecIssue,
] {
  guard !preparation.identity.is_empty() &&
    @scalar.admit_utf8_length(preparation.identity, read.limits.identity_bytes)
    is Ok(_) else {
    return Err(InvalidResponse)
  }
  Ok(
    prepared_http_list_codec(read, {
      observations: [],
      verification: None,
      request: preparation.request,
      binding: AdoptedColumns(preparation.list, input => {
        (preparation.observe)(preparation.identity, input, name => {
          @list.bounded_identity_field(
            input.root,
            name,
            read.limits.identity_bytes,
          )
        })
        .map_err(declared_http_list_issue)
        .bind(matches => if matches { Ok(()) } else { Err(IdentityMismatch) })
      }),
    }),
  )
}
