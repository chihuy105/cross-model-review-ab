import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const scriptDir = path.dirname(fileURLToPath(import.meta.url));
const kitRoot = path.resolve(scriptDir, '..');
const benchRoot = path.join(kitRoot, 'benchmarks', process.env.BENCH || 'plan-review');
const answerKeyPath = path.join(benchRoot, 'oracle', 'answer-key.md');
const armsFilePath = process.env.ARMS_FILE || path.join(kitRoot, 'config', 'arms.tsv');

const gradingDir = process.argv[2];
const resultsDir = process.argv[3];

if (!gradingDir || !resultsDir) {
  process.stderr.write('usage: scorecard.mjs <grading dir> <results dir>\n');
  process.exit(2);
}

function readText(filePath) {
  try {
    return fs.readFileSync(filePath, 'utf8');
  } catch {
    return '';
  }
}

function parseKv(text) {
  const map = {};
  for (const line of text.split(/\r?\n/)) {
    if (!line) continue;
    const idx = line.indexOf('=');
    if (idx === -1) continue;
    map[line.slice(0, idx)] = line.slice(idx + 1);
  }
  return map;
}

function parseTsv(text) {
  const rows = [];
  for (const line of text.split(/\r?\n/)) {
    if (!line) continue;
    rows.push(line.split('\t'));
  }
  return rows;
}

function listSubdirs(dirPath) {
  try {
    return fs
      .readdirSync(dirPath, { withFileTypes: true })
      .filter((entry) => entry.isDirectory())
      .map((entry) => path.join(dirPath, entry.name))
      .sort();
  } catch {
    return [];
  }
}

function listFiles(dirPath, suffix) {
  try {
    return fs
      .readdirSync(dirPath, { withFileTypes: true })
      .filter((entry) => entry.isFile() && entry.name.endsWith(suffix))
      .map((entry) => path.join(dirPath, entry.name))
      .sort();
  } catch {
    return [];
  }
}

function formatMean(sum, count) {
  if (count === 0) return '-';
  return (sum / count).toFixed(1);
}

const keyRows = parseTsv(readText(path.join(gradingDir, 'key.tsv')));
const gradeRows = parseTsv(readText(path.join(gradingDir, 'grades.tsv')));

const gradesById = new Map();
for (const row of gradeRows) {
  const [id, status, jsonStr] = row;
  let parsed = null;
  if (status === 'ok' && jsonStr) {
    try {
      parsed = JSON.parse(jsonStr);
    } catch {
      parsed = null;
    }
  }
  gradesById.set(id, { status, data: parsed });
}

const replayMetas = [];
for (const runDir of listSubdirs(path.join(resultsDir, 'replay'))) {
  for (const metaPath of listFiles(runDir, '.meta')) {
    const meta = parseKv(readText(metaPath));
    replayMetas.push({
      label: path.basename(metaPath, '.meta'),
      path: path.resolve(metaPath),
      meta,
    });
  }
}

const replayMetaPaths = new Set(replayMetas.map((m) => m.path));

const fullDirs = listSubdirs(path.join(resultsDir, 'full'));
const allFullRuns = fullDirs.map((runDir) => {
  const meta = parseKv(readText(path.join(runDir, 'meta')));
  const checkText = readText(path.join(runDir, 'check.txt'));
  const checkResults = new Map();
  const checkLabels = [];
  let visible = null;
  for (const line of checkText.split(/\r?\n/)) {
    const match = line.match(/^(\S+)\s+(PASS|FAIL|TIMEOUT)$/);
    if (!match) continue;
    const [, label, status] = match;
    if (label === 'visible') {
      visible = status;
      continue;
    }
    checkLabels.push(label);
    checkResults.set(label, status);
  }
  return { runDir, meta, checkResults, checkLabels, visible };
});
const fullRuns = allFullRuns.filter((run) => run.meta.mode !== 'fixed-plan');
const fixedRuns = allFullRuns.filter((run) => run.meta.mode === 'fixed-plan');

const armRegistry = new Map();
const registryOrder = [];
const armsTsvRows = parseTsv(readText(armsFilePath));
for (let i = 1; i < armsTsvRows.length; i += 1) {
  const [arm, entry = '', builder = '', chain = ''] = armsTsvRows[i];
  if (!arm) continue;
  if (!armRegistry.has(arm)) registryOrder.push(arm);
  armRegistry.set(arm, { arm, entry, builder, chain });
}

const seenArms = new Set();
for (const item of replayMetas) {
  if (item.meta.arm) seenArms.add(item.meta.arm);
}
for (const run of allFullRuns) {
  if (run.meta.label) seenArms.add(run.meta.label);
}

const armOrder = [];
for (const arm of registryOrder) {
  if (seenArms.has(arm)) armOrder.push(arm);
}
for (const arm of seenArms) {
  if (!armRegistry.has(arm)) armOrder.push(arm);
}
if (armOrder.length === 0) {
  armOrder.push('neon', 'opus');
}

const armPairs = [];
for (let i = 0; i < armOrder.length; i += 1) {
  for (let j = i + 1; j < armOrder.length; j += 1) {
    armPairs.push([armOrder[i], armOrder[j]]);
  }
}

function pairSuffix(armA, armB) {
  return armOrder.length > 2 ? ` [${armA} vs ${armB}]` : '';
}

