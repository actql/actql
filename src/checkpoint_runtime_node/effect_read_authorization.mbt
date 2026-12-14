///|
pub(all) struct EffectReadAuthorizationPorts {
  refusal : (String) -> TargetReadHostValue
  create_gate : (TargetReadHostValue) -> TargetReadHostValue
  source_scope_cid : (TargetReadHostValue) -> String
  target_scope_cid : (TargetReadHostValue) -> String
  target_wire : (TargetReadHostValue) -> String
}

///|
extern "js" fn read_authorization_json(value : TargetReadHostValue) -> String = "value => JSON.stringify(value)"

///|
extern "js" fn read_authorization_freeze(
  value : TargetReadHostValue,
) -> TargetReadHostValue =
  #|value => {
  #|  const freeze = value => {
  #|    if (value !== null && typeof value === 'object') {
  #|      for (const child of Object.values(value)) freeze(child);
  #|      Object.freeze(value);
  #|    }
  #|    return value;
  #|  };
  #|  return freeze(value);
  #|}

///|
extern "js" fn read_authorization_copy_array(
  values : TargetReadHostValue,
) -> TargetReadHostValue = "values => [...values]"

///|
extern "js" fn TargetReadHostValue::number_value(self : Self) -> Double = "value => value"

///|
extern "js" fn read_authorization_milliseconds(
  value : TargetReadHostValue,
) -> Double = "value => Date.parse(value)"

///|
extern "js" fn read_authorization_time(value : Double) -> TargetReadHostValue = "value => new Date(value).toISOString()"

///|
extern "js" fn read_authorization_gate_options(
  owner : TargetReadHostValue,
  configuration : TargetReadHostValue,
  reviewers : TargetReadHostValue,
  describe : (TargetReadHostValue) -> @js_async.Promise[TargetReadHostValue],
) -> TargetReadHostValue =
  #|(owner, configuration, answeringAuthorities, describe) => ({
  #|  accountConstruction: owner.accountConstruction, accountConfiguration: configuration.accountConfiguration,
  #|  context: configuration.context, ...owner.decisionOptions, decide: owner.decide, answeringAuthorities,
  #|  deferral: {journal: owner.journalPort, authorities: owner.authorities, binding: owner.binding, describe}})

///|
extern "js" fn read_authorization_options(
  options : TargetReadHostValue,
  scope_cid : String,
) -> TargetReadHostValue = "(options, subjectCid) => ({...options, subjectCid})"

///|
extern "js" fn read_authorization_gate(
  scope_cid : String,
  read : TargetReadHostValue,
  authorize : (TargetReadHostValue) -> TargetReadHostValue,
  resume_read : (TargetReadHostValue) -> TargetReadHostValue,
  current : (TargetReadHostValue) -> TargetReadHostValue,
  include_target : Bool,
) -> TargetReadHostValue =
  #|(scopeCid, read, authorize, resume, current, target) => Object.freeze({
  #|  scopeCid, ...(target ? {configurationCid: read.configurationCid} : {}), contextCid: read.contextCid,
  #|  assertCurrent: () => read.assertConfigurationCurrent(), authorize, resume,
  #|  ...(target ? {current, cleanup: () => read.cleanup(), cleanupPending: () => read.cleanupPending()} : {}),
  #|  close: () => read.close(),
  #|})

///|
fn EffectReadAuthorizationPorts::fail(
  self : Self,
  code : String,
) -> TargetReadHostFailure {
  TargetReadFailed((self.refusal)(code))
}

///|
fn read_checkpoint_identifier(value : TargetReadHostValue) -> Bool {
  guard value.string() else { return false }
  let id = value.text()
  id.length() > 0 &&
  id.length() <= 128 &&
  id
  .iter()
  .all(c => {
    (c >= 'A' && c <= 'Z') ||
    (c >= 'a' && c <= 'z') ||
    (c >= '0' && c <= '9') ||
    c == '.' ||
    c == '_' ||
    c == ':' ||
    c == '-'
  })
}

///|
priv struct EffectReadCheckpoint {
  source : Bool
  owner : TargetReadHostValue
  input : TargetReadHostValue
  current_gate : TargetReadHostValue
  occurrence : TargetReadHostValue
  scope : TargetReadHostValue
  scope_cid : String
  run_id : TargetReadHostValue
  definition : TargetReadHostValue
  unit_id : TargetReadHostValue
  results : TargetReadHostValue
  invalid : String
  ports : EffectReadAuthorizationPorts
}

