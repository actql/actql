import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import {isAbsolute, join} from 'node:path';
import {pathToFileURL} from 'node:url';

const consumer = process.env.ACTQL_TEST_SALESFORCE_PACKED_CONSUMER;
assert(consumer && isAbsolute(consumer));
const parentURL = pathToFileURL(join(consumer, 'package.json')).href;
const modules = ['@actql/client-wire', '@actql/sdk', '@actql/local-node', '@actql/node'];

// The test sources stay in the checkout. Both the runner and its forked
// processes resolve public package imports from the admitted installation.
registerHooks({resolve(specifier, context, next) {
  return modules.some(name => specifier === name || specifier.startsWith(name + '/'))
    ? next(specifier, {...context, parentURL}) : next(specifier, context);
}});
