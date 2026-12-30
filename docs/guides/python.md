# Python

The `actql-sdk` package connects a Python application to an existing HTTPS
ActQL Host. It provides synchronous and asynchronous Clients, with typed
dataclasses for Run state. Use Python 3.11 or later.

Install the SDK from your configured package index.

```sh
uv add actql-sdk
# or
pip install actql-sdk
```

## A short query

These Source-backed examples use a configured Remote Host. The Host must
support SQL and AQL against the `crm.accounts` Source, and your account must
have permission to read that Source and its Results.

```python
import os
from actql_sdk import Client

with Client.connect(
    endpoint=os.environ["ACTQL_ENDPOINT"], token=os.environ["ACTQL_TOKEN"]
) as db:
    rows = db.sql(
        "SELECT id, name FROM crm.accounts WHERE owner = @owner",
        {"owner": "kim"},
    ).all()
    print(rows)

    with db.aql("FROM crm.accounts |> LIMIT 1000").rows() as reader:
        for row in reader:
            print(row["id"])
```

`sql()` takes an ordinary `SELECT`; `aql()` takes Pipe syntax. The second
argument is the parameters map. `all()` reads every row; `rows()` streams.
Both run inside the `with` block — the handle is closed when it ends.

Short queries read; a Program with an Effect goes through `run()`.

## Connecting

Use the Host's `https://` URL or an `actql://` Workspace connection string.
The token can be a string or a callable that returns one. A context manager
closes the Client when the block ends.

Inside an event loop, use `AsyncClient`.

```python
import os
from actql_sdk import AsyncClient

async def query():
    async with await AsyncClient.connect(
        endpoint=os.environ["ACTQL_ENDPOINT"], token=os.environ["ACTQL_TOKEN"]
    ) as client:
        return await client.sql("SELECT 1 AS id").all()
```

`client.sql(…)` returns a query handle; awaiting `.all()` (or iterating
`.rows()`) is what runs it, so there is one `await` per read.

## Running a Program

Use a connected Host that supports the Program's AQL, configured Sources and
Effects, with an account authorized for those operations. Use `stop_before`
only when that Host supports Checkpoints.

```python
source = open("churn-risk.aql").read()
execution = client.run(
    source,
    format="aql",
    parameters={"owner": "kim"},
    stop_before="commit",        # optional: stop before the first write
)
state = execution.wait()
print(state.status)              # "succeeded", "waiting_checkpoint", "failed", …
```

`run()` submits the Program and returns an Execution. Pass `format=` for
text, or pass the Program dictionary directly. With `AsyncClient`, use
`await client.run(...)` and `await execution.wait()`. `wait()` returns
at the next **stable state** — waiting for a decision, waiting for
reconciliation, or final — as a `RunState` dataclass with `status`,
`checkpoint`, `effects` and `revision`. If the Run is already stable, `wait()`
returns that state at once; `wait(since=state.revision)` waits for the state
after it. `succeeded` means every computation and Effect has an outcome; an
asynchronous Effect may be `accepted` with the external system still
finishing. `execution.ref` is the Run's reference — save it if another process
needs the Run.

Read a named Result after success:

```python
rows = execution.result("updates").all(max_rows=10_000)
```

Reads are bounded; pass `max_rows` or stream with `rows()`. To validate and
type the rows, pass a `schema=`: a pydantic model, or any validator the
Python SDK accepts; a row that does not match raises, nothing is coerced.

## Checkpoints

These examples require a Host with Checkpoint review and resolution enabled
and a signer authorized to resolve the Checkpoint.

When policy defers a write, or you passed `stop_before="commit"`:

```python
state = execution.wait()
if state.status == "waiting_checkpoint":
    ckpt = state.checkpoint
    print(ckpt.id, ckpt.effect.target, len(ckpt.items))
    for change in ckpt.preview.changes:
        print(change.id, change.field, change.before, "→", change.after)
```

