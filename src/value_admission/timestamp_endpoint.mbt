///|
pub enum TimestampEndpoint {
  EndpointLiteral(String)
  EndpointParameter(String)
}

///|
pub enum TimestampEndpointIssue {
  EndpointDecode(@decode.Issue)
  EndpointInvalidTimestamp
  EndpointUnknownParameter(String, @decode.Cursor)
  EndpointIncompatibleParameter(String, @decode.Cursor)
}

///|
/// Resolve an authored Timestamp or a non-null Timestamp parameter reference.
pub fn admit_timestamp_endpoint(
  source : @decode.Cursor,
  parameters : Map[String, @contract.ParameterType],
) -> Result[TimestampEndpoint, TimestampEndpointIssue] {
  if @decode.view(source) is TextValue(text) {
    guard admit(@contract.primitive(TimestampType, nullable=false), source, {
        max_nodes: 1,
        max_depth: 0,
        max_text_bytes: 30,
      })
      is Ok(_) else {
      return Err(EndpointInvalidTimestamp)
    }
    return Ok(EndpointLiteral(text))
  }
  @decode.closed_object(source, ["$param"])
  .bind(object => @decode.required(object, "$param"))
  .map_err(issue => EndpointDecode(issue))
  .bind(cursor => {
    @decode.text(cursor)
    .map_err(issue => EndpointDecode(issue))
    .bind(name => {
      guard parameters.get(name) is Some(parameter) else {
        return Err(EndpointUnknownParameter(name, cursor))
      }
      guard !parameter.contract.nullable &&
        parameter.contract.shape is @contract.Timestamp else {
        return Err(EndpointIncompatibleParameter(name, cursor))
      }
      Ok(EndpointParameter(name))
    })
  })
}
