///|
/// The selected words and the corresponding entries of the admitted Context
/// or Facts, in their original order. No new program or execution identity.
pub struct ClientExplanationSummaryClause {
  kind : String
  text : String
  context_items : Array[Int32]
  step_ids : Array[String]
}

///|
pub enum ClientExplanationNarrativeItem {
  ContextItem(Int32)
  FactStep(Int32, String)
}

///|
fn explanation_summary_append_separator(
  text : ExplanationNarrativeText,
  index : Int32,
) -> Unit raise ClientExplanationNarrativeIssue {
  if index > 0 {
    text.say(", ", "、")
  }
}

///|
fn explanation_summary_sources(
  value : @canonical.CanonicalValue,
  text : ExplanationNarrativeText,
  indices : Array[Int32],
) -> Unit raise ClientExplanationNarrativeIssue {
  let seen : Map[String, Map[String, Unit]] = Map([])
  let mut count = 0
  visit_explanation_narrative_array(value, text.budget, (index, item) => {
    if explanation_narrative_string(item, "kind") == "source" {
      indices.push(index)
      let view = explanation_narrative_field(item, "source_view")
      let connector = explanation_narrative_string(view, "connector")
      let resource = explanation_narrative_string(view, "resource")
      let resources = match seen.get(connector) {
        Some(resources) => resources
        None => {
          let resources = Map([])
          seen[connector] = resources
          resources
        }
      }
      if !resources.contains(resource) {
        resources[resource] = ()
        explanation_summary_append_separator(text, count)
        if count == 0 {
          text.say("Read ", "")
        }
        text.quote(connector)
        text.say(".", " の ")
        text.quote(resource)
        count += 1
      }
    }
  })
  if count > 0 {
    text.say("", " を読む")
  }
}

///|
fn explanation_summary_target(
  target : String,
  text : ExplanationNarrativeText,
) -> Unit raise ClientExplanationNarrativeIssue {
  let prefix = "connector://"
  if target.length() <= 128 && target.has_prefix(prefix) {
    let part = target.unsafe_substring(
      start=prefix.length(),
      end=target.length(),
    )
    let pieces = part.split("/").to_array()
    if pieces.length() == 2 && !pieces[0].is_empty() && !pieces[1].is_empty() {
      match text.budget.language {
        English => {
          text.quote(pieces[1].to_owned())
          text.append(" in ")
          text.quote(pieces[0].to_owned())
        }
        Japanese => {
          text.quote(pieces[0].to_owned())
          text.append(" の ")
          text.quote(pieces[1].to_owned())
        }
      }
      return
    }
  }
  text.quote(target)
}

///|
fn explanation_summary_effects(
  item : @canonical.CanonicalValue,
  text : ExplanationNarrativeText,
) -> Unit raise ClientExplanationNarrativeIssue {
  text.say("Plan to ", "")
  visit_explanation_narrative_array(
    explanation_narrative_field(item, "members"),
    text.budget,
    (index, entry) => {
      if index > 0 {
        text.say(" and ", "、")
      }
      let declaration = explanation_narrative_field(entry, "declaration")
      let contract = explanation_narrative_field(declaration, "contract")
      match explanation_narrative_string(contract, "kind") {
        "mapping" => {
          let kind = explanation_narrative_string(declaration, "effect_kind")
          match kind {
            "create" => text.say("create records in ", "")
            "update" => text.say("update ", "")
            "delete" => text.say("delete records in ", "")
            "upsert" => text.say("upsert records in ", "")
            "store" => text.say("store data in ", "")
            _ => raise InvalidExplanation
          }
          explanation_summary_target(
            explanation_narrative_string(contract, "declared_target"),
            text,
          )
          match kind {
            "create" => text.say("", " にレコードを作成する")
            "update" => text.say("", " を更新する")
            "delete" => text.say("", " のレコードを削除する")
            "upsert" =>
              text.say("", " にレコードを作成または更新する")
            "store" => text.say("", " にデータを保存する")
            _ => raise InvalidExplanation
          }
        }
        "command" => {
          text.say("send command ", "コマンド ")
          text.quote(explanation_narrative_string(contract, "reference"))
          text.say("", " を送る")
        }
        _ => raise InvalidExplanation
      }
    },
  )
  text.say("", "計画")
}

