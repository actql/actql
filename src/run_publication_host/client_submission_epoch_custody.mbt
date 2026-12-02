///|
const CLIENT_SUBMISSION_EPOCH_CUSTODY_BYTES : Int32 = 4096

///|
pub fn client_submission_epoch_custody_body_limit() -> Int32 {
  CLIENT_SUBMISSION_EPOCH_CUSTODY_BYTES
}

///|
const CLIENT_SUBMISSION_EPOCH_CUSTODY_VERSION : String = "actql-native-submission-epoch-custody/0.1"

///|
const CLIENT_SUBMISSION_EPOCH_CUSTODY_CLOCK_MAX : Int64 = 9007199168340991L

///|
/// The canonical body of the Store's existing epoch authority row.
struct ClientSubmissionEpochCustody {
  authentication_key : Bytes
  observed_at : Int64
}

///|
pub(all) enum ClientSubmissionEpochCustodyIssue {
  CustodyLost
  Encoding
}

///|
/// Encode the existing Native authority body. The owning Store selects the
/// 32-byte key, the monotone clock sample and any physical commit.
pub fn encode_client_submission_epoch_custody(
  key : Bytes,
  observed_at : Int64,
) -> Result[Bytes, ClientSubmissionEpochCustodyIssue] {
  if key.length() != 32 ||
    observed_at < 0L ||
    observed_at > CLIENT_SUBMISSION_EPOCH_CUSTODY_CLOCK_MAX {
    return Err(Encoding)
  }
  try {
    let writer = @encode.writer(CLIENT_SUBMISSION_EPOCH_CUSTODY_BYTES, 16, 4)
    @encode.begin_object(writer)
    @encode.key(writer, "authentication_key")
    @encode.string_value(writer, @base64.encode(key))
    @encode.key(writer, "observed_at")
    @encode.number_value(writer, observed_at.to_double())
    @encode.key(writer, "version")
    @encode.string_value(writer, CLIENT_SUBMISSION_EPOCH_CUSTODY_VERSION)
    @encode.end_object(writer)
    Ok(@utf8.encode(@encode.finish(writer)))
  } catch {
    _ => Err(Encoding)
  }
}

///|
/// Validate the selected body's closed format and exact canonical bytes.
/// Singleton selection, currentness and tag authentication belong to the
/// original Store and crypto operations.
pub fn admit_client_submission_epoch_custody(
  body : Bytes,
) -> Result[ClientSubmissionEpochCustody, ClientSubmissionEpochCustodyIssue] {
  guard @source.parse_json_bytes_preserving(body, {
      max_input_bytes: CLIENT_SUBMISSION_EPOCH_CUSTODY_BYTES,
      max_nodes: 32,
      max_depth: 4,
    })
    is Ok(value) &&
    @decode.admit(value, {
      max_nodes: 32,
      max_depth: 4,
      max_string_bytes: 1024,
      max_total_string_bytes: CLIENT_SUBMISSION_EPOCH_CUSTODY_BYTES,
    })
    is Ok(cursor) &&
    @decode.closed_object(cursor, [
      "authentication_key", "observed_at", "version",
    ])
    is Ok(object) &&
    @decode.required(object, "version") is Ok(version) &&
    @decode.text(version) == Ok(CLIENT_SUBMISSION_EPOCH_CUSTODY_VERSION) &&
    @decode.required(object, "authentication_key") is Ok(key) &&
    @decode.text(key) is Ok(encoded) &&
    encoded.length() == 44 &&
    @decode.required(object, "observed_at") is Ok(clock) &&
    @decode.safe_integer(clock) is Ok(observed_at) &&
    observed_at >= 0L &&
    observed_at <= CLIENT_SUBMISSION_EPOCH_CUSTODY_CLOCK_MAX else {
    return Err(CustodyLost)
  }
  let authentication_key = @base64.decode(encoded) catch {
    _ => return Err(CustodyLost)
  }
  if authentication_key.length() != 32 {
    return Err(CustodyLost)
  }
  match
    encode_client_submission_epoch_custody(authentication_key, observed_at) {
    Ok(expected) if expected == body => Ok({ authentication_key, observed_at, })
    Ok(_) => Err(CustodyLost)
    Err(issue) => Err(issue)
  }
}

///|
/// The selected original key and its clock floor, for the internal crypto and
/// currentness owners of the same Store operation.
pub fn client_submission_epoch_custody_originals(
  value : ClientSubmissionEpochCustody,
) -> (Bytes, Int64) {
  (value.authentication_key, value.observed_at)
}

///|
pub(all) enum ClientSubmissionEpochTransitionIssue {
  InvalidCustody(ClientSubmissionEpochCustodyIssue)
  ChangedCustody
  InvalidClock
}

///|
/// The proposed replacement is absent when this operation did not advance the
/// retained watermark. Only the original physical writer can apply a proposal.
pub(all) struct ClientSubmissionEpochTransition {
  key : Bytes
  observed_at : Int64
  replacement : Bytes?
}

///|
pub fn prepare_client_submission_epoch_transition(
  original : Bytes,
  previous : (Bytes, Int64)?,
  sample : Int64?,
) -> Result[
  ClientSubmissionEpochTransition,
  ClientSubmissionEpochTransitionIssue,
] {
  let admitted = match admit_client_submission_epoch_custody(original) {
    Ok(value) => value
    Err(issue) => return Err(InvalidCustody(issue))
  }
  let key = admitted.authentication_key
  let retained = admitted.observed_at
  if previous is Some((expected, minimum)) &&
    (expected != key || retained < minimum) {
    return Err(ChangedCustody)
  }
  guard sample is Some(now) else {
    return Ok({ key, observed_at: retained, replacement: None, })
  }
  if now < 0L || now > CLIENT_SUBMISSION_EPOCH_CUSTODY_CLOCK_MAX {
    return Err(InvalidClock)
  }
  if now <= retained {
    return Ok({ key, observed_at: retained, replacement: None, })
  }
  encode_client_submission_epoch_custody(key, now)
  .map(body => { key, observed_at: now, replacement: Some(body), })
  .map_err(issue => InvalidCustody(issue))
}
