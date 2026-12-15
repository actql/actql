import test from 'node:test';
import {readOpeningCases} from './client-read-opening-cases.fixture.mjs';

for (const {name, run} of readOpeningCases('local')) {
  test(name, {timeout: 20000}, run);
}
