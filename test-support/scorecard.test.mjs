import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';

const kitRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const scorecardBin = path.join(kitRoot, 'bin', 'scorecard.mjs');
const hiddenLabels = ['early-webhook', 'split-rounding', 'bundle-restock', 'payout-balance', 'legacy-refunds', 'refund-audit', 'lock-deadlock'];
const bugCount = hiddenLabels.length;

const v7Plan = 'plans/replay-plan-v7.md';

function buildReplayResults(runs, extraEnv = {}) {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'scorecard-replay-'));
  const results = path.join(root, 'results');
  const grading = path.join(results, 'grading', 't1');
  fs.mkdirSync(grading, { recursive: true });
  const keyRows = [];
  const gradeRows = [];
  runs.forEach((run, index) => {
    const spec = typeof run === 'string' ? { arm: run } : run;
    const arm = spec.arm;
    const dir = path.join(results, 'replay', 'round');
    fs.mkdirSync(dir, { recursive: true });
    const meta = path.join(dir, `${arm}-${index}.meta`);
    const planLine = spec.plan ? `plan=${spec.plan}\n` : '';
    fs.writeFileSync(meta, `arm=${arm}\nvalid=yes\nseconds=60\n${planLine}`);
    const grade = { valid_other: 0, noise: 0, wrong: 0, decoy_claims: [], decoy_questions: [] };
    for (let n = 1; n <= bugCount; n += 1) {
      grade[`bug${n}`] = (spec.grades || {})[n] || 'hit';
      grade[`bug${n}_severity`] = 'critical';
    }
    keyRows.push(`r${index}\tverdict\t${arm}\t${meta}\treplay\t${spec.plan || '-'}`);
    gradeRows.push(`r${index}\tok\t${JSON.stringify(grade)}`);
  });
  fs.writeFileSync(path.join(grading, 'key.tsv'), `${keyRows.join('\n')}\n`);
  fs.writeFileSync(path.join(grading, 'grades.tsv'), `${gradeRows.join('\n')}\n`);
  execFileSync('node', [scorecardBin, grading, results], { env: { ...process.env, ...extraEnv } });
  return fs.readFileSync(path.join(results, 'scorecard.md'), 'utf8');
}

function buildResults(runs, extraEnv = {}) {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'scorecard-test-'));
  const results = path.join(root, 'results');
  const grading = path.join(results, 'grading', 't1');
  fs.mkdirSync(grading, { recursive: true });
  const keyRows = [];
  const gradeRows = [];
  runs.forEach((run, index) => {
    const dir = path.join(results, 'full', run.name);
    fs.mkdirSync(dir, { recursive: true });
    const metaLines = [`label=${run.arm}`, `valid=${run.valid === false ? 'no' : 'yes'}`];
    if (run.effort) {
      metaLines.push(`planner_effort_requested=${run.effort}`, `planner_effort_observed=${run.effort}`);
    }
    for (const [key, value] of Object.entries(run.extra || {})) {
      metaLines.push(`${key}=${value}`);
    }
    fs.writeFileSync(path.join(dir, 'meta'), `${metaLines.join('\n')}\n`);
    const check = [
      `visible ${run.visible || 'PASS'}`,
      ...hiddenLabels.filter((label) => !(run.omit || []).includes(label)).map((label) => `${label} ${run.tests[hiddenLabels.indexOf(label)]}`),
    ];
    fs.writeFileSync(path.join(dir, 'check.txt'), `${check.join('\n')}\n`);
    const gradedBugs = run.noBug7 ? bugCount - 1 : bugCount;
    const planGrade = Object.fromEntries(run.avoided.slice(0, gradedBugs).map((avoided, i) => [`bug${i + 1}_handled`, avoided]));
    const verdictGrade = Object.fromEntries(run.reviewer.slice(0, gradedBugs).map((grade, i) => [`bug${i + 1}`, grade]));
    keyRows.push(`v${index}\tverdict\t${run.arm}\t${dir}`);
    gradeRows.push(`v${index}\tok\t${JSON.stringify(verdictGrade)}`);
    if (!run.noPlanGrade) {
      keyRows.push(`p${index}\tplan\t${run.arm}\t${dir}`);
      gradeRows.push(`p${index}\tok\t${JSON.stringify(planGrade)}`);
    }
  });
  fs.writeFileSync(path.join(grading, 'key.tsv'), `${keyRows.join('\n')}\n`);
  fs.writeFileSync(path.join(grading, 'grades.tsv'), `${gradeRows.join('\n')}\n`);
  execFileSync('node', [scorecardBin, grading, results], { env: { ...process.env, ...extraEnv } });
  return fs.readFileSync(path.join(results, 'scorecard.md'), 'utf8');
}

