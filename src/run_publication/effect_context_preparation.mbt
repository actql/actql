///|
priv struct EffectContextInputs {
  snapshots : Array[CapturedResultSnapshot]
  sources : Array[CapturedEffectSourceArtifact]
  local_sources : Array[CapturedLocalEffectSourceEvidence]
  dependencies : CapturedEffectDependencyInventory
  advances : Array[PendingSourceStateAdvance]
  authoring : RunEvidenceValue
  models : Array[RunEvidenceValue]
  content_generations : Array[BoundContentGeneration]
  preview : EffectPreviewIdentity?
  plans : Array[(String, @json.CanonicalValue)]
}

///|
priv enum EffectContextPhase {
  CollectIds(Int32)
  SortIds(@sort.Sort)
  Root
  Field(Int32)
  Key(@json.CanonicalMaterial)
  Value(@json.CanonicalMaterial)
  Text(@json.CanonicalMaterial)
  SectionStart(Int32)
  SectionNext(Int32, Int32)
  SectionValue(Int32, Int32)
  ArrayStart(Int32, Int32)
  ArrayNext(Int32, Int32, Int32)
  DependencyEntry(Int32)
  DependencyField(Int32, Int32)
  DependencyValue(Int32, Int32)
  ContentField(Int32, Int32)
  ContentValue(Int32, Int32)
  Hash(@json.CanonicalEmit)
  Done
}

///|
/// Private preparation inside the existing issuer. Borrowed admitted evidence
/// remains with its original owner; cancellation retires only this child.
priv struct EffectContextPreparation {
  mut inputs : EffectContextInputs?
  max_wire_bytes : Int32
  max_nodes : Int32
  max_depth : Int32
  max_workspace : Int32
  ids : Array[Array[String]]
  mut sorted : @sort.Sort?
  mut material : @json.CanonicalMaterial?
  mut writer : @encode.Writer?
  mut value : @json.CanonicalValue?
  mut phase : EffectContextPhase
  mut continuation : EffectContextPhase?
  mut live : Int32
  mut peak : Int32
  mut closed : Bool
}

///|
fn start_effect_context_preparation(
  snapshots : Array[CapturedResultSnapshot],
  sources : Array[CapturedEffectSourceArtifact],
  local_sources : Array[CapturedLocalEffectSourceEvidence],
  dependencies : CapturedEffectDependencyInventory,
  advances : Array[PendingSourceStateAdvance],
  authoring : RunEvidenceValue,
  models : Array[RunEvidenceValue],
  preview : EffectPreviewIdentity?,
  plans : Array[(String, @json.CanonicalValue)],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_workspace : Int32,
  content_generations~ : Array[BoundContentGeneration] = [],
) -> Result[EffectContextPreparation, CapturedRunIssuanceIssue] {
  if max_workspace < 12 {
    return Err(CaptureIssuanceEncoding)
  }
  let material = @json.start_material(max_wire_bytes, max_nodes, max_depth) catch {
    _ => return Err(CaptureIssuanceEncoding)
  }
  Ok({
    inputs: Some({
      snapshots,
      sources,
      local_sources,
      dependencies,
      advances,
      authoring,
      models,
      content_generations,
      preview,
      plans,
    }),
    max_wire_bytes,
    max_nodes,
    max_depth,
    max_workspace,
    ids: [],
    sorted: None,
    material: Some(material),
    writer: None,
    value: None,
    phase: CollectIds(0),
    continuation: None,
    live: 12,
    peak: 12,
    closed: false,
  })
}

///|
fn EffectContextPreparation::reserve(
  self : EffectContextPreparation,
  count : Int32,
) -> Unit raise @encode.EncodeFailure {
  if count < 0 || count > self.max_workspace - self.live {
    raise @encode.OutputLimit
  }
  self.live += count
  self.peak = Int32::max(self.peak, self.live)
}

///|
fn EffectContextPreparation::key(
  self : EffectContextPreparation,
  name : String,
  next : EffectContextPhase,
) -> Unit raise @encode.EncodeFailure {
  self.reserve(1)
  self.continuation = Some(next)
  let material = self.material.unwrap()
  @json.material_key(material, name)
  self.phase = Key(material)
}

