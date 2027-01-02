# Configuration

Every file and environment variable a Host reads, with its fields. This is
the reference; [Local and remote Hosts](../guides/hosts.md) explains how to
put them together. Configuration selects what a Host may do and record; it
never enters a Program's meaning.

## `actql.config.json`

The project file. The CLI searches from the current directory upward for
`actql.config.json` and resolves every path in it relative to the file. The
SDKs accept the same fields as `connect()` options. `--config <file>` on the
CLI selects a different file explicitly, and command flags override its
values. It supplies connections, model tasks, the Store and fixtures; it
cannot grant permission or name signers — those live in the
[Host configuration](#host-configuration) below, which a cloned repository
cannot change.

```json
{
  "version": "actql-config/0.1",
  "connectors": "./connectors.json",
  "model_tasks": "./model-tasks.json",
  "state_dir": "./.actql",
  "profile": "mock",
  "mock": {
    "catalog": "./mock/catalog.json",
    "data": "./mock/data.json",
    "answers": {"model-task:churn-risk.v1": "./mock/churn-risk.v1.answers.yaml"}
  }
}
```

| Field | Type | Meaning | Default |
| --- | --- | --- | --- |
| `version` | string | Always `actql-config/0.1`. | required |
| `connectors` | path | The [connectors file](#connectors-file). | none; Programs that read or write need it |
| `model_tasks` | path | The [model tasks file](#model-tasks-file), the registry of tasks and providers. | none; `INFER` needs it |
| `state_dir` | path | The Store: Runs, observations, Results, Checkpoints, keys. Keep it out of version control. | `./.actql` |
| `profile` | string | Default profile name. Native CLI precedence is `--profile`, then `ACTQL_PROFILE`, then this field. | none |
| `profiles` | object | Named project locators. Each entry supplies its own `connectors`, `model_tasks`, `state_dir`, and, for `mock`, the `mock` inputs. | none |
| `mock` | object | Inputs for the mock profile: `catalog`, the explicit Connector declarations; `data`, the records each mock Connector serves (with each source's `key`); and `answers`, one answer file per model task. Nothing is discovered by file name. | none; no declaration, record or answer file is selected |

A project with `profiles` keeps its locators in the named entries. For example,
`"profile": "mock", "profiles": {"mock": {…}, "dev": {}, "prod": {}}` selects
the Mock entry from that file. `dev` and `prod` are conventional names and
projects can declare additional names. The CLI rejects a missing selection or
an undeclared name in a named project. Selecting an empty entry supplies no
installed connections or authority. Native CLI profile and connection
diagnostics use stderr so result output stays on stdout.

`mock.catalog` is an optional nonempty path, resolved relative to the project
file like `mock.data`. It selects declarations using the existing Relation,
SourceView and Mapping contracts; it does not infer schemas from sample rows,
select a scenario-specific runtime or grant Host authority. An absent locator
selects no catalog file. Explicit null, empty paths and unknown `mock` fields
are rejected. The locator is retained with the original project and is exposed
only when the selected profile is `mock`.

Set `mock.upstream_model_outputs` to the project-relative path of an
`actql-local-model-output-policy/0.1` document when one Mock Model consumes
another Model's Result. Explicit `actql adopt` retains the selected document in
the installation. CLI and SDK use that retained policy and the same producer
and Result verification as HTTP Models. An omitted declaration leaves the
dependent Model input unclassified. An existing installation cannot change
the selected policy through a project edit.

For multiple receiving Models, use a document with `version` and a nonempty
`receivers` array. Each receiver contains `receiving_stage` and
`receiving_step` (zero-based checked Program coordinates),
`receiving_task_cid`, `receiving_profile_cid`, and `inputs`. Each input keeps
the original producer coordinates, Task, provider binding, profile, schema,
receiving binding, and classification. Receiver coordinates must be unique.
A Task reused at different coordinates needs its own receiver declaration at
each dependent occurrence. The single-receiver document remains valid for
a Program with one matching dependent occurrence.

For a Native HTTP Model, put the policy document inline as
`upstream_model_outputs` in the receiving installation's `run_policy_file`.
Use the producer and receiver from the same checked Program and the Task,
profile, binding, and schema CIDs declared by the installations you are about
to adopt. Write the policy before running `actql adopt`. The declaration
classifies the upstream result for that receiver without granting permission
to send it.

## Host configuration

`~/.config/actql/host.json`, created by `actql init`, or the file named with
`--host-config`. It holds what grants and verifies authority: the account
configuration, the Host's decisions for delegated operations, and the signers
it accepts. A project file cannot add to it.

```json
{
  "version": "actql-host/0.1",
  "account_config": "./accounts.json",
  "run_policy": {
    "principal": "agent:churn-risk",
    "namespace": "acme",
    "policy_contract_cid": "sha256:…",
    "decision": "review",
    "expires_at": "2027-01-01T00:00:00.000Z"
  },
  "effect_policy": {
    "decision": "review",
    "policy_contract_cid": "sha256:…"
  },
  "signers": {
    "ops-approver": {
      "principal": "ops",
      "key_id": "ops-2026",
      "private_key": "./keys/ops.pem",
      "public_key": "./keys/ops.pub.pem",
      "checkpoint_kinds": ["effect_set"]
    }
  }
}
```

| Field | Type | Meaning | Default |
| --- | --- | --- | --- |
| `version` | string | Always `actql-host/0.1`. | required |
| `account_config` | path | The [account configuration](#account-configuration) that routes each protected operation to allow, deny or delegate. | none: the Host's standard policy applies — pure computation, reads from configured connections and `INFER` through registered tasks run; every Effect is delegated to `effect_policy` |
| `run_policy` | object | The Host's decision for a delegated run-scope decision (see below). | none |
| `effect_policy` | object | The Host's decision for a delegated Effect Set decision. | `{"decision": "review"}` |
| `signers` | object | Named signers the Host accepts for approvals, keyed by signer id. | none: approvals are signed with the local key `actql init` generated in the Store, which identifies the machine's user |

### Execution Site receiver registration

Set `execution_site.receiver_registration.operation_capability_cid` and
`execution_site.receiver_registration.issuer_capability_cid` to the
administrator's existing Resident `--operation-capability-cid` and
`--issuer-capability-cid` values. The Host admits the receiver for File
Compute placement only when both roles and the implementation match the
adopted Site key, generation and signed runtime bundle.

### Execution Site gateway credentials

An administrator can set `execution_site.gateway` in `host.json` to the name
of one private installation file, for example `gateway-tls.json`. Include
that file in the adopted installation file set. The Host applies the
existing installation file and byte limits to the whole file.

The file contains the PEM values for the listener and the exact peer
certificates. Each peer has a `site_binding` reference to the existing
binding file for the selected execution Site or its configured File
producer. Include the selected execution Site.

```json
{
  "key": "<gateway private key PEM>",
  "cert": "<gateway certificate PEM>",
  "ca": "<CA certificate PEM>",
  "peers": [
    {
      "certificate": "<compute Site certificate PEM>",
      "site_binding": "compute-site.json"
    }
  ]
}
```

Keep the private key in this private file. The Host uses each adopted Site
key and generation for mTLS authentication. Dispatch and Transfer
authorization continues to use the existing capabilities and grants.

For a configured File producer, the same private file can carry an
`input_transfer` object with `origin`, `key`, `cert`, and `ca`. The origin
is the execution Site's HTTPS authority without a path. The PEM client
certificate must match the adopted File producer peer. The execution Site's
adopted peer certificate supplies the destination pin. These fields are
included in the same file's adoption byte count. The listener's TLS material
and the return Transfer's origin and grants retain their own roles.

A measured `input_transfer.estimate` can supply `startup_ms`, `fixed_ms`,
`per_row_ms`, and `per_wire_byte_ms` as nonnegative integers, plus
`retained_bytes` and `execution_bytes` as decimal strings. File placement
uses these coefficients with the captured row count and canonical wire
size. When the route estimate is absent, its placement cost stays unknown and
the Host skips opening the File placement transfer and listener.

Set `input_transfer.compute_estimate` to record Compute time measured by the
operator before the Run. Use the same nonnegative integer coefficients
`fixed_ms`, `per_row_ms`, and `per_wire_byte_ms` as for the transfer estimate.
Include the `site_key` and `site_generation` of the measured execution Site
and its exact `connector_revision` and `strategy_revision`. The Host applies
the coefficients to the captured row count and canonical wire size. For
example, a measurement taken for generation 7 of `compute-site` can be
recorded as follows.

```json
{
  "site_key": "compute-site",
  "site_generation": 7,
  "connector_revision": "local/1",
  "strategy_revision": "strategy/1",
  "fixed_ms": 7,
  "per_row_ms": 0,
  "per_wire_byte_ms": 0
}
```

Omitting the Compute estimate or changing its Site, generation, or revisions
leaves the Compute duration unknown, so the Host skips separate-Site Compute.
A valid local candidate always runs locally. The Host considers a matching
estimate only when local preparation has no candidate, and still applies the
existing Site authorization, capacity, and Transfer checks.

In v0.0.3, File Compute selected for Local runs within the Local memory
budget and returns a capacity refusal if it exceeds that budget. Selecting
a separate Site based on insufficient Local memory is planned for v0.0.4.

Set `receiver_limits` independently on `input_transfer` and
`output_transfer` from the corresponding receiver's existing settings.
The decimal strings `max_bytes` and `max_objects` name the receiver's
`--max-bytes` and `--max-objects`. The positive integers `max_chunks`,
`max_manifest_bytes` and `max_binding_bytes` name the existing
`--max-chunks`, `--max-manifest-bytes` and `--max-binding-bytes`.
Placement requires both selections. For a Direct return, the existing
`direct_receiver` storage limits also apply.

The File producer can select its existing RuntimeBundle Store in
`execution_site.file_producer.runtime_store`. Set `root` to the producer's
absolute Resident `--runtime-root` directory and supply the producer's
`--max-bytes` and `--max-record-bytes` as the decimal string fields
`max_bytes` and `max_record_bytes`. Use the producer's existing
`--max-operations` and `--max-transfers` as the integer fields
`max_operations` and `max_transfers`. The producer's signed bundle, existing
Store catalog and actual execution component must agree. Omitting this
selection leaves the File producer ineligible for placement.

### `run_policy` and `effect_policy`

When the account configuration answers `delegate`, the Host consults these
policies. Each is its decision for that kind of boundary.

| Field | Type | Meaning |
| --- | --- | --- |
| `decision` | `allow` \| `review` \| `deny` | `allow` permits immediately; `review` stops at a Checkpoint and waits for a signer; `deny` rejects. These decisions apply only when the account configuration answers `delegate`; an explicit account `deny` is never overridden. |
| `policy_contract_cid` | string | Identity of the policy contract the decision is recorded under. |
| `principal` | string | (`run_policy`) The principal the Run executes as. |
| `namespace` | string | (`run_policy`) The namespace the Run belongs to. |
| `expires_at` | timestamp | (`run_policy`) When this policy stops applying. |

The installed Run and Effect policies use the
[Checkpoint approval flow](../guides/effects-and-approvals.md) for review.

### Effect Review readers

To allow Effect Preview disclosure on adopted Local and HTTPS Hosts, set
`native.local.effect_review_readers` in the administrator-owned
`actql-config/0.1` document selected by `adopt --config-file`. For example,
add `"effect_review_readers": ["review-admin"]` inside `native.local`.
Names are exact authenticated principal identities. Omitting the setting or
providing an empty array leaves disclosure disabled. A selected reader also
needs current signed RunRead authority for the original Run scope. Checkpoint
listing and signing or resolving answers use their own permissions.

### Source acquisition answering authorities

In an adopted Native installation, set
`native.local.source_acquisition_answering_authorities` in the operator-owned
`actql-config/0.1` document selected by `adopt --config-file`. The standalone
`actql-host/0.1` `host.json` uses the schema shown above. The optional setting
selects a nonempty `answering_authorities` array of distinct identities for
each listed `source_ref`. Use the exact reference from the installed resident
Source, declared File view or HTTPS Site profile. Omitting the setting selects
no Source answering authorities.

### Run and Result read answering authorities

Set `native.local.read_answering_authorities` to a nonempty array of distinct
identities in the same operator configuration. For example, use
`"read_answering_authorities": ["data-reader"]` to let that authority answer
delegated Run and named Result reads. Omitting this field leaves delegated
reads disabled. Source and Effect answering identities are independent.

### Delegated Host decisions

Pass `installation.authorization.decide` to Local Node `connect()` or
`open()`. Pass `authorization.decide` to the Node HTTPS listener through
`openInstalledRemoteHttpHost` from `@actql/local-node/http-host`. Both use the
same Host decision for an Account `delegate`.

- `acquisition` identifies a checked resident DuckDB, declared File or HTTPS
  Site read. The Source reference above selects who can answer. The Account
  checks the physical connection and resource, which can have different names.
  The Host checks the current Account and answering authority again before
  reading and before publishing the Result.
- `activation` identifies the original Model invocation. The installed Model
  answering authorities and required claims govern the answer. A defer or
  omission of the callback uses the existing Model Checkpoint.
- `transfer` identifies one `run` or `result/<name>` read on the actual control
  connection. An immediate permit echoes `view.subject`, names a configured read
  authority, and supplies `claims: []`. A rejected, deferred, missing or invalid
  answer stops the read. The Host rechecks the Account after the callback.
  A wait reuses one decision across its internal polls.
- `effect_commit` identifies the checked Effect Set Preview and target. The
  existing Effect reviewer selection governs the answer. Effects that require
  signed approval still wait for a signed Checkpoint answer.

An answer echoes the supplied subject. A permit names an eligible authority
and supplies the required claims. Account allows and denies apply directly.

### `signers`

| Field | Type | Meaning |
| --- | --- | --- |
| `principal` | string | Who the signer acts as. |
| `key_id` | string | Identifier recorded with every approval. |
| `private_key`, `public_key` | path | PEM files. The Host accepts only configured signers; an approval never supplies its own key. |
| `checkpoint_kinds` | array | Which Checkpoint kinds this signer may resolve, e.g. `effect_set`. |

## Connectors file

A JSON document listing the connections a Host offers, keyed by the name
Programs use (`salesforce` in `salesforce.accounts`). Each entry names the
Connector, the account or endpoint, and where its credentials come from.
Store credentials in an environment variable or a separate file.

Run `actql adopt` from the project directory to adopt a Calendar connection.
The CLI, Local SDK, and configured HTTPS Host use the selection saved in
the Host's Store. After editing the connections file, run `actql adopt` again
and open a new SDK connection to use the updated selection. CLI `check` and
`explain` report changes that are waiting for adoption. An accepted Run keeps
the selection it used. Re-adoption reclaims superseded selections that no
retained Run references.

The following Calendar entry exposes `work_calendar.calendars`. For a private
HTTPS endpoint, set `api_origin` and supply its CA file with `ca_path`.

```json
{
  "version": "actql-connectors/0.1",
  "connections": {
    "work_calendar": {
      "connector": "calendar",
      "credentials": {"token": {"env": "CALENDAR_ACCESS_TOKEN"}}
    }
  }
}
```

```json
{
  "version": "actql-connectors/0.1",
  "connections": {
    "salesforce": {
      "connector": "salesforce",
      "instance_url": "https://acme.my.salesforce.com",
      "credentials": {"access_token": {"env": "SALESFORCE_ACCESS_TOKEN"}}
    },
    "snowflake": {
      "connector": "snowflake",
      "account": "acme-prod",
      "database": "ANALYTICS",
      "user": "ACTQL",
      "credentials": {"private_key": {"path": "./keys/snowflake.p8"}}
    }
  }
}
```

| Field | Type | Meaning |
| --- | --- | --- |
| `connector` | string | Which Connector handles this connection (see [Connectors](../connectors/README.md)). |
| connection fields | varies | Endpoint, account, database, project — as each Connector page documents. |
| `credentials` | object | One entry per secret the Connector needs, each referencing an environment variable (`{"env": "NAME"}`) or a file (`{"path": "./file"}`); secrets are never written inline. Each Connector page lists its fields. |

On Local or Project HTTP connections, `resourceClassifications` maps each
resource name to its data classification. Use the exact resource name, such
as `files`, `contents`, a declared CSV table, or `calendars`. Qualifying one
resource leaves all other resources unknown unless separately declared.
An unknown classification prevents sending that input to an external Model.
The Host still applies its existing read and Model egress policies.

The `--profile mock` option replaces every connection with a mock Connector
serving the records in `mock.data`, and the model with the answers in
`mock.answers`, without editing this file.

## Model tasks file

A JSON document that lists the model tasks `INFER` may name, each pointing at
its definition file, plus the model providers.

```json
{
  "version": "actql-model-tasks/0.1",
  "tasks": {
    "model-task:churn-risk.v1": "./model-tasks/churn-risk.v1.yaml"
  },
  "providers": {
    "openai": {"type": "openai", "api_key_env": "OPENAI_API_KEY"}
  },
  "default_provider": "openai"
}
```

| Field | Type | Meaning |
| --- | --- | --- |
| `tasks` | object | Model task id → path of its definition file. |
| `providers` | object | Named providers; `type` selects the API, `api_key_env` names the variable holding the key. A model task may pick its provider in its `model` section. |
| `default_provider` | string | The provider used by tasks that do not name one. |

The definition file format (`task`, `input`, `instructions`, `output`,
`model`, `limits`) is described in [Models and INFER](../guides/models.md).

## Account configuration

An `actql-execution-account-config/0.1` document decides, for every protected
operation, whether it is allowed, denied or delegated to the Host's decision.
It is the only place authority is granted; a Program cannot change it.

```json
{
  "version": "actql-execution-account-config/0.1",
  "account_id": "acme-prod",
  "entries": [
    {
      "entry_id": "reads",
      "outcome": "allow",
      "principal": {"any_of": ["agent:churn-risk"]},
      "connection": {"all": true},
      "resource": {"all": true},
      "operation": {"any_of": ["read"]},
      "exclusions": []
    },
    {
      "entry_id": "salesforce-writes",
      "outcome": "delegate",
      "principal": {"any_of": ["agent:churn-risk"]},
      "connection": {"any_of": ["salesforce"]},
      "resource": {"all": true},
      "operation": {"any_of": ["effect"]},
      "exclusions": []
    }
  ]
}
```

| Field | Type | Meaning |
| --- | --- | --- |
| `account_id` | string | The execution account this configuration describes. |
| `entries[].entry_id` | string | Unique; entries are kept in ascending order. |
| `entries[].outcome` | `allow` \| `deny` \| `delegate` | What happens when the entry matches. |
| `entries[].principal`, `connection`, `resource`, `operation` | selector | `{"all": true}` (current and future members) or `{"any_of": [ids]}` (exact identifiers). |
| `entries[].exclusions` | array | Tuples (one selector per dimension) removed from this entry's set. |

Operations are `read` (any read, including catalog and metadata), `infer`
(a model call), `write` (data leaving for another system or store) and
`effect` (an Effect commit). Identifiers match by exact equality — no
prefixes, patterns or case folding.

Two entries with different outcomes must not overlap; the Host refuses a
configuration where they do, regardless of order. Once a configuration
exists, an operation that no entry matches is denied, and reported as "no
match" rather than as an explicit deny. An invalid file is refused, never
read as allow. No file at all means the Host's standard policy
([Local and remote Hosts](../guides/hosts.md#policy-who-may-do-what)), which
needs no configuration to read, infer and hold Effects for approval.

## Environment variables

| Variable | Meaning |
| --- | --- |
| `ACTQL_CONFIG` | Path of the configuration file, instead of searching upward. |
| `ACTQL_STATE_DIR` | Overrides `state_dir`. |
| `ACTQL_PROFILE` | Default profile, e.g. `mock`. |
| Credential variables | Whatever names the connectors and model tasks files reference under `credentials.env`. |
| `ACTQL_LOG` | Log level for the Host (`error`, `warn`, `info`, `debug`). |

Environment variables select configuration; they are never read by a Program.
