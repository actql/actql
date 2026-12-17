///|
/// Immutable private transport of the same original process/domain. Tags and
/// observations are DATA, never a substitute for its retained typed custody.
struct InstalledArenaProcessReply {
  host : @arena.InstalledArenaHost
  domain : @arena.InstalledArenaDomain
  process : InstalledArenaProcess?
  operation : Int32
  issue : @bootstrap_worker.NativeBackedProcessRegionIssue?
  descriptors : (Int32, Int32)?
  backing_descriptor : Int32
  stop_observation : Int32
  stop_request_observation : Int32
}

///|
pub fn prepare_installed_arena_process_reply(
  host : @arena.InstalledArenaHost,
  domain : @arena.InstalledArenaDomain,
  path : String,
  descriptor : Int32,
  nonce : Int64,
  retained : Int64,
  execution : Int64,
) -> InstalledArenaProcessReply {
  let (process, issue) = match
    prepare_process(host, domain, path, descriptor, nonce, retained, execution) {
    Err(issue) => (None, Some(issue))
    Ok(PreparedProcess(process)) => (Some(process), None)
    Ok(PendingProcess(process, issue)) => (Some(process), Some(issue))
  }
  {
    host: domain.worker_original_host(),
    domain,
    process,
    operation: 1,
    issue,
    descriptors: None,
    backing_descriptor: -1,
    stop_observation: 0,
    stop_request_observation: 0,
  }
}

///|
pub fn operate_installed_arena_process_reply(
  host : @arena.InstalledArenaHost,
  domain : @arena.InstalledArenaDomain,
  process : InstalledArenaProcess,
  operation : Int32,
) -> InstalledArenaProcessReply {
  let mut descriptors = None
  let mut backing_descriptor = -1
  let mut stop_observation = 0
  let mut stop_request_observation = 0
  let result = match operation {
    2 => require_process_current(host, domain, process).map(_ => ())
    3 =>
      match process_descriptors(host, domain, process) {
        Err(issue) => Err(issue)
        Ok(value) => {
          descriptors = Some(value)
          Ok(())
        }
      }
    4 => restrict_process_transport(host, domain, process)
    5 => return_process_transport(host, domain, process)
    6 =>
      match poll_process_stop(host, domain, process) {
        Err(issue) => Err(issue)
        Ok(stopped) => {
          stop_observation = if stopped { 2 } else { 1 }
          Ok(())
        }
      }
    7 => close_prepared_process(host, domain, process)
    8 => retire_stopped_process(host, domain, process)
    11 => spawn_prepared_process_child(host, domain, process)
    12 =>
      match request_process_child_stop(host, domain, process) {
        Err(issue) => Err(issue)
        Ok(relayed) => {
          stop_request_observation = if relayed { 1 } else { 0 }
          Ok(())
        }
      }
    9 =>
      match process_backing_descriptor(host, domain, process) {
        Err(issue) => Err(issue)
        Ok(value) => {
          backing_descriptor = value
          Ok(())
        }
      }
    _ =>
      Err(
        @bootstrap_worker.Domain(@bootstrap.Bootstrap(@bootstrap.Unavailable)),
      )
  }
  {
    host: process.domain.worker_original_host(),
    domain: process.domain,
    process: Some(process),
    operation,
    issue: match result {
      Ok(_) => None
      Err(issue) => Some(issue)
    },
    descriptors,
    backing_descriptor,
    stop_observation,
    stop_request_observation,
  }
}

///|
pub fn InstalledArenaProcessReply::original_host(
  self : InstalledArenaProcessReply,
) -> @arena.InstalledArenaHost {
  self.host
}

///|
pub fn InstalledArenaProcessReply::original_domain(
  self : InstalledArenaProcessReply,
) -> @arena.InstalledArenaDomain {
  self.domain
}

///|
pub fn InstalledArenaProcessReply::original_process(
  self : InstalledArenaProcessReply,
) -> InstalledArenaProcess? {
  self.process
}

///|
pub fn InstalledArenaProcessReply::original_channel(
  self : InstalledArenaProcessReply,
) -> @bootstrap_worker.NativeBackedLiveChannel[
  @arena.InstalledArenaHost,
  @arena.InstalledArenaDomain,
]? {
  match self.process {
    None => None
    Some(process) => process.channel
  }
}

///|
pub fn InstalledArenaProcessReply::original_frame(
  self : InstalledArenaProcessReply,
) -> @resources.ImportedChildLedger? {
  match self.process {
    None => None
    Some(process) => process.frame
  }
}

///|
pub fn InstalledArenaProcessReply::operation_tag(
  self : InstalledArenaProcessReply,
) -> Int32 {
  self.operation
}

