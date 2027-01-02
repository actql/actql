# Runtime limits

Every runnable Program has a finite ceiling for each quantity that matters.
A ceiling is never a request for the first N items: exceeding it fails the
protected work with an error, and nothing is truncated or returned as if it
were complete.
Which forms run today in each environment is on
[Implementation status](status.md).

## Where a limit comes from

| Source | Example |
| --- | --- |
| Program proof | A `LIMIT 10` or a proven unique key bounds the rows that follow. |
| Author guard | `MAX_OUTPUT_ROWS n` on a join, `MAX ITEMS n` on `INFER`, a guard bound from `--params`. |
| Connector contract | A source's page size and maximum rows; an Effect's maximum items per request. |
| Language law | Fixed ceilings such as the decimal precision of 38. |
| Host policy | Capacity limits the operator configures for the Host. |

The effective limit is the smallest applicable candidate. An author guard that
is stricter than everything else is *binding*; otherwise it is kept and
reported as *currently non-binding*. The plan (`actql explain --json`) shows
every resolved limit with its source.

## Default ceilings

| Quantity | Default | Set by |
| --- | --- | --- |
| Rows admitted by a local Values lowering sequence | 100 across its Values roots | Host Run policy; `native.run.source_free.values_max_rows` configures the source-free, single-task Values profile |
| Rows read from a source per Run | Connector contract | Connector |
| Logical retained and execution byte capacities | 512 MiB for each counter in the default Local policy | Host policy |
| Transfer bytes and total work | Separate admitted Host and operation limits | Host and selected profile |
| Model calls per `INFER` | Row count, capped by `MAX ITEMS` when set; no call is made if the count would exceed the limit | Program and Connector |
| Model retries | Transient failures only, within a fixed bound | Language law |
| Rows produced by a join | `MAX_OUTPUT_ROWS` when set, otherwise Host capacity policy | Program and Host |
| Effect items per Set | Connector contract | Connector |
| Result wire bytes | Selected Host limits; the current Node Local profile advertises 10 MiB total per read and 1 MiB per row | Host; client options can only tighten |
| Query text | A fixed decoded size and token budget | Language law |

### Capacity and Result quantities

The ordinary captured native Program entrance derives its byte and node
bounds from the same original Request's observed SDK snapshot. It keeps depth
64 and reserves construction under the existing Host retained/execution byte
ceilings; the former fixed 1 MiB/65,536-node default is not an independent
support boundary. Saved intent intake derives its bounds from that original
wire's existing preflight. Explicit preparation limits and tighter Host
selections remain applicable.
The same Request reserves the actual parser/index and Program construction
before allocating them. Passing input admission still supplies no execution,
Result or cleanup permission.

The Local policy's 512 MiB figures are separate logical retained-byte and
execution-byte ceilings. They are not a per-Run network-transfer allowance,
a process RSS limit, a physical allocation, or a latency bound. Transfer and
work have their own counters. A policy ceiling does not supply the backing for
a constructor: its actual input, workspace, output and failed-child overlap
still need admission under the same original resource.

The current Node Local Result profile derives collection's retained-byte and
necessary row ceilings from the same installed Local Task resource policy.
It does not impose a separate 10,000-row maximum. These ceilings remain bounds,
not an allocation or permission. Wire transfer stays bounded by the original
policy and at most 10 MiB; each row retains its separate 1 MiB wire and decoded
limits. Batches retain their 1,000-row and 10 MiB flow-control bounds, narrowed
by the original byte policy. Streaming does not apply collection's cumulative
row/retention bounds to the whole stream. A total wire limit is not a per-row
or decoded-retention limit.
Client Result-read options default to the negotiated bounds and may only make
them smaller. The authorized delivery grant uses that same total-wire ceiling;
publication output bounds do not supply the Result-read ceiling.
Other Host profiles must state their own selected bounds; these
Node Local values do not establish a universal Result maximum. See the
[Local Host profile](../../packages/local-node/README.md).

### Local Values profiles and JOIN

The ordinary Local profile can execute bounded source-free `VALUES` joins,
including filter, derive, group and sort pipelines. Its finite preparation
budget is shared by the Values roots of a lowered sequence: 90 order rows
plus 10 customer rows fit the default 100-row budget; 100 plus 10 do not.
Separate output guards and work, cell, value and byte ceilings still apply.

The CLI, Local SDK and HTTPS Host use the same adopted Run configuration.
Set `native.run.request_memory.retained_bytes` and
`native.run.request_memory.execution_bytes` together as positive safe integers.
Omitting `request_memory` keeps both defaults at 512 MiB. The original Host
must still supply the physical capacity. Reopen the same installation to
read a saved Run under its original settings.

Set `native.run.source_free.max_work` to a positive signed 32-bit integer
to select finite source-free Local Compute work. When omitted, the counter uses its
signed 32-bit representation bound. In a Relation chain the limit applies to
each original operation across polls, including the charged handoff that
prepares its inputs. Grouping operations into one Task preserves those limits.
The setting also bounds the existing cumulative Fragment counters. The per-poll
yield quantum and the total Run/Host work remain independent. The same
selection bounds the runtime Fragment's
Root/Demand preparation; it does not issue a second preparation allowance.
Program parsing and checking retain their separate compiler limits. It does not
increase acquired Source/Model/Effect budgets or the independent retained/workspace
budgets. A finite work selection is not sufficient workload admission.

`native.run.source_free.values_max_rows` in the selected Run configuration
selects the **single-task** Values profile. The setting accepts positive signed
32-bit integers, including ceilings above 10,000 rows. Workload admission still
applies independent checks for cells, values, bytes, work and Host resources.
It is not a general increase to the ordinary multi-task
profile's capacity. A single authored Stage can still need several tasks
after compilation. The explicit profile refuses any Program that needs
multiple tasks, even when each input fits within the row limit. Omit the
setting to use the ordinary profile within its existing limits. See the
[Local Host profile](../../packages/local-node/README.md).

CLI, Local SDK and HTTPS apply that value during authored Values preparation.
When no row limit is selected, the ordinary profile retains the 100-row limit.

`check()` can report `verified` and contextual `runnable: yes` for such a
Program without admitting execution under the selected physical profile.
Checking neither runs the JOIN nor grants additional capacity; execution
admission can still refuse it. See [Checking](../design/check-sdk.md).

## Author guards

A guard is a positive integer the author adds to a Program, as a literal or a
parameter: `JOIN … MAX_OUTPUT_ROWS 1000`, `INFER … MAX ITEMS 500`, and the
per-operation guards listed in the [language specification](../spec/language.md).
Guards are kept even when a proof or a ceiling is tighter, so a reviewer can
see the author's intent.

## What a limit does not do

- It does not select rows. `LIMIT` selects; a guard only fails.
- It does not change meaning when the Host changes; only whether the Program
  may run.
- It does not promise that an external system answers. Finite work can still
  wait for a reply, and an unknown outcome is reconciled, not timed out into
  failure.

See [Execution model and guarantees](../concepts/execution-model.md#bounded-execution)
for the guarantee these limits implement.