Decide from code, or hand it to a person and let this process end — the Run
waits in the Store:

```python
if len(ckpt.items) <= 100:
    execution.approve(ckpt.id)
    final = execution.wait(since=state.revision)
else:
    notify_reviewer(run_ref=execution.ref, checkpoint=ckpt.id)
    # Nothing to wait for here. The reviewer approves from the CLI or elsewhere;
    # a later process attaches to execution.ref and reads the outcome.
```

`execution.approve(checkpoint_id)` and `execution.reject(checkpoint_id)`
read the specified pending Checkpoint and verify that it belongs to the
Execution before signing. Approving continues the same Run. Rejecting ends it as
`cancelled`. Use `client.approve(checkpoint_id)` or
`client.reject(checkpoint_id)` for a Checkpoint created before a Run or when
reviewing multiple Runs.

`client.checkpoints()`,
`client.review_checkpoint(item)` and
`client.resolve_checkpoints(items, signer=...)` expose the same operations with
explicit signing and paging, for review tools.

## Attaching to a Run

```python
execution = client.attach(saved_ref)
state = execution.status()       # current state, no waiting
```

After a restart the Run is where it was. A write whose reply was lost shows
as `needs_reconciliation`:

```python
if state.status == "needs_reconciliation":
    after = execution.reconcile()   # asks the system what happened; never resends
    print(after.status, after.effects)
```

`execution.cancel()` asks the Run to stop. Starting the same Program with the
same `request_id` returns the existing Run instead of running it again — when
the Program, parameters, inputs and authorization scope are the same. The same
`request_id` with different content raises `RequestConflict`:

```python
execution = client.run(source, format="aql", request_id="nightly-2026-10-15")
```

## Checking without running

```python
outcome = client.check(source, kind="text", format="aql", scope="template_only")
if outcome.report.verdict != "valid":
    for reason in outcome.report.reasons:
        print(reason.code, reason.location)
```

`client.explain(source, format="aql")` returns the Host's static explanation.
Read its Plan with `explanation["plan"]` and its explanation facts with
`explanation["facts"]`. String input defaults to `aql-text`; a Program dictionary
already specifies its structure. This operation creates no Run.

Use `execution.explain()` to read the explanation for an existing Run. Its
`plan_view` and `execution_attempts` fields are present when the Host has retained
and can disclose them. The `explanation` field reports whether explanation facts
are available. A refusal limited to the facts is reported in that field with
`state="refused"` and the Host's code. Retained Plan and attempt information
can still be present. With `AsyncExecution`, await the same method.

Reading a file's content, creating one with `SERIALIZE` and collecting a
Result are three different things; [Working with files](../authoring.md#working-with-files)
keeps them apart.

## Errors

Failures raise `actql_sdk.ClientError` with a stable `code`.

| Exception | When |
| --- | --- |
| `CheckFailed` | The Program is invalid; the report is attached |
| `RequestHeld` | Policy deferred the Run before it started (a pre-Run Checkpoint); resolve it like any other Checkpoint, then `attach` to the Run |
| `RequestConflict` | The `request_id` was used before with a different Program, parameters, inputs or scope |
| `SubmissionUnknown` | The reply to a start was lost. Look the request up; do not start again under a new ID |
| `ResolutionUnknown` | The reply to an approval was lost; resend the same items — the Host recognises the repeat and does not apply it twice |
| `CheckpointNotPending` | The Checkpoint is unavailable for the requested decision, including when it belongs to a different Run or precedes Run creation |
| `ClientClosed` | The client was closed |

A lost reply never means nothing happened. Look the request or Run up by its
identity; never retry a write by resubmitting it.

## Next

- [Quickstart](../getting-started/quickstart.md): the churn-risk Program end
  to end.
- [Local and remote Hosts](hosts.md): connections, credentials and policy.
- [Run lifecycle and recovery](run-lifecycle.md): every state and what to do
  in it.
