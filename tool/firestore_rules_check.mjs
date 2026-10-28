// Focused authorization checks for firestore.rules, run ONLY against the
// local Firestore emulator with the demo project:
//
//   firebase emulators:exec --only firestore --project demo-tuberya "node tool/firestore_rules_check.mjs"
//
// Uses the emulator REST API and unsigned emulator ID tokens, so no extra
// npm packages are needed. It refuses to run without FIRESTORE_EMULATOR_HOST.

const host = process.env.FIRESTORE_EMULATOR_HOST;
if (!host) {
  console.error('FIRESTORE_EMULATOR_HOST is not set; refusing to run outside the emulator.');
  process.exit(2);
}
const project = 'demo-tuberya';
const root = `http://${host}/v1/projects/${project}/databases/(default)/documents`;
const docName = (path) => `projects/${project}/databases/(default)/documents/${path}`;

function token(uid, claims = {}) {
  const encode = (value) => Buffer.from(JSON.stringify(value)).toString('base64url');
  const now = Math.floor(Date.now() / 1000);
  return `${encode({ alg: 'none', typ: 'JWT' })}.${encode({
    iss: `https://securetoken.google.com/${project}`,
    aud: project,
    sub: uid,
    user_id: uid,
    iat: now,
    auth_time: now,
    exp: now + 3600,
    firebase: { sign_in_provider: 'password' },
    ...claims,
  })}.`;
}

function value(v) {
  if (v === null) return { nullValue: null };
  if (v instanceof Date) return { timestampValue: v.toISOString() };
  if (typeof v === 'boolean') return { booleanValue: v };
  if (typeof v === 'string') return { stringValue: v };
  if (typeof v === 'object' && v.$double !== undefined) return { doubleValue: v.$double };
  if (typeof v === 'number') return Number.isInteger(v) ? { integerValue: String(v) } : { doubleValue: v };
  return { mapValue: { fields: fields(v) } };
}
const fields = (object) => Object.fromEntries(Object.entries(object).map(([k, v]) => [k, value(v)]));

async function request(method, url, auth, body) {
  const response = await fetch(url, {
    method,
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${auth}` },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  return response.status;
}

/** set(..., merge) with server-time fields, as the app writes. */
const commit = (auth, path, data, serverTimeFields = []) =>
  request('POST', `${root}:commit`, auth, {
    writes: [
      {
        update: { name: docName(path), fields: fields(data) },
        updateMask: { fieldPaths: Object.keys(data) },
        updateTransforms: serverTimeFields.map((fieldPath) => ({
          fieldPath,
          setToServerValue: 'REQUEST_TIME',
        })),
      },
    ],
  });

const createDoc = (auth, collection, id, data) =>
  request('POST', `${root}/${collection}?documentId=${id}`, auth, { fields: fields(data) });
const read = (auth, path) => request('GET', `${root}/${path}`, auth);
const patch = (auth, path, data) =>
  request(
    'PATCH',
    `${root}/${path}?${Object.keys(data).map((k) => `updateMask.fieldPaths=${k}`).join('&')}`,
    auth,
    { fields: fields(data) },
  );

const profile = (overrides) => ({
  name: 'Test User',
  email: null,
  phone: null,
  role: 'user',
  requested_role: 'user',
  status: 'approved',
  household_id: 'household-1',
  created_at: new Date('2026-10-01T00:00:00Z'),
  ...overrides,
});

const detection = (overrides = {}) => ({
  schema_version: 1,
  flow_absolute_tolerance_lpm: { $double: 0.5 },
  flow_relative_tolerance: { $double: 0.1 },
  sustained_seconds: 30,
  continuity_gap_seconds: 15,
  stale_after_seconds: 30,
  rearm_seconds: 60,
  settling_seconds: 0,
  timezone: 'Asia/Manila',
  utc_offset_minutes: 480,
  ...overrides,
});

const schedule = {
  inactive_start: '22:00',
  inactive_end: '06:00',
  boost_multiplier: { $double: 2.0 },
  is_enabled: true,
};
const thresholds = {
  flow_suspect_lpm: { $double: 2.0 },
  flow_leak_lpm: { $double: 5.0 },
  pressure_baseline_psi: { $double: 70.0 },
  pressure_drop_suspect_psi: { $double: 10.0 },
  pressure_drop_leak_psi: { $double: 25.0 },
  vibration_suspect_m_s2: { $double: 0.8 },
  vibration_leak_m_s2: { $double: 2.0 },
};

const results = [];
async function expectStatus(name, promise, allowed) {
  const status = await promise;
  const ok = allowed ? status === 200 : status === 403;
  results.push({ name, expected: allowed ? 'allow' : 'deny', status, ok });
}