///|
pub fn InstalledArenaProcessReply::issue_family(
  self : InstalledArenaProcessReply,
) -> Int32 {
  match self.issue {
    None => 0
    Some(@bootstrap_worker.Domain(@bootstrap.Bootstrap(issue))) =>
      @arena.installed_arena_issue_family(Some(issue))
    Some(@bootstrap_worker.Domain(@bootstrap.Accounting(_))) => 8
    Some(@bootstrap_worker.Process(_)) => 9
    Some(@bootstrap_worker.OriginalChild(@resources.Unknown)) => 10
    Some(@bootstrap_worker.OriginalChild(_)) => 11
  }
}

///|
pub fn InstalledArenaProcessReply::descriptor(
  self : InstalledArenaProcessReply,
  ordinal : Int32,
) -> Int32 {
  match self.descriptors {
    Some((writer, _)) if ordinal == 0 => writer
    Some((_, reader)) if ordinal == 1 => reader
    _ => -1
  }
}

///|
pub fn InstalledArenaProcessReply::stop_observation(
  self : InstalledArenaProcessReply,
) -> Int32 {
  self.stop_observation
}

///|
/// Closed operation12 request DATA only. In particular, this is never the
/// operation6 stopped observation, even when the request was relayed.
pub fn InstalledArenaProcessReply::stop_request_observation(
  self : InstalledArenaProcessReply,
) -> Int32 {
  self.stop_request_observation
}

///|
/// Existing four-scalar private transport, discriminated by its exact checked
/// operation tag: operation6 carries running1/stopped2, operation12 carries
/// request-not-confirmed0/relayed1. Consumers must not interchange these laws.
pub fn InstalledArenaProcessReply::transport_observation(
  self : InstalledArenaProcessReply,
) -> Int32 {
  if self.operation == 12 {
    self.stop_request_observation
  } else {
    self.stop_observation
  }
}

///|
pub fn InstalledArenaProcessReply::backing_descriptor(
  self : InstalledArenaProcessReply,
) -> Int32 {
  self.backing_descriptor
}

///|
pub fn InstalledArenaProcessReply::issue_description(
  self : InstalledArenaProcessReply,
) -> String {
  match self.issue {
    None => ""
    Some(issue) => @debug.to_string(issue)
  }
}

///|
/// Retain original custody and the typed preparation result before projecting
/// DATA. A false or lost reply never supplies a new process or permission.
pub fn prepare_installed_arena_process_child_reply(
  host : @arena.InstalledArenaHost,
  domain : @arena.InstalledArenaDomain,
  process : InstalledArenaProcess,
  executable : String,
  arguments : Array[String],
  environment : Array[(String, String)],
) -> InstalledArenaProcessReply {
  let issue = match
    prepare_process_child(
      host, domain, process, executable, arguments, environment,
    ) {
    Ok(_) => None
    Err(issue) => Some(issue)
  }
  {
    host: process.domain.worker_original_host(),
    domain: process.domain,
    process: Some(process),
    operation: 10,
    issue,
    descriptors: None,
    backing_descriptor: -1,
    stop_observation: 0,
    stop_request_observation: 0,
  }
}

///|
// Private transport DATA only: NUL-terminated UTF-8 fields, with an empty
// block denoting no fields. D's original Holder still validates argv/env and
// owns their immutable snapshot; no managed Array layout is copied into C.
fn decode_process_fields(block : Bytes, maximum : Int32) -> Array[String]? {
  let fields = []
  let mut start = 0
  for index = 0; index < block.length(); index = index + 1 {
    if block[index] == (0 : Byte) {
      if fields.length() >= maximum {
        return None
      }
      let field = @utf8.decode(block[start:index]) catch { _ => return None }
      fields.push(field)
      start = index + 1
    }
  }
  if start != block.length() {
    None
  } else {
    Some(fields)
  }
}

///|
/// Decode only the private argument/environment transport into the same
/// original Holder. Invalid transport is a known pre-operation refusal, not
/// Unknown and not authority. Environment fields alternate name then value.
pub fn prepare_installed_arena_process_child_bytes_reply(
  host : @arena.InstalledArenaHost,
  domain : @arena.InstalledArenaDomain,
  process : InstalledArenaProcess,
  executable : String,
  arguments : Bytes,
  environment : Bytes,
) -> InstalledArenaProcessReply {
  let result = match require_process_current(host, domain, process) {
    Err(issue) => Err(issue)
    Ok(_) =>
      match
        (
          decode_process_fields(arguments, 255),
          decode_process_fields(environment, 8),
        ) {
        (Some(arguments), Some(fields)) if fields.length() % 2 == 0 => {
          let environment = []
          for index = 0; index < fields.length(); index = index + 2 {
            environment.push((fields[index], fields[index + 1]))
          }
          prepare_process_child(
            host, domain, process, executable, arguments, environment,
          )
        }
        _ => Err(@bootstrap_worker.Process(@executor.InvalidConfiguration))
      }
  }
  {
    host: process.domain.worker_original_host(),
    domain: process.domain,
    process: Some(process),
    operation: 10,
    issue: match result {
      Ok(_) => None
      Err(issue) => Some(issue)
    },
    descriptors: None,
    backing_descriptor: -1,
    stop_observation: 0,
    stop_request_observation: 0,
  }
}