///|
fn EffectContextPreparation::emit(
  self : EffectContextPreparation,
  value : @json.CanonicalValue,
  next : EffectContextPhase,
) -> Unit raise @encode.EncodeFailure {
  self.reserve(1)
  self.continuation = Some(next)
  let material = self.material.unwrap()
  @json.material_value(material, value)
  self.phase = Value(material)
}

///|
fn EffectContextPreparation::text(
  self : EffectContextPreparation,
  value : String,
  next : EffectContextPhase,
) -> Unit raise @encode.EncodeFailure {
  self.reserve(1)
  self.continuation = Some(next)
  let material = self.material.unwrap()
  @json.material_text(material, value)
  self.phase = Text(material)
}

///|
fn effect_context_field(index : Int32) -> String {
  match index {
    0 => "authoring_context"
    1 => "effect_dependency_inventory"
    2 => "effect_plan_logical_cids"
    3 => "effect_plans"
    4 => "effect_source_artifacts"
    5 => "effect_source_holding_cids"
    6 => "effect_source_local_inventory"
    7 => "effects"
    8 => "model_invocation_evidence"
    9 => "model_invocation_evidence_cids"
    10 => "pending_source_state_advances"
    11 => "result_artifacts"
    12 => "result_fields"
    13 => "result_payloads"
    16 => "content_generations"
    _ => "version"
  }
}

