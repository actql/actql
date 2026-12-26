///|
/// The already selected Discovery caller supplies a resource and display
/// bounds. The connector can describe its requests and decode receipts.
pub(all) struct InstalledDiscoveryQueryRequest {
  resource : String
  fields : Array[String]
  max_rows : Int32
  max_bytes : Int32
  max_nodes : Int32
}

///|
/// Identity of one authorized Discovery request. Neither CID names a Run.
pub(all) struct InstalledDiscoveryQuerySubject {
  invocation_cid : String
  dispatch_cid : String
}

///|
pub(all) struct InstalledDiscoveryQueryDisplay {
  observation_cid : String
  rows_json : String
  limited : Bool
}

///|
pub(all) enum InstalledDiscoveryQueryCodecIssue {
  BadRequest
  InvalidDescribe
  ForeignDescribe
  InvalidQuery
  InvalidPage
  InvalidValue(code~ : String, wire~ : String)
  DisplayLimit
}

///|
pub(all) struct InstalledDiscoveryQueryCodec {
  rejection_code : String
  describe : InstalledHttpSourceRequest
  prepare : (@http.Receipt) -> Result[
    InstalledDiscoveryQueryPlan,
    InstalledDiscoveryQueryCodecIssue,
  ]
}

///|
pub(all) struct InstalledDiscoveryQueryPlan {
  recheck : (@http.Receipt) -> Result[
    InstalledDiscoveryQueryPage,
    InstalledDiscoveryQueryCodecIssue,
  ]
}

///|
pub(all) struct InstalledDiscoveryQueryPage {
  query : InstalledHttpSourceRequest
  display : (@http.Receipt) -> Result[
    InstalledDiscoveryQueryDisplay,
    InstalledDiscoveryQueryCodecIssue,
  ]
}

///|
pub(all) enum InstalledDiscoveryInspection {
  Ready(String)
  CatalogRequired(String)
}

///|
/// Metadata from the same adopted publication used by the Source. The
/// Host must apply current disclosure authority before returning it.
pub(all) struct InstalledDiscoveryCatalog {
  observation_cid : String
  snapshot_truncated : Bool
  snapshot_complete : Bool
  size : Int32
  entry : (Int32) -> (String, String)
  valid_inspection : (String, Int32) -> Bool
  inspect : (String, Int32) -> InstalledDiscoveryInspection?
}

///|
pub(all) struct InstalledDiscoveryQueryDefinition {
  catalog : InstalledDiscoveryCatalog
  describe_bytes : Int32
  display_bytes : Int32
  prepare : (InstalledDiscoveryQueryRequest, InstalledDiscoveryQuerySubject) -> Result[
    InstalledDiscoveryQueryCodec,
    InstalledDiscoveryQueryCodecIssue,
  ]
}

///|
/// Bind the selected fields in their original order before authorizing display.
pub fn installed_discovery_query_subject_cid(
  principal : String,
  connection : String,
  resource : String,
  fields : FixedArray[String],
  max_rows : Int32,
) -> String raise @encode.EncodeFailure {
  let writer = @encode.hashing_writer(0x7fffffff, fields.length() + 16, 3)
  @encode.begin_object(writer)
  @encode.key(writer, "version")
  @encode.string_value(writer, "actql-resource-peek-request/0.1")
  @encode.key(writer, "principalId")
  @encode.string_value(writer, principal)
  @encode.key(writer, "resourceConnection")
  @encode.string_value(writer, connection)
  @encode.key(writer, "resource")
  @encode.string_value(writer, resource)
  @encode.key(writer, "fields")
  @encode.begin_array(writer)
  for field in fields {
    @encode.string_value(writer, field)
  }
  @encode.end_array(writer)
  @encode.key(writer, "maxRows")
  @encode.decimal_number_value(writer, max_rows.to_string())
  @encode.end_object(writer)
  "sha256:" + @encode.finish_hash(writer)
}
