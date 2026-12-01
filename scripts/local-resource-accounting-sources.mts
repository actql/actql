import fs from 'node:fs';
import path from 'node:path';
import {boundedSorterAliases, isProductionMoonSource} from './local-resource-api-guard.mjs';

type AccountingSource = Readonly<
  | {exists: false; directory?: never; text?: never; json?: never}
  | {exists: true; directory: true; text?: never; json?: never}
  | {exists: true; directory?: never; text: string; json?: unknown}
>;
export type AccountingSources = Readonly<Record<string, AccountingSource>>;
type SnapshotInputs = {
  root: string;
  manifest: {inventories?: {rela?: string; families?: string}};
  routes: unknown;
  previousSources?: AccountingSources;
};

export function deepFreeze<T>(value: T): T {
  if (value && typeof value === 'object' && !Object.isFrozen(value)) {
    for (const child of Object.values(value)) deepFreeze(child);
    Object.freeze(value);
  }
  return value;
}

// These sources are read by cross-route checks, independently of the paths
// declared in a particular manifest/route fixture.
const fixedSources = [
  'package.json',
  'adapters/connectors/duckdb/node/test/retained-values-chain.test.mjs',
  'adapters/connectors/duckdb/node/test/standard-host.test.mjs',
  'src/connectors/duckdb/conformance/subgraph_cancel_fixture.mbt',
  'adapters/local-node/strategy-bundle.mjs',
  'adapters/host-node/embedded-installation.test.mjs',
  'scripts/graph-public-host.test.mjs',
  'scripts/graph-public-host.test.mts',
  'scripts/fixtures/graph-host-cases.mts',
  'scripts/graph-surface-checker.test.mjs',
  'scripts/test-packed-graph.mjs',
  'src/connectors/local/driver/dispatch.mbt',
  'src/connectors/local/driver/managed_dispatch.mbt',
  'src/connectors/local/materializing.mbt',
  'src/connectors/local/selected_relation_provider.mbt',
  'src/program_check/check.mbt',
  'src/managed_record_storage/append_steps.mbt',
  'src/managed_record_runtime/output.mbt',
  'src/execution_relation/bounded_group.mbt',
  'src/execution_relation/bounded_global_count.mbt',
  'src/execution_relation/bounded_row_window.mbt',
  'src/execution_relation/bounded_unpivot.mbt',
  'src/execution_relation/bounded_unnest.mbt',
  'src/execution_relation/bounded_join.mbt',
  'src/execution_relation/bounded_nest.mbt',
  'src/execution_relation/bounded_interval_join.mbt',
  'src/execution_relation/bounded_asof_join.mbt',
  'src/execution_relation/bounded_sequence_match.mbt',
  'src/execution_relation/row_metadata_cursor.mbt',
  'src/execution_relation/admitted_input.mbt',
  'src/execution_relation/admitted_output.mbt',
  'src/execution_relation/admitted_output_reclamation_wbtest.mbt',
  'src/execution_relation/bounded_values.mbt',
  'src/execution_relation/bounded_append.mbt',
  'src/execution_relation/bounded_set.mbt',
  'src/execution_relation/bounded_cross_join.mbt',
  'src/execution_relation/bounded_binding_rows.mbt',
  'src/connectors/local/values_provider.mbt',
  'src/connectors/local/append_provider.mbt',
  'src/connectors/local/set_provider.mbt',
  'src/connectors/local/cross_join_provider.mbt',
  'src/connectors/local/global_count_provider.mbt',
  'src/connectors/local/group_provider.mbt',
  'src/local_tea_provider/asof_join.mbt',
  'src/local_tea_provider/interval_join.mbt',
  'src/connectors/local/selected_join_execution.mbt',
  'src/local_tea_provider/sequence_match.mbt',
  'src/connectors/local/nest_provider.mbt',
  'src/connectors/local/unpivot_provider.mbt',
  'src/connectors/local/row_window_provider.mbt',
  'src/connectors/local/unnest_provider.mbt',
];