///|
async fn EffectReadCheckpoint::describe(
  self : Self,
  view : TargetReadHostValue,
) -> TargetReadHostValue {
  guard view.field("boundary").text() == "acquisition" &&
    view.field("subject").field("subject_cid").text() == self.scope_cid else {
    raise self.ports.fail(
      if self.source {
        "InvalidComputationSourceCheckpointBoundary"
      } else {
        "InvalidEffectTargetCheckpointBoundary"
      },
    )
  }
  let source_checkpoint = if self.source {
    guard @checkpoint.effect_source_read_checkpoint_id(
        self.run_id.text(),
        self.scope_cid,
      )
      is Some(id) else {
      raise self.ports.fail(self.invalid)
    }
    id
  } else {
    ""
  }
  ignore(target_read_await(() => self.input.field("beforeDefer").call([])))
  let wire = target_read_await(() => self.input.field("continuation").call([]))
  guard wire.string() else { raise self.ports.fail(self.invalid) }
  let review = source_read_object([
    ("scope", self.scope),
    ("configuration_cid", self.current_gate.field("configurationCid")),
    ("context_cid", self.current_gate.field("contextCid")),
  ])
  let review_wire = target_read_attempt(() => {
    if self.source {
      read_authorization_json(review)
    } else {
      (self.ports.target_wire)(review)
    }
  })
  guard source_read_byte_count(review_wire).to_double() <=
    self.owner.field("maxReviewBytes").number_value() else {
    raise self.ports.fail("CheckpointReviewTooLarge")
  }
  let refs = target_read_await(() => {
    self.owner
    .field("hold")
    .call([self.run_id, self.definition, target_read_string(review_wire), wire])
  }).values()
  let created = target_read_attempt(() => self.owner.field("now").call([])).number_value()
  let expires = created + self.owner.field("checkpointTtlMs").number_value()
  let valid_until = self.owner.field("runValidUntil")
  let expires = if valid_until.missing() {
    expires
  } else {
    let cutoff = read_authorization_milliseconds(valid_until) - 1.0
    if cutoff.is_nan() {
      cutoff
    } else {
      expires.min(cutoff)
    }
  }
  guard !expires.is_nan() && !expires.is_inf() && expires > created else {
    raise self.ports.fail("RequestedEffectStopLifetimeUnavailable")
  }
  let checkpoint = if self.source {
    source_checkpoint
  } else {
    @checkpoint.effect_target_read_checkpoint_id(
      self.run_id.text(),
      self.occurrence.field("index").index(),
    )
  }
  let resource = if self.source {
    self.occurrence.field("checkedSource").field("sourceRef").text()
  } else {
    "Effect target " +
    self.occurrence.field("readTuple").field("resource").text()
  }
  let subject = source_read_object([
    ("kind", target_read_string("run_unit")),
    ("run_id", self.run_id),
    ("unit_id", self.unit_id),
    ("continuation", target_read_string("resume_unit")),
  ])
  let artifact = source_read_object([
    ("artifact_type", target_read_string("read_scope")),
    ("artifact_cid", target_read_string(self.scope_cid)),
  ])
  let body = source_read_object([
    ("checkpoint_id", target_read_string(checkpoint)),
    ("run_id", self.run_id),
    ("run_definition_cid", self.definition),
    ("continuation_state_cid", refs[1]),
    ("subject", subject),
    ("kind", target_read_string("read_access")),
    ("required_artifact", artifact),
    ("review_projection_cid", refs[0]),
    (
      "human_summary",
      target_read_string("Read " + resource + " for Run " + self.run_id.text()),
    ),
    ("created_at", read_authorization_time(created)),
    ("expires_at", read_authorization_time(expires)),
  ])
  let results = if self.source {
    self.results
  } else {
    read_authorization_copy_array(self.results)
  }
  source_read_object([
    ("priorStatus", target_read_string("running")),
    ("declaredResults", results),
    ("body", body),
  ])
}

