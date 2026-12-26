///|
priv suberror CommandStop {
  CommandStop(String)
}

///|
fn[T] stop(message : String) -> T raise CommandStop {
  raise CommandStop(message)
}

///|
fn required(
  matches : @argparse.Matches,
  name : String,
) -> String raise CommandStop {
  match matches.values.get(name) {
    Some([value]) if !value.is_empty() => value
    _ => stop("missing or repeated option --" + name)
  }
}

///|
fn optional(matches : @argparse.Matches, name : String) -> String {
  match matches.values.get(name) {
    Some([value]) => value
    _ => ""
  }
}

///|
fn open_transfer_client(
  library_path : String,
  ca : String,
  cert : String,
  key : String,
  max_bytes : Int64,
) -> Result[@http.Client, String] {
  guard @http.load_library(library_path) is Ok(library) else {
    return Err("HTTP library load failed")
  }
  library
  .create_client(ca, cert, key, max_bytes, 2000, 30000)
  .map_err(_ => "HTTP client creation failed")
}

///|
fn fetch_contract_body(
  matches : @argparse.Matches,
  url : String,
  max_bytes : Int64,
) -> String raise CommandStop {
  let client = match
    open_transfer_client(
      required(matches, "http-library"),
      required(matches, "ca"),
      required(matches, "cert"),
      required(matches, "key"),
      max_bytes,
    ) {
    Ok(value) => value
    Err(issue) => stop(issue)
  }
  let response = client.request(@http.Get, url, [], b"")
  let closed = client.close()
  guard response is Ok(value) && value.status == 200 && closed else {
    stop("Transfer contract fetch failed")
  }
  @utf8.decode(value.body) catch {
    _ => stop("Transfer contract is not UTF-8")
  }
}

///|
fn required_int(
  matches : @argparse.Matches,
  name : String,
) -> Int32 raise CommandStop {
  let value : Int32 = @string.from_str(required(matches, name)) catch {
    _ => stop("invalid integer option --" + name)
  }
  value
}

///|
fn required_int64(
  matches : @argparse.Matches,
  name : String,
) -> Int64 raise CommandStop {
  let value : Int64 = @string.from_str(required(matches, name)) catch {
    _ => stop("invalid integer option --" + name)
  }
  value
}

///|
/// The application fixture supplies original UTF-8 chunks by manifest index.
/// The common sender verifies their bytes before upload.
fn send_store_fixture(
  journal : @journal.Journal,
  client : @http.Client,
  origin : String,
  request : @transfer.RemoteTransferRequest,
  chunk_root : String,
) -> Result[Int32, String] {
  let lengths = @transfer.request_chunk_byte_lengths(request)
  let projection = @transfer.request_projection(request)
  let read_count = Ref(0)
  let pending : Ref[@bounded_files.NativeBoundedTextFailure?] = Ref(None)
  let source = @client.prepare_transfer_chunk_source(
    projection[6],
    projection[7],
    index => {
      match
        @bounded_files.read_bounded_text_file_with_custody(
          chunk_root,
          "chunk-" + index.to_string(),
          lengths[index],
        ) {
        Ok(value) => {
          read_count.val += 1
          Ok(@utf8.encode(value))
        }
        Err(failure) => {
          pending.val = Some(failure)
          Err("Transfer input chunk read failed")
        }
      }
    },
    () => Ok(()),
    () => {
      match pending.val {
        None => Ok(())
        Some(failure) =>
          failure
          .retry_cleanup()
          .map_err(_ => "Transfer source cleanup pending")
      }
    },
  )
  guard source is Ok(source) else {
    return Err("Transfer source admission failed")
  }
  match
    @client.send_durable_store_upload_from_source(
      journal, client, origin, request, source,
    ) {
    Ok(record) if @transfer.record_is_destination_committed(record) =>
      Ok(read_count.val)
    Ok(_) => Err("Store destination commit is unavailable")
    Err(failure) =>
      if @client.transfer_send_failure_cleanup_pending(failure) &&
        !@client.retry_transfer_send_failure_cleanup(failure) {
        Err("Transfer source cleanup pending")
      } else {
        Err("Store Transfer send failed")
      }
  }
}