///|
fn explanation_summary_sentence(
  clauses : Array[(String, String)],
  budget : ExplanationNarrativeBudget,
) -> String raise ClientExplanationNarrativeIssue {
  let sentence : ExplanationNarrativeText = { budget, out: StringBuilder(), }
  if clauses.is_empty() {
    sentence.say(
      "Describe the checked computation.", "確認済みの処理を説明する。",
    )
    return sentence.out.to_string()
  }
  for index, (kind, text) in clauses {
    let last = index == clauses.length() - 1
    match budget.language {
      English =>
        if index > 0 {
          if last {
            sentence.append(if index == 1 { " and " } else { ", and " })
          } else {
            sentence.append(", ")
          }
          // The first letter belongs to the fixed English verb, not its arguments.
          sentence.append(text.unsafe_substring(start=0, end=1).to_lower())
          sentence.append(text.unsafe_substring(start=1, end=text.length()))
        } else {
          sentence.append(text)
        }
      Japanese =>
        if last {
          sentence.append(text)
        } else {
          let (ending, conjunction) = match kind {
            "source" => ("読む", "読み")
            "join" => ("結合する", "結合し")
            "model_task" => ("問い合わせる", "問い合わせ")
            "filter" => ("絞り込む", "絞り込み")
            "result" => ("返す", "返し")
            _ => raise InvalidExplanation
          }
          if !text.has_suffix(ending) {
            raise InvalidExplanation
          }
          sentence.append(
            text.unsafe_substring(start=0, end=text.length() - ending.length()),
          )
          sentence.append(conjunction)
          sentence.append("、")
        }
    }
  }
  sentence.say(".", "。")
  sentence.out.to_string()
}

///|
fn write_explanation_summary_filter(
  text : ExplanationNarrativeText,
  example : String?,
) -> Unit raise ClientExplanationNarrativeIssue {
  if example is Some(address) {
    text.say("Filter on checks including ", "")
    text.append(address)
    text.say("", " などの条件で絞り込む")
  } else {
    text.say("Filter rows", "行を絞り込む")
  }
}

///|
fn explanation_summary_model_text(
  names : Array[String],
  budget : ExplanationNarrativeBudget,
) -> String raise ClientExplanationNarrativeIssue {
  let text : ExplanationNarrativeText = { budget, out: StringBuilder(), }
  text.say("Ask ", "")
  for index, name in names {
    explanation_summary_append_separator(text, index)
    text.quote(name)
  }
  text.say("", " に問い合わせる")
  text.out.to_string()
}

