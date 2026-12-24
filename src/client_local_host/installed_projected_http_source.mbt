///|
pub(all) enum InstalledProjectedHttpCatalog {
  RestoredRelation(
    connector_id~ : String,
    registration~ : String,
    revision~ : String,
    wire~ : String,
    original_catalog_cid~ : String,
  )
  /// Already retained by the original adoption Read.
  AdoptedDeclaration(@row_source_host.RowDeclaration)
}

///|
pub(all) struct InstalledProjectedHttpSource {
  catalog : InstalledProjectedHttpCatalog
  authentication : @http.RestAuth
  operations : FixedArray[InstalledHttpSourceOperation]
  max_page_size : Int32
  content_limits : Array[String]
}

///|
pub struct InstalledProjectedHttpRead {
  priv columns : Array[String]
  priv limits : InstalledJsonSourceReaderLimits
  priv content : Map[String, Int32]
  max_requests : Int32
  max_request_bytes : Int32
  max_rows : Int32
}

///|
pub fn InstalledProjectedHttpRead::decode_limits(
  self : Self,
) -> @list.DecodeLimits {
  installed_declared_http_decode_limits(self.limits)
}

///|
pub fn InstalledProjectedHttpRead::content_limit(
  self : Self,
  name : String,
) -> Int32? {
  self.content.get(name)
}

