///|
/// The existing accepted client_requests row. Frame is the physical owner's
/// nominal complete row; the bounded projection coordinates belong to it.
pub(all) struct ClientStatusRequestOriginal[Frame] {
  frame : Frame
  run_id : String
  revision : Int64
  key : String?
}

///|
priv struct ClientStatusRequestUpdate[Frame] {
  frame : Frame
  change : ClientStatusRequestStateWrite
  wire : String
}

///|
/// Observe the original request Journal layout. The Common observation codec
/// selects its public revision. The adapter compares the original complete
/// row, allowing only these two status columns to change on acknowledgement.
pub async fn[Selection, Frame, Evidence, Attempt, Cause] client_status_request_run(
  selection : Selection,
  journal : ClientStatusJournalPort[
    Selection,
    ClientStatusRequestOriginal[Frame],
    Evidence,
    ClientStatusRequestStateWrite,
    Attempt,
    Cause,
  ],
  observer : ClientStatusObservationPort[
    Selection,
    ClientStatusRequestOriginal[Frame],
    Evidence,
    Cause,
  ],
  clock : ClientStatusClock[Cause],
  same_frame : (Frame, Frame, ClientStatusRequestStateWrite?) -> Result[
    Bool,
    ClientStatusIssue[Cause],
  ],
) -> Result[String, ClientStatusIssue[Cause]] {
  let storage : ClientStatusStorage[
    ClientStatusRequestOriginal[Frame],
    Evidence,
    ClientStatusRequestUpdate[Frame],
    ClientStatusRequestStateWrite,
    Cause,
  ] = {
    prepare: (before, current, observed) => {
      match same_frame(before.original.frame, current.original.frame, None) {
        Err(issue) => return Err(issue)
        Ok(false) => return Err(StatusObservationChanged)
        Ok(true) => ()
      }
      let previous = current.original
      let candidate = @publication.prepare_run_state_observation(
          observed.value,
          previous.run_id,
          previous.revision,
          65536,
          8192,
          64,
        )
        .bind(observation => {
          observation
          .next_revision(previous.key, previous.revision)
          .bind(revision => {
            observation
            .wire(revision)
            .map(wire => (observation.key(), revision, wire))
          })
        })
        .map_err(issue => StatusStateFailure(Observation(issue)))
      match candidate {
        Err(issue) => Err(issue)
        Ok((key, _, wire)) if previous.key == Some(key) =>
          Ok(RetainStatus(wire))
        Ok((key, revision, wire)) => {
          let change : ClientStatusRequestStateWrite = { revision, key, }
          Ok(WriteStatus({ frame: previous.frame, change, wire, }, change))
        }
      }
    },
    confirm: (update, read, _) => {
      let successor = read.original
      if successor.key != Some(update.change.key) ||
        successor.revision != update.change.revision {
        return Err(StatusOriginalUnavailable)
      }
      same_frame(update.frame, successor.frame, Some(update.change)).bind(same => {
        if same {
          Ok(update.wire)
        } else {
          Err(StatusOriginalUnavailable)
        }
      })
    },
  }
  match
    @async.handle_cancellation(() => {
      run_client_status_operation(
        selection, journal, observer, clock, storage, false, 7,
      )
    }) {
    Some(result) => result
    None => Err(StatusCancelled)
  }
}