///|
// The complete paired presentation uses one budget with the existing
// individual descriptions. Preserve every original item and relevant Step.
fn explain_narrative_summary(
  context : @canonical.CanonicalValue?,
  facts : @canonical.CanonicalValue,
  filter_examples : Array[String?],
  budget : ExplanationNarrativeBudget,
) -> (
  String,
  Array[ClientExplanationSummaryClause],
  Array[ClientExplanationNarrativeItem],
) raise ClientExplanationNarrativeIssue {
  let items : Array[ClientExplanationNarrativeItem] = []
  let sources : Array[Int32] = []
  let models : Array[Int32] = []
  let model_names : Array[String] = []
  let model_steps : Map[String, Array[String]] = Map([])
  let unplaced_models : Array[String] = []
  let sentence : Array[(String, String)] = []
  let results : Array[Int32] = []
  let effects : Array[Int32] = []
  let joins : Array[String] = []
  let filters : Array[String] = []
  let read : ExplanationNarrativeText = { budget, out: StringBuilder(), }
  let output : ExplanationNarrativeText = { budget, out: StringBuilder(), }
  let effect : ExplanationNarrativeText = { budget, out: StringBuilder(), }
  let join : ExplanationNarrativeText = { budget, out: StringBuilder(), }
  let filter : ExplanationNarrativeText = { budget, out: StringBuilder(), }
  if context is Some(context) {
    let original_items = explanation_narrative_field(context, "items")
    explanation_summary_sources(original_items, read, sources)
    visit_explanation_narrative_array(original_items, budget, (index, item) => {
      items.push(ContextItem(index))
      match explanation_narrative_string(item, "kind") {
        "model_task" => {
          let name = explanation_narrative_string(item, "task_id")
          models.push(index)
          model_names.push(name)
          let producer = explanation_narrative_field(item, "producer")
          if explanation_narrative_string(producer, "state") == "projected" {
            let id = explanation_narrative_string(producer, "step_id")
            let names = model_steps.get_or_init(id, () => [])
            names.push(name)
          } else {
            unplaced_models.push(name)
          }
        }
        "result" => {
          if results.is_empty() {
            output.say("Return ", "")
          }
          explanation_summary_append_separator(output, results.length())
          output.quote(explanation_narrative_string(item, "name"))
          results.push(index)
        }
        "effect_set" => {
          if !effects.is_empty() {
            raise InvalidExplanation
          }
          explanation_summary_effects(item, effect)
          effects.push(index)
        }
        "source" => ()
        _ => raise InvalidExplanation
      }
    })
  }
  if !sources.is_empty() {
    sentence.push(("source", read.out.to_string()))
  }
  if !results.is_empty() {
    output.say("", " を結果として返す")
  }
  let mut example_filter = None
  visit_explanation_narrative_array(
    explanation_narrative_field(facts, "steps"),
    budget,
    (index, fact) => {
      let id = explanation_narrative_string(fact, "step_id")
      items.push(FactStep(index, id))
      if @canonical.object_field(fact, "operator")
        is Some(@canonical.String(operator)) {
        match operator {
          "join" => {
            joins.push(id)
            if !(sentence.last() is Some(("join", _))) {
              let text : ExplanationNarrativeText = {
                budget,
                out: StringBuilder(),
              }
              text.say("Join inputs", "入力を結合する")
              sentence.push(("join", text.out.to_string()))
            }
          }
          "filter" => {
            filters.push(id)
            let example = filter_examples[index]
            if example_filter is None {
              example_filter = example
            }
            if !(sentence.last() is Some(("filter", _))) {
              let text : ExplanationNarrativeText = {
                budget,
                out: StringBuilder(),
              }
              write_explanation_summary_filter(text, example)
              sentence.push(("filter", text.out.to_string()))
            }
          }
          _ => ()
        }
      }
      if model_steps.get(id) is Some(names) {
        sentence.push(
          ("model_task", explanation_summary_model_text(names, budget)),
        )
        model_steps.remove(id)
      }
    },
  )
  // Unprojected model tasks remain visible as declarations. Only original
  // producer Steps determine positions within the checked computation.
  if !unplaced_models.is_empty() {
    sentence.push(
      ("model_task", explanation_summary_model_text(unplaced_models, budget)),
    )
  }
  if !results.is_empty() {
    sentence.push(("result", output.out.to_string()))
  }
  if !effects.is_empty() {
    sentence.push(("effect", effect.out.to_string()))
  }
  if !joins.is_empty() {
    join.say("Join inputs", "入力を結合する")
  }
  if !filters.is_empty() {
    write_explanation_summary_filter(filter, example_filter)
  }
  let clauses : Array[ClientExplanationSummaryClause] = []
  let ask = if model_names.is_empty() {
    ""
  } else {
    explanation_summary_model_text(model_names, budget)
  }
  for
    (kind, part, context_items, step_ids) in [
      ("source", read.out.to_string(), sources, []),
      ("join", join.out.to_string(), [], joins),
      ("model_task", ask, models, []),
      ("filter", filter.out.to_string(), [], filters),
      ("result", output.out.to_string(), results, []),
      ("effect", effect.out.to_string(), effects, []),
    ] {
    if !context_items.is_empty() || !step_ids.is_empty() {
      clauses.push({ kind, text: part, context_items, step_ids, })
    }
  }
  (explanation_summary_sentence(sentence, budget), clauses, items)
}
