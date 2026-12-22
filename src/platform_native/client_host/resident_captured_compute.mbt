///|
async fn NativeClientSourceWork::execute_installed_captured_tasks(
  self : Self,
  entry : NativeLocalResidentSourceEntry,
  store : @publication_store.Store,
  physical : @resident.ResidentCooperativeCompute?,
  yield_turn : async () -> Bool noraise,
) -> Result[Unit, NativeLocalSourceTaskFailure] noraise {
  guard @local.installed_managed_capture_duckdb_plan_original(
      entry.managed,
      entry.prepared,
      entry.original.request,
    )
    is Some(plan) else {
    return Err(Progress(Configuration))
  }
  let run = self.owner.execution_graph()
  let graph = @strategy.captured_dag_graph(run)
  let setup = self.owner.configured_compute()
  let snapshots = native_local_carrier_snapshot_ports(
    Some(store),
    self.definition,
    @builtin.configured_local_module(@builtin.configured_host_modules(setup)),
    @host.prepared_client_has_graph_task_output(entry.prepared),
    @local.input_stage_relation_snapshot_tasks(entry.prepared),
  )
  let failure : Ref[NativeLocalSourceTaskFailure?] = Ref(None)
  let retain = (issue : NativeLocalSourceTaskFailure) => {
    if failure.val is None {
      failure.val = Some(issue)
    }
    @local.Fenced
  }
  let current = () => {
    match self.require_current() {
      Ok(_) => true
      Err(issue) => {
        retain(Progress(issue)) |> ignore
        false
      }
    }
  }
  let refuse = issue => retain(Progress(Work(issue)))
  let scope = @local.prepare_installed_captured_compute_scope(
    plan,
    setup,
    current,
    index => self.acquire_checked_slot(index).map_err(retain),
    (index, borrow) => {
      guard @strategy.graph_task_original_index(graph, index) is Some(task) else {
        return Err(refuse(Unavailable))
      }
      self.owner.prepare_mixed_task(task, physical, current, borrow, refuse)
    },
    index => {
      guard @strategy.graph_task_original_index(graph, index) is Some(task) else {
        return Err(refuse(Unavailable))
      }
      self.owner.observe_compute_completed(task).map_err(refuse)
    },
    carrier_storage=snapshots.map(ports => ports.0),
    cleanup_ready=snapshots.map(ports => ports.1),
  )
  let authorize : async (Int32) -> Result[Unit, Unit] noraise = _ => Ok(())
  let executed = match scope {
    Err(issue) => Err(issue)
    Ok(scope) =>
      @local.drive_scheduled_local_task_execution(
        scope,
        1024,
        authorize,
        () => @env.now().to_double(),
        yield_turn,
      )
      .map(value => value.0)
      .map_err(value => value.0)
  }
  match executed {
    Ok(outputs) => {
      self.captured_outputs = Some(outputs)
      Ok(())
    }
    Err(issue) => {
      self.captured_failure = Some(issue)
      Err(
        failure.val.unwrap_or(
          Progress(
            LocalExecution(@local.local_values_execution_failure_issue(issue)),
          ),
        ),
      )
    }
  }
}