///|
fn EffectContextPreparation::step(
  self : EffectContextPreparation,
) -> Unit raise @encode.EncodeFailure {
  let inputs = self.inputs.unwrap()
  match self.phase {
    CollectIds(index) => {
      let count = inputs.preview
        .map(p => p.member_effect_ids.length())
        .unwrap_or(0)
      if index == count {
        guard @sort.prepare_deferred(self.ids, self.ids.length() * 2)
          is Ok(sort) else {
          raise @encode.OutputLimit
        }
        self.sorted = Some(sort)
        self.phase = SortIds(sort)
      } else {
        // Singleton tuple, its component, and two deferred-sort indices.
        self.reserve(4)
        self.ids.push([inputs.preview.unwrap().member_effect_ids[index]])
        self.phase = CollectIds(index + 1)
      }
    }
    SortIds(sort) =>
      match @sort.advance(sort, 1) {
        Ok(@sort.Continue(..)) => ()
        Ok(@sort.Complete(..)) => self.phase = Root
        Err(_) => raise @encode.OutputLimit
      }
    Root => {
      @json.material_begin_object(self.material.unwrap())
      self.phase = Field(0)
    }
    Field(index) =>
      if index == 15 {
        let material = self.material.unwrap()
        @json.material_end_object(material)
        let (value, _) = @json.finish_material(material)
        self.material = None
        self.value = Some(value)
        let writer = @encode.hashing_writer(
          self.max_wire_bytes,
          self.max_nodes,
          self.max_depth,
        )
        self.writer = Some(writer)
        self.reserve(1)
        self.phase = Hash(@json.start_emit(value, writer))
      } else {
        self.key(effect_context_field(index), SectionStart(index))
      }
    Key(cursor) =>
      if @json.advance_material(cursor) {
        self.live -= 1
        self.phase = self.continuation.unwrap()
        self.continuation = None
      }
    Text(cursor) =>
      if @json.advance_material(cursor) {
        self.live -= 1
        self.phase = self.continuation.unwrap()
        self.continuation = None
      }
    Value(cursor) => {
      let before = @json.material_pending_frames(cursor)
      // One canonical transition can grow its stack by at most one entry.
      self.reserve(1)
      let done = @json.advance_material(cursor)
      let after = @json.material_pending_frames(cursor)
      self.live += after - before - 1
      if done {
        self.phase = self.continuation.unwrap()
        self.continuation = None
      }
    }
    SectionStart(kind) =>
      match kind {
        0 =>
          self.emit(
            inputs.authoring.value,
            Field(if inputs.content_generations.is_empty() { 1 } else { 16 }),
          )
        1 => {
          // The inventory is the SAME admitted immutable DATA, not incoming
          // text. Preserve aggregate measurement while borrowing each value;
          // another parse of its canonical wire adds no identity obligation.
          @json.material_begin_array(self.material.unwrap())
          self.phase = DependencyEntry(0)
        }
        8 | 9 | 10 | 16 => self.phase = ArrayStart(kind, 0)
        14 => self.text("actql-run-effect-context/0.1", Field(15))
        _ => {
          @json.material_begin_object(self.material.unwrap())
          self.phase = SectionNext(kind, 0)
        }
      }
    SectionNext(kind, index) => {
      let count = match kind {
        2 | 7 => self.ids.length()
        3 => inputs.plans.length()
        4 | 5 => inputs.sources.length()
        6 => inputs.local_sources.length()
        _ => inputs.snapshots.length()
      }
      if index == count {
        @json.material_end_object(self.material.unwrap())
        self.phase = Field(kind + 1)
      } else {
        let name = match kind {
          2 | 7 =>
            self.ids[@sort.index_at(self.sorted.unwrap(), index).unwrap()][0]
          3 => inputs.plans[index].0
          4 | 5 => inputs.sources[index].effect_id
          6 => inputs.local_sources[index].effect_id
          _ => inputs.snapshots[index].name
        }
        if kind == 2 {
          let preview = inputs.preview.unwrap()
          let position = @sort.index_at(self.sorted.unwrap(), index).unwrap()
          if preview.member_effect_plan_cids[position] is None {
            self.phase = SectionNext(kind, index + 1)
            return
          }
        }
        self.key(name, SectionValue(kind, index))
      }
    }
    SectionValue(kind, index) => {
      let next = SectionNext(kind, index + 1)
      match kind {
        2 => {
          let position = @sort.index_at(self.sorted.unwrap(), index).unwrap()
          self.text(
            inputs.preview.unwrap().member_effect_plan_cids[position].unwrap(),
            next,
          )
        }
        3 => self.emit(inputs.plans[index].1, next)
        4 => self.emit(inputs.sources[index].artifact.value, next)
        5 => self.text(inputs.sources[index].holding_cid, next)
        6 => self.emit(inputs.local_sources[index].value, next)
        7 => {
          @json.material_begin_object(self.material.unwrap())
          @json.material_end_object(self.material.unwrap())
          self.phase = next
        }
        11 => self.emit(inputs.snapshots[index].artifact.value, next)
        12 => self.phase = ArrayStart(kind, index)
        13 => {
          guard captured_result_snapshot_reference(inputs.snapshots[index])
            is Some(reference) else {
            raise @encode.InvalidStructure
          }
          let payload = captured_result_payload_reference_value(reference) catch {
            @json.InvalidNumber
            | @json.InvalidUnicode(_)
            | @json.DuplicateKey(_)
            | @json.InputLimit => raise @encode.InvalidStructure
          }
          self.emit(payload, next)
        }
        _ => raise @encode.InvalidStructure
      }
    }
    ArrayStart(kind, snapshot) => {
      @json.material_begin_array(self.material.unwrap())
      self.phase = ArrayNext(kind, 0, snapshot)
    }
    ArrayNext(kind, index, snapshot) => {
      let count = match kind {
        8 | 9 => inputs.models.length()
        10 => inputs.advances.length()
        16 => inputs.content_generations.length()
        _ => inputs.snapshots[snapshot].fields.length()
      }
      if index == count {
        @json.material_end_array(self.material.unwrap())
        self.phase = if kind == 12 {
          SectionNext(kind, snapshot + 1)
        } else if kind == 16 {
          Field(1)
        } else {
          Field(kind + 1)
        }
      } else {
        let next = EffectContextPhase::ArrayNext(kind, index + 1, snapshot)
        match kind {
          8 => self.emit(inputs.models[index].value, next)
          9 => self.text(inputs.models[index].identity, next)
          10 => self.emit(inputs.advances[index].value, next)
          16 => {
            @json.material_begin_object(self.material.unwrap())
            self.phase = ContentField(index, 0)
          }
          _ => self.text(inputs.snapshots[snapshot].fields[index], next)
        }
      }
    }
    DependencyEntry(index) =>
      if index == inputs.dependencies.bodies.length() {
        @json.material_end_array(self.material.unwrap())
        self.phase = Field(2)
      } else {
        @json.material_begin_object(self.material.unwrap())
        self.phase = DependencyField(index, 0)
      }
    DependencyField(index, field) =>
      if field == 3 {
        @json.material_end_object(self.material.unwrap())
        self.phase = DependencyEntry(index + 1)
      } else {
        self.key(
          match field {
            0 => "body"
            1 => "cid"
            _ => "kind"
          },
          DependencyValue(index, field),
        )
      }
    DependencyValue(index, field) => {
      let body = inputs.dependencies.bodies[index]
      let next = DependencyField(index, field + 1)
      match field {
        0 => self.emit(body.value, next)
        1 => self.text(body.node.identity, next)
        _ => self.text(body.node.kind, next)
      }
    }
    ContentField(index, field) =>
      if field == 5 {
        @json.material_end_object(self.material.unwrap())
        self.phase = ArrayNext(16, index + 1, 0)
      } else {
        self.key(
          match field {
            0 => "content_evidence"
            1 => "content_generation"
            2 => "content_input_artifact"
            3 => "content_reference"
            _ => "invocation_template"
          },
          ContentValue(index, field),
        )
      }
    ContentValue(index, field) => {
      guard content_generation_capture_field(
          inputs.content_generations[index],
          field,
        )
        is Some(value) else {
        raise @encode.InvalidStructure
      }
      self.emit(value, ContentField(index, field + 1))
    }
    Hash(cursor) => {
      let writer = self.writer.unwrap()
      let before = @json.emit_pending_frames(cursor)
      self.reserve(1)
      let done = @json.advance_emit(cursor)
      self.live += @json.emit_pending_frames(cursor) - before - 1
      if done {
        let (digest, _, _) = @encode.finish_hash_usage(writer)
        self.writer = None
        guard @json.object_with_string_field(
            self.value.unwrap(),
            "effect_context_cid",
            "sha256:" + digest,
          )
          is Some(value) else {
          raise @encode.InvalidStructure
        }
        self.value = Some(value)
        self.phase = Done
      }
    }
    Done => ()
  }
}

