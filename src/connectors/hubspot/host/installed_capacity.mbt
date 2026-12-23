///|
/// The installed reader and decoder prices are the existing HubSpot prices.
pub struct HubSpotReaderSizing {
  priv reader : Array[Int32]
  priv protocol : Array[Int32]
  priv target_bytes : Int32
  priv columns : Int32
  priv secret_bytes : Int32
}

///|
pub fn hubspot_reader_sizing(
  profile : HubSpotInstalledProfile,
  routes : HubSpotInstalledReadRoutes,
) -> HubSpotReaderSizing {
  let metadata = profile.metadata_limits
  let page = profile.page_limits
  {
    reader: [
      metadata.max_bytes,
      routes.transfer_bytes.to_int(),
      metadata.max_nodes,
      metadata.max_depth,
      page.max_rows,
      profile.max_rows,
      profile.max_requests,
      page.max_rows,
      page.max_cursor_units,
      metadata.max_bytes,
      routes.target_bytes,
      page.max_value_nodes,
      page.max_value_text_bytes,
      profile.wire_bytes,
      profile.wire_nodes,
      profile.wire_depth,
    ],
    protocol: [
      metadata.max_bytes,
      metadata.max_nodes,
      metadata.max_depth,
      metadata.max_properties,
      metadata.max_name_units,
      profile.max_pages,
      profile.max_rows,
      profile.max_requests,
      page.max_rows,
      page.max_columns,
      page.max_cursor_units,
      page.max_value_nodes,
      page.max_value_text_bytes,
      profile.wire_bytes,
      profile.wire_nodes,
      profile.wire_depth,
    ],
    target_bytes: routes.target_bytes,
    columns: routes.columns,
    secret_bytes: profile.secret_bytes,
  }
}

///|
fn HubSpotReaderSizing::response_capacity(
  self : Self,
  bodies : Array[Int32],
  bytes : Int64,
  geometry : Array[Int32],
) -> @execution.ExecutionCapacity? {
  @local.installed_native_source_reader_capacity(
    self.reader,
    self.columns,
    self.secret_bytes,
    @catalog.source_read_observed_construction_capacity(
      self.protocol,
      self.target_bytes,
      bodies,
      geometry,
    ),
    received=Some((bytes, bodies.length())),
    max_query_bytes=self.target_bytes,
  )
}

///|
pub fn HubSpotReaderSizing::initial_capacity(
  self : Self,
) -> @execution.ExecutionCapacity? {
  self.response_capacity([], 0L, [])
}

///|
priv struct HubSpotReadConstruction {
  sizing : HubSpotReaderSizing
  bodies : Array[Int32]
  mut bytes : Int64
  mut properties : Result[
    @catalog.PropertyResponseSource,
    @catalog.PropertyIssue,
  ]?
  mut geometry : Array[Int32]
}

///|
fn HubSpotReadConstruction::observe(
  self : Self,
  read : HubSpotSourceRead,
  request : @http.Request,
  response : @http.Response,
) -> Result[@execution.ExecutionCapacity, @local.InstalledHttpSourceCodecIssue] {
  let bytes = response.body.length()
  self.bodies.push(bytes)
  self.bytes += bytes.to_int64()
  if self.bodies.length() == 2 {
    let source = @catalog.prepare_property_response_source(
      response.body,
      request.path,
      read.catalog.object_type,
      read.profile.metadata_limits,
    )
    self.properties = Some(source)
    self.geometry = @catalog.property_response_source_geometry_data(source)
  }
  match self.sizing.response_capacity(self.bodies, self.bytes, self.geometry) {
    Some(capacity) => Ok(capacity)
    None => Err(ResponseCapacity)
  }
}
