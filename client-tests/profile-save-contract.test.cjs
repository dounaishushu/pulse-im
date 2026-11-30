const { test } = require('node:test');
const assert = require('node:assert/strict');
const { create } = require('../client-shared/go-v2.js');

const uid = '11111111-1111-4111-8111-111111111111';
const media = '22222222-2222-4222-8222-222222222222';
const base = 'https://chat.example.org/api/v2';

function fixture(extra = {}, conflict = false) {
  const current = { id: uid, account: 'legacy.name', nickname: '原昵称', gender: 'unspecified', bio: '简介', birthday: '2000-01-02', avatar_id: '', version: '3', ...extra };
  const requests = [], values = new Map();
  const invalid = () => Response.json({ error: { code: 'invalid_request' } }, { status: 400 });
  const client = create({ base, storage: { getItem: key => values.get(key) ?? null, setItem: (key, value) => values.set(key, value) },
    fetch: async (url, options) => {
      const path = new URL(url).pathname.replace('/api/v2', ''), method = options.method || 'GET';
      const body = options.body ? JSON.parse(options.body) : undefined;
      requests.push({ path, method, body });
      if (path === '/me/profile' && method === 'GET') return Response.json(current);
      if (path === '/me/profile' && method === 'PATCH') {
        if (typeof body.expected_version !== 'string' || !/^[1-9]\d*$/.test(body.expected_version)) return invalid();
        if (conflict || body.expected_version !== current.version) return Response.json({ error: { code: 'conflict' } }, { status: 409 });
        if ('nickname' in body && (typeof body.nickname !== 'string' || [...body.nickname].length < 2 || [...body.nickname].length > 32 || !body.nickname.trim())) return invalid();
        if ('gender' in body && !['male', 'female', 'unspecified'].includes(body.gender)) return invalid();
        if ('account' in body && !/^[a-z0-9_]{2,32}$/.test(body.account)) return invalid();
        if ('bio' in body && (typeof body.bio !== 'string' || [...body.bio].length > 70)) return invalid();
        for (const key of ['nickname', 'gender', 'account', 'bio', 'birthday']) if (key in body) current[key] = body[key];
        current.version = String(Number(current.version) + 1);
        return Response.json(current);
      }
      if (path === '/me/avatar' && method === 'PUT') {
        if (body.media_id !== media || body.expected_version !== current.version) return invalid();
        current.avatar_id = media; current.version = String(Number(current.version) + 1);
        return new Response(null, { status: 204 });
      }
      if (path === '/media/' + media + '/grants') return Response.json({ content_path: '/api/v2/media-grants/' + 'a'.repeat(64) + '/content', expires_in: 120 });
      throw new Error('Unexpected route ' + method + ' ' + path);
    } });
  client.session('fixture-session');
  return { client, current, requests, save: body => client.request('/auth/profile', { method: 'POST', body }) };
}

for (const [value, expected] of [['', 'unspecified'], ['男', 'male'], ['女', 'female'], ['保密', 'unspecified'], [' FEMALE ', 'female']]) {
  test('profile save normalizes picker gender ' + JSON.stringify(value), async () => {
    const f = fixture();
    const result = await f.save({ nickname: '新昵称', gender: value, signature: '简介' });
    assert.equal(result.nickname, '新昵称'); assert.equal(result.gender, expected);
    const patch = f.requests.find(r => r.method === 'PATCH').body;
    assert.equal(patch.expected_version, '3');
    if (expected === 'unspecified') assert.equal('gender' in patch, false);
    else assert.equal(patch.gender, expected);
    assert.equal('bio' in patch, false, 'unchanged fields must not be rewritten');
  });
}

test('saving a nickname preserves an unchanged legacy account outside the new account pattern', async () => {
  const f = fixture(); await f.save({ nickname: '新昵称', username: 'LEGACY.NAME' });
  assert.deepEqual(f.requests.find(r => r.method === 'PATCH').body, { expected_version: '3', nickname: '新昵称' });
});

for (const nickname of ['猿', '历'.repeat(40)]) {
  test('avatar update ignores unchanged historical nickname length ' + [...nickname].length, async () => {
    const f = fixture({ nickname });
    const result = await f.save({ nickname, avatar_url: 'pulse-media:' + media });
    assert.equal(result.nickname, nickname); assert.equal(result.avatar_id, media);
    assert.equal(f.requests.some(r => r.method === 'PATCH'), false);
    assert.deepEqual(f.requests.find(r => r.path === '/me/avatar').body, { media_id: media, expected_version: '3' });
  });
}

test('avatar-only update keeps profile fields untouched and uses the current string version', async () => {
  const f = fixture(); await f.save({ avatar_url: 'pulse-media:' + media });
  assert.equal(f.requests.some(r => r.method === 'PATCH'), false);
  assert.deepEqual(f.requests.find(r => r.path === '/me/avatar').body, { media_id: media, expected_version: '3' });
});

test('combined name/avatar update uses the incremented profile version for avatar binding', async () => {
  const f = fixture(); await f.save({ nickname: '新昵称', avatar_url: 'pulse-media:' + media });
  assert.deepEqual(f.requests.find(r => r.path === '/me/avatar').body, { media_id: media, expected_version: '4' });
});

test('profile conflict prevents avatar binding and is not retried as success', async () => {
  const f = fixture({}, true);
  await assert.rejects(f.save({ nickname: '新昵称', avatar_url: 'pulse-media:' + media }), { status: 409, code: 'conflict' });
  assert.equal(f.requests.filter(r => r.method === 'PATCH').length, 1);
  assert.equal(f.requests.some(r => r.path === '/me/avatar'), false);
});

test('invalid gender, new nickname or version cannot issue a write', async () => {
  for (const [current, requested] of [[{}, { gender: 'unknown' }], [{}, { nickname: '猿' }], [{}, { nickname: '长'.repeat(33) }], [{ version: '0' }, { nickname: '新昵称' }], [{ version: 3 }, { nickname: '新昵称' }]]) {
    const f = fixture(current);
    await assert.rejects(f.save(requested));
    assert.equal(f.requests.some(r => r.method !== 'GET'), false);
  }
});
