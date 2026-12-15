///|
#external
priv type NodeSubjectUnits

///|
extern "js" fn subject_units(value : Int32) -> NodeSubjectUnits = "BigInt"

///|
extern "js" fn NodeSubjectUnits::add(self : Self, units : Self) -> Self = "(self, units) => self + units"

///|
extern "js" fn subject_text_units(
  value : NodeRunRequestValue,
) -> NodeSubjectUnits = "value => BigInt(value.length)"

///|
extern "js" fn subject_scale(
  units : NodeSubjectUnits,
  factor : Int32,
) -> NodeSubjectUnits =
  #|(units, factor) => units * BigInt(factor)

///|
extern "js" fn visit_subject_values(
  values : NodeRunRequestValue,
  visit : (NodeRunRequestValue) -> Unit,
) -> Unit = "(values, visit) => { for (const value of values) visit(value); }"

///|
extern "js" fn subject_text_less(
  left : NodeRunRequestValue,
  right : NodeRunRequestValue,
) -> Bool = "(left, right) => left < right"

///|
extern "js" fn subject_text(value : NodeRunRequestValue) -> String = "value => value"

///|
extern "js" fn subject_pair(
  provider : NodeRunRequestValue,
  task : NodeRunRequestValue,
) -> NodeRunRequestValue = "(provider, task) => [provider, task]"

///|
extern "js" fn subject_array(
  items : FixedArray[NodeRunRequestValue],
) -> NodeRunRequestValue = "items => items"

///|
extern "js" fn standard_account_subjects(
  connection : String,
  configured : NodeRunRequestValue,
  models : FixedArray[NodeRunRequestValue],
  realization : String,
) -> NodeRunRequestValue =
  #|(controlConnection, configuredConnections, modelTasks, realization) =>
  #|  Object.freeze({controlConnection, configuredConnections, modelTasks, requestTarget: [controlConnection, realization]})

///|
extern "js" fn subject_frame_record(
  frame : NodeRunRequestValue,
  units : NodeSubjectUnits,
  slots : NodeSubjectUnits,
  depth : NodeSubjectUnits,
) -> Unit = "(frame, units, slots, depth) => { frame.record(units, slots, depth); }"

///|
extern "js" fn subject_frame_finish(
  frame : NodeRunRequestValue,
  success : Bool,
) -> Unit =
  #|(frame, success) => { frame.finish(success); }

///|
extern "js" fn subject_frame_failure(
  frame : NodeRunRequestValue,
  cause : @node_journal.HostError,
) -> Unit = "(frame, cause) => { frame.failure(cause); }"

///|
extern "js" fn subject_start(
  work : () -> NodeRunRequestPromise,
) -> NodeRunRequestPromise = "async work => work()"

///|
extern "js" fn subject_catch(
  pending : NodeRunRequestPromise,
  failed : (@node_journal.HostError) -> NodeRunRequestValue,
) -> NodeRunRequestPromise = "(pending, failed) => pending.catch(failed)"

///|
pub(all) struct NodeStandardAccountSubjectPorts {
  begin : () -> NodeRunRequestValue
  checkpoint_connections : () -> NodeRunRequestValue
  model_tasks : () -> NodeRunRequestValue
  validated_accesses : (NodeRunRequestValue) -> NodeRunRequestValue
  control_connection : () -> String
}

///|
fn visit_host_subject_connections(
  project : NodeRunRequestValue,
  inventory : NodeRunRequestValue,
  profile : NodeRunRequestValue,
  validated_accesses : (NodeRunRequestValue) -> NodeRunRequestValue,
  validate : Bool,
  visit : (NodeRunRequestValue) -> Unit,
) -> Unit {
  let connection = item => visit(host_journal_field(item, "connection"))
  if !node_run_request_missing(project) {
    visit_subject_values(project, connection)
    return
  }
  if !node_run_request_missing(inventory) {
    visit_subject_values(inventory, visit)
    return
  }
  if node_run_request_missing(profile) {
    return
  }
  let add = source => {
    if validate {
      visit_subject_values(validated_accesses(source), connection)
    } else {
      let accesses = host_journal_field(source, "sourceReadAccesses")
      if node_run_request_missing(accesses) {
        connection(host_journal_field(source, "sourceAccess"))
      } else {
        visit_subject_values(accesses, connection)
      }
    }
  }
  let sources = host_journal_field(profile, "sources")
  if node_run_request_missing(sources) {
    add(profile)
  } else {
    visit_subject_values(sources, add)
  }
}