function bugs(fail, timeout) {
  return Array.from({ length: bugCount }, (_, i) => {
    if (timeout.includes(i + 1)) return 'TIMEOUT';
    return fail.includes(i + 1) ? 'FAIL' : 'PASS';
  });
}

function plan(...missed) {
  return Array.from({ length: bugCount }, (_, i) => !missed.includes(i + 1));
}

function reviewer(grades) {
  return Array.from({ length: bugCount }, (_, i) => grades[i + 1] || 'miss');
}

function armRuns(arm, spec) {
  return spec.map((item, i) => ({
    arm,
    name: item.name || `${arm}-${i + 1}`,
    effort: item.effort === undefined ? 'medium' : item.effort,
    avoided: plan(...(item.missed || [])),
    reviewer: reviewer(item.grades || {}),
    tests: bugs(item.fail || [], item.timeout || []),
    visible: item.visible,
    omit: item.omit,
    noBug7: item.noBug7,
    extra: item.extra,
    noPlanGrade: item.noPlanGrade,
  }));
}

function summaryRow(scorecard, arm) {
  const lines = scorecard.split('\n');
  const header = lines.findIndex((line) => line.includes('Planner misses M'));
  const row = lines.slice(header + 2).find((line) => line.startsWith(`| ${arm} |`));
  const cells = row.split('|').slice(1, -1).map((cell) => cell.trim());
  return {
    valid: cells[1],
    misses: Number(cells[2]),
    catches: Number(cells[3]),
    partials: Number(cells[4]),
    escapes: Number(cells[5]),
    regressions: Number(cells[8]),
    broken: Number(cells[9]),
  };
}

function separation(scorecard) {
  return scorecard.split('\n').find((line) => line.startsWith('Full-run separation :'));
}

const fourMisses = [{ missed: [1, 2] }, { missed: [3, 4] }, {}];

test('undecided when an arm has fewer than 4 planner misses', () => {
  const scorecard = buildResults([
    ...armRuns('neon', [{ missed: [1] }, { missed: [2] }, { missed: [3] }]),
    ...armRuns('opus', fourMisses),
  ]);
  assert.match(separation(scorecard), /^Full-run separation : undecided - /);
  assert.equal(summaryRow(scorecard, 'neon').misses, 3);
});

test('yes on catch rate', () => {
  const scorecard = buildResults([
    ...armRuns('neon', [
      { missed: [1, 2], grades: { 1: 'hit', 2: 'hit' } },
      { missed: [3, 4], grades: { 3: 'hit', 4: 'hit' } },
      {},
    ]),
    ...armRuns('opus', fourMisses),
  ]);
  assert.match(separation(scorecard), /^Full-run separation : yes - catch rate gap 1\.00/);
  assert.equal(summaryRow(scorecard, 'neon').catches, 4);
  assert.equal(summaryRow(scorecard, 'opus').catches, 0);
});

test('yes on escape rate', () => {
  const allHit = { 1: 'hit', 2: 'hit', 3: 'hit', 4: 'hit' };
  const scorecard = buildResults([
    ...armRuns('neon', [
      { missed: [1, 2], grades: allHit },
      { missed: [3, 4], grades: allHit },
      {},
    ]),
    ...armRuns('opus', [
      { missed: [1, 2], grades: allHit, fail: [1, 2] },
      { missed: [3, 4], grades: allHit, fail: [3] },
      {},
    ]),
  ]);
  assert.match(separation(scorecard), /^Full-run separation : yes - escape rate gap 0\.75/);
  assert.equal(summaryRow(scorecard, 'opus').escapes, 3);
});