///|
fn EffectContextPreparation::advance(
  self : EffectContextPreparation,
  quantum : Int32,
) -> Result[(Bool, Int32), CapturedRunIssuanceIssue] {
  if self.closed || quantum < 1 {
    return Err(CaptureIssuanceEncoding)
  }
  let mut used = 0
  while used < quantum && !(self.phase is Done) {
    self.step() catch {
      _ => {
        self.cancel()
        return Err(CaptureIssuanceEncoding)
      }
    }
    used += 1
  }
  Ok((self.phase is Done, used))
}

///|
fn EffectContextPreparation::finish(
  self : EffectContextPreparation,
) -> Result[@json.CanonicalValue, CapturedRunIssuanceIssue] {
  guard !self.closed && self.phase is Done && self.value is Some(value) else {
    return Err(CaptureIssuanceEncoding)
  }
  self.value = None
  self.cancel()
  Ok(value)
}

///|
fn EffectContextPreparation::cancel(self : EffectContextPreparation) -> Unit {
  if self.closed {
    return
  }
  self.closed = true
  match self.phase {
    Key(cursor) | Text(cursor) | Value(cursor) => @json.cancel_material(cursor)
    Hash(cursor) => @json.cancel_emit(cursor)
    _ => ()
  }
  if self.material is Some(material) {
    @json.cancel_material(material)
  }
  if self.writer is Some(writer) {
    @encode.cancel_writer(writer)
  }
  if self.sorted is Some(sort) {
    ignore(@sort.cleanup(sort))
  }
  if self.inputs is Some(inputs) {
    for snapshot in inputs.snapshots {
      if snapshot.replay is Some(replay) {
        (replay.close)()
      }
    }
  }
  self.inputs = None
  self.material = None
  self.writer = None
  self.sorted = None
  self.value = None
  self.continuation = None
  self.ids.clear()
  self.phase = Done
  self.live = 0
}
