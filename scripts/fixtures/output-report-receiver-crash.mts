// Terminate the common Coordinator's receiver after its exact durable write,
// before it can return the ACK to the original Site.
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {pathToFileURL} from 'node:url';
import type * as Coordinator from '../../packages/coordinator-core/index.mjs';
import {residentCoordinator} from './resident-coordinator.mjs';

const [modulePath, directory, authority, inputPath] = process.argv.slice(2);
const input = JSON.parse(await readFile(inputPath, 'utf8'));
const coordinator = await import(pathToFileURL(modulePath).href) as typeof Coordinator;
const receiver = residentCoordinator(coordinator, directory, authority);
const receipt = receiver.observe(input.observation, input.expected);
assert.equal(typeof ('outputAckWire' in receipt && receipt.outputAckWire), 'string');
process.kill(process.pid, 'SIGKILL');