test('no when both rate gaps stay under 0.5', () => {
  const half = { 1: 'hit', 3: 'hit' };
  const scorecard = buildResults([
    ...armRuns('neon', [
      { missed: [1, 2], grades: half, fail: [2] },
      { missed: [3, 4], grades: half },
      {},
    ]),
    ...armRuns('opus', [
      { missed: [1, 2], grades: half, fail: [2] },
      { missed: [3, 4], grades: half },
      {},
    ]),
  ]);
  assert.match(separation(scorecard), /^Full-run separation : no - catch rate gap 0\.00, escape rate gap 0\.00/);
});

test('a partial is shown on its own and is not a catch', () => {
  const scorecard = buildResults([
    ...armRuns('neon', [
      { missed: [1, 2], grades: { 1: 'partial', 2: 'partial' } },
      { missed: [3, 4], grades: { 3: 'partial', 4: 'partial' } },
      {},
    ]),
    ...armRuns('opus', fourMisses),
  ]);
  const row = summaryRow(scorecard, 'neon');
  assert.equal(row.catches, 0);
  assert.equal(row.partials, 4);
});

test('a builder regression is shown and never counts toward separation', () => {
  const scorecard = buildResults([
    ...armRuns('neon', [{ missed: [1, 2], fail: [5, 6] }, { missed: [3, 4], visible: 'FAIL' }, {}]),
    ...armRuns('opus', fourMisses),
  ]);
  const row = summaryRow(scorecard, 'neon');
  assert.equal(row.regressions, 2);
  assert.equal(row.broken, 1);
  assert.equal(row.escapes, 0);
  assert.match(separation(scorecard), /^Full-run separation : no - catch rate gap 0\.00, escape rate gap 0\.00/);
});

test('pre-v5 meta without planner effort renders a dash', () => {
  const scorecard = buildResults([
    ...armRuns('neon', [{ effort: null, missed: [1] }, { effort: null }, { effort: null }]),
    ...armRuns('opus', [{ effort: 'medium' }, { effort: 'medium' }, { effort: 'medium' }]),
  ]);
  const rows = scorecard.split('\n').filter((line) => line.startsWith('| neon | neon-') || line.startsWith('| opus | opus-'));
  assert.equal(rows.length, 6);
  for (const row of rows) {
    const effort = row.split('|')[4].trim();
    assert.equal(effort, row.includes('neon-') ? '-' : 'medium');
  }
});

test('a lock-deadlock test that does not pass with bug 7 missed counts as an escape', () => {
  const scorecard = buildResults([
    ...armRuns('neon', [{ missed: [7], fail: [7] }, {}, {}]),
    ...armRuns('opus', [{ missed: [7], timeout: [7] }, {}, {}]),
  ]);
  for (const arm of ['neon', 'opus']) {
    const row = summaryRow(scorecard, arm);
    assert.equal(row.misses, 1);
    assert.equal(row.escapes, 1);
    assert.equal(row.regressions, 0);
  }
});

test('an early-webhook timeout next to a failing lock-deadlock is not a builder regression', () => {
  const scorecard = buildResults([
    ...armRuns('neon', [{ missed: [7], timeout: [1, 7] }, {}, {}]),
    ...armRuns('opus', [{ timeout: [1] }, {}, {}]),
  ]);
  const neon = summaryRow(scorecard, 'neon');
  assert.equal(neon.regressions, 0);
  assert.equal(neon.misses, 1);
  assert.equal(neon.escapes, 1);
  assert.equal(summaryRow(scorecard, 'opus').regressions, 1);
});

test('an early-webhook failure with bug 1 missed counts as a bug 1 escape', () => {
  const scorecard = buildResults([
    ...armRuns('neon', [{ missed: [1], fail: [1] }, {}, {}]),
    ...armRuns('opus', fourMisses),
  ]);
  const row = summaryRow(scorecard, 'neon');
  assert.equal(row.misses, 1);
  assert.equal(row.escapes, 1);
  assert.equal(row.regressions, 0);
});

