///|
priv struct HolderRelease {
  request : @remote.DispatchRequest
  mut relay_pending : Bool
}

///|
/// Bookkeeping of the already authenticated Release. Each explicit delivery
/// gets an offer, including a repeat asking for the holder's observation.
fn remember_holder_release(
  holder : @remote.DispatchRequest,
  retained : Map[String, HolderRelease],
  request : @remote.DispatchRequest,
  max_tasks : Int32,
) -> HolderRelease? {
  guard holder_can_receive(holder, request) else { return None }
  let identity = @remote.dispatch_request_identity(request)
  if retained.get(identity) is Some(original) {
    original.relay_pending = true
    return Some(original)
  }
  guard max_tasks > 0 && retained.length() < max_tasks else { return None }
  let release = { request, relay_pending: true, }
  retained[identity] = release
  Some(release)
}

///|
fn relay_holder_release(
  identity : String,
  release : HolderRelease,
  send : (String) -> Bool,
) -> Bool {
  if release.relay_pending && send("release " + identity) {
    release.relay_pending = false
    report("release-relayed", [("request_cid", identity)])
  }
  !release.relay_pending
}

///|
/// A failed offer can advance a different, older frame. Retry the same
/// authenticated Release on the live holder's progress cadence before any
/// new Review tick. A relay leaves the original duty available to recovery.
fn relay_holder_progress(
  releases : Map[String, HolderRelease],
  send : (String) -> Bool,
) -> Unit {
  for identity, release in releases {
    if !relay_holder_release(identity, release, send) {
      return
    }
  }
  ignore(send("effect-review"))
}

///|
fn begin_ended_holder_release(
  journal : @journal.Journal,
  delegation : @resident.ResidentSiteDelegation,
  generation : Int32,
  request : @remote.DispatchRequest,
) -> Bool {
  match
    @resident_host.begin_resident_output_release(
      journal, delegation, generation, request,
    ) {
    Ok(_) => true
    Err(@resident_host.OutputUnavailable) =>
      match journal.require(request) {
        Ok(record) =>
          // The original failure Owner may already have confirmed cleanup
          // before its Release reached the ended holder. It has no successful
          // Output to begin releasing; the existing status ACK still owns
          // retirement of this same retained request duty.
          @remote.dispatch_record_state(record).0 is @remote.ExecutionFailed &&
          @remote.remote_runtime_record_released(record)
        Err(_) => false
      }
    Err(_) => false
  }
}

///|
/// Child exit alone cannot select release. Reuse the received typed requests,
/// actual scoped stop and current exclusive Slot before the existing Journal
/// Owner begins cleanup. Keep every request through its later status ACK.
fn begin_ended_holder_releases(
  original : EndedHolderResponsibility,
  environment : ControlEnvironment,
  slot : @slot.NativeExecutorSlot,
  delegation : @resident.ResidentSiteDelegation,
) -> Bool {
  if original.original.releases.is_empty() {
    return true
  }
  guard original.process_retirement is HolderProcessRetired &&
    slot.try_acquire() == Ok(true) &&
    slot.verify_current_hold() == Ok(()) else {
    return false
  }
  guard retry_control_replay_journal_cleanup(original.journal) else {
    return false
  }
  let journal = match
    open_control_replay_journal(environment, original.journal) {
    Some(value) => value
    None => return false
  }
  let mut begun = true
  for release in original.original.releases.values() {
    if !begin_ended_holder_release(
        journal,
        delegation,
        environment.site_generation,
        release.request,
      ) {
      begun = false
    }
  }
  let closed = retry_control_replay_journal_cleanup(original.journal)
  begun && closed
}

///|
/// Shared by a newly polled no-holder Release and the same request retained
/// before a live relay. Recovery and reporting use their existing Owners;
/// no relay, process exit or transport ACK substitutes for resource cleanup.
fn finish_stopped_control_release(
  matches : @argparse.Matches,
  environment : ControlEnvironment,
  request : @remote.DispatchRequest,
  delegation : @resident.ResidentSiteDelegation,
  recovery : Ref[StoppedReleaseRecovery?],
  close_failures : Ref[Int32],
  retained : Ref[ControlReplayJournalCustody?],
  client : @http.Client,
  observation_url : String,
  recover_now~ : Bool,
) -> Bool raise CommandStop {
  guard @resident.check_resident_dispatch_delegation(
      delegation,
      request,
      environment.site_generation,
    )
    is Ok(_) else {
    return false
  }
  guard retry_control_replay_journal_cleanup(retained) else { return false }
  let journal = match open_control_replay_journal(environment, retained) {
    Some(value) => value
    None => return false
  }
  let needs_recovery = match journal.require(request) {
    Ok(record) => {
      let codes = @remote.dispatch_record_state_codes(record)
      codes[0] == 3 &&
      (
        recovery.val is Some(_) ||
        codes[2] == 0 ||
        codes[2] == 1 ||
        codes[2] == 3
      )
    }
    _ => false
  }
  guard retry_control_replay_journal_cleanup(retained) else { return false }
  if recover_now && needs_recovery {
    if recover_stopped_release(
        matches, environment, request, recovery, close_failures,
      ) {
      report("release-recovered", [
        ("request_cid", @remote.dispatch_request_identity(request)),
      ])
    }
  }
  // The recovery may have committed through another Journal. Only a fresh
  // original durable view can report that new revision; never relax admission.
  guard retry_control_replay_journal_cleanup(retained) else { return false }
  let current = match open_control_replay_journal(environment, retained) {
    Some(value) => value
    None => return false
  }
  let acknowledged = match
    @client.acknowledge_status(current, client, observation_url, request) {
    Ok(value) => {
      report("release-observed", [
        ("request_cid", @remote.dispatch_request_identity(request)),
      ])
      value is Some(record) && @remote.remote_runtime_record_released(record)
    }
    Err(issue) => {
      report("release-failed", [("reason", client_code(issue))])
      false
    }
  }
  let closed = retry_control_replay_journal_cleanup(retained)
  acknowledged && closed
}

///|
/// This request map belongs to the same ended-holder carrier, including terminal
/// handoff. Only the actual same-request Released report ACK removes a duty.
fn finish_ended_holder_releases(
  original : EndedHolderResponsibility,
  matches : @argparse.Matches,
  environment : ControlEnvironment,
  delegation : @resident.ResidentSiteDelegation,
  recovery : Ref[StoppedReleaseRecovery?],
  close_failures : Ref[Int32],
  client : @http.Client,
  observation_url : String,
) -> Bool raise CommandStop {
  let identities = original.original.releases.keys().to_array()
  for identity in identities {
    guard original.original.releases.get(identity) is Some(release) else {
      continue
    }
    if finish_stopped_control_release(
        matches,
        environment,
        release.request,
        delegation,
        recovery,
        close_failures,
        original.journal,
        client,
        observation_url,
        recover_now=true,
      ) {
      ignore(original.original.releases.remove(identity))
    }
  }
  original.original.releases.is_empty()
}