///|
fn command() -> @argparse.Command {
  @argparse.Command(
    "actql-native-remote-transfer-receive",
    about="Run one durable Transfer operation at a native Site",
    version="0.1",
    options=[
      @argparse.OptionArg("sqlite-library", required=true),
      @argparse.OptionArg("http-library"),
      @argparse.OptionArg("journal", required=true),
      @argparse.OptionArg("root", required=true),
      @argparse.OptionArg("origin"),
      @argparse.OptionArg("ca"),
      @argparse.OptionArg("cert"),
      @argparse.OptionArg("key"),
      @argparse.OptionArg("request-root", default_values=[""]),
      @argparse.OptionArg("request-file", default_values=["request.json"]),
      @argparse.OptionArg("manifest-file", default_values=["manifest.json"]),
      @argparse.OptionArg("request-url", default_values=[""]),
      @argparse.OptionArg("manifest-url", default_values=[""]),
      @argparse.OptionArg("request-cid", required=true),
      @argparse.OptionArg("manifest-cid", required=true),
      @argparse.OptionArg("use-id", required=true),
      @argparse.OptionArg("mode", default_values=["receive"]),
      @argparse.OptionArg("max-record-bytes", default_values=["1048576"]),
      @argparse.OptionArg("max-chunks", default_values=["65536"]),
      @argparse.OptionArg("max-manifest-bytes", default_values=["1048576"]),
      @argparse.OptionArg("max-bytes", default_values=["268435456"]),
      @argparse.OptionArg("max-objects", default_values=["65536"]),
      @argparse.OptionArg("max-binding-bytes", default_values=["1048576"]),
    ],
  )
}