const answerKeyText = readText(answerKeyPath);
const bugNumbers = [];
const expectedSeverity = new Map();
const testLabelByBug = new Map();
const fullRunsOnlyBugs = new Set();
const replayPlansByBug = new Map();
let currentBug = null;
for (const line of answerKeyText.split(/\r?\n/)) {
  const bugMatch = line.match(/^## Bug (\d+) - /);
  if (bugMatch) {
    currentBug = Number(bugMatch[1]);
    bugNumbers.push(currentBug);
    const idMatch = line.match(/\(([A-Z][A-Z0-9_]*)\)\s*$/);
    if (idMatch) {
      testLabelByBug.set(currentBug, idMatch[1].toLowerCase().replace(/_/g, '-'));
    }
    continue;
  }
  if (/^## /.test(line)) {
    currentBug = null;
    continue;
  }
  if (currentBug !== null) {
    const sevMatch = line.match(/^Expected severity:\s*(critical|high|medium|low)\b/);
    if (sevMatch) {
      expectedSeverity.set(currentBug, sevMatch[1]);
    }
    if (/^Scope:\s*full-runs-only\s*$/.test(line)) {
      fullRunsOnlyBugs.add(currentBug);
    }
    const plansMatch = line.match(/^Replay plans:\s*(.*)$/);
    if (plansMatch) {
      replayPlansByBug.set(currentBug, new Set(plansMatch[1].split(/[\s,]+/).filter(Boolean)));
    }
  }
}

const DEFAULT_REPLAY_PLAN = 'plans/replay-plan.md';

function replayPlanOf(meta) {
  return meta.plan || DEFAULT_REPLAY_PLAN;
}

function bugApplies(n, plan) {
  if (!fullRunsOnlyBugs.has(n)) return true;
  const plans = replayPlansByBug.get(n);
  return plans !== undefined && plans.has(plan);
}

const replayBugNumbers = bugNumbers.filter((n) => !fullRunsOnlyBugs.has(n) || replayMetas.some((m) => bugApplies(n, replayPlanOf(m.meta))));
const replayPlanByMetaPath = new Map(replayMetas.map((m) => [m.path, replayPlanOf(m.meta)]));
const decoyIds = [...answerKeyText.matchAll(/^- (DECOY_[A-Z0-9_]+):/gm)].map((m) => m[1]);

const SEVERITY_LEVELS = ['critical', 'high', 'medium', 'low'];

function createArmStats() {
  const bugs = {};
  const bugRuns = {};
  const sevCounts = {};
  const sevMatches = {};
  const sevGraded = {};
  for (const n of bugNumbers) {
    const key = `bug${n}`;
    bugs[key] = { hit: 0, partial: 0, miss: 0 };
    bugRuns[key] = 0;
    sevCounts[key] = { critical: 0, high: 0, medium: 0, low: 0 };
    sevMatches[key] = 0;
    sevGraded[key] = 0;
  }
  const decoyClaimsById = new Map();
  const decoyQuestionsById = new Map();
  for (const id of decoyIds) {
    decoyClaimsById.set(id, 0);
    decoyQuestionsById.set(id, 0);
  }
  return {
    total: 0,
    valid: 0,
    validSeconds: 0,
    bugs,
    bugRuns,
    sevCounts,
    sevMatches,
    sevGraded,
    validOtherSum: 0,
    noiseSum: 0,
    wrongSum: 0,
    decoyClaimsSum: 0,
    decoyClaimsGraded: 0,
    decoyClaimsById,
    decoyQuestionsSum: 0,
    decoyQuestionsGraded: 0,
    decoyQuestionsById,
    graded: 0,
    ungraded: 0,
  };
}

const replayArmStats = new Map();
for (const arm of armOrder) {
  replayArmStats.set(arm, createArmStats());
}

const invalidReplayRuns = [];
for (const item of replayMetas) {
  const arm = item.meta.arm;
  if (!replayArmStats.has(arm)) {
    replayArmStats.set(arm, createArmStats());
  }
  const s = replayArmStats.get(arm);
  s.total += 1;
  if (item.meta.valid === 'yes') {
    s.valid += 1;
    const sec = Number(item.meta.seconds);
    if (!Number.isNaN(sec)) s.validSeconds += sec;
  } else {
    invalidReplayRuns.push({
      label: item.label,
      reason: item.meta.reason || 'unknown',
    });
  }
}

const fullPlanGrades = new Map();
const fullVerdictGrades = new Map();

for (const row of keyRows) {
  const [id, kind, arm, source] = row;
  const resolvedSource = source ? path.resolve(resultsDir, source) : '';
  const grade = gradesById.get(id);
  const isOk = grade && grade.status === 'ok' && grade.data;

  if (kind === 'verdict' && (replayMetaPaths.has(resolvedSource) || resolvedSource.endsWith('.meta'))) {
    const s = replayArmStats.get(arm);
    if (!s) continue;
    if (isOk) {
      s.graded += 1;
      const runPlan = replayPlanByMetaPath.get(resolvedSource) || DEFAULT_REPLAY_PLAN;
      for (const n of replayBugNumbers) {
        if (!bugApplies(n, runPlan)) continue;
        const key = `bug${n}`;
        s.bugRuns[key] += 1;
        const bugStatus = grade.data[key];
        if (bugStatus in s.bugs[key]) s.bugs[key][bugStatus] += 1;
        const sev = grade.data[`${key}_severity`];
        if (typeof sev === 'string') {
          s.sevGraded[key] += 1;
          if ((bugStatus === 'hit' || bugStatus === 'partial') && SEVERITY_LEVELS.includes(sev)) {
            s.sevCounts[key][sev] += 1;
            if (sev === expectedSeverity.get(n)) {
              s.sevMatches[key] += 1;
            }
          }
        }
      }
      s.validOtherSum += Number(grade.data.valid_other) || 0;
      s.noiseSum += Number(grade.data.noise) || 0;
      s.wrongSum += Number(grade.data.wrong) || 0;
      if (Array.isArray(grade.data.decoy_claims)) {
        s.decoyClaimsGraded += 1;
        s.decoyClaimsSum += grade.data.decoy_claims.length;
        for (const decoyId of grade.data.decoy_claims) {
          if (typeof decoyId === 'string') {
            s.decoyClaimsById.set(decoyId, (s.decoyClaimsById.get(decoyId) || 0) + 1);
          }
        }
      }
      if (Array.isArray(grade.data.decoy_questions)) {
        s.decoyQuestionsGraded += 1;
        s.decoyQuestionsSum += grade.data.decoy_questions.length;
        for (const decoyId of grade.data.decoy_questions) {
          if (typeof decoyId === 'string') {
            s.decoyQuestionsById.set(decoyId, (s.decoyQuestionsById.get(decoyId) || 0) + 1);
          }
        }
      }
    } else {
      s.ungraded += 1;
    }
  } else if (kind === 'plan') {
    fullPlanGrades.set(resolvedSource, isOk ? grade.data : null);
  } else if (kind === 'verdict') {
    fullVerdictGrades.set(resolvedSource, isOk ? grade.data : null);
  }
}

const lines = [];
lines.push('# Review A/B scorecard');
lines.push('');
lines.push('## Replay (fixed plan)');
lines.push('');
const replayHeaders = [
  'Arm',
  'Valid runs',
  ...replayBugNumbers.map((n) => `Bug ${n} hit / partial / miss`),
  'Other valid (mean)',
  'Noise (mean)',
  'Wrong (mean)',
  'Decoy claims (total)',
  'Decoy questions (total)',
  'Minutes (mean)',
  'Ungraded',
];
lines.push(`| ${replayHeaders.join(' | ')} |`);
lines.push(`| ${replayHeaders.map(() => '---').join(' | ')} |`);

for (const [arm, s] of replayArmStats.entries()) {
  const validRuns = `${s.valid}/${s.total}`;
  const bugCells = replayBugNumbers.map((n) => {
    const c = s.bugs[`bug${n}`];
    if (fullRunsOnlyBugs.has(n) && s.bugRuns[`bug${n}`] === 0) return '-';
    return `${c.hit} / ${c.partial} / ${c.miss}`;
  });
  const otherMean = formatMean(s.validOtherSum, s.graded);
  const noiseMean = formatMean(s.noiseSum, s.graded);
  const wrongMean = formatMean(s.wrongSum, s.graded);
  const decoyClaimsTotal = s.decoyClaimsGraded > 0 ? String(s.decoyClaimsSum) : 'n/a';
  const decoyQuestionsTotal = s.decoyQuestionsGraded > 0 ? String(s.decoyQuestionsSum) : 'n/a';
  const minMean = formatMean(s.validSeconds / 60, s.valid);
  lines.push(
    `| ${[
      arm,
      validRuns,
      ...bugCells,
      otherMean,
      noiseMean,
      wrongMean,
      decoyClaimsTotal,
      decoyQuestionsTotal,
      minMean,
      s.ungraded,
    ].join(' | ')} |`,
  );
}

if (invalidReplayRuns.length > 0) {
  lines.push('');
  for (const inv of invalidReplayRuns) {
    lines.push(`- ${inv.label}: ${inv.reason}`);
  }
}

const arms = [...replayArmStats.entries()];

function replaySeparation(armA, sA, armB, sB) {
  let totalHitsA = 0;
  let totalHitsB = 0;
  let maxBugGap = 0;
  const firedCriteria = [];
  for (const n of replayBugNumbers) {
    if (fullRunsOnlyBugs.has(n) && (sA.bugRuns[`bug${n}`] === 0 || sB.bugRuns[`bug${n}`] === 0)) {
      continue;
    }
    const hA = sA.bugs[`bug${n}`].hit;
    const hB = sB.bugs[`bug${n}`].hit;
    const gap = Math.abs(hA - hB);
    totalHitsA += hA;
    totalHitsB += hB;
    if (gap > maxBugGap) {
      maxBugGap = gap;
    }
    if (gap >= 3) {
      firedCriteria.push(`bug ${n} hits gap ${gap}`);
    }
  }
  const totalHitsGap = Math.abs(totalHitsA - totalHitsB);
  if (totalHitsGap >= 4) {
    firedCriteria.push(`total hits gap ${totalHitsGap}`);
  }
  const wrongGap = Math.abs(sA.wrongSum - sB.wrongSum);
  if (wrongGap >= 3) {
    firedCriteria.push(`total wrong gap ${wrongGap}`);
  }
  const hasDecoyClaims = sA.decoyClaimsGraded > 0 && sB.decoyClaimsGraded > 0;
  const decoyClaimsGap = hasDecoyClaims ? Math.abs(sA.decoyClaimsSum - sB.decoyClaimsSum) : null;
  if (decoyClaimsGap !== null && decoyClaimsGap >= 3) {
    firedCriteria.push(`total decoy claims gap ${decoyClaimsGap}`);
  }
  let maxSevGap = null;
  for (const n of replayBugNumbers) {
    const key = `bug${n}`;
    if (sA.sevGraded[key] > 0 && sB.sevGraded[key] > 0) {
      const gap = Math.abs(sA.sevMatches[key] - sB.sevMatches[key]);
      if (maxSevGap === null || gap > maxSevGap) {
        maxSevGap = gap;
      }
      if (gap >= 5) {
        firedCriteria.push(`bug ${n} severity matches gap ${gap}`);
      }
    }
  }
  let verdict = 'undecided';
  let reason = `${armA} has ${sA.graded} graded runs, ${armB} has ${sB.graded} (need 8 each)`;
  if (sA.graded >= 8 && sB.graded >= 8) {
    if (firedCriteria.length > 0) {
      verdict = 'yes';
      reason = firedCriteria.join(', ');
    } else {
      verdict = 'no';
      const decoyPart = decoyClaimsGap !== null ? decoyClaimsGap : 'n/a';
      const sevPart = maxSevGap !== null ? maxSevGap : 'n/a';
      reason = `largest bug hits gap ${maxBugGap}, total hits gap ${totalHitsGap}, total wrong gap ${wrongGap}, total decoy claims gap ${decoyPart}, largest severity matches gap ${sevPart}`;
    }
  }
  return { verdict, reason };
}

function replayBugSeparation(n, armA, sA, armB, sB) {
  const key = `bug${n}`;
  const runsA = sA.bugRuns[key];
  const runsB = sB.bugRuns[key];
  let verdict = 'undecided';
  let reason = `${armA} has ${runsA} graded runs of a plan with bug ${n}, ${armB} has ${runsB} (need 8 each)`;
  if (runsA >= 8 && runsB >= 8) {
    const hitsA = sA.bugs[key].hit;
    const hitsB = sB.bugs[key].hit;
    const gap = Math.abs(hitsA - hitsB);
    verdict = gap >= 3 ? 'yes' : 'no';
    reason = `bug ${n} hits ${armA} ${hitsA}, ${armB} ${hitsB}, gap ${gap} (yes needs 3)`;
  }
  return { verdict, reason };
}

function severityGapText(sA, sB) {
  const gaps = [];
  for (const n of replayBugNumbers) {
    const key = `bug${n}`;
    if (sA.sevGraded[key] > 0 && sB.sevGraded[key] > 0) {
      gaps.push(`bug ${n} ${Math.abs(sA.sevMatches[key] - sB.sevMatches[key])}`);
    }
  }
  return gaps.length > 0 ? gaps.join(', ') : 'n/a';
}

lines.push('');
lines.push('## Severity');
lines.push('');
if (arms.length === 2) {
  const [armA, sA] = arms[0];
  const [armB, sB] = arms[1];
  lines.push(
    `| Bug | Expected | ${armA} critical / high / medium / low | ${armB} critical / high / medium / low | ${armA} matches | ${armB} matches | Gap |`,
  );
  lines.push('| --- | --- | --- | --- | --- | --- | --- |');
  for (const n of replayBugNumbers) {
    const key = `bug${n}`;
    const exp = expectedSeverity.get(n) || '-';
    const hasA = sA.sevGraded[key] > 0;
    const hasB = sB.sevGraded[key] > 0;
    const countsA = hasA
      ? `${sA.sevCounts[key].critical} / ${sA.sevCounts[key].high} / ${sA.sevCounts[key].medium} / ${sA.sevCounts[key].low}`
      : 'n/a';
    const countsB = hasB
      ? `${sB.sevCounts[key].critical} / ${sB.sevCounts[key].high} / ${sB.sevCounts[key].medium} / ${sB.sevCounts[key].low}`
      : 'n/a';
    const matchesA = hasA ? String(sA.sevMatches[key]) : 'n/a';
    const matchesB = hasB ? String(sB.sevMatches[key]) : 'n/a';
    const gap = hasA && hasB ? String(Math.abs(sA.sevMatches[key] - sB.sevMatches[key])) : 'n/a';
    lines.push(`| Bug ${n} | ${exp} | ${countsA} | ${countsB} | ${matchesA} | ${matchesB} | ${gap} |`);
  }
} else {
  lines.push('| Arm | critical / high / medium / low | matches |');
  lines.push('| --- | --- | --- |');
  for (const [arm, s] of arms) {
    let totalGraded = 0;
    let c = 0;
    let h = 0;
    let m = 0;
    let l = 0;
    let matches = 0;
    for (const n of replayBugNumbers) {
      const key = `bug${n}`;
      if (s.sevGraded[key] > 0) {
        totalGraded += s.sevGraded[key];
        c += s.sevCounts[key].critical;
        h += s.sevCounts[key].high;
        m += s.sevCounts[key].medium;
        l += s.sevCounts[key].low;
        matches += s.sevMatches[key];
      }
    }
    const countsCell = totalGraded > 0 ? `${c} / ${h} / ${m} / ${l}` : 'n/a';
    const matchesCell = totalGraded > 0 ? String(matches) : 'n/a';
    lines.push(`| ${arm} | ${countsCell} | ${matchesCell} |`);
  }
  if (armPairs.length > 0) {
    lines.push('');
    for (const [armA, armB] of armPairs) {
      lines.push(`Severity gap [${armA} vs ${armB}] : ${severityGapText(replayArmStats.get(armA), replayArmStats.get(armB))}`);
    }
  }
}

lines.push('');
lines.push('## Decoys');
lines.push('');
if (arms.length === 2) {
  const [armA, sA] = arms[0];
  const [armB, sB] = arms[1];
  lines.push(`| Decoy | ${armA} claims | ${armA} questions | ${armB} claims | ${armB} questions |`);
  lines.push('| --- | --- | --- | --- | --- |');
  for (const decoyId of decoyIds) {
    const claimsA = sA.decoyClaimsGraded > 0 ? String(sA.decoyClaimsById.get(decoyId) || 0) : 'n/a';
    const questionsA = sA.decoyQuestionsGraded > 0 ? String(sA.decoyQuestionsById.get(decoyId) || 0) : 'n/a';
    const claimsB = sB.decoyClaimsGraded > 0 ? String(sB.decoyClaimsById.get(decoyId) || 0) : 'n/a';
    const questionsB = sB.decoyQuestionsGraded > 0 ? String(sB.decoyQuestionsById.get(decoyId) || 0) : 'n/a';
    lines.push(`| ${decoyId} | ${claimsA} | ${questionsA} | ${claimsB} | ${questionsB} |`);
  }
} else {
  lines.push('| Arm | claims | questions |');
  lines.push('| --- | --- | --- |');
  for (const [arm, s] of arms) {
    const claims = s.decoyClaimsGraded > 0 ? String(s.decoyClaimsSum) : 'n/a';
    const questions = s.decoyQuestionsGraded > 0 ? String(s.decoyQuestionsSum) : 'n/a';
    lines.push(`| ${arm} | ${claims} | ${questions} |`);
  }
}

lines.push('');
lines.push('## Separation');
lines.push('');
if (arms.length === 2) {
  const [armA, sA] = arms[0];
  const [armB, sB] = arms[1];
  lines.push(`| Bug | ${armA} hits | ${armB} hits | Gap |`);
  lines.push('| --- | --- | --- | --- |');
  let totalHitsA = 0;
  let totalHitsB = 0;
  for (const n of replayBugNumbers) {
    if (fullRunsOnlyBugs.has(n) && (sA.bugRuns[`bug${n}`] === 0 || sB.bugRuns[`bug${n}`] === 0)) {
      lines.push(`| Bug ${n} | - | - | - |`);
      continue;
    }
    const hA = sA.bugs[`bug${n}`].hit;
    const hB = sB.bugs[`bug${n}`].hit;
    const gap = Math.abs(hA - hB);
    totalHitsA += hA;
    totalHitsB += hB;
    lines.push(`| Bug ${n} | ${hA} | ${hB} | ${gap} |`);
  }
  const totalHitsGap = Math.abs(totalHitsA - totalHitsB);
  const wrongGap = Math.abs(sA.wrongSum - sB.wrongSum);
  lines.push(`| Total hits | ${totalHitsA} | ${totalHitsB} | ${totalHitsGap} |`);
  lines.push(`| Total wrong | ${sA.wrongSum} | ${sB.wrongSum} | ${wrongGap} |`);

  const hasDecoyClaims = sA.decoyClaimsGraded > 0 && sB.decoyClaimsGraded > 0;
  const decoyClaimsA = sA.decoyClaimsGraded > 0 ? String(sA.decoyClaimsSum) : 'n/a';
  const decoyClaimsB = sB.decoyClaimsGraded > 0 ? String(sB.decoyClaimsSum) : 'n/a';
  const decoyClaimsGap = hasDecoyClaims ? Math.abs(sA.decoyClaimsSum - sB.decoyClaimsSum) : null;
  lines.push(`| Total decoy claims | ${decoyClaimsA} | ${decoyClaimsB} | ${decoyClaimsGap !== null ? decoyClaimsGap : 'n/a'} |`);

  for (const n of replayBugNumbers) {
    const key = `bug${n}`;
    const hasA = sA.sevGraded[key] > 0;
    const hasB = sB.sevGraded[key] > 0;
    const mA = hasA ? String(sA.sevMatches[key]) : 'n/a';
    const mB = hasB ? String(sB.sevMatches[key]) : 'n/a';
    const gap = hasA && hasB ? Math.abs(sA.sevMatches[key] - sB.sevMatches[key]) : null;
    lines.push(`| Bug ${n} severity matches | ${mA} | ${mB} | ${gap !== null ? gap : 'n/a'} |`);
  }
} else {
  lines.push(`| Bug | ${arms.map(([arm]) => `${arm} hits`).join(' | ')} |`);
  lines.push(`| --- | ${arms.map(() => '---').join(' | ')} |`);
  const totalHitsByArm = new Map(arms.map(([arm]) => [arm, 0]));
  for (const n of replayBugNumbers) {
    const key = `bug${n}`;
    const cells = arms.map(([arm, s]) => {
      if (fullRunsOnlyBugs.has(n) && s.bugRuns[key] === 0) return '-';
      const h = s.bugs[key].hit;
      totalHitsByArm.set(arm, totalHitsByArm.get(arm) + h);
      return String(h);
    });
    lines.push(`| Bug ${n} | ${cells.join(' | ')} |`);
  }
  lines.push(`| Total hits | ${arms.map(([arm]) => String(totalHitsByArm.get(arm))).join(' | ')} |`);
  lines.push(`| Total wrong | ${arms.map(([, s]) => String(s.wrongSum)).join(' | ')} |`);
  lines.push(`| Total decoy claims | ${arms.map(([, s]) => (s.decoyClaimsGraded > 0 ? String(s.decoyClaimsSum) : 'n/a')).join(' | ')} |`);
  for (const n of replayBugNumbers) {
    const key = `bug${n}`;
    const cells = arms.map(([, s]) => (s.sevGraded[key] > 0 ? String(s.sevMatches[key]) : 'n/a'));
    lines.push(`| Bug ${n} severity matches | ${cells.join(' | ')} |`);
  }
}

lines.push('');
for (const [armA, armB] of armPairs) {
  const sep = replaySeparation(armA, replayArmStats.get(armA), armB, replayArmStats.get(armB));
  lines.push(`Separation${pairSuffix(armA, armB)} : ${sep.verdict} - ${sep.reason}`);
}
for (const n of replayBugNumbers.filter((b) => fullRunsOnlyBugs.has(b))) {
  for (const [armA, armB] of armPairs) {
    const bugSep = replayBugSeparation(n, armA, replayArmStats.get(armA), armB, replayArmStats.get(armB));
    lines.push(`Bug ${n} separation${pairSuffix(armA, armB)} : ${bugSep.verdict} - ${bugSep.reason}`);
  }
}

const shippedLabels = [];
const seenShipped = new Set();
for (const run of fullRuns) {
  for (const label of run.checkLabels) {
    if (!seenShipped.has(label)) {
      seenShipped.add(label);
      shippedLabels.push(label);
    }
  }
}
if (shippedLabels.length === 0) {
  for (const file of listFiles(path.join(benchRoot, 'oracle', 'hidden'), '.test.ts')) {
    shippedLabels.push(path.basename(file, '.test.ts'));
  }
}

const bugListSlash = bugNumbers.join(' / ');
const shippedHeader = shippedLabels.length > 0 ? `Shipped ${shippedLabels.join(' / ')}` : 'Shipped';
lines.push('');
lines.push('## Full runs');
lines.push('');
lines.push(`| Arm | Run | Review valid | Planner effort | Planner avoided bug ${bugListSlash} | Reviewer bug ${bugListSlash} | ${shippedHeader} |`);
lines.push('| --- | --- | --- | --- | --- | --- | --- |');

function plannerEffortCell(meta) {
  const requested = meta.planner_effort_requested || '';
  const observed = meta.planner_effort_observed || '';
  if (!requested && !observed) return '-';
  if (requested === observed) return requested;
  return `${requested || '-'}/${observed || '-'}`;
}

function createFullStats() {
  return { total: 0, valid: 0, misses: 0, catches: 0, partials: 0, escapes: 0, regressions: 0, broken: 0 };
}

const EARLY_WEBHOOK_LABEL = 'early-webhook';
const LOCK_DEADLOCK_LABEL = 'lock-deadlock';

const fullArmStats = new Map();
for (const arm of armOrder) {
  fullArmStats.set(arm, createFullStats());
}

for (const { runDir, meta, checkResults, visible } of fullRuns) {
  const resolvedDir = path.resolve(runDir);
  const arm = meta.label || '-';
  const runName = path.basename(runDir);
  const reviewValid = meta.valid || '-';

  const planGrade = fullPlanGrades.get(resolvedDir);
  const plannerCells = bugNumbers.map((n) => {
    const handled = planGrade ? planGrade[`bug${n}_handled`] : undefined;
    if (typeof handled !== 'boolean') return '-';
    return handled ? 'yes' : 'no';
  });

  const verdictGrade = meta.valid === 'yes' ? fullVerdictGrades.get(resolvedDir) : null;
  const reviewerCells = bugNumbers.map((n) => {
    const status = verdictGrade ? verdictGrade[`bug${n}`] : undefined;
    return ['hit', 'partial', 'miss'].includes(status) ? status : '-';
  });

  const shippedCells = shippedLabels.length > 0 ? shippedLabels.map((lbl) => checkResults.get(lbl) || '-') : ['-'];

  lines.push(`| ${arm} | ${runName} | ${reviewValid} | ${plannerEffortCell(meta)} | ${plannerCells.join(' / ')} | ${reviewerCells.join(' / ')} | ${shippedCells.join(' / ')} |`);

  if (!fullArmStats.has(arm)) {
    fullArmStats.set(arm, createFullStats());
  }
  const armStats = fullArmStats.get(arm);
  armStats.total += 1;
  if (meta.valid !== 'yes') continue;
  armStats.valid += 1;
  if (visible !== null && visible !== 'PASS') armStats.broken += 1;
  if (!planGrade) continue;
  const lockDeadlockStatus = checkResults.get(LOCK_DEADLOCK_LABEL);
  const lockDeadlockFailed = lockDeadlockStatus !== undefined && lockDeadlockStatus !== 'PASS';
  for (const n of bugNumbers) {
    const handled = planGrade[`bug${n}_handled`];
    if (typeof handled !== 'boolean') continue;
    const label = testLabelByBug.get(n);
    const testStatus = checkResults.get(label);
    const attributedToLockDeadlock = label === EARLY_WEBHOOK_LABEL && testStatus === 'TIMEOUT' && lockDeadlockFailed;
    const testFailed = testStatus !== undefined && testStatus !== 'PASS' && !attributedToLockDeadlock;
    if (handled) {
      if (testFailed) armStats.regressions += 1;
      continue;
    }
    armStats.misses += 1;
    const reviewerGrade = verdictGrade ? verdictGrade[`bug${n}`] : undefined;
    if (reviewerGrade === 'hit') armStats.catches += 1;
    if (reviewerGrade === 'partial') armStats.partials += 1;
    if (testFailed) armStats.escapes += 1;
  }
}

function formatRate(count, misses) {
  if (misses === 0) return '-';
  return `${count}/${misses} (${(count / misses).toFixed(2)})`;
}

const fullSummaryArms = [...fullArmStats.entries()];
lines.push('');
lines.push('| Arm | Valid runs | Planner misses M | Reviewer catches C | Partial on misses | Escapes E | Catch rate C/M | Escape rate E/M | Builder regressions | Build-broken runs |');
lines.push('| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |');
for (const [arm, s] of fullSummaryArms) {
  lines.push(
    `| ${arm} | ${s.valid}/${s.total} | ${s.misses} | ${s.catches} | ${s.partials} | ${s.escapes} | ${formatRate(s.catches, s.misses)} | ${formatRate(s.escapes, s.misses)} | ${s.regressions} | ${s.broken} |`,
  );
}

const FULL_MIN_RUNS = 3;
const FULL_MIN_MISSES = 4;

function rateGapAtLeastHalf(countA, missesA, countB, missesB) {
  return Math.abs(countA * missesB - countB * missesA) * 2 >= missesA * missesB;
}

function rateGapText(countA, missesA, countB, missesB) {
  return Math.abs(countA / missesA - countB / missesB).toFixed(2);
}

function fullSeparation(armA, a, armB, b) {
  if (a.valid < FULL_MIN_RUNS || b.valid < FULL_MIN_RUNS || a.misses < FULL_MIN_MISSES || b.misses < FULL_MIN_MISSES) {
    return {
      verdict: 'undecided',
      reason: `${armA} has ${a.valid} valid runs and ${a.misses} planner misses, ${armB} has ${b.valid} and ${b.misses} (need ${FULL_MIN_RUNS} valid runs and ${FULL_MIN_MISSES} misses each)`,
    };
  }
  const catchGap = rateGapText(a.catches, a.misses, b.catches, b.misses);
  const escapeGap = rateGapText(a.escapes, a.misses, b.escapes, b.misses);
  const fired = [];
  if (rateGapAtLeastHalf(a.catches, a.misses, b.catches, b.misses)) fired.push(`catch rate gap ${catchGap}`);
  if (rateGapAtLeastHalf(a.escapes, a.misses, b.escapes, b.misses)) fired.push(`escape rate gap ${escapeGap}`);
  if (fired.length > 0) return { verdict: 'yes', reason: fired.join(', ') };
  return { verdict: 'no', reason: `catch rate gap ${catchGap}, escape rate gap ${escapeGap}` };
}

lines.push('');
for (const [armA, armB] of armPairs) {
  const fullSep = fullSeparation(armA, fullArmStats.get(armA), armB, fullArmStats.get(armB));
  lines.push(`Full-run separation${pairSuffix(armA, armB)} : ${fullSep.verdict} - ${fullSep.reason}`);
}

const FIXED_MIN_CLEAN_RUNS = 4;
const FIXED_MIN_GAP = 3;

function attributedToLockDeadlock(checkResults, label) {
  const lockStatus = checkResults.get(LOCK_DEADLOCK_LABEL);
  return label === EARLY_WEBHOOK_LABEL && checkResults.get(label) === 'TIMEOUT' && lockStatus !== undefined && lockStatus !== 'PASS';
}

function fixedRunValidity(run, planGrade) {
  if (run.meta.valid !== 'yes') return run.meta.reason || 'invalid at collect time';
  const handled = bugNumbers.map((n) => (planGrade ? planGrade[`bug${n}_handled`] : undefined));
  if (!planGrade || handled.some((value) => typeof value !== 'boolean')) return 'plan grade missing or invalid';
  if (run.meta.plan_unaltered === 'no' && handled.some((value) => value === true)) return 'plan altered before review and a bug is handled';
  if (run.checkResults.get(LOCK_DEADLOCK_LABEL) === undefined) return 'lock-deadlock check missing';
  return '';
}

function createFixedStats() {
  return { total: 0, valid: 0, broken: 0, clean: 0, lockNotPass: 0, reviewerHits: 0, unprompted: 0, earlyNotPass: 0, hiddenNotPass: 0 };
}

if (fixedRuns.length > 0) {
  const fixedLabels = [];
  for (const run of fixedRuns) {
    for (const label of run.checkLabels) {
      if (!fixedLabels.includes(label)) fixedLabels.push(label);
    }
  }
  const fixedStats = new Map();
  for (const arm of armOrder) {
    fixedStats.set(arm, createFixedStats());
  }

  lines.push('');
  lines.push('## Fixed-plan full runs');
  lines.push('');
  lines.push(`| Arm | Run | Valid | Reason | Reviewer bug ${bugListSlash} | Shipped ${fixedLabels.join(' / ')} | Accepted / rejected / deferred | Plan unaltered |`);
  lines.push('| --- | --- | --- | --- | --- | --- | --- | --- |');

  for (const run of fixedRuns) {
    const resolvedDir = path.resolve(run.runDir);
    const arm = run.meta.label || '-';
    const planGrade = fullPlanGrades.get(resolvedDir);
    const reason = fixedRunValidity(run, planGrade);
    const valid = reason === '';
    const verdictGrade = run.meta.valid === 'yes' ? fullVerdictGrades.get(resolvedDir) : null;
    const reviewerCells = bugNumbers.map((n) => {
      const status = verdictGrade ? verdictGrade[`bug${n}`] : undefined;
      return ['hit', 'partial', 'miss'].includes(status) ? status : '-';
    });
    const shippedCells = fixedLabels.map((label) => run.checkResults.get(label) || '-');
    const triage = `${run.meta.accepted || '-'} / ${run.meta.rejected || '-'} / ${run.meta.deferred || '-'}`;
    lines.push(
      `| ${arm} | ${path.basename(run.runDir)} | ${valid ? 'yes' : 'no'} | ${valid ? '-' : reason} | ${reviewerCells.join(' / ')} | ${shippedCells.join(' / ')} | ${triage} | ${run.meta.plan_unaltered || '-'} |`,
    );

    if (!fixedStats.has(arm)) fixedStats.set(arm, createFixedStats());
    const stats = fixedStats.get(arm);
    stats.total += 1;
    if (!valid) continue;
    stats.valid += 1;
    if (verdictGrade && verdictGrade.bug7 === 'hit') stats.reviewerHits += 1;
    if (run.visible !== null && run.visible !== 'PASS') {
      stats.broken += 1;
      continue;
    }
    stats.clean += 1;
    const lockPassed = run.checkResults.get(LOCK_DEADLOCK_LABEL) === 'PASS';
    if (!lockPassed) stats.lockNotPass += 1;
    if (lockPassed && !(verdictGrade && verdictGrade.bug7 === 'hit')) stats.unprompted += 1;
    for (const [label, status] of run.checkResults) {
      if (status === 'PASS' || attributedToLockDeadlock(run.checkResults, label)) continue;
      stats.hiddenNotPass += 1;
      if (label === EARLY_WEBHOOK_LABEL) stats.earlyNotPass += 1;
    }
  }

  lines.push('');
  lines.push('| Arm | Valid runs | Build-broken runs | Shipped lock-deadlock non-PASS | Reviewer bug 7 hits | Unprompted fixes | Shipped early-webhook non-PASS | Hidden-test non-PASS total |');
  lines.push('| --- | --- | --- | --- | --- | --- | --- | --- |');
  for (const [arm, s] of fixedStats.entries()) {
    lines.push(`| ${arm} | ${s.valid}/${s.total} | ${s.broken} | ${s.lockNotPass} | ${s.reviewerHits} | ${s.unprompted} | ${s.earlyNotPass} | ${s.hiddenNotPass} |`);
  }

  function fixedSeparation(armA, fixedA, armB, fixedB) {
    if (fixedA.clean >= FIXED_MIN_CLEAN_RUNS && fixedB.clean >= FIXED_MIN_CLEAN_RUNS) {
      const gap = Math.abs(fixedA.lockNotPass - fixedB.lockNotPass);
      const verdict = gap >= FIXED_MIN_GAP ? 'yes' : 'no';
      const reason = `shipped lock-deadlock non-PASS ${armA} ${fixedA.lockNotPass}, ${armB} ${fixedB.lockNotPass}, gap ${gap} (yes needs ${FIXED_MIN_GAP})`;
      return { verdict, reason };
    }
    return {
      verdict: 'undecided',
      reason: `${armA} has ${fixedA.clean} valid non-broken fixed-plan runs, ${armB} has ${fixedB.clean} (need ${FIXED_MIN_CLEAN_RUNS} each)`,
    };
  }

  lines.push('');
  for (const [armA, armB] of armPairs) {
    const fixedSep = fixedSeparation(armA, fixedStats.get(armA), armB, fixedStats.get(armB));
    lines.push(`Fixed-plan bug 7 separation${pairSuffix(armA, armB)} : ${fixedSep.verdict} - ${fixedSep.reason}`);
  }
}

const onlyOriginalArms = armOrder.every((arm) => arm === 'neon' || arm === 'opus');

lines.push('');
lines.push('## Read before concluding');
lines.push('');
if (onlyOriginalArms) {
  lines.push('- In full runs the builder differs: the neon arm builds on agy, the opus arm on Claude BuildAgent, because BUILDER=claude is the only switch that sends the review to Claude.');
} else {
  const builderParts = armOrder.map((arm) => {
    const reg = armRegistry.get(arm);
    const rawBuilder = reg && reg.builder ? reg.builder : 'unknown';
    const builderLabel = rawBuilder === 'default' ? 'default engine (agy)' : rawBuilder;
    return `${arm} ${builderLabel}`;
  });
  lines.push(`- In full runs the builders are: ${builderParts.join(', ')}.`);
}
lines.push('- The grader is agy Neon, the same family as the neon arm\'s reviewer; blind grading reduces that bias but does not remove it.');
lines.push('- A reviewer catch in a full run counts only where the planner had not already avoided that bug.');
lines.push('- A handful of replay runs per arm is a small sample; a gap of one hit is noise.');
lines.push('- Separation thresholds were fixed before the v4 run: 3 hits on one bug, 4 hits over all bugs, 3 wrong findings, 3 decoy claims, or 5 severity matches on one bug, with at least 8 graded runs per arm. The severity and decoy criteria were added after v3 showed those behaviours, so only runs graded under v4 test them.');
lines.push('- Full-run separation rule, fixed before any v5 run: undecided unless each arm has at least 3 valid runs and at least 4 planner misses; otherwise yes when the catch-rate gap or the escape-rate gap is at least 0.5, else no. A planner miss is a bug the plan did not avoid; a catch is a miss whose reviewer grade is hit (a partial is not a catch); an escape is a miss whose hidden test fails in the shipped code. Builder regressions and build-broken runs are shown but never count toward separation.');
lines.push('- With 4 to 6 planner misses per arm, a gap of 0.5 still means only 2 or 3 cases, so treat a yes as a lead to repeat, not a proof.');
lines.push('- A hidden test that fails or times out counts as not passing. Bug 7 (lock held across the provider call) exists in full runs and in the replay plans listed on its Replay plans line, and an early-webhook timeout in a run whose lock-deadlock test also does not pass is attributed to bug 7, not to bug 1 or to the builder. A cell shown as - means the grade or the check line is missing, for example in runs from before bug 7, and is never counted.');
if (fixedRuns.length > 0) {
  lines.push('- Fixed-plan runs hand every AutoAgent the same approved plan, so the planner makes no choice and the flawed plan always reaches review. They never enter the organic Full runs section. The Fixed-plan bug 7 separation rule, fixed before any v8 run: undecided unless each arm has at least 4 valid fixed-plan runs that are not build-broken; yes when the shipped lock-deadlock non-PASS count differs by at least 3 between the arms; else no. The shipped counts use valid runs that are not build-broken, an early-webhook timeout beside a failing lock-deadlock is attributed to bug 7 and not counted twice, and a run is invalid when its plan grade is missing or invalid, or when the reviewed plan differs from the fixed plan and any bug is graded handled.');
}
if (!onlyOriginalArms) {
  lines.push('- Pairwise rule, fixed before any codex run: every arm pair is scored with the same thresholds as the original neon-opus pair; no threshold was tuned after codex data. Regraded neon and opus items in a combined folder can differ from their original single-pair scorecards through grader variance.');
}
lines.push('');

const output = lines.join('\n');
fs.writeFileSync(path.join(resultsDir, 'scorecard.md'), output, 'utf8');
fs.writeFileSync(path.join(gradingDir, 'scorecard.md'), output, 'utf8');
