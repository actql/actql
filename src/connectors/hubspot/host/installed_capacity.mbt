///|
/// The installed reader and decoder prices are the existing HubSpot prices.
pub struct HubSpotReaderSizing {
  priv reader : @local.InstalledJsonSourceReaderLimits
  priv protocol : @catalog.SourceReadConstructionLimits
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
    reader: {
      response_bytes: metadata.max_bytes,
      total_response_bytes: routes.transfer_bytes,
      response_nodes: metadata.max_nodes,
      response_depth: metadata.max_depth,
      page_rows: page.max_rows,
      max_rows: profile.max_rows,
      quoted_responses: profile.max_requests,
      page_size: page.max_rows,
      cursor_bytes: page.max_cursor_units.to_int64(),
      identity_bytes: metadata.max_bytes,
      target_bytes: routes.target_bytes,
      value_nodes: page.max_value_nodes,
      value_text_bytes: page.max_value_text_bytes,
      wire_bytes: profile.wire_bytes,
      wire_nodes: profile.wire_nodes,
      wire_depth: profile.wire_depth,
    },
    protocol: {
      metadata,
      max_pages: profile.max_pages,
      max_rows: profile.max_rows,
      max_requests: profile.max_requests,
      page_rows: page.max_rows,
      columns: page.max_columns,
      cursor_units: page.max_cursor_units,
      value_nodes: page.max_value_nodes,
      value_text_bytes: page.max_value_text_bytes,
      wire_bytes: profile.wire_bytes,
      wire_nodes: profile.wire_nodes,
      wire_depth: profile.wire_depth,
    },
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
  self.reader.native_capacity(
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