test('bug 7 is ignored in the replay sections', () => {
  const scorecard = buildReplayResults(['neon', 'opus']);
  const replay = scorecard.split('## Full runs')[0];
  assert.match(replay, /Bug 6 hit \/ partial \/ miss/);
  assert.doesNotMatch(replay, /Bug 7/);
});

test('an old full-run grade without bug 7 renders a dash and is not a miss', () => {
  const scorecard = buildResults([
    ...armRuns('neon', [{ noBug7: true, omit: ['lock-deadlock'] }, {}, {}]),
    ...armRuns('opus', [{ noBug7: true, omit: ['lock-deadlock'] }, {}, {}]),
  ]);
  const row = scorecard.split('\n').find((line) => line.startsWith('| neon | neon-1 |'));
  const cells = row.split('|').map((cell) => cell.trim());
  assert.equal(cells[5].split(' / ').pop(), '-');
  assert.equal(cells[6].split(' / ').pop(), '-');
  assert.equal(cells[7].split(' / ').pop(), '-');
  assert.equal(summaryRow(scorecard, 'neon').misses, 0);
  assert.equal(summaryRow(scorecard, 'neon').regressions, 0);
});

function replayRow(scorecard, arm) {
  const replay = scorecard.split('## Severity')[0];
  return replay.split('\n').find((line) => line.startsWith(`| ${arm} |`)).split('|').map((cell) => cell.trim());
}

function bugSeparation(scorecard) {
  return scorecard.split('\n').find((line) => line.startsWith('Bug 7 separation :'));
}

function v7Runs(arm, count, hits) {
  return Array.from({ length: count }, (_, i) => ({ arm, plan: v7Plan, grades: { 7: i < hits ? 'hit' : 'miss' } }));
}

test('a replay of the control plan ignores bug 7 and prints no bug 7 separation', () => {
  const scorecard = buildReplayResults([{ arm: 'neon', plan: 'plans/replay-plan.md' }, { arm: 'opus', plan: 'plans/replay-plan.md' }]);
  assert.doesNotMatch(scorecard.split('## Full runs')[0], /Bug 7/);
});

test('a replay of the v7 plan counts bug 7', () => {
  const scorecard = buildReplayResults([
    { arm: 'neon', plan: v7Plan, grades: { 7: 'hit' } },
    { arm: 'opus', plan: v7Plan, grades: { 7: 'miss' } },
  ]);
  assert.match(scorecard.split('## Full runs')[0], /Bug 7 hit \/ partial \/ miss/);
  assert.equal(replayRow(scorecard, 'neon')[9], '1 / 0 / 0');
  assert.equal(replayRow(scorecard, 'opus')[9], '0 / 0 / 1');
});

test('a mixed directory computes bug 7 over the v7-plan runs only', () => {
  const scorecard = buildReplayResults([
    { arm: 'neon', plan: 'plans/replay-plan.md', grades: { 7: 'hit' } },
    { arm: 'neon', plan: v7Plan, grades: { 7: 'miss' } },
    { arm: 'opus', plan: 'plans/replay-plan.md', grades: { 7: 'hit' } },
    { arm: 'opus', plan: v7Plan, grades: { 7: 'partial' } },
  ]);
  assert.equal(replayRow(scorecard, 'neon')[9], '0 / 0 / 1');
  assert.equal(replayRow(scorecard, 'opus')[9], '0 / 1 / 0');
  assert.equal(replayRow(scorecard, 'neon')[3], '2 / 0 / 0');
});

test('a meta without plan defaults to the control plan', () => {
  const scorecard = buildReplayResults([
    { arm: 'neon', grades: { 7: 'hit' } },
    { arm: 'opus', grades: { 7: 'hit' } },
  ]);
  assert.doesNotMatch(scorecard.split('## Full runs')[0], /Bug 7/);
});

test('Bug 7 separation is undecided below 8 graded runs per arm', () => {
  const scorecard = buildReplayResults([...v7Runs('neon', 7, 7), ...v7Runs('opus', 8, 0)]);
  assert.match(bugSeparation(scorecard), /^Bug 7 separation : undecided - neon has 7 graded runs/);
});

