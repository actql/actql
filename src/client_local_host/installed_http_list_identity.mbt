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
        .bind(matches => if matches { Ok(()) } else { Err(InvalidResponse) })
      }),
    }),
  )
}
