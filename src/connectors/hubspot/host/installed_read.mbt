///|
pub struct HubSpotSourceRead {
  priv profile : HubSpotInstalledProfile
  priv catalog : @catalog.PropertyCatalog
  priv object_segment : String
  priv properties : Array[String]
  priv target_bytes : Int32
}

///|
pub struct HubSpotSourcePage {
  rows_wire : String
  row_keys : Array[String]
  next_after : String?
}

///|
pub fn prepare_hubspot_source_read(
  profile : HubSpotInstalledProfile,
  catalog : @catalog.PropertyCatalog,
  columns : Array[String],
  target_bytes : Int32,
) -> Result[HubSpotSourceRead, @local.InstalledHttpSourceCodecIssue] {
  let name_units = profile.metadata_limits.max_name_units
  guard catalog.object_type.length() <= name_units &&
    @http.encode_async_query_component(catalog.object_type, target_bytes)
    is Some(object_segment) else {
    return Err(InvalidResponse)
  }
  let properties : Array[String] = []
  let selected : Set[String] = Set([])
  let mut remaining_units = name_units
  for name in columns {
    if selected.contains(name) {
      return Err(InvalidResponse)
    }
    selected.insert(name)
    if name != "id" {
      guard !name.is_empty() &&
        !name.contains(",") &&
        name.length() <= remaining_units &&
        @catalog.property_named(catalog, name) is Some(_) else {
        return Err(InvalidResponse)
      }
      remaining_units -= name.length()
      properties.push(name)
    }
  }
  guard properties.length() <= profile.page_limits.max_columns else {
    return Err(InvalidResponse)
  }
  Ok({ profile, catalog, object_segment, properties, target_bytes, })
}

///|
fn HubSpotSourceRead::request(
  self : Self,
  operation : String,
  request : (@http.Method, String, Array[(String, String)]),
) -> Result[
  @local.InstalledHttpSourceRequest,
  @local.InstalledHttpSourceCodecIssue,
] {
  let (_, path, query) = request
  guard @http.credential_query_target(path, query[:], self.target_bytes)
    is Some(target) else {
    return Err(ResponseCapacity)
  }
  Ok({ operation, path: target.text(), body: b"", })
}

///|
pub fn HubSpotSourceRead::account_request(
  self : Self,
) -> Result[
  @local.InstalledHttpSourceRequest,
  @local.InstalledHttpSourceCodecIssue,
] {
  self.request(ACCOUNT_OPERATION, @catalog.account_details_http_read())
}

///|
pub fn HubSpotSourceRead::properties_request(
  self : Self,
) -> Result[
  @local.InstalledHttpSourceRequest,
  @local.InstalledHttpSourceCodecIssue,
] {
  self.request(
    PROPERTIES_OPERATION,
    @catalog.object_properties_http_read(self.object_segment),
  )
}

///|
pub fn HubSpotSourceRead::page_request(
  self : Self,
  after : String?,
  remaining : Int64,
) -> Result[
  @local.InstalledHttpSourceRequest,
  @local.InstalledHttpSourceCodecIssue,
] {
  guard remaining > 0L else { return Err(ResponseCapacity) }
  let rows = Int64::min(remaining, self.profile.page_limits.max_rows.to_int64())
  self.request(
    OBJECTS_OPERATION,
    @catalog.object_list_http_read(
      self.object_segment,
      rows.to_string(),
      self.properties.join(","),
      after,
    ),
  )
}

///|
pub fn HubSpotSourceRead::observe_account(
  self : Self,
  body : Bytes,
) -> Result[Unit, @local.InstalledHttpSourceCodecIssue] {
  @catalog.project_account_identity(
    body,
    hubspot_account_parse_limits(self.profile),
  )
  .bind(account => {
    @catalog.recheck_account_identity(account, self.profile.portal_id)
  })
  .map_err(issue => {
    match issue {
      BudgetExceeded => ResponseCapacity
      _ => InvalidResponse
    }
  })
}

///|
pub fn HubSpotSourceRead::observe_properties(
  self : Self,
  body : Bytes,
) -> Result[Unit, @local.InstalledHttpSourceCodecIssue] {
  self.check_properties(body, body => {
    @catalog.project_properties(
      body,
      self.catalog.object_type,
      self.profile.metadata_limits,
    )
  })
}

///|
fn HubSpotSourceRead::check_properties(
  self : Self,
  body : Bytes,
  project : (Bytes) -> Result[@catalog.PropertyCatalog, @catalog.PropertyIssue],
) -> Result[Unit, @local.InstalledHttpSourceCodecIssue] {
  project(body)
  .bind(current => {
    @catalog.recheck_property_catalog(
      self.catalog,
      current,
      self.profile.metadata_limits.max_properties,
    )
  })
  .map_err(issue => {
    match issue {
      BudgetExceeded => ResponseCapacity
      _ => InvalidResponse
    }
  })
}

