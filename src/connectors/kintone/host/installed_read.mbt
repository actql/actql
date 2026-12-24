///|
fn installed_record_path(
  catalog : @catalog.FormFieldCatalog,
  field : @catalog.FormFieldMetadata,
  form_path : Array[String],
  path : Array[String],
  contract : @contract.Contract,
) -> Result[@list.ColumnSource, @local.InstalledHttpSourceCodecIssue] {
  let source : @list.ColumnSource = match field.native_type {
    "SUBTABLE" => {
      guard contract.shape is @contract.Array(item, ..) &&
        item.shape is @contract.Object(fields) else {
        return Err(InvalidResponse)
      }
      let members : Map[String, @list.ColumnSource] = Map([])
      for index in 0..<@contract.field_count(fields) {
        let child = @contract.field_at(fields, index).unwrap()
        if child.name == "id" {
          members[child.name] = At(["id"])
          continue
        }
        let child_form_path = form_path + [child.name]
        guard @catalog.form_field_named(catalog, child_form_path)
          is Some(metadata) &&
          installed_record_path(
            catalog,
            metadata,
            child_form_path,
            ["value", child.name],
            child.contract,
          )
          is Ok(source) else {
          return Err(InvalidResponse)
        }
        members[child.name] = source
      }
      KeyedArrayElements([], ObjectProjection([], members), {
        field: "id",
        accepts: @catalog.form_digits,
        members_field: "value",
        members_count: members.length() - 1,
      })
    }
    "CREATOR" | "MODIFIER" => ObjectText([], field="code", companion="name")
    "USER_SELECT"
    | "ORGANIZATION_SELECT"
    | "GROUP_SELECT"
    | "STATUS_ASSIGNEE" =>
      ArrayElements([], ObjectText([], field="code", companion="name"))
    _ =>
      if contract.shape is @contract.Timestamp {
        ScalarText([], Temporal(@catalog.record_timestamp_text))
      } else if contract.shape is @contract.Date {
        DateText([], project=@catalog.record_date_text)
      } else {
        At([])
      }
  }
  Ok(
    TaggedValue(
      {
        path,
        tag_field: "type",
        tag: field.native_type,
        value_field: "value",
        nullable: contract.nullable && !(contract.shape is @contract.Timestamp),
      },
      source,
    ),
  )
}

///|
fn installed_kintone_read(
  profile : KintoneSourceReadProfile,
  original : RecordDeclaration,
  selected : Array[(String, @contract.Contract)],
  form : KintoneHttpTarget,
  records : KintoneHttpTarget,
) -> Result[
  @local.InstalledHttpListPreparation,
  @local.InstalledHttpSourceCodecIssue,
] {
  let names = []
  let columns : Array[@list.Column] = []
  for (name, contract) in selected {
    if name == "$id" {
      columns.push({ name, contract, source: At(["$id", "value"]), })
      continue
    }
    names.push(name)
    guard @catalog.form_field_named(original.catalog, [name]) is Some(metadata) &&
      installed_record_path(
        original.catalog,
        metadata,
        [name],
        [name],
        contract,
      )
      is Ok(source) else {
      return Err(InvalidResponse)
    }
    columns.push({ name, contract, source, })
  }
  match
    @catalog.check_record_projection_contracts(
      original.catalog,
      original.settings,
      names,
      selected.map(column => column.0),
      selected.map(column => column.1),
      profile.values,
      profile.max_contract_pairs,
    ) {
    Ok(_) => ()
    Err(BudgetExceeded) => return Err(ResponseCapacity)
    Err(_) => return Err(InvalidResponse)
  }
  let list : @list.ListSpec[Unit] = {
    resource: profile.resource,
    request: {
      path: records.path,
      operation: records.operation,
      fixed: [],
      size_arg: None,
      cursor_arg: None,
    },
    rows_at: Required(["records"]),
    cursor: Single,
    columns,
    unique_key: Some("$id"),
    errors: Map([]),
    envelope_fields: None,
    check_page: Some((_, object) => {
      // Keep a configured page overflow in the capacity failure family.
      @catalog.verify_read_records_envelope(object, profile.page.max_rows).map_err(issue => {
          if issue is BudgetExceeded {
            BudgetExceeded
          } else {
            InvalidResponse
          }
        },
      )
    }),
    check_row: Some(row => {
      @catalog.verify_read_record_identity(row).map_err(_ => InvalidResponse)
    }),
  }
  let body = match record_form_body(profile.app_id, profile.max_request_bytes) {
    Ok(body) => @utf8.encode(body)
    Err(_) => return Err(ResponseCapacity)
  }
  let request : @local.InstalledHttpSourceRequest = {
    operation: form.operation,
    path: form.path,
    body,
  }
  let observe = fn(
    input : @list.PageInput,
  ) -> Result[Unit, @local.InstalledHttpSourceCodecIssue] {
    match
      @catalog.verify_read_form_fields(
        original.catalog,
        input.root,
        profile.form,
      ) {
      Ok(_) => Ok(())
      Err(BudgetExceeded) => Err(ResponseCapacity)
      Err(_) => Err(InvalidResponse)
    }
  }
  Ok(
    @local.prepare_installed_http_list(
      request,
      AdoptedColumns(list, observe),
      verification=Some(AfterEveryPage({ request, observe, })),
      pagination=OrderedJsonBody(
        (cursor, size) => {
          record_page_fields(profile.app_id, names, cursor, size).map_err(_ => {
            @local.InstalledHttpSourceCodecIssue::InvalidResponse
          })
        },
        record_id_after,
        key_path=["$id", "value"],
        value_depth=profile.values.max_depth,
      ),
      keys=PreserveKeys,
      wire_limits=Some({
        tagged_cells: profile.page.max_cells,
        keyed_array_items: profile.page.max_table_rows,
      }),
    ),
  )
}
