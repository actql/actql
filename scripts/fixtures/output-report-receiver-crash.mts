// Terminate the common Coordinator's receiver after its exact durable write,
// before it can return the ACK to the original Site.
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {residentHost} from './resident-host.mjs';
import {residentCoordinator} from './resident-coordinator.mjs';

const [directory, authority, inputPath] = process.argv.slice(2);
const input = JSON.parse(await readFile(inputPath, 'utf8'));
const receiver = residentCoordinator(residentHost, directory, authority);
const receipt = receiver.observe(input.observation, input.expected);
assert.equal(typeof ('outputAckWire' in receipt && receipt.outputAckWire), 'string');
process.kill(process.pid, 'SIGKILL');