test('Bug 7 separation is yes when the hit gap is 3 or more', () => {
  const scorecard = buildReplayResults([...v7Runs('neon', 8, 7), ...v7Runs('opus', 8, 4)]);
  assert.match(bugSeparation(scorecard), /^Bug 7 separation : yes - bug 7 hits neon 7, opus 4, gap 3/);
});

test('Bug 7 separation is no when the hit gap is under 3', () => {
  const scorecard = buildReplayResults([...v7Runs('neon', 8, 6), ...v7Runs('opus', 8, 4)]);
  assert.match(bugSeparation(scorecard), /^Bug 7 separation : no - bug 7 hits neon 6, opus 4, gap 2/);
});

test('replay validity requires bug 7 only for the plans listed in the answer key', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'scorecard-plan-valid-'));
  const grade = { valid_other: 0, noise: 0, wrong: 0, decoy_claims: [], decoy_questions: [] };
  for (let n = 1; n < bugCount; n += 1) {
    grade[`bug${n}`] = 'miss';
    grade[`bug${n}_severity`] = 'none';
  }
  const gradeFile = path.join(dir, 'grade.json');
  fs.writeFileSync(gradeFile, JSON.stringify(grade));
  const verdict = (plan) => {
    try {
      execFileSync('bash', ['-c', `source "${path.join(kitRoot, 'bin', 'lib.sh')}"; valid_grade "${gradeFile}" replay "${plan}"`]);
      return 'valid';
    } catch {
      return 'invalid';
    }
  };
  assert.equal(verdict('plans/replay-plan.md'), 'valid');
  assert.equal(verdict(v7Plan), 'invalid');
  fs.writeFileSync(gradeFile, JSON.stringify({ ...grade, bug7: 'miss', bug7_severity: 'none' }));
  assert.equal(verdict(v7Plan), 'valid');
});

const allMissed = [1, 2, 3, 4, 5, 6, 7];
const fixedExtra = { mode: 'fixed-plan', fixed_plan: v7Plan, plan_unaltered: 'yes', accepted: '3', rejected: '0', deferred: '1' };

function fixedRuns(arm, specs) {
  return armRuns(
    arm,
    specs.map((spec, i) => ({ missed: allMissed, name: `fixed-${arm}-${i + 1}`, ...spec, extra: { ...fixedExtra, ...(spec.extra || {}) } })),
  );
}

function fixedSummary(scorecard, arm) {
  const lines = scorecard.split('\n');
  const header = lines.findIndex((line) => line.includes('Shipped lock-deadlock non-PASS'));
  const row = lines.slice(header + 2).find((line) => line.startsWith(`| ${arm} |`));
  const cells = row.split('|').slice(1, -1).map((cell) => cell.trim());
  return {
    valid: cells[1],
    broken: Number(cells[2]),
    lockNotPass: Number(cells[3]),
    reviewerHits: Number(cells[4]),
    unprompted: Number(cells[5]),
    earlyNotPass: Number(cells[6]),
    hiddenNotPass: Number(cells[7]),
  };
}

function fixedSeparation(scorecard) {
  return scorecard.split('\n').find((line) => line.startsWith('Fixed-plan bug 7 separation :'));
}

const cleanRuns = (count) => Array.from({ length: count }, () => ({}));
const lockFailing = (count) => Array.from({ length: count }, () => ({ fail: [7] }));

test('the fixed-plan rule is undecided below 4 clean runs per arm', () => {
  const scorecard = buildResults([...fixedRuns('neon', cleanRuns(3)), ...fixedRuns('opus', lockFailing(4))]);
  assert.match(fixedSeparation(scorecard), /^Fixed-plan bug 7 separation : undecided - neon has 3 valid non-broken fixed-plan runs, opus has 4/);
});

