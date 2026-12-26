///|
/// Select the receipt from the same authorized Run Read that chose the Run.
pub fn NativeLocalJournalCapture::lookup_saved_control_operation_in_original_read(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  original : NativeClientOriginalRunSelection,
  operation : Json,
  limits : (Int32, Int32, Int32),
) -> Result[Result[String, String], NativeLocalAdoptionIssue] {
  guard authority.belongs_to_original_run_read(self) &&
    original.scope == authority.scope else {
    return Err(Journal(AuthorizationDenied))
  }
  let current = () => authority.current_in_original_run_read(self)
  self.with_original_journal_queries((host, queries) => {
    let (input_bytes, input_nodes, input_depth) = @publication.local_debug_control_evidence_limits()
    let operation = try {
      let value = @canonical.from_json(
        operation,
        input_nodes,
        input_depth,
        input_bytes,
        data_keys=true,
      )
      @canonical.stringify_value(value, input_bytes, input_nodes, input_depth)
    } catch {
      _ => return Ok(Err("InvalidClientHostControlOperationLookup"))
    }
    let read = queries.access()
    queries.with_original_journal_snapshot(read, () => {
      let (bytes, nodes, depth) = limits
      Ok(
        @host.read_client_combined_control_history(
          @host.client_request_scope_cid(original.request),
          original.definition,
          original.scope,
          operation,
          current,
          (namespace_name, key, max_body_bytes) => {
            host.journal
            .read_bounded_journal_point(
              { key: { namespace_name, key, }, max_body_bytes, },
              Some(read),
            )
            .map_err(issue => {
              match issue {
                Physical(Collision | BodyTooLarge) =>
                  @host.CombinedControlHistoryReceiptCorrupt
                _ => @host.CombinedControlHistoryReadUnavailable
              }
            })
          },
          (size, nodes, depth) => {
            queries.fund_control_projection(size, nodes, depth)
          },
          bytes,
          nodes,
          depth,
        ).map_err(@host.client_control_history_issue_code),
      )
    })
  })
}

///|
fn NativeLocalJournalReadQueries::fund_control_projection(
  self : Self,
  size : Int32,
  nodes : Int32,
  depth : Int32,
  issuing~ : Bool = false,
) -> Bool {
  let cost = @host.client_control_receipt_construction_bytes(
    size, nodes, depth, issuing,
  )
  let raw = @sqlite.publication_construction_block_bound(nodes, nodes, size)
  cost > 0L && self.prepare_metadata_construction(0L, cost, raw) is Ok(_)
}
