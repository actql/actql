///|
pub(all) enum StatementReply {
  Running(String)
  Results
}

///|
/// A running reply carries only the original statement handle. Accounting,
/// progress and stopping stay with the caller that owns the response receipt.
pub fn project_statement_reply(
  kind : @http.AsyncQueryPhase[Int32],
  status_code : Int32,
  body : Bytes,
  limits : @response.ResponseLimits,
  expected_handle : String?,
) -> Result[StatementReply, StatementIssue] {
  match status_code {
    200 => Ok(Results)
    202 => {
      if kind is ReadQueryPage(_) {
        return Err(InvalidResponse)
      }
      match @response.project_running_statement(body, limits) {
        Err(issue) => Err(Read(Response(issue)))
        Ok(handle) =>
          if expected_handle is Some(expected) && expected != handle {
            Err(ForeignHandle)
          } else {
            Ok(Running(handle))
          }
      }
    }
    _ => Err(HttpRejected(status_code))
  }
}

///|
/// Project the first SQL API Result against the original columns and the
/// handle already observed by the caller. The caller owns its response charge.
pub fn project_statement_first_result(
  body : Bytes,
  limits : @response.ResponseLimits,
  contracts : Array[(String, @contract.Contract)],
  max_contract_pairs : Int32,
  expected_handle : String?,
  ordered_envelope~ : Bool = false,
) -> Result[
  (@response.ResultSet, Array[Array[@admitted.CheckedValue]]),
  ReadIssue,
] {
  project_completed_statement_first_result(
    body,
    limits,
    contracts,
    max_contract_pairs,
    expected_handle,
    ordered_envelope~,
  ).map_err(issue => issue.1)
}

///|
/// Keep completion evidence only after matching the original accepted handle.
pub fn project_completed_statement_first_result(
  body : Bytes,
  limits : @response.ResponseLimits,
  contracts : Array[(String, @contract.Contract)],
  max_contract_pairs : Int32,
  expected_handle : String?,
  ordered_envelope~ : Bool = false,
) -> Result[
  (@response.ResultSet, Array[Array[@admitted.CheckedValue]]),
  (String?, ReadIssue),
] {
  match
    @response.project_completed_result_set_with_contracts(
      body,
      limits,
      contracts,
      max_contract_pairs,
      ordered_envelope~,
    ) {
    Ok(value) =>
      if expected_handle.map_or(true, expected => {
          expected == @response.result_set_handle(value)
        }) {
        Ok(@response.result_set_first_page(value))
      } else {
        Err((None, WrongStatement))
      }
    Err((Some(handle), _)) if !expected_handle.map_or(true, expected => {
        expected == handle
      }) => Err((None, WrongStatement))
    Err((handle, @response.ContractMismatch(name))) =>
      Err((handle, SchemaMismatch(name)))
    Err((handle, issue)) => Err((handle, Response(issue)))
  }
}

///|
/// Project one partition using the same original Result's metadata.
pub fn project_statement_partition(
  body : Bytes,
  original : @response.ResultSet,
  ordinal : Int32,
  limits : @response.ResponseLimits,
) -> Result[Array[Array[@admitted.CheckedValue]], ReadIssue] {
  let page = match
    @response.project_partition(body, original, ordinal, limits) {
    Ok(value) => value
    Err(issue) => return Err(Response(issue))
  }
  let values = []
  for row in 0..<@response.partition_row_count(page) {
    let cells = []
    for column in 0..<@response.result_set_column_count(original) {
      cells.push(@response.partition_cell(page, row, column).unwrap())
    }
    values.push(cells)
  }
  Ok(values)
}
