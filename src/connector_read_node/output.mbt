///|
#external
pub type NodeReadOutput

///|
#external
priv type NodeAcceptedPage

///|
extern "js" fn accepted_page(
  page : Int32,
  use_cid : String,
  rows : Int32,
) -> NodeAcceptedPage = "(page, useCid, rows) => ({page, useCid, rows})"

///|
#external
priv type NodeUnfetched

///|
extern "js" fn unfetched(
  page : Int32,
  has_after : Bool,
  after : String,
) -> NodeUnfetched = "(page, hasAfter, after) => ({after: hasAfter ? after : undefined, page})"

///|
extern "js" fn complete_read(
  pages : FixedArray[NodeAcceptedPage],
) -> NodeReadOutput = "(pages) => ({kind: 'complete', pages})"

///|
extern "js" fn stopped_read(
  code : String,
  details_wire : String,
  accepted_pages : FixedArray[NodeAcceptedPage],
  next : NodeUnfetched,
  row_limit : Bool,
) -> NodeReadOutput =
  #| (code, detailsWire, acceptedPages, unfetched, rowLimit) => ({
  #|   kind: 'stopped', code, detailsWire, acceptedPages, unfetched, hasCause: false,
  #|   ...(rowLimit ? {refusal: {kind: 'row_limit', message: code}} : {}),
  #| })

///|
extern "js" fn stopped_read_with_cause(
  code : String,
  details_wire : String,
  accepted_pages : FixedArray[NodeAcceptedPage],
  next : NodeUnfetched,
  cause : @journal.HostError,
) -> NodeReadOutput = "(code, detailsWire, acceptedPages, unfetched, cause) => ({kind: 'stopped', code, detailsWire, acceptedPages, unfetched, hasCause: true, cause})"

///|
fn accepted_pages(
  pages : Array[@progress.AcceptedPage],
) -> FixedArray[NodeAcceptedPage] {
  FixedArray::makei(pages.length(), index => {
    let page = pages[index]
    accepted_page(page.page, page.use_cid, page.rows)
  })
}

///|
pub fn[Issue, Quota] output(
  outcome : Result[
    Array[@progress.AcceptedPage],
    @progress.Stopped[Issue, Quota, NodeReadFailure],
  ],
  classify : (
    @progress.ReadIssue[Issue, Quota, NodeReadFailure],
    Map[String, Json],
  ) -> String,
) -> NodeReadOutput {
  match outcome {
    Ok(pages) => complete_read(accepted_pages(pages))
    Err(stopped) => {
      let facts : Map[String, Json] = Map([])
      let report = stopped.report(issue => classify(issue, facts))
      let pages = accepted_pages(report.accepted)
      let next = match report.unfetched.after {
        Some(after) => unfetched(report.unfetched.page, true, after)
        None => unfetched(report.unfetched.page, false, "")
      }
      let wire = Json::object(facts).stringify()
      match report.cause {
        Some(Original(cause)) =>
          stopped_read_with_cause(report.diagnostic, wire, pages, next, cause)
        Some(MissingOutcome) | None =>
          stopped_read(
            report.diagnostic,
            wire,
            pages,
            next,
            stopped.issue is Allowance(RowLimit),
          )
      }
    }
  }
}

///|
#external
pub type Preparation

///|
pub extern "js" fn refused(code : String) -> Preparation = "(code) => ({kind: 'refused', code})"

///|
#external
pub type Input

///|
pub extern "js" fn Input::number(self : Self) -> Double = "(value) => typeof value === 'number' ? value : NaN"

///|
pub extern "js" fn Input::is_string(self : Self) -> Bool = "(value) => typeof value === 'string'"

///|
pub extern "js" fn Input::string(self : Self) -> String = "(value) => value"

///|
pub extern "js" fn Input::is_array(self : Self) -> Bool = "Array.isArray"

///|
pub extern "js" fn Input::array(self : Self) -> FixedArray[Input] = "(value) => value"