// Capture input paths, including mutated foreign entrypoints/evidence. Reuse
// only already captured immutable source bytes; validation always runs anew.
// A new load without previousSources sees the current filesystem (the CLI
// always does this). Tests extend one snapshot within a single suite run.
export function loadResourceAccountingSources({
  root, manifest, routes, previousSources = {},
}: SnapshotInputs): AccountingSources {
  const files: Record<string, AccountingSource> = {...previousSources};
  // Discover imports independently of the route manifest, so a new consumer
  // cannot bypass the eager-sorter guard by omitting inventory registration.
  const consumerPaths: string[] = [];
  const discover = (directory: string) => {
    if (!fs.existsSync(directory)) return;
    const entries = fs.readdirSync(directory, {withFileTypes: true})
      .sort((left, right) => left.name.localeCompare(right.name));
    if (entries.some(entry => entry.name === 'moon.pkg' && entry.isFile())) {
      const file = path.join(directory, 'moon.pkg');
      files[file] ??= Object.freeze({exists: true, text: fs.readFileSync(file, 'utf8')});
      if (boundedSorterAliases(files[file].text ?? '', files[file]).size) {
        for (const entry of entries) {
          if (entry.isFile() && isProductionMoonSource(entry.name)) {
            consumerPaths.push(path.join(directory, entry.name));
          }
        }
      }
    }
    for (const entry of entries) if (entry.isDirectory()) discover(path.join(directory, entry.name));
  };
  discover(path.resolve(root, 'src'));
  const paths = new Set([path.resolve(root), ...consumerPaths,
    ...fixedSources.map(file => path.resolve(root, file))]);
  const pathKeys = new Set(['path', 'sources', 'rela', 'families', 'production_routes']);
  const addPaths = (value: unknown, key?: string) => {
    if (typeof value === 'string') {
      if ((key !== undefined && pathKeys.has(key)) || value.includes('/') || /\.(?:json|mbt|mjs|md)$/u.test(value)) {
        paths.add(path.resolve(root, value));
      }
    } else if (Array.isArray(value)) {
      for (const child of value) addPaths(child, key);
    } else if (value && typeof value === 'object') {
      for (const [childKey, child] of Object.entries(value)) addPaths(child, childKey);
    }
  };
  addPaths(manifest);
  addPaths(routes);
  // Missing inventory paths deliberately retain the original directory/read
  // behavior instead of quietly substituting another inventory.
  const jsonPaths = new Set([
    path.join(root, manifest.inventories?.rela ?? ''),
    path.join(root, manifest.inventories?.families ?? ''),
    path.join(root, 'package.json'),
  ]);
  for (const file of jsonPaths) paths.add(file);
  for (const file of paths) {
    if (Object.hasOwn(files, file)) continue;
    if (!fs.existsSync(file)) {
      files[file] = Object.freeze({exists: false});
      continue;
    }
    if (fs.statSync(file).isDirectory()) {
      files[file] = Object.freeze({exists: true, directory: true});
      continue;
    }
    const text = fs.readFileSync(file, 'utf8');
    files[file] = Object.freeze({exists: true, text,
      ...(jsonPaths.has(file) ? {json: deepFreeze(JSON.parse(text))} : {}),
    });
  }
  // A previously captured text source can become an inventory in a later
  // fixture. Parse that input independently without altering the old snapshot.
  for (const file of jsonPaths) {
    const source = files[file];
    if (source.exists && !Object.hasOwn(source, 'json')) {
      if (source.directory) throw new Error(`cannot read inventory directory ${file}`);
      files[file] = Object.freeze({...source, json: deepFreeze(JSON.parse(source.text))});
    }
  }
  return Object.freeze(files);
}

export function sourceAccess(sources: AccountingSources): {
  existsSync(file: string): boolean;
  readFileSync(file: string, encoding?: 'utf8'): string;
  readJson(file: string): unknown;
} {
  const get = (file: string) => {
    const source = sources[file];
    if (!source?.exists) throw new Error(`source snapshot lacks ${file}`);
    if (source.directory) throw new Error(`cannot read source directory ${file}`);
    return source;
  };
  return {
    existsSync: (file: string) => sources[file]?.exists === true,
    readFileSync: (file: string) => get(file).text,
    readJson: (file: string) => get(file).json,
  };
}