///|
fn execute_checked(matches : @argparse.Matches) -> Unit raise CommandStop {
  let max_record_bytes = required_int64(matches, "max-record-bytes")
  let max_chunks = required_int(matches, "max-chunks")
  let max_manifest_bytes = required_int(matches, "max-manifest-bytes")
  let max_bytes = required_int64(matches, "max-bytes")
  let max_objects = required_int64(matches, "max-objects")
  let max_binding_bytes = required_int(matches, "max-binding-bytes")
  if max_record_bytes < 1L ||
    max_chunks < 1 ||
    max_manifest_bytes < 1 ||
    max_bytes < 1L ||
    max_objects < 1L ||
    max_binding_bytes < 1 {
    stop("invalid Transfer limits")
  }
  let request_root = optional(matches, "request-root")
  let request_url = optional(matches, "request-url")
  let manifest_url = optional(matches, "manifest-url")
  let use_network = !request_url.is_empty() && !manifest_url.is_empty()
  if use_network == !request_root.is_empty() ||
    request_url.is_empty() != manifest_url.is_empty() {
    stop("select exactly one Transfer contract source")
  }
  let request_body = if use_network {
    fetch_contract_body(matches, request_url, max_record_bytes)
  } else {
    match
      @bounded_files.read_bounded_text_file(
        request_root,
        required(matches, "request-file"),
        max_record_bytes,
      ) {
      Ok(value) => value
      Err(_) => stop("failed to read Transfer request")
    }
  }
  let manifest_body = if use_network {
    fetch_contract_body(matches, manifest_url, max_manifest_bytes.to_int64())
  } else {
    match
      @bounded_files.read_bounded_text_file(
        request_root,
        required(matches, "manifest-file"),
        max_manifest_bytes.to_int64(),
      ) {
      Ok(value) => value
      Err(_) => stop("failed to read Transfer manifest")
    }
  }
  let request = match
    @transfer.admit_request_json(
      request_body,
      manifest_body,
      required(matches, "request-cid"),
      required(matches, "manifest-cid"),
      max_chunks,
      max_manifest_bytes,
      max_bytes,
    ) {
    Ok(value) => value
    Err(_) => stop("Transfer request admission failed")
  }
  let use_id = required(matches, "use-id")
  let mode = required(matches, "mode")
  match mode {
    "receive" | "receive-output" | "reclaim" | "send-store" => ()
    _ => stop("invalid Transfer operation")
  }
  let route = @transfer.request_route(request)
  if mode == "send-store" && route != @transfer.TransferStore {
    stop("Store send requires the original Store route")
  }
  let store_transport = match route {
    DirectStream => {
      if use_id != @client.direct_destination_use_id() {
        stop("invalid Direct destination use")
      }
      None
    }
    TransferStore =>
      Some(
        (
          required(matches, "http-library"),
          required(matches, "origin"),
          required(matches, "ca"),
          required(matches, "cert"),
          required(matches, "key"),
        ),
      )
  }
  let sqlite_library = match
    @sqlite.load_library(required(matches, "sqlite-library")) {
    Ok(value) => value
    Err(_) => stop("SQLite library load failed")
  }
  let root_path = required(matches, "root")
  let transfer_journal = match
    @journal.open_journal(
      sqlite_library,
      required(matches, "journal"),
      max_record_bytes,
      max_chunks,
      max_manifest_bytes,
      max_bytes,
    ) {
    Ok(value) => value
    Err(_) => stop("Transfer journal open failed")
  }
  if mode == "send-store" {
    guard store_transport is Some((library, origin, ca, cert, key)) else {
      abort("Store transport required")
    }
    let uploaded = match
      open_transfer_client(
        library,
        ca,
        cert,
        key,
        Int64::min(max_record_bytes, 16384L),
      ) {
      Err(issue) => Err(issue)
      Ok(http_client) => {
        let sent = send_store_fixture(
          transfer_journal, http_client, origin, request, root_path,
        )
        if !http_client.close() {
          Err("native Transfer sender HTTP cleanup remains pending")
        } else {
          sent
        }
      }
    }
    if !transfer_journal.close() {
      stop("native Transfer sender journal cleanup remains pending")
    }
    let read_count = match uploaded {
      Ok(value) => value
      Err(issue) => stop(issue)
    }
    println(
      "{\"request_cid\":" +
      Json::string(@transfer.request_cid(request)).stringify() +
      ",\"read_chunks\":" +
      read_count.to_string() +
      "}",
    )
    return
  }
  let destination_root = match @filesystem.open_root(root_path) {
    Ok(value) => value
    Err(_) => {
      ignore(transfer_journal.close())
      stop("Transfer root open failed")
    }
  }
  if mode == "reclaim" {
    let receipt = match transfer_journal.inspect_destination_receipt(request) {
      Ok(Some(value)) => value
      _ => {
        ignore(transfer_journal.close())
        stop("destination receipt is unavailable")
      }
    }
    let receipt_cid = @transfer.destination_receipt_cid(receipt)
    let prepared = match route {
      TransferStore =>
        @client.pin_durable_store_destination_material(
          transfer_journal, destination_root, request, use_id, "native-transfer-reclaim",
          receipt_cid,
        )
      DirectStream =>
        @client.recover_durable_direct_destination_cleanup(
          transfer_journal, destination_root, request, receipt_cid,
        )
    }
    let material = match prepared {
      Ok(value) => value
      Err(_) => {
        ignore(transfer_journal.close())
        stop("destination material pin failed")
      }
    }
    if route == @transfer.TransferStore {
      match @client.validate_destination_material_use(material) {
        Ok(_) => ()
        Err(_) => {
          ignore(@client.release_destination_material_use(material))
          ignore(transfer_journal.close())
          stop("destination material validation failed")
        }
      }
    }
    match @client.reclaim_durable_destination_material(material) {
      Ok(_) => ()
      Err(_) => {
        ignore(transfer_journal.close())
        stop("destination material reclaim failed")
      }
    }
    if !transfer_journal.close() {
      stop("Transfer journal cleanup remains pending")
    }
    println("{\"reclaimed\":true}")
    return
  }
  let (received, http_client) = match store_transport {
    // Direct already committed in this Journal. Observe that original without
    // opening another transport or copying the body.
    None => (transfer_journal.require(request).map_err(_ => ()), None)
    Some((library, origin, ca, cert, key)) => {
      let http_client = match
        open_transfer_client(library, ca, cert, key, max_record_bytes) {
        Ok(value) => value
        Err(issue) => {
          ignore(transfer_journal.close())
          stop(issue)
        }
      }
      let received = @client.receive_durable_store_transfer(
        transfer_journal, http_client, destination_root, origin, request, use_id,
        max_bytes, max_objects,
      )
      (received.map_err(_ => ()), Some(http_client))
    }
  }
  let client_closed = http_client.map(client => client.close()).unwrap_or(true)
  guard received is Ok(record) &&
    @transfer.record_is_destination_committed(record) else {
    ignore(transfer_journal.close())
    stop(
      if route == @transfer.TransferStore {
        "Store Transfer receive failed"
      } else {
        "Direct Transfer destination is unavailable"
      },
    )
  }
  let receipt = match transfer_journal.inspect_destination_receipt(request) {
    Ok(Some(value)) => value
    _ => {
      ignore(transfer_journal.close())
      stop("destination receipt is unavailable")
    }
  }
  if mode == "receive-output" {
    let body = match @transfer.remote_transfer_reply_json(record) {
      Ok(value) => value
      Err(_) => {
        ignore(transfer_journal.close())
        stop("destination Transfer result is invalid")
      }
    }
    let close_journal = transfer_journal.close()
    if !client_closed || !close_journal {
      stop("native Transfer receiver cleanup remains pending")
    }
    println(body)
    return
  }
  let input = match
    @remote_standard.prepare_native_remote_standard_transfer_input(
      request,
      use_id,
      @transfer.destination_receipt_cid(receipt),
      max_binding_bytes,
    ) {
    Ok(value) => value
    Err(_) => {
      ignore(transfer_journal.close())
      stop("standard input binding failed")
    }
  }
  let binding = @remote_standard.native_remote_standard_transfer_binding(input)
  let body = @remote.remote_input_binding_body(binding)
  let close_journal = transfer_journal.close()
  if !client_closed || !close_journal {
    stop("native Transfer receiver cleanup remains pending")
  }
  println(body)
}

///|
fn main {
  let matches = command().parse() catch { error => abort(error.to_string()) }
  execute_checked(matches) catch {
    CommandStop(issue) =>
      abort("actql-native-remote-transfer-receive: " + issue)
  }
}
