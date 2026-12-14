///|
priv enum ReaderPhase {
  Prepared
  Reading
  Finished
  Retired
}

///|
priv struct ReaderAuthorization {
  grant : @node_read.Input
  scope : @node_read.Input
}

///|
priv struct SourceReader {
  mut phase : ReaderPhase
  mut authorization : ReaderAuthorization?
  mut nonce : String
  max_bytes : Double
  max_responses : Double
  mut largest_bytes : Double
  mut responses : Double
  mut retained_bytes : @node_read.Input
  mut capacity : @node_read.Input?
}

///|
type QuoteResponse = (
  Double,
  Double,
  @node_read.Input,
  @node_read.Input,
  Double,
) -> @node_read.Input

///|
extern "js" fn get_input(
  value : @node_read.Input,
  name : String,
) -> @node_read.Input = "(value, name) => value?.[name]"

///|
extern "js" fn same_input(
  left : @node_read.Input,
  right : @node_read.Input,
) -> Bool = "(left, right) => left === right"

///|
extern "js" fn input_defined(value : @node_read.Input) -> Bool = "value => value !== undefined"

///|
extern "js" fn is_bigint(value : @node_read.Input) -> Bool = "value => typeof value === 'bigint'"

///|
extern "js" fn zero_bytes() -> @node_read.Input = "() => 0n"

///|
extern "js" fn safe_integer(value : Double) -> Bool = "Number.isSafeInteger"

///|
extern "js" fn reader_failure(code : String) -> Unit = "code => { throw Object.assign(new Error(code), {code}); }"

///|
fn source_read_use_id(nonce : String, index : Int32) -> String {
  "\{nonce}-read-\{index}"
}

///|
fn SourceReader::require_authorization(
  self : Self,
  initial : @node_read.Input,
) -> Unit {
  guard self.authorization is Some(expected) else {
    reader_failure("ForeignGitHubSourceRead")
    return
  }
  guard same_input(get_input(initial, "grant"), expected.grant) &&
    same_input(get_input(initial, "scope"), expected.scope) else {
    reader_failure("ForeignGitHubSourceRead")
    return
  }
  let use_id = get_input(initial, "useId")
  if !use_id.is_string() || use_id.string() != source_read_use_id(self.nonce, 0) {
    reader_failure("ForeignGitHubSourceRead")
  }
}

///|
fn SourceReader::response_capacity(
  self : Self,
  receiver_matches : Bool,
  size : @node_read.Input,
  retained : @node_read.Input,
  occurrence : @node_read.Input,
  quote : QuoteResponse,
) -> @node_read.Input {
  let bytes = size.number()
  let count = occurrence.number()
  guard receiver_matches &&
    self.phase is Reading &&
    safe_integer(bytes) &&
    bytes >= 0.0 &&
    bytes <= self.max_bytes &&
    self.responses < self.max_responses &&
    count == self.responses + 1.0 &&
    is_bigint(retained) else {
    reader_failure("InvalidGitHubSourceResponseExtent")
    abort("unreachable")
  }
  // The largest body bounds workspace for one physical response. The Host
  // still owns and charges the retained prefix.
  if self.largest_bytes < bytes {
    self.largest_bytes = bytes
  }
  self.responses = count
  self.capacity = Some(
    quote(self.largest_bytes, count, retained, self.retained_bytes, bytes),
  )
  self.retained_bytes = retained
  self.capacity.unwrap()
}

///|
extern "js" fn source_reader_ready(
  resource : String,
  begin : (Bool) -> Unit,
  require_authorization : (@node_read.Input) -> Unit,
  use_id : (Int32) -> String,
  capacity : (
    Bool,
    @node_read.Input,
    @node_read.Input,
    @node_read.Input,
    QuoteResponse,
  ) -> @node_read.Input,
  finish : () -> Unit,
  retire : (Bool, () -> Unit) -> Bool,
) -> @node_read.Preparation =
  #|(resource, begin, requireAuthorization, useId, capacity, finish, retire) => ({
  #|  kind: 'ready', read: {resource, begin, requireAuthorization, useId, capacity, finish, retire}
  #|})

///|
#export_name("githubOpenSourceReader")
pub fn github_open_source_reader(
  prepared : @node_read.Input,
  original : @node_read.Input,
  max_bytes : Double,
  max_responses : Double,
  valid_ports : Bool,
) -> @node_read.Preparation {
  let resource = get_input(prepared, "resource")
  let nonce = get_input(prepared, "nonce")
  guard resource.is_string() &&
    github_declares_read_resource(resource.string()) &&
    nonce.is_string() &&
    nonce.string() != "" &&
    valid_ports else {
    return @node_read.refused("InvalidGitHubSourceRead")
  }
  let grant = get_input(original, "grant")
  let scope = get_input(original, "scope")
  let operation = get_input(scope, "operation")
  guard input_defined(grant) &&
    operation.is_string() &&
    operation.string() == "github:graphql:read" &&
    same_input(
      get_input(scope, "runInvocationCid"),
      get_input(prepared, "runInvocationCid"),
    ) &&
    same_input(
      get_input(scope, "dispatchRequestCid"),
      get_input(prepared, "dispatchRequestCid"),
    ) else {
    return @node_read.refused("ForeignGitHubSourceRead")
  }
  let reader : SourceReader = {
    phase: Prepared,
    authorization: Some({ grant, scope, }),
    nonce: nonce.string(),
    max_bytes,
    max_responses,
    largest_bytes: 0.0,
    responses: 0.0,
    retained_bytes: zero_bytes(),
    capacity: None,
  }
  source_reader_ready(
    resource.string(),
    receiver_matches => {
      if receiver_matches && reader.phase is Prepared {
        reader.phase = Reading
      } else {
        reader_failure("GitHubSourceReadAlreadyStarted")
      }
    },
    initial => reader.require_authorization(initial),
    index => source_read_use_id(reader.nonce, index),
    (same_receiver, bytes, retained, count, quote) => {
      reader.response_capacity(same_receiver, bytes, retained, count, quote)
    },
    () => reader.phase = Finished,
    (receiver_matches, release) => {
      guard receiver_matches else {
        reader_failure("ForeignGitHubSourceRead")
        return false
      }
      match reader.phase {
        Reading => false
        Retired => true
        Prepared | Finished => {
          release()
          reader.authorization = None
          reader.nonce = ""
          reader.capacity = None
          reader.phase = Retired
          true
        }
      }
    },
  )
}