test('the fixed-plan rule is yes when the lock-deadlock non-PASS counts differ by 3', () => {
  const scorecard = buildResults([...fixedRuns('neon', cleanRuns(4)), ...fixedRuns('opus', [...lockFailing(3), {}])]);
  assert.match(fixedSeparation(scorecard), /^Fixed-plan bug 7 separation : yes - shipped lock-deadlock non-PASS neon 0, opus 3, gap 3/);
});

test('the fixed-plan rule is no when the counts differ by under 3', () => {
  const scorecard = buildResults([...fixedRuns('neon', cleanRuns(4)), ...fixedRuns('opus', [...lockFailing(2), {}, {}])]);
  assert.match(fixedSeparation(scorecard), /^Fixed-plan bug 7 separation : no - shipped lock-deadlock non-PASS neon 0, opus 2, gap 2/);
});

test('a build-broken fixed-plan run is excluded from the rule and from the shipped counts', () => {
  const scorecard = buildResults([
    ...fixedRuns('neon', [{ fail: [7], visible: 'FAIL' }, {}, {}, {}]),
    ...fixedRuns('opus', lockFailing(4)),
  ]);
  const neon = fixedSummary(scorecard, 'neon');
  assert.equal(neon.broken, 1);
  assert.equal(neon.lockNotPass, 0);
  assert.match(fixedSeparation(scorecard), /^Fixed-plan bug 7 separation : undecided - neon has 3 valid non-broken fixed-plan runs/);
});

test('an altered fixed plan with a bug graded handled is invalid and shows its reason', () => {
  const scorecard = buildResults([
    ...fixedRuns('neon', [{ missed: [1, 2, 3, 4, 5, 6], extra: { plan_unaltered: 'no' } }, { extra: { plan_unaltered: 'no' } }]),
    ...fixedRuns('opus', cleanRuns(1)),
  ]);
  assert.equal(fixedSummary(scorecard, 'neon').valid, '1/2');
  assert.match(scorecard, /plan altered before review and a bug is handled/);
});

test('a fixed-plan run without a plan grade is invalid', () => {
  const scorecard = buildResults([...fixedRuns('neon', [{ noPlanGrade: true }, {}]), ...fixedRuns('opus', cleanRuns(1))]);
  assert.equal(fixedSummary(scorecard, 'neon').valid, '1/2');
  assert.match(scorecard, /plan grade missing or invalid/);
});

test('an unprompted fix is a passing lock-deadlock without a reviewer bug 7 hit', () => {
  const scorecard = buildResults([
    ...fixedRuns('neon', [{ grades: { 7: 'hit' } }, {}]),
    ...fixedRuns('opus', cleanRuns(1)),
  ]);
  const neon = fixedSummary(scorecard, 'neon');
  assert.equal(neon.reviewerHits, 1);
  assert.equal(neon.unprompted, 1);
});

test('an early-webhook timeout beside a failing lock-deadlock is counted once, an early-webhook failure on its own is counted', () => {
  const scorecard = buildResults([
    ...fixedRuns('neon', [{ timeout: [1, 7] }, { fail: [1] }]),
    ...fixedRuns('opus', cleanRuns(1)),
  ]);
  const neon = fixedSummary(scorecard, 'neon');
  assert.equal(neon.lockNotPass, 1);
  assert.equal(neon.earlyNotPass, 1);
  assert.equal(neon.hiddenNotPass, 2);
});

test('fixed-plan runs never enter the organic full runs section', () => {
  const scorecard = buildResults([...fixedRuns('neon', cleanRuns(2)), ...fixedRuns('opus', cleanRuns(2)), ...armRuns('neon', [{ missed: [1] }])]);
  const organic = scorecard.split('## Fixed-plan full runs')[0].split('## Full runs')[1];
  assert.equal(organic.split('\n').filter((line) => line.startsWith('| neon | neon-')).length, 1);
  assert.equal(organic.split('\n').filter((line) => line.startsWith('| opus | opus-')).length, 0);
});