///|
async fn open_read_authorization(
  source : Bool,
  owner : TargetReadHostValue,
  input : TargetReadHostValue,
  ports : EffectReadAuthorizationPorts,
) -> TargetReadHostValue {
  let invalid = if source {
    "InvalidComputationSourceContinuation"
  } else {
    "InvalidEffectTargetContinuation"
  }
  let occurrence = input.field(if source { "occurrence" } else { "target" })
  let run_id = input.field("runId")
  let unit_id = input.field("unitId")
  let definition = input.field("runDefinitionCid")
  let results = input.field("declaredResults")
  guard read_checkpoint_identifier(run_id) &&
    read_checkpoint_identifier(unit_id) &&
    definition.string() &&
    input.field("continuation").callable() &&
    input.field("beforeDefer").callable() &&
    results.array() else {
    raise ports.fail(invalid)
  }
  let (occurrence, configuration, current_gate, results) = if source {
    for coordinate in ["stage", "input", "task"] {
      let value = occurrence.field(coordinate)
      guard value.safe_integer() && value.number_value() >= 0 else {
        raise ports.fail(invalid)
      }
    }
    let occurrence = target_read_attempt(() => {
      target_read_parse(read_authorization_json(occurrence))
    })
    let source_ref = occurrence.field("checkedSource").field("sourceRef")
    let installed = owner.field("installedSources").values()
    let selected = if owner.field("sources").missing() {
      if installed.length() == 0 {
        None
      } else {
        Some(installed[0])
      }
    } else {
      let mut chosen = None
      for candidate in installed {
        if candidate
          .field("configuration")
          .field("sourceRef")
          .identical(source_ref) {
          chosen = Some(candidate)
          break
        }
      }
      chosen
    }
    guard selected is Some(options) else {
      raise ports.fail("HeldAcquisitionChanged")
    }
    let installed_ref = options.field("configuration").field("sourceRef")
    guard installed_ref.missing() || installed_ref.identical(source_ref) else {
      raise ports.fail("HeldAcquisitionChanged")
    }
    (
      occurrence,
      options.field("configuration"),
      options.field("gate"),
      source_read_this_object(read_authorization_copy_array(results)),
    )
  } else {
    let index = occurrence.field("index").index()
    let bindings = occurrence.field("physicalBindings")
    guard input.field("inventoryCid").string() &&
      index >= 0 &&
      index < 1000 &&
      occurrence.field("readTuple").field("operation").text() == "read" &&
      bindings.array() &&
      bindings.length() != 0 else {
      raise ports.fail(invalid)
    }
    let occurrence = target_read_attempt(() => {
      target_read_parse((ports.target_wire)(occurrence))
    })
    (
      occurrence,
      owner.field("authorization"),
      owner.field("currentGate"),
      results,
    )
  }
  let scope = source_read_object([
    (
      "version",
      target_read_string(
        if source {
          "actql-effect-source-read-scope/0.1"
        } else {
          "actql-effect-target-read-scope/0.1"
        },
      ),
    ),
    ("run_definition_cid", definition),
    ("unit_id", unit_id),
    ("authority_scope_cid", owner.field("authorityScopeCid")),
    ("principal_id", owner.field("ownerPrincipal")),
  ])
  if source {
    source_read_field(scope, "occurrence", occurrence)
  } else {
    source_read_field(scope, "inventory_cid", input.field("inventoryCid"))
    source_read_field(scope, "target", occurrence)
  }
  ignore(target_read_attempt(() => read_authorization_freeze(scope)))
  let scope_cid = target_read_attempt(() => {
    if source {
      (ports.source_scope_cid)(scope)
    } else {
      (ports.target_scope_cid)(scope)
    }
  })
  let checkpoint : EffectReadCheckpoint = {
    source,
    owner,
    input,
    current_gate,
    occurrence,
    scope,
    scope_cid,
    run_id,
    definition,
    unit_id,
    results,
    invalid,
    ports,
  }
  let reviewers = owner.field("answeringAuthorities")
  let reviewers = if reviewers.nullish() {
    let authorities = owner.field("authorities").values()
    source_read_values(
      FixedArray::makei(authorities.length(), index => {
        authorities[index].field("reviewerId")
      }),
    )
  } else {
    reviewers
  }
  let read = target_read_await(() => {
    (ports.create_gate)(
      read_authorization_gate_options(owner, configuration, reviewers, view => {
        target_read_async(() => checkpoint.describe(view))
      }),
    )
  })
  guard read
    .field("configurationCid")
    .identical(current_gate.field("configurationCid")) &&
    read.field("contextCid").identical(current_gate.field("contextCid")) else {
    ignore(target_read_attempt(() => read.invoke("close", [])))
    raise ports.fail(
      if source {
        "SourceCheckpointConfigurationChanged"
      } else {
        "EffectTargetCheckpointConfigurationChanged"
      },
    )
  }
  let tuple = occurrence.field("readTuple")
  let acquire = (
    receiver : TargetReadHostValue,
    action : String,
    opts : TargetReadHostValue,
  ) => {
    target_read_sync(() => {
      target_read_attempt(() => {
        receiver.invoke(action, [
          target_read_string("acquisition"),
          tuple,
          read_authorization_options(opts, scope_cid),
        ])
      })
    })
  }
  read_authorization_gate(
    scope_cid,
    read,
    opts => acquire(read, "authorize", opts),
    opts => acquire(read, "resume", opts),
    opts => acquire(current_gate, "authorize", opts),
    !source,
  )
}

///|
#export_name("openEffectReadAuthorization")
pub fn open_effect_read_authorization(
  source : Bool,
  owner : TargetReadHostValue,
  input : TargetReadHostValue,
  ports : EffectReadAuthorizationPorts,
) -> @js_async.Promise[TargetReadHostValue] {
  target_read_async(() => open_read_authorization(source, owner, input, ports))
}