async function main() {
  await request('DELETE', `http://${host}/emulator/v1/projects/${project}/databases/(default)/documents`, 'owner');
  const admin = token('admin-1', { email: 'admin@example.test', email_verified: true });
  const resident = token('resident-1', { email: 'resident@example.test', email_verified: true });
  const other = token('resident-2', { email: 'other@example.test', email_verified: true });
  const pending = token('pending-1', { email: 'pending@example.test', email_verified: true });

  await createDoc('owner', 'profiles', 'admin-1', profile({ role: 'admin', requested_role: 'admin', email: 'admin@example.test', name: 'Admin' }));
  await createDoc('owner', 'profiles', 'resident-1', profile({ email: 'resident@example.test', name: 'Resident' }));
  await createDoc('owner', 'profiles', 'resident-2', profile({ email: 'other@example.test', name: 'Other' }));
  await createDoc('owner', 'profiles', 'pending-1', profile({ email: 'pending@example.test', status: 'pending', household_id: null }));

  const stamp = (uid) => ({ updated_by: uid });
  await expectStatus('admin saves legacy configuration (no detection map)',
    commit(admin, 'configs/household-1', { ...schedule, alert_thresholds: thresholds, ...stamp('admin-1') }, ['updated_at']), true);
  await expectStatus('admin saves valid detection settings',
    commit(admin, 'configs/household-1', { detection: detection(), ...stamp('admin-1') }, ['updated_at']), true);
  await expectStatus('admin cannot save relative tolerance above 100 %',
    commit(admin, 'configs/household-1', { detection: detection({ flow_relative_tolerance: { $double: 2.0 } }), ...stamp('admin-1') }, ['updated_at']), false);
  await expectStatus('admin cannot save zero absolute tolerance',
    commit(admin, 'configs/household-1', { detection: detection({ flow_absolute_tolerance_lpm: { $double: 0.0 } }), ...stamp('admin-1') }, ['updated_at']), false);
  await expectStatus('admin cannot save fractional seconds',
    commit(admin, 'configs/household-1', { detection: detection({ sustained_seconds: { $double: 30.5 } }), ...stamp('admin-1') }, ['updated_at']), false);
  await expectStatus('admin cannot add unknown detection fields',
    commit(admin, 'configs/household-1', { detection: detection({ min_groups_for_leak: 1 }), ...stamp('admin-1') }, ['updated_at']), false);
  await expectStatus('admin cannot save a continuity gap below one upload interval',
    commit(admin, 'configs/household-1', { detection: detection({ continuity_gap_seconds: 5 }), ...stamp('admin-1') }, ['updated_at']), false);
  await expectStatus('admin cannot attribute a save to another user',
    commit(admin, 'configs/household-1', { detection: detection(), updated_by: 'resident-1' }, ['updated_at']), false);
  await expectStatus('resident cannot save configuration',
    commit(resident, 'configs/household-1', { detection: detection(), ...stamp('resident-1') }, ['updated_at']), false);
  await expectStatus('approved resident can read configuration', read(resident, 'configs/household-1'), true);
  await expectStatus('pending user cannot read configuration', read(pending, 'configs/household-1'), false);

  await expectStatus('owner can change own display name', patch(resident, 'profiles/resident-1', { name: 'Resident Renamed' }), true);
  await expectStatus('owner cannot clear own display name', patch(resident, 'profiles/resident-1', { name: '' }), false);
  await expectStatus('owner cannot set an 81-character name', patch(resident, 'profiles/resident-1', { name: 'x'.repeat(81) }), false);
  await expectStatus('owner cannot change own role', patch(resident, 'profiles/resident-1', { role: 'admin' }), false);
  await expectStatus('owner cannot change own household', patch(resident, 'profiles/resident-1', { household_id: 'household-2' }), false);
  await expectStatus('resident cannot rename another user', patch(other, 'profiles/resident-1', { name: 'Hijacked' }), false);
  await expectStatus('resident cannot read another profile', read(other, 'profiles/resident-1'), false);

  await expectStatus('resident still cannot create shared alerts',
    createDoc(resident, 'alerts', 'client-alert', { household_id: 'household-1', severity: 'suspect', status: 'active' }), false);
  await expectStatus('admin still cannot create shared alerts',
    createDoc(admin, 'alerts', 'client-alert-2', { household_id: 'household-1', severity: 'suspect', status: 'active' }), false);
  await expectStatus('resident cannot create own server inbox entries',
    createDoc(resident, 'profiles/resident-1/notifications', 'n1', { alert_id: 'a', title: 't', body: 'b' }), false);

  await expectStatus('approved resident can still submit a report (unchanged)',
    commit(resident, 'reports/r1', {
      type: 'leak', pipe_subtype: null, location: 'Main line', description: 'Wet joint',
      status: 'pending', household_id: 'household-1', reported_by: 'resident-1',
    }, ['submitted_at']), true);
  await expectStatus('resident cannot submit a report as someone else',
    commit(resident, 'reports/r2', {
      type: 'leak', pipe_subtype: null, location: 'Main line', description: 'Wet joint',
      status: 'pending', household_id: 'household-1', reported_by: 'resident-2',
    }, ['submitted_at']), false);

  let failed = 0;
  for (const r of results) {
    if (!r.ok) failed++;
    console.log(`${r.ok ? 'PASS' : 'FAIL'}  ${r.expected.padEnd(5)}  HTTP ${r.status}  ${r.name}`);
  }
  console.log(`\n${results.length - failed} passed, ${failed} failed`);
  process.exit(failed === 0 ? 0 : 1);
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});