///|
pub fn admit_installed_projected_http_source(
  adoption : InstalledHttpSourceAdoption,
  definition : InstalledProjectedHttpSource,
  codec : (InstalledHttpSourceReadSelection, InstalledProjectedHttpRead) -> Result[
    InstalledHttpSourceCodec[InstalledHttpSourceCodecIssue],
    InstalledHttpSourceCodecIssue,
  ],
) -> Result[InstalledHttpSourceDefinition, InstalledHttpSourceInstallationIssue] {
  guard adoption.profile.dimensions is Some(size) &&
    installed_json_source_reader_policy(0, adoption.origin.length())
    is Some(policy) else {
    return Err(Limits)
  }
  let (limits, content) = match
    installed_declared_http_list_limits(
      adoption.profile,
      size,
      Some(definition.max_page_size),
      false,
      false,
      definition.content_limits,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let declaration = match definition.catalog {
    AdoptedDeclaration(original) => original
    RestoredRelation(
      connector_id~,
      registration~,
      revision~,
      wire~,
      original_catalog_cid~,
    ) =>
      match
        @row_source_host.restore_funded_relation_row_declaration(
          connector_id,
          registration,
          revision,
          wire,
          Some(original_catalog_cid),
          units => {
            guard @execution.preparation_representation_cost(units)
              is Some(bytes) &&
              (adoption.fund)(bytes, bytes) else {
              return Err(InstalledHttpSourceInstallationIssue::Limits)
            }
            Ok(())
          },
          _ => Profile,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
  }
  let columns = declaration.views
    .iter()
    .fold(init=0, (count, view) => Int32::max(count, view.fields.length()))
  let capacity = match
    policy.capacity({
      limits,
      columns,
      declaration_bytes: size.declaration_bytes,
      declaration_nodes: size.declaration_nodes,
      followups: None,
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok({
    connector_id: declaration.connector_id,
    authentication: definition.authentication,
    declaration,
    capacity,
    operations: definition.operations,
    codec: selection => {
      guard selection.columns() is Some(columns) &&
        selection.source_identity() is Some((source_ref, _)) &&
        @row_source_host.row_declaration_view(declaration, source_ref)
        is Some(view) else {
        return Err(InvalidResponse)
      }
      // Acquisition projection may omit keys that the checked physical
      // view still decodes. Reserve that view's width alongside key storage.
      let physical_columns = view.fields.length()
      let projection = {
        columns,
        limits,
        content,
        max_requests: size.requests,
        max_request_bytes: size.request_bytes,
        max_rows: size.rows,
      }
      codec(selection, projection).map(codec => {
        ..codec,
        response_capacity: Some((_, reply) => {
          installed_projected_http_response_capacity(
            limits,
            physical_columns,
            size.request_bytes,
            reply,
          )
        }),
      })
    },
  })
}

///|
fn installed_projected_http_response_capacity(
  limits : InstalledJsonSourceReaderLimits,
  columns : Int32,
  request_bytes : Int32,
  reply : InstalledHttpSourceAcceptedReply,
) -> Result[@execution.ExecutionCapacity, InstalledHttpSourceCodecIssue] {
  guard reply.received_bytes <= limits.total_response_bytes &&
    reply.received_responses <= limits.quoted_responses &&
    reply.largest_received_body <= limits.response_bytes else {
    return Err(ResponseCapacity)
  }
  guard installed_streamed_source_sequence_capacity_for_limits(
      limits,
      columns,
      0,
      request_bytes,
      reply.received_bytes,
      reply.received_responses,
      reply.largest_received_body,
    )
    is Some(reader) else {
    return Err(ResponseCapacity)
  }
  // A continued page may still borrow text and collections from earlier
  // received bodies. Keep a bounded decoded envelope in addition to the
  // Reader's current parser, projected row wire and original byte buffers.
  let bytes = reply.received_bytes.to_int()
  let nodes = Int64::min(
    reply.received_bytes,
    reply.received_responses.to_int64() * limits.response_nodes.to_int64(),
  ).to_int()
  guard installed_source_response_workspace(
      bytes.max(1),
      nodes.max(1),
      limits.response_depth,
    )
    is Some(prefix) &&
    @execution.preparation_execution_capacity({
      retained: prefix,
      workspace: {
        record_headers: 0L,
        reference_slots: 0L,
        scalar_words: 0L,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      },
      retained_nodes: 0L,
      workspace_nodes: 0L,
      retained_bytes: 0L,
      workspace_bytes: 0L,
    })
    is Some(retained) &&
    @execution.add_execution_capacity(reader, retained) is Some(required) else {
    return Err(ResponseCapacity)
  }
  Ok(required)
}

///|
/// Encode provider-projected JSON in the order of the original acquisition.
/// The RowRun still admits the wire against that acquisition's contracts.
pub fn InstalledProjectedHttpRead::rows(
  self : Self,
  rows : Array[Json],
  key : String,
  position : InstalledHttpSourcePosition,
  remaining_rows : Int64,
) -> Result[InstalledHttpSourceProjection, InstalledHttpSourceCodecIssue] {
  let limits = self.limits
  if rows.length() > limits.page_rows ||
    rows.length().to_int64() > remaining_rows {
    return Err(RowBound)
  }
  if position is Cursor(cursor) &&
    @scalar.admit_utf8_length64(cursor, limits.cursor_bytes) is Err(_) {
    return Err(ResponseCapacity)
  }
  let writer = @encode.writer(
    limits.wire_bytes,
    limits.wire_nodes,
    limits.wire_depth,
  ) catch {
    _ => return Err(ResponseCapacity)
  }
  let keys = Array(capacity=rows.length())
  try {
    @encode.begin_array(writer)
    for row in rows {
      guard row is Object(cells) &&
        cells.get(key) is Some(String(identity)) &&
        !identity.is_empty() else {
        @encode.cancel_writer(writer)
        return Err(InvalidResponse)
      }
      guard @scalar.utf8_length_within(identity, limits.identity_bytes)
        is Some(_) else {
        @encode.cancel_writer(writer)
        return Err(ResponseCapacity)
      }
      keys.push(identity)
      @encode.begin_object(writer)
      for name in self.columns {
        guard cells.get(name) is Some(value) else {
          @encode.cancel_writer(writer)
          return Err(InvalidResponse)
        }
        @encode.key(writer, name)
        @encode.emit_json(value, writer)
      }
      @encode.end_object(writer)
    }
    @encode.end_array(writer)
    Ok(
      Rows({
        rows_wire: @encode.finish(writer),
        row_count: rows.length(),
        row_keys: keys,
        position,
      }),
    )
  } catch {
    _ => {
      @encode.cancel_writer(writer)
      Err(ResponseCapacity)
    }
  }
}
