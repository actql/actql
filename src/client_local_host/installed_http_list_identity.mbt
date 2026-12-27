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
pub(all) struct InstalledHttpSourceRelationView {
  resource : String
  resource_kind : String
  fields : Array[(String, @contract.Contract)]
  facts_wire : String
}

///|
/// Build one adopted Catalog for regular lists and related projected views.
pub fn installed_http_list_catalog(
  adoption : InstalledHttpSourceAdoption,
  connector_id : String,
  definitions : Array[@list.HttpListDefinition[Unit]],
  observation : InstalledHttpSourceOperation,
  related_views~ : Array[InstalledHttpSourceRelationView] = [],
  related_operations~ : FixedArray[InstalledHttpSourceOperation] = [],
) -> Result[InstalledProjectedHttpSource, InstalledHttpSourceInstallationIssue] {
  guard adoption.profile.dimensions is Some(size) else { return Err(Limits) }
  guard !definitions.is_empty() else { return Err(Profile) }
  let first = definitions[0]
  let views = []
  let operations = [observation]
  let seen : Set[String] = Set([])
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
    let request = list.request
    if !seen.contains(request.operation) {
      seen.insert(request.operation)
      operations.push({
        name: request.operation,
        route: FixedPath(request.path, ExactPath),
        verb: Get,
        metadata: NoMetadataAuthorization,
        request_headers: definition.request_headers,
        response_headers: definition.response_headers,
      })
    }
  }
  for definition in related_views {
    guard installed_http_source_relation_view(definition, size) is Ok(view) else {
      return Err(Profile)
    }
    views.push(view)
  }
  for operation in related_operations {
    operations.push(operation)
  }
  prepare_installed_http_relation_declaration(
    connector_id,
    first.registration,
    first.revision,
    views,
    adoption.fund,
    classifications=Some(
      views.map(view => adoption.profile.site_classification(view.resource)),
    ),
    adopted=adoption.profile.adopted_relation_catalog(),
  ).map(declaration => {
    catalog: AdoptedDeclaration(declaration),
    authentication: first.authentication,
    operations: FixedArray::from_array(operations),
    quota_refusal: None,
    max_page_size: first.max_page_size,
  })
}

///|
/// Select the admitted resource's codec on the same adopted declaration.
/// A continued resource retains its original history and children until it
/// yields the coalesced rows; the shared reader funds that overlap.
pub fn admit_installed_http_identity_source(
  adoption : InstalledHttpSourceAdoption,
  definition : InstalledProjectedHttpSource,
  setup : (InstalledHttpSourceReadSelection) -> Result[
    InstalledHttpIdentityList,
    InstalledHttpSourceCodecIssue,
  ],
  continued~ : (
    InstalledHttpSourceRelationView,
    InstalledHttpSourceRequest,
    (InstalledProjectedHttpRead) -> Result[
      InstalledHttpSourceCodec[InstalledHttpSourceCodecIssue],
      InstalledHttpSourceCodecIssue,
    ],
  )? = None,
) -> Result[InstalledHttpSourceDefinition, InstalledHttpSourceInstallationIssue] {
  admit_installed_projected_http_source_with_layout(adoption, definition, (
    selection,
    read,
  ) => {
    if continued is Some((view, initial_request, codec)) &&
      selection.target_resource() == Some(view.resource) {
      let compounds = view.fields
        .iter()
        .fold(init=0, (count, field) => {
          if field.1.shape is (Array(_, ..) | Object(_) | Vector(..) | Json) {
            count + 1
          } else {
            count
          }
        })
      guard installed_threaded_source_capacity(
          read.limits,
          view.fields.length(),
          compounds,
          initial_request.body.length().to_int64(),
        )
        is Some(layout) else {
        return Err(ResponseCapacity)
      }
      return codec(read).map(codec => (codec, Some(layout)))
    }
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
  installed_http_identity_observation(read, preparation).map(observation => {
    prepared_http_list_codec(
      read,
      prepare_installed_http_list(
        observation.request,
        AdoptedColumns(preparation.list, observation.observe),
      ),
    )
  })
}

///|
fn installed_http_identity_observation(
  read : InstalledProjectedHttpRead,
  preparation : InstalledHttpIdentityList,
) -> Result[InstalledHttpListObservation, InstalledHttpSourceCodecIssue] {
  guard !preparation.identity.is_empty() &&
    @scalar.admit_utf8_length(preparation.identity, read.limits.identity_bytes)
    is Ok(_) else {
    return Err(InvalidResponse)
  }
  Ok({
    request: preparation.request,
    observe: input => {
      (preparation.observe)(preparation.identity, input, name => {
        @list.bounded_identity_field(
          input.root,
          name,
          read.limits.identity_bytes,
        )
      })
      .map_err(declared_http_list_issue)
      .bind(matches => if matches { Ok(()) } else { Err(IdentityMismatch) })
    },
  })
}

///|
pub using @row_source_host {type RowDeclaration, type RowRelationViewSpec}

///|
/// Build the original declared views under the adopted configuration Read.
/// Installations that retain the preparation reservations keep those charges
/// after construction. Other installations charge the measured declaration
/// after reserving temporary construction space.
pub fn prepare_installed_http_relation_declaration(
  connector_id : String,
  registration : String,
  revision : String,
  views : Array[RowRelationViewSpec],
  fund : (Int64, Int64) -> Bool,
  classifications~ : Array[@environment.DataClassification]? = None,
  adopted~ : @row_source_host.AdoptedRelationCatalogRead? = None,
  retain_preparation~ : Bool = false,
) -> Result[RowDeclaration, InstalledHttpSourceInstallationIssue] {
  @row_source_host.generate_funded_relation_row_declaration(
    connector_id,
    registration,
    revision,
    views,
    units => {
      guard @execution.preparation_representation_cost(units) is Some(bytes) else {
        return Err(Limits)
      }
      let retained = if retain_preparation { bytes } else { 0L }
      guard fund(retained, bytes) else { return Err(Limits) }
      Ok(())
    },
    issue => {
      match issue {
        Physical(ExecutionLimit) => Limits
        _ => Profile
      }
    },
    classifications~,
    adopted~,
    retain_unadopted=declaration => {
      if retain_preparation {
        return Ok(())
      }
      guard @row_source_host.relation_declaration_retained_bytes(declaration)
        is Some(bytes) &&
        fund(bytes, bytes) else {
        return Err(Limits)
      }
      Ok(())
    },
  )
}
