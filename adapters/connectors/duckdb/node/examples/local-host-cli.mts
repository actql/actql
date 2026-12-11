import {readFile} from 'node:fs/promises';
import type {OpenOptions} from '@actql/node';
import {runLocalHost} from './local-host.mjs';

const [optionsPath, ...extra] = process.argv.slice(2);
if (optionsPath === undefined || extra.length > 0) {
  console.error('Usage: node local-host-cli.mjs <open-options.json>');
  process.exitCode = 2;
} else {
  try {
    const options = JSON.parse(await readFile(optionsPath, 'utf8')) as OpenOptions;
    console.log(JSON.stringify(await runLocalHost(options)));
  } catch (error) {
    console.error(error instanceof Error ? error.message : String(error));
    process.exitCode = 1;
  }
}
