///|
#export_name("processLengthFrames")
pub fn process_length_frames(limit : Int32) -> @physical.ProcessLengthFrames {
  @physical.ProcessLengthFrames::new(limit)
}

///|
#export_name("processBeginFrameFeed")
pub fn process_begin_frame_feed(reader : @physical.ProcessLengthFrames) -> Bool {
  reader.begin_feed()
}

///|
#export_name("processFinishFrameFeed")
pub fn process_finish_frame_feed(
  reader : @physical.ProcessLengthFrames,
  failed : Bool,
) -> Unit {
  reader.finish_feed(failed)
}

///|
fn frame_issue_code(
  outcome : Result[Unit, @physical.ProcessLengthFrameIssue],
) -> String {
  match outcome {
    Ok(_) => ""
    Err(ChannelReaderClosed) => "FrameReaderClosed"
    Err(ChannelFrameTooLarge) => "FrameByteLimit"
    Err(ChannelFrameTruncated) => "TruncatedFrame"
  }
}

///|
#export_name("processEndFrames")
pub fn process_end_frames(reader : @physical.ProcessLengthFrames) -> String {
  frame_issue_code(reader.end())
}

///|
#export_name("processFeedFrames")
pub fn process_feed_frames(
  reader : @physical.ProcessLengthFrames,
  length : Int32,
  copy : (Bool, Int32, Int32, Int32) -> Unit,
  announced : () -> UInt32,
  admit : (Int32) -> Unit,
  allocate : (Int32) -> Unit,
  received : () -> Unit,
  decode : () -> Unit,
  deliver : () -> Unit,
) -> String {
  frame_issue_code(
    reader.feed(
      length, copy, announced, admit, allocate, received, decode, deliver,
    ),
  )
}
