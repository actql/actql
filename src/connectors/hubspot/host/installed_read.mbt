///|
fn installed_hubspot_property_column(
  catalog : @catalog.PropertyCatalog,
  name : String,
) -> Result[@list.Column, @local.InstalledHttpSourceCodecIssue] {
  guard @catalog.property_named(catalog, name) is Some(property) &&
    @catalog.property_contract(catalog, name) is Ok(contract) else {
    return Err(InvalidResponse)
  }
  let path = ["properties", name]
  let source : @list.ColumnSource = match property.native_type {
    "number" => DecimalText(path)
    "bool" => ScalarText(path, BooleanToken)
    "date" =>
      ScalarText(
        path,
        Temporal(value => @catalog.hubspot_temporal(value, true)),
      )
    "datetime" =>
      ScalarText(
        path,
        Temporal(value => @catalog.hubspot_temporal(value, false)),
      )
    "enumeration" if property.field_type == "checkbox" =>
      SplitNonemptyText(path, separator=";")
    "enumeration" => ScalarText(path, Text)
    _ => At(path)
  }
  Ok({ name, contract, source, })
}

///|
fn installed_hubspot_read_preparation(
  profile : HubSpotInstalledProfile,
  original : @catalog.PropertyCatalog,
  names : Array[String],
  segment : String,
) -> Result[
  @local.InstalledHttpListPreparation,
  @local.InstalledHttpSourceCodecIssue,
] {
  let properties = names.filter(name => name != "id")
  // A comma belongs to the provider's field separator, not to a property name.
  let columns = [@list.column("id", StringType, ["id"], nullable=false)]
  for name in properties {
    guard !name.contains(",") &&
      installed_hubspot_property_column(original, name) is Ok(column) else {
      return Err(InvalidResponse)
    }
    columns.push(column)
  }
  let property_request : @local.InstalledHttpSourceRequest = {
    operation: PROPERTIES_OPERATION,
    path: @catalog.object_properties_http_read_path(segment),
    body: b"",
  }
  let observe_properties = fn(
    input : @list.PageInput,
  ) -> Result[Unit, @local.InstalledHttpSourceCodecIssue] {
    @catalog.recheck_projected_properties(
      original,
      input.root,
      profile.metadata_limits,
    ).map_err(issue => {
      match issue {
        BudgetExceeded => ResponseCapacity
        _ => InvalidResponse
      }
    })
  }
  let account : @local.InstalledHttpListObservation = {
    request: {
      operation: ACCOUNT_OPERATION,
      path: @catalog.account_details_http_read_path(),
      body: b"",
    },
    observe: input => {
      guard input.number_field_token("portalId") is Some(token) &&
        @catalog.exact_account_portal_id(input.root, token) is Ok(portal) &&
        portal.to_string() == profile.portal_id else {
        return Err(InvalidResponse)
      }
      Ok(())
    },
  }
  let list : @list.ListSpec[Unit] = {
    resource: original.object_type,
    request: {
      path: @catalog.object_list_http_read_path(segment),
      operation: OBJECTS_OPERATION,
      fixed: [],
      size_arg: None,
      cursor_arg: None,
    },
    rows_at: Required(["results"]),
    cursor: RequiredNestedToken(
      parent_at=["paging", "next"],
      field_name="after",
    ),
    columns,
    unique_key: Some("id"),
    errors: Map([]),
    envelope_fields: None,
    check_page: None,
    check_row: Some(row => {
      guard @decode.lookup(row, "archived").bind(value => {
          @decode.boolean(value).to_option()
        })
        is Some(false) &&
        @decode.lookup(row, "properties").bind(value => {
          @decode.open_object(value).to_option()
        })
        is Some(fields) &&
        properties.iter().all(name => @decode.lookup(fields, name) is Some(_)) else {
        return Err(InvalidResponse)
      }
      Ok(())
    }),
  }
  let property_argument = properties.join(",")
  Ok({
    observations: [account],
    request: property_request,
    verification: Some(
      AfterFinalPage({ request: property_request, observe: observe_properties, }),
    ),
    page_query: Some((page_size, cursor) => {
      let (_, _, query) = @catalog.object_list_http_read(
        segment,
        page_size.to_string(),
        property_argument,
        cursor,
      )
      query
    }),
    binding: AdoptedColumns(list, observe_properties),
  })
}
