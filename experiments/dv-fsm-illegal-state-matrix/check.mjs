#!/usr/bin/env node
'use strict';

import fs from 'node:fs';

const legal = ['000', '001', '011', '010', '110'];
const legalNext = ['001', '011', '010', '110', '000'];
const illegal = ['100', '101', '111'];
const specs = ['RECOVER', 'HOLD', 'REPORT'];
const header = [
  'spec', 'kind', 'code', 'start', 'final', 'recovery_cycles',
  'error_injected', 'error_final', 'checks', 'status'
];

function expectedRows() {
  const rows = [];
  for (const spec of specs) {
    for (let i = 0; i < legal.length; i += 1) {
      rows.push({
        spec, kind: 'LEGAL', code: legal[i], start: legal[i],
        final: legalNext[i], recovery_cycles: '0', error_injected: '0',
        error_final: '0', checks: '4', status: 'PASS'
      });
    }
    for (const code of illegal) {
      rows.push({
        spec, kind: 'ILLEGAL', code, start: code,
        final: spec === 'RECOVER' ? '000' : code,
        recovery_cycles: spec === 'RECOVER' ? '1' : '-1',
        error_injected: spec === 'HOLD' ? '0' : '1',
        error_final: spec === 'REPORT' ? '1' : '0',
        checks: '5', status: 'PASS'
      });
    }
  }
  return rows;
}

function parseCsv(text) {
  const lines = text.trimEnd().split('\n');
  if (lines[0] !== header.join(',')) {
    throw new Error(`CSV header mismatch: ${lines[0]}`);
  }
  return lines.slice(1).map((line, rowIndex) => {
    const fields = line.split(',');
    if (fields.length !== header.length) {
      throw new Error(`row ${rowIndex + 2}: expected 10 fields, got ${fields.length}`);
    }
    return Object.fromEntries(header.map((key, i) => [key, fields[i]]));
  });
}

function parseSummary(text) {
  const result = {};
  for (const line of text.trimEnd().split('\n')) {
    const match = /^([a-z_]+)=([0-9]+)$/.exec(line);
    if (!match) throw new Error(`bad summary line: ${line}`);
    if (Object.hasOwn(result, match[1])) throw new Error(`duplicate summary key: ${match[1]}`);
    result[match[1]] = Number(match[2]);
  }
  return result;
}

function main() {
  const [csvPath, summaryPath, policy] = process.argv.slice(2);
  if (!csvPath || !summaryPath || !['--expect-pass', '--expect-fault'].includes(policy)) {
    console.error('usage: node check.mjs <matrix.csv> <summary.txt> --expect-pass|--expect-fault');
    process.exit(2);
  }
  const actual = parseCsv(fs.readFileSync(csvPath, 'utf8'));
  const expected = expectedRows();
  if (actual.length !== expected.length) {
    throw new Error(`scenario count mismatch: actual=${actual.length} expected=${expected.length}`);
  }

  const mismatches = [];
  for (let i = 0; i < expected.length; i += 1) {
    for (const field of header) {
      if (actual[i][field] !== expected[i][field]) {
        mismatches.push({ row: i + 2, spec: expected[i].spec, code: expected[i].code,
          field, actual: actual[i][field], expected: expected[i][field] });
      }
    }
  }
  for (const mismatch of mismatches) {
    console.log(`ORACLE_MISMATCH row=${mismatch.row} spec=${mismatch.spec} code=${mismatch.code} field=${mismatch.field} actual=${mismatch.actual} expected=${mismatch.expected}`);
  }

  const summary = parseSummary(fs.readFileSync(summaryPath, 'utf8'));
  const counts = {
    scenarios: actual.length,
    legal: actual.filter(row => row.kind === 'LEGAL').length,
    illegal: actual.filter(row => row.kind === 'ILLEGAL').length,
    recover_illegal: actual.filter(row => row.spec === 'RECOVER' && row.kind === 'ILLEGAL').length,
    hold_illegal: actual.filter(row => row.spec === 'HOLD' && row.kind === 'ILLEGAL').length,
    report_illegal: actual.filter(row => row.spec === 'REPORT' && row.kind === 'ILLEGAL').length,
    checks: actual.reduce((sum, row) => sum + Number(row.checks), 0),
    failed_rows: actual.filter(row => row.status === 'FAIL').length,
    assertion_failures: policy === '--expect-fault' ? 9 : 0
  };
  const expectedKeys = Object.keys(counts);
  if (Object.keys(summary).length !== expectedKeys.length) {
    throw new Error('summary key count mismatch');
  }
  for (const key of expectedKeys) {
    if (summary[key] !== counts[key]) {
      throw new Error(`summary ${key}: actual=${summary[key]} recomputed=${counts[key]}`);
    }
  }
  if (counts.scenarios !== 24 || counts.legal !== 15 || counts.illegal !== 9 || counts.checks !== 105) {
    throw new Error(`coverage totals are incomplete: ${JSON.stringify(counts)}`);
  }

  const faultFields = mismatches.filter(item => item.spec === 'RECOVER' &&
    illegal.includes(item.code) && item.kind !== 'LEGAL');
  if (policy === '--expect-pass') {
    if (mismatches.length !== 0 || counts.failed_rows !== 0) {
      throw new Error(`expected clean matrix, got field_mismatches=${mismatches.length} failed_rows=${counts.failed_rows}`);
    }
  } else {
    const badCodes = new Set(faultFields.map(item => item.code));
    const outsideFault = mismatches.filter(item => !(item.spec === 'RECOVER' &&
      illegal.includes(item.code) && item.kind !== 'LEGAL'));
    if (badCodes.size !== 3 || counts.failed_rows !== 3 || outsideFault.length !== 0) {
      throw new Error(`fault scope mismatch: codes=${badCodes.size} failed_rows=${counts.failed_rows} outside=${outsideFault.length}`);
    }
  }
  console.log(`ORACLE_SUMMARY scenarios=${counts.scenarios} legal=${counts.legal} illegal=${counts.illegal} checks=${counts.checks} field_mismatches=${mismatches.length} failed_rows=${counts.failed_rows}`);
  console.log(policy === '--expect-pass' ? 'ORACLE_PASS' : 'ORACLE_EXPECTED_FAULT_PASS');
}

try {
  main();
} catch (error) {
  console.error(`ORACLE_ERROR ${error.message}`);
  process.exit(1);
}
