// Journal startup arguments, bounded directory inspection, and durability.
import {closeSync, fsyncSync, openSync} from 'node:fs';
import {basename, dirname, isAbsolute, join, resolve} from 'node:path';
import {inspectJournalDirectory} from '../host-common/sqlite-format-inspection.mjs';
import {assertHostJournalDirectoryInspector, inspectHostJournalDirectory} from './host-journal-directory.mjs';
import {snapshotClientSourceOperationLimits} from './client-source-operation.mjs';
import {assertOriginalPreparedLocalPublicationStoreOwnership} from '../store-local/prepared-publication-store-ownership.mjs';
import {snapshotSqliteSchemaReadLimits, snapshotSqliteSchemaSqlSupport}
  from '../host-common/sqlite-schema-resource-bounds.mjs';
import {boundedJournalWalFrames, fail, snapshotPrimaryExecutionLimits, snapshotPrimarySqlLimits,
  type boundedPrimarySql} from './client-request-journal-sql.mjs';

type JournalConfigurationInput = Readonly<{
  maxRecords?: number; maxInspectionEntries?: number; maxInspectionBytes?: number;
  maxDatabaseBytes?: number; maxWalFrames?: number;
  primarySqlLimits?: unknown; primaryExecutionLimits?: unknown;
  primarySchemaLimits?: unknown; primarySchemaSqlSupport?: unknown;
  primaryCurrent?: Parameters<typeof boundedPrimarySql>[3]; primaryDirectoryInspection?: unknown;
  inspectionTemporaryDirectory?: string;
  maxRunDefinitionWireBytes?: number; submissionEpochTtlMs?: number; submissionEpochNow?: () => number;
  updateOriginalControl?: unknown; sourceOperationLimits?: unknown;
}>;

// This is an inspection-work ceiling, not a stored-request limit, format
// rule, physical capacity supplier or permission. Never materialize a complete
// unbounded listing before checking it. Preserve the exact full-name snapshot
// (including unrelated retained entries) for the existing currentness check.
export function journalDirectoryEntries(directory: string, maxInspectionEntries: number, primaryDirectoryInspection: unknown) {
  if (primaryDirectoryInspection !== undefined) {
    return inspectHostJournalDirectory(primaryDirectoryInspection, directory, maxInspectionEntries);
  }
  return inspectJournalDirectory(directory, {maxEntries: maxInspectionEntries,
    unavailableCode: 'ClientRequestJournalInspectionUnavailable',
    cleanupCode: 'ClientRequestJournalInspectionCleanupPending'});
}

export function syncDirectory(path: string) {
  const descriptor = openSync(path, 'r');
  try { fsyncSync(descriptor); }
  finally { closeSync(descriptor); }
}

export const maxEpochTtlMs = 7 * 24 * 60 * 60 * 1000;

const pathText = (value: unknown): value is string => typeof value === 'string' && value.length > 0;

