///|
#external
pub type JsResultDeliverySinkReport

///|
#external
pub type JsResultDeliverySinkProgress

///|
extern "js" fn delivery_sink_write_report(
  source : JsResultDeliverySinkReport,
  reply : (Double) -> @publication.DeliverySinkWriteReport,
  malformed : (Double) -> @publication.DeliverySinkWriteReport,
  rejected_exact : (Double) -> @publication.DeliverySinkWriteReport,
  rejected_bounded : (Double, Double) -> @publication.DeliverySinkWriteReport,
) -> @publication.DeliverySinkWriteReport =
  #|(source, reply, malformed, rejectedExact, rejectedBounded) => {
  #|  if (source.kind === "reply") return reply(source.count);
  #|  if (source.kind === "malformed") return malformed(source.count);
  #|  return source.possible === undefined ? rejectedExact(source.count)
  #|    : rejectedBounded(source.count, source.possible);
  #|}

///|
extern "js" fn sink_write_exact(
  confirmed : Int32,
) -> JsResultDeliverySinkProgress = "(confirmed) => ({confirmed})"

///|
extern "js" fn sink_write_bounded(
  confirmed : Int32,
  possible : Int32,
) -> JsResultDeliverySinkProgress = "(confirmed, possible) => ({confirmed, possible})"

///|
pub fn observe_result_delivery_sink_js(
  offered : Int32,
  source : JsResultDeliverySinkReport,
) -> JsResultDeliverySinkProgress? {
  result_delivery_sink_refusal_js(offered, source).map(sink_write_progress_js)
}

///|
pub fn result_delivery_sink_refusal_js(
  offered : Int32,
  source : JsResultDeliverySinkReport,
) -> @publication.DeliverySinkWriteRefusal? {
  let report = delivery_sink_write_report(
    source,
    count => @publication.SinkWriteAcknowledged(count),
    count => @publication.SinkWriteMalformed(count),
    count => @publication.SinkWriteRejected(count, None),
    (count, possible) => @publication.SinkWriteRejected(count, Some(possible)),
  )
  match @publication.observe_delivery_sink_write(offered, report) {
    Ok(_) => None
    Err(refusal) => Some(refusal)
  }
}

///|
pub fn sink_write_progress_js(
  refusal : @publication.DeliverySinkWriteRefusal,
) -> JsResultDeliverySinkProgress {
  match refusal {
    @publication.InvalidSinkAcknowledgement(confirmed, possible)
    | @publication.ReportedSinkWriteFailure(confirmed, Some(possible)) =>
      sink_write_bounded(confirmed, possible)
    @publication.ReportedSinkWriteFailure(confirmed, None) =>
      sink_write_exact(confirmed)
  }
}
