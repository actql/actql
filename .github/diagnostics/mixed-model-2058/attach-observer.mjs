import assert from 'node:assert/strict';
import {readFileSync, writeFileSync} from 'node:fs';

const path = process.argv[2];
const source = readFileSync(path, 'utf8');
const original = '    return runPackedCompositionChild({ script, cwd: root, env, args, expectedExit,';
assert.equal(source.split(original).length, 2);
writeFileSync(path, source.replace(original, `    if (script === 'effect-run.mjs' && args[0] === 'rce-submit' && env.PACKED_FILE_HTTP_MODEL === '1') {
        env = {...env, ACTQL_MIXED_OBSERVATIONS: process.env.ACTQL_MIXED_OBSERVATIONS,
            NODE_OPTIONS: [env.NODE_OPTIONS, '--import=' + pathToFileURL(process.env.ACTQL_MIXED_OBSERVER).href].filter(Boolean).join(' ')};
    }
` + original));