// Snapshot the original Journal options once, in the caller's argument order,
// before any selected directory or SQLite acquisition.
export function snapshotJournalConfiguration(directory: unknown, {
  maxRecords = 100_000,
  maxInspectionEntries = 100_000,
  maxInspectionBytes = 64 * 1024 * 1024,
  maxDatabaseBytes,
  maxWalFrames,
  primarySqlLimits: rawPrimarySqlLimits,
  primaryExecutionLimits: rawPrimaryExecutionLimits,
  primarySchemaLimits: rawPrimarySchemaLimits,
  primarySchemaSqlSupport: rawPrimarySchemaSqlSupport,
  primaryCurrent,
  primaryDirectoryInspection,
  inspectionTemporaryDirectory,
  maxRunDefinitionWireBytes = 65_536,
  submissionEpochTtlMs = maxEpochTtlMs,
  submissionEpochNow = Date.now,
  updateOriginalControl,
  sourceOperationLimits: rawSourceOperationLimits,
}: JournalConfigurationInput = {}, ownedOriginal?: unknown) {
  if (ownedOriginal !== undefined) {
    if (!pathText(directory) || basename(resolve(directory)) !== 'requests') {
      fail('InvalidClientRequestJournalConfiguration');
    }
    assertOriginalPreparedLocalPublicationStoreOwnership(ownedOriginal,
      join(dirname(resolve(directory)), 'publication'));
  }
  if (!pathText(directory) || !Number.isSafeInteger(maxRecords) ||
      !Number.isSafeInteger(maxInspectionEntries) || maxInspectionEntries < 1 ||
      !Number.isSafeInteger(maxInspectionBytes) || maxInspectionBytes < 1 ||
      maxDatabaseBytes !== undefined &&
        (!Number.isSafeInteger(maxDatabaseBytes) || maxDatabaseBytes < 1) ||
      maxWalFrames !== undefined &&
        (!Number.isSafeInteger(maxWalFrames) || maxWalFrames < 1) ||
      maxRecords < 1 || !Number.isSafeInteger(maxRunDefinitionWireBytes) ||
      maxRunDefinitionWireBytes < 1024 ||
      !Number.isSafeInteger(submissionEpochTtlMs) || submissionEpochTtlMs < 1 ||
      submissionEpochTtlMs > maxEpochTtlMs || typeof submissionEpochNow !== 'function') {
    fail('InvalidClientRequestJournalConfiguration');
  }
  const sourceOperationLimits = snapshotClientSourceOperationLimits(rawSourceOperationLimits);
  if (primaryCurrent !== undefined && typeof primaryCurrent !== 'function') {
    fail('InvalidClientRequestJournalConfiguration');
  }
  if (inspectionTemporaryDirectory !== undefined &&
      (typeof inspectionTemporaryDirectory !== 'string' ||
        inspectionTemporaryDirectory.length === 0 || inspectionTemporaryDirectory.length > 4096 ||
        !isAbsolute(inspectionTemporaryDirectory) || inspectionTemporaryDirectory.includes('\0'))) {
    fail('InvalidClientRequestJournalConfiguration');
  }
  if (primaryDirectoryInspection !== undefined) {
    // Validate the same private view and exact selected bound BEFORE any
    // directory/format/native acquisition. No fallback on selected refusal.
    assertHostJournalDirectoryInspector(primaryDirectoryInspection, maxInspectionEntries);
  }
  const primarySqlLimits = snapshotPrimarySqlLimits(rawPrimarySqlLimits);
  const primaryExecutionLimits = snapshotPrimaryExecutionLimits(rawPrimaryExecutionLimits);
  const primarySchemaLimits = snapshotSqliteSchemaReadLimits(rawPrimarySchemaLimits);
  const primarySchemaSqlSupport = snapshotSqliteSchemaSqlSupport(rawPrimarySchemaSqlSupport, primarySchemaLimits);
  if (primaryExecutionLimits !== undefined &&
      (primarySqlLimits === undefined || maxDatabaseBytes === undefined)) {
    fail('InvalidClientRequestJournalConfiguration');
  }
  if (primarySchemaLimits !== undefined && maxDatabaseBytes === undefined) {
    fail('InvalidClientRequestJournalConfiguration');
  }
  if (maxWalFrames !== undefined && (maxDatabaseBytes === undefined ||
      primarySqlLimits === undefined || primaryExecutionLimits === undefined)) {
    fail('InvalidClientRequestJournalConfiguration');
  }
  // An optional selected-facility support bound is not a format rule or a
  // capacity issuer. Refuse original DB/WAL extent before its copy/SQLite
  // inspection, not after materializing rows. Unselected callers are unchanged.
  const inspectionBytes = maxDatabaseBytes === undefined ? maxInspectionBytes :
    Math.min(maxInspectionBytes, maxDatabaseBytes);
  const walFrames = boundedJournalWalFrames(maxWalFrames, inspectionBytes, maxDatabaseBytes);
  return {maxRecords, maxInspectionEntries, maxInspectionBytes, maxDatabaseBytes,
    primarySqlLimits, primaryExecutionLimits, primarySchemaLimits, primarySchemaSqlSupport,
    primaryCurrent, primaryDirectoryInspection, inspectionTemporaryDirectory,
    maxRunDefinitionWireBytes, submissionEpochTtlMs, submissionEpochNow, updateOriginalControl,
    sourceOperationLimits, inspectionBytes, walFrames};
}