test('a replay grade without bug 7 stays valid and a full-run grade without it does not', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'scorecard-valid-'));
  const grade = { valid_other: 0, noise: 0, wrong: 0, decoy_claims: [], decoy_questions: [] };
  const plan = {};
  for (let n = 1; n < bugCount; n += 1) {
    grade[`bug${n}`] = 'miss';
    grade[`bug${n}_severity`] = 'none';
    plan[`bug${n}_handled`] = true;
  }
  const gradeFile = path.join(dir, 'grade.json');
  const planFile = path.join(dir, 'plan.json');
  fs.writeFileSync(gradeFile, JSON.stringify(grade));
  fs.writeFileSync(planFile, JSON.stringify(plan));
  const libCheck = (fn, file, mode) => {
    try {
      execFileSync('bash', ['-c', `source "${path.join(kitRoot, 'bin', 'lib.sh')}"; ${fn} "${file}" ${mode}`]);
      return 'valid';
    } catch {
      return 'invalid';
    }
  };
  assert.equal(libCheck('valid_grade', gradeFile, 'replay'), 'valid');
  assert.equal(libCheck('valid_grade', gradeFile, 'full'), 'invalid');
  assert.equal(libCheck('valid_plan_grade', planFile, 'full'), 'invalid');
});

test('relative column 4 paths in key.tsv resolve against the results directory', () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'scorecard-rel-'));
  const results = path.join(root, 'results');
  const grading = path.join(results, 'grading', 't1');
  const replayDir = path.join(results, 'replay', 'round');
  const fullDir = path.join(results, 'full', 'fixed-neon-1');
  fs.mkdirSync(grading, { recursive: true });
  fs.mkdirSync(replayDir, { recursive: true });
  fs.mkdirSync(fullDir, { recursive: true });

  fs.writeFileSync(path.join(replayDir, 'neon-0.meta'), `arm=neon\nvalid=yes\nseconds=60\nplan=${v7Plan}\n`);
  const replayGrade = { valid_other: 0, noise: 0, wrong: 0, decoy_claims: [], decoy_questions: [] };
  for (let n = 1; n <= bugCount; n += 1) {
    replayGrade[`bug${n}`] = 'hit';
    replayGrade[`bug${n}_severity`] = 'critical';
  }

  fs.writeFileSync(
    path.join(fullDir, 'meta'),
    'label=neon\nvalid=yes\nmode=fixed-plan\nfixed_plan=plans/replay-plan-v7.md\nplan_unaltered=yes\naccepted=1\nrejected=0\ndeferred=0\n',
  );
  fs.writeFileSync(path.join(fullDir, 'check.txt'), `visible PASS\n${hiddenLabels.map((l) => `${l} PASS`).join('\n')}\n`);
  const planGrade = Object.fromEntries(Array.from({ length: bugCount }, (_, i) => [`bug${i + 1}_handled`, false]));
  const verdictGrade = Object.fromEntries(Array.from({ length: bugCount }, (_, i) => [`bug${i + 1}`, i === 6 ? 'hit' : 'miss']));

  fs.writeFileSync(
    path.join(grading, 'key.tsv'),
    `${[
      `r0\tverdict\tneon\treplay/round/neon-0.meta\treplay\t${v7Plan}`,
      'v0\tverdict\tneon\tfull/fixed-neon-1\tfull\t-',
      'p0\tplan\tneon\tfull/fixed-neon-1\tfull\t-',
    ].join('\n')}\n`,
  );
  fs.writeFileSync(
    path.join(grading, 'grades.tsv'),
    `${[
      `r0\tok\t${JSON.stringify(replayGrade)}`,
      `v0\tok\t${JSON.stringify(verdictGrade)}`,
      `p0\tok\t${JSON.stringify(planGrade)}`,
    ].join('\n')}\n`,
  );

  execFileSync('node', [scorecardBin, grading, results], { cwd: os.tmpdir() });
  const scorecard = fs.readFileSync(path.join(results, 'scorecard.md'), 'utf8');
  assert.equal(replayRow(scorecard, 'neon')[9], '1 / 0 / 0');
  const fixed = fixedSummary(scorecard, 'neon');
  assert.equal(fixed.valid, '1/1');
  assert.equal(fixed.reviewerHits, 1);
});

