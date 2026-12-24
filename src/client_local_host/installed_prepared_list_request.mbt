///|
fn InstalledProjectedHttpRead::prepared_list_request(
  self : Self,
  request : @list.RequestSpec,
  pagination : InstalledHttpListPagination,
  cursor : String?,
  remaining : Int64,
) -> Result[InstalledHttpSourceRequest, InstalledHttpSourceCodecIssue] {
  match pagination {
    DeclaredTarget => self.declared_query_request(request, cursor, remaining)
    OrderedJsonBody(recipe, _, ..) => {
      let target = installed_declared_http_list_target(
        request.operation,
        request.path,
        request.fixed[:],
        self.limits.target_bytes,
      )
      target.bind(target => {
        recipe(cursor, self.limits.page_rows).bind(fields => {
          let body = installed_http_list_json_body(
            fields,
            self.bounds.max_request_bytes,
          ) catch {
            _ => return Err(ResponseCapacity)
          }
          Ok({ ..target, body: @utf8.encode(body), })
        })
      })
    }
  }
}

///|
pub fn installed_http_list_json_body(
  fields : Array[(String, InstalledHttpListJsonField)],
  max_bytes : Int32,
) -> String raise @encode.EncodeFailure {
  let writer = @encode.writer(max_bytes, max_bytes, 3)
  errdefer ignore(@encode.cancel_writer(writer))
  @encode.begin_object(writer)
  for (name, field) in fields {
    @encode.key(writer, name)
    match field {
      Text(value) => @encode.string_value(writer, value)
      Texts(values) => {
        @encode.begin_array(writer)
        for value in values {
          @encode.string_value(writer, value)
        }
        @encode.end_array(writer)
      }
    }
  }
  @encode.end_object(writer)
  @encode.finish(writer)
}