///|
fn build_host_standard_account_subjects(
  realization : String,
  project : NodeRunRequestValue,
  profile : NodeRunRequestValue,
  frame : NodeRunRequestValue,
  ports : NodeStandardAccountSubjectPorts,
) -> NodeRunRequestValue {
  let inventory = if node_run_request_missing(project) {
    (ports.checkpoint_connections)()
  } else {
    canonical_host_undefined()
  }
  let models = (ports.model_tasks)()
  if !node_run_request_missing(frame) {
    let mut units = subject_units(512)
    let mut connections = subject_units(0)
    visit_host_subject_connections(
      project,
      inventory,
      profile,
      ports.validated_accesses,
      false,
      connection => {
        units = units.add(subject_text_units(connection))
        connections = connections.add(subject_units(1))
      },
    )
    let mut task_count = 0
    visit_subject_values(models, task => {
      units = units.add(
        subject_text_units(host_journal_field(task, "providerId")),
      )
      units = units.add(subject_text_units(host_journal_field(task, "taskCid")))
      task_count += 1
    })
    let slots = subject_units(64).add(
      subject_scale(subject_units(task_count).add(connections), 16),
    )
    subject_frame_record(frame, units, slots, subject_units(4))
  }
  let configured = if node_run_request_missing(inventory) {
    let seen : Set[String] = Set([])
    let connections = []
    let mut missing_connection = false
    visit_host_subject_connections(
      project,
      inventory,
      profile,
      ports.validated_accesses,
      true,
      connection => {
        if node_run_request_missing(connection) {
          missing_connection = true
        } else {
          let key = subject_text(connection)
          if !seen.contains(key) {
            seen.insert(key)
            connections.push(connection)
          }
        }
      },
    )
    connections.sort_by((left, right) => {
      if subject_text_less(left, right) {
        -1
      } else if subject_text_less(right, left) {
        1
      } else {
        0
      }
    })
    if missing_connection {
      connections.push(canonical_host_undefined())
    }
    subject_array(FixedArray::from_array(connections))
  } else {
    inventory
  }
  let model_pairs = []
  visit_subject_values(models, task => {
    model_pairs.push(
      (
        host_journal_field(task, "providerId"),
        host_journal_field(task, "taskCid"),
      ),
    )
  })
  model_pairs.sort_by((left, right) => {
    if subject_text_less(left.0, right.0) {
      -1
    } else if subject_text_less(right.0, left.0) {
      1
    } else if subject_text_less(left.1, right.1) {
      -1
    } else if subject_text_less(right.1, left.1) {
      1
    } else {
      0
    }
  })
  standard_account_subjects(
    (ports.control_connection)(),
    configured,
    FixedArray::from_array(
      model_pairs.map(pair => subject_pair(pair.0, pair.1)),
    ),
    realization,
  )
}

///|
#export_name("clientNodeWithStandardAccountSubjects")
pub fn client_node_with_standard_account_subjects(
  realization : String,
  project : NodeRunRequestValue,
  profile : NodeRunRequestValue,
  ports : NodeStandardAccountSubjectPorts,
  open : (NodeRunRequestValue) -> NodeRunRequestPromise,
) -> NodeRunRequestPromise {
  subject_start(() => {
    let frame = (ports.begin)()
    let failed = cause => {
      if !node_run_request_missing(frame) {
        subject_frame_failure(frame, cause)
        subject_frame_finish(frame, false)
      }
      @node_journal.abort_write(cause)
      canonical_host_undefined()
    }
    match
      @node_journal.attempt(() => {
        let selected = build_host_standard_account_subjects(
          realization, project, profile, frame, ports,
        )
        host_initialization_then(
          host_initialization_promise_value(open(selected)),
          result => {
            if !node_run_request_missing(frame) {
              ignore(
                host_journal_call(host_journal_field(frame, "hold"), frame),
              )
              subject_frame_finish(frame, true)
            }
            result
          },
        )
      }) {
      Ok(pending) => subject_catch(pending, failed)
      Err(cause) => host_initialization_result(failed(cause))
    }
  })
}