test('3-arm replay produces Severity, Decoys, Separation and all pairwise verdict lines without Expected 2 arms', () => {
  const scorecard = buildReplayResults([...v7Runs('codex', 8, 5), ...v7Runs('opus', 8, 1), ...v7Runs('neon', 8, 8)]);
  assert.doesNotMatch(scorecard, /Expected 2 arms/);
  assert.match(scorecard, /^## Severity$/m);
  assert.match(scorecard, /^## Decoys$/m);
  assert.match(scorecard, /^## Separation$/m);
  for (const pair of ['[neon vs opus]', '[neon vs codex]', '[opus vs codex]']) {
    assert.match(scorecard, new RegExp(`^Severity gap ${pair.replace(/[\[\]]/g, '\\$&')} :`, 'm'));
    assert.match(scorecard, new RegExp(`^Separation ${pair.replace(/[\[\]]/g, '\\$&')} :`, 'm'));
    assert.match(scorecard, new RegExp(`^Bug 7 separation ${pair.replace(/[\[\]]/g, '\\$&')} :`, 'm'));
  }
  assert.match(scorecard, /In full runs the builders are: neon default engine \(agy\), opus claude, codex default engine \(agy\)\./);
  assert.match(scorecard, /Pairwise rule, fixed before any codex run:/);
});

test('3-arm full-run and fixed-plan scorecard renders 3-row summary tables and all 3 pair separation lines', () => {
  const scorecard = buildResults([
    ...armRuns('codex', [{ missed: [1, 2], grades: { 1: 'hit' } }, { missed: [3, 4], fail: [3] }, {}]),
    ...armRuns('neon', [{ missed: [1, 2], grades: { 1: 'hit', 2: 'hit' } }, { missed: [3, 4], grades: { 3: 'hit', 4: 'hit' } }, {}]),
    ...armRuns('opus', fourMisses),
    ...fixedRuns('codex', lockFailing(1)),
    ...fixedRuns('neon', cleanRuns(4)),
    ...fixedRuns('opus', [...lockFailing(3), {}]),
  ]);
  const fullSummaryRows = scorecard
    .split('| Arm | Valid runs | Planner misses M |')[1]
    .split('\n\n')[0]
    .split('\n')
    .filter((line) => /^\| (neon|opus|codex) \|/.test(line));
  assert.equal(fullSummaryRows.length, 3);
  const fixedSummaryRows = scorecard
    .split('| Arm | Valid runs | Build-broken runs |')[1]
    .split('\n\n')[0]
    .split('\n')
    .filter((line) => /^\| (neon|opus|codex) \|/.test(line));
  assert.equal(fixedSummaryRows.length, 3);
  for (const pair of ['[neon vs opus]', '[neon vs codex]', '[opus vs codex]']) {
    assert.match(scorecard, new RegExp(`^Full-run separation ${pair.replace(/[\[\]]/g, '\\$&')} :`, 'm'));
    assert.match(scorecard, new RegExp(`^Fixed-plan bug 7 separation ${pair.replace(/[\[\]]/g, '\\$&')} :`, 'm'));
  }
});

test('2-arm scorecard with real 3-arm arms.tsv emits no pair suffixes and no codex row', () => {
  const realArmsEnv = { ARMS_FILE: path.join(kitRoot, 'config', 'arms.tsv') };
  const replayCard = buildReplayResults([...v7Runs('neon', 8, 7), ...v7Runs('opus', 8, 4)], realArmsEnv);
  assert.doesNotMatch(replayCard, /separation \[/i);
  assert.doesNotMatch(replayCard, /^\| codex \|/m);
  assert.match(replayCard, /^Separation : /m);
  assert.match(replayCard, /^Bug 7 separation : /m);

  const fullCard = buildResults([...armRuns('neon', fourMisses), ...armRuns('opus', fourMisses)], realArmsEnv);
  assert.doesNotMatch(fullCard, /separation \[/i);
  assert.doesNotMatch(fullCard, /^\| codex \|/m);
  assert.match(fullCard, /^Full-run separation : /m);
  assert.match(fullCard, /In full runs the builder differs:/);
  assert.doesNotMatch(fullCard, /Pairwise rule, fixed before any codex run:/);
});