///|
pub fn HubSpotSourceRead::observe_page(
  self : Self,
  body : Bytes,
  remaining : Int64,
) -> Result[HubSpotSourcePage, @local.InstalledHttpSourceCodecIssue] {
  guard remaining > 0L else { return Err(ResponseCapacity) }
  let limits = self.profile.page_limits
  let rows = Int64::min(remaining, limits.max_rows.to_int64()).to_int()
  @catalog.project_object_page(body, self.catalog, self.properties, {
    ..limits,
    max_rows: rows,
  })
  .bind(page => {
    @catalog.encode_object_page_rows(
      page,
      self.profile.wire_bytes,
      self.profile.wire_nodes,
      self.profile.wire_depth,
    ).map(rows_wire => {
      let row_keys = @catalog.object_page_rows(page).map(row => row.id)
      { rows_wire, row_keys, next_after: page.next_after, }
    })
  })
  .map_err(issue => {
    match issue {
      BudgetExceeded => ResponseCapacity
      _ => InvalidResponse
    }
  })
}

///|
priv enum HubSpotSourcePhase {
  Account
  InitialProperties
  Objects
  FinalProperties
}

///|
priv struct HubSpotSourcePages {
  read : HubSpotSourceRead
  account : @local.InstalledHttpSourceRequest
  properties : @local.InstalledHttpSourceRequest
  construction : HubSpotReadConstruction
  mut phase : HubSpotSourcePhase
}

///|
fn HubSpotSourceRead::pages(
  self : Self,
  sizing : HubSpotReaderSizing,
) -> Result[HubSpotSourcePages, @local.InstalledHttpSourceCodecIssue] {
  self
  .account_request()
  .bind(account => {
    self
    .properties_request()
    .map(properties => {
      read: self,
      account,
      properties,
      construction: {
        sizing,
        bodies: [],
        bytes: 0L,
        geometry: [],
        properties: None,
      },
      phase: Account,
    })
  })
}

///|
fn HubSpotSourcePages::request(
  self : Self,
  after : String?,
  remaining : Int64,
) -> Result[
  @local.InstalledHttpSourceRequest,
  @local.InstalledHttpSourceCodecIssue,
] {
  match self.phase {
    Account => Ok(self.account)
    InitialProperties => Ok(self.properties)
    Objects => self.read.page_request(after, remaining)
    FinalProperties => Err(InvalidResponse)
  }
}

///|
fn HubSpotSourcePages::price(
  self : Self,
  request : @local.InstalledHttpSourceRequest,
  body : Bytes,
) -> Result[@execution.ExecutionCapacity, @local.InstalledHttpSourceCodecIssue] {
  self.construction.observe(self.read, request, body)
}

///|
fn HubSpotSourcePages::decode_body(
  self : Self,
  request : @local.InstalledHttpSourceRequest,
  body : Bytes,
  remaining : Int64,
) -> Result[
  @local.InstalledHttpSourceProjection,
  @local.InstalledHttpSourceCodecIssue,
] {
  match self.phase {
    Account =>
      self.read
      .observe_account(body)
      .map(_ => {
        self.phase = InitialProperties
        @local.InstalledHttpSourceProjection::Observation
      })
    InitialProperties => {
      guard self.construction.properties is Some(prepared) else {
        return Err(InvalidResponse)
      }
      self.construction.properties = None
      let observed = self.read.check_properties(body, body => {
        @catalog.consume_property_response_source(prepared, request.path, body)
      })
      @catalog.retire_property_response_source(prepared)
      observed.map(_ => {
        self.phase = Objects
        @local.InstalledHttpSourceProjection::Observation
      })
    }
    Objects =>
      self.read
      .observe_page(body, remaining)
      .map(page => {
        let position = match page.next_after {
          Some(after) => @local.InstalledHttpSourcePosition::Cursor(after)
          None => {
            self.phase = FinalProperties
            @local.InstalledHttpSourcePosition::Verify(
              self.properties,
              FinishAfterVerification,
            )
          }
        }
        @local.InstalledHttpSourceProjection::Rows({
          rows_wire: page.rows_wire,
          row_count: page.row_keys.length(),
          row_keys: page.row_keys,
          position,
        })
      })
    FinalProperties =>
      self.read
      .observe_properties(body)
      .map(_ => @local.InstalledHttpSourceProjection::Verified)
  }
}

///|
/// The shared Reader owns page admission and terminal verification.
pub fn HubSpotSourceRead::codec(
  self : Self,
  sizing : HubSpotReaderSizing,
) -> Result[
  @local.InstalledHttpSourceCodec[@local.InstalledHttpSourceCodecIssue],
  @local.InstalledHttpSourceCodecIssue,
] {
  self
  .pages(sizing)
  .map(pages => {
    request: (after, remaining) => {
      pages.request(after, remaining).map(request => Some(request))
    },
    retire: None,
    reject_response: None,
    response_capacity: Some((request, reply) => {
      pages.price(request, reply.body())
    }),
    consume: (request, reply, remaining) => {
      pages.decode_body(request, reply.body(), remaining)
    },
  })
}
