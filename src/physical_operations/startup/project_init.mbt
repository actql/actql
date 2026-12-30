///|
pub(all) struct ProjectInitSupport {
  explicit_host_default : String
  default_template : Bool
  source_free : Bool
  churn_risk : Bool
  deal_review : Bool
}

///|
pub fn project_init_named_template(name : String) -> Bool {
  match name {
    "source-free" | "churn-risk-mock" | "deal-review-mock" => true
    _ => false
  }
}

///|
/// The private Native reply has one canonical spelling, including key order.
pub fn project_init_support_wire(support : ProjectInitSupport) -> String? {
  guard project_init_named_template(support.explicit_host_default) else {
    return None
  }
  Some(
    "{\"version\":\"actql-project-init-support/0.1\",\"explicitHostDefault\":\"\{support.explicit_host_default}\",\"templates\":{" +
    "\"default\":\{support.default_template},\"source-free\":\{support.source_free},\"churn-risk-mock\":\{support.churn_risk},\"deal-review-mock\":\{support.deal_review}}}",
  )
}

///|
/// An empty name selects the original default template. An explicit Host
/// supplies its named default only when the operator omitted the template.
pub fn select_project_init_template(
  support : ProjectInitSupport,
  requested : String,
  explicit_host : Bool,
) -> String? {
  let name = if requested.is_empty() && explicit_host {
    support.explicit_host_default
  } else {
    requested
  }
  let available = match name {
    "" => support.default_template
    "source-free" => support.source_free
    "churn-risk-mock" => support.churn_risk
    "deal-review-mock" => support.deal_review
    _ => false
  }
  if available {
    Some(name)
  } else {
    None
  }
}
