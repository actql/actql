///|
extern "js" fn row_limit_refusal(output : NodeReadOutput) -> String =
  #| (output) => output.refusal?.kind === 'row_limit' ? output.refusal.message : ''

///|
test "only a typed row-limit stop supplies a Source refusal" {
  let stop = (issue : @progress.ReadIssue[Unit, Unit, NodeReadFailure]) => {
    let stopped : @progress.Stopped[Unit, Unit, NodeReadFailure] = {
      issue,
      accepted: [],
      unfetched: { after: None, page: 1, },
    }
    output(Err(stopped), (_, _) => "ReaderLimit")
  }
  assert_eq(row_limit_refusal(stop(Allowance(RowLimit))), "ReaderLimit")
  assert_eq(row_limit_refusal(stop(Allowance(RequestLimit))), "")
  assert_eq(row_limit_refusal(stop(Provider((), None))), "")
}
