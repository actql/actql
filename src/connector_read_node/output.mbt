///|
#external
pub type NodeReadOutput

///|
extern "js" fn complete_read(wire : String) -> NodeReadOutput = "(wire) => ({kind: 'complete', wire})"

///|
extern "js" fn stopped_read(code : String, wire : String) -> NodeReadOutput = "(code, wire) => ({kind: 'stopped', code, wire, hasCause: false})"

///|
extern "js" fn stopped_read_with_cause(
  code : String,
  wire : String,
  cause : @journal.HostError,
) -> NodeReadOutput = "(code, wire, cause) => ({kind: 'stopped', code, wire, hasCause: true, cause})"

///|
fn page_json(page : @progress.AcceptedPage) -> Json {
  {
    "page": Json(page.page),
    "useCid": Json(page.use_cid),
    "rows": Json(page.rows),
  }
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
    Ok(pages) => complete_read(Json(pages.map(page_json)).stringify())
    Err(stopped) => {
      let facts : Map[String, Json] = Map([])
      let code = classify(stopped.issue, facts)
      facts["acceptedPages"] = Json(stopped.accepted.map(page_json))
      facts["unfetched"] = {
        "after": stopped.unfetched.after
        .map(value => Json(value))
        .unwrap_or(Json::null()),
        "page": Json(stopped.unfetched.page),
      }
      let wire = Json::object(facts).stringify()
      match stopped.issue {
        Exchange(Original(cause))
        | Observation(Original(cause))
        | Page(Original(cause)) => stopped_read_with_cause(code, wire, cause)
        _ => stopped_read(code, wire)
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
