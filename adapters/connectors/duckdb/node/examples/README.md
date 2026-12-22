# DuckDB Source through the public Local Host

Install the development tarballs as in the [Quickstart](../../../../../README.md#quickstart).
Copy `local-host.mjs`, `local-host-cli.mjs`, `program.json` and `parameters.json`
into the consumer directory. Give the CLI the same options JSON that an
application would pass to `@actql/node.open`:

```sh
node local-host-cli.mjs open-options.json
```

Use the options and adopted DuckDB Source configuration from the
[two-source example](../../../../../examples/two-source-join/). The Source
profile for this example binds `connector://crm/main/r#v` to the trusted
database's `main.records` table. Its Environment declares the schema and its
Account authorizes the read.

The example submits the checked-in `program.json` and `parameters.json`,
waits for the Run and prints one JSON object with its public `ref`, `status`
and the rows of Named Results `b` and `c`. For source ids `[3,1,2,3]`
and minimum 1, `b` contains ids 2, 3 and 3, and `c` contains ids 3 and 3.
Each invocation submits a new Run. The installed Host owns authorization and
storage. A refused submission or failed Run exits with an error.
