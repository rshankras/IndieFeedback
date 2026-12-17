/**
 * Worker unit tests: GitHub App JWT signing + vote ledger logic.
 * Runs against the real worker modules with mocked KV/GitHub/fetch.
 * Usage: npm test (no framework needed — plain node asserts)
 */
import crypto from 'node:crypto';
import assert from 'node:assert';
import { GitHubAuth } from '../src/auth.js';
import { VoteManager } from '../src/votemanager.js';
import { reportIssue, REPORTED_LABEL } from '../src/report.js';

// ---------- helpers ----------
function mockKV() {
	const store = new Map();
	return {
		store,
		async get(key, opts) {
			const v = store.has(key) ? store.get(key) : null;
			if (v !== null && opts && opts.type === 'json') return JSON.parse(v);
			return v;
		},
		async put(key, value) { store.set(key, String(value)); },
		async delete(key) { store.delete(key); },
	};
}

function mockGitHub() {
	let nextId = 1000;
	const comments = [];
	return {
		comments,
		async getComments() { return comments.map(c => ({ ...c })); },
		async createComment(issueNumber, body) {
			const c = { id: ++nextId, body, user: { login: 'bot' } };
			comments.push(c);
			return c;
		},
		async updateComment(commentId, body) {
			const c = comments.find(c => c.id === commentId);
			if (!c) throw new Error('404 comment not found');
			c.body = body;
			return c;
		},
	};
}

// ---------- Test 1: App JWT is well-formed and correctly signed ----------
{
	const { privateKey, publicKey } = crypto.generateKeyPairSync('rsa', { modulusLength: 2048 });
	const pem = privateKey.export({ type: 'pkcs8', format: 'pem' });

	const auth = new GitHubAuth({ GITHUB_APP_ID: 12345, GITHUB_APP_PRIVATE_KEY: pem }, null);
	const jwt = await auth.buildAppJWT();
	const [h, p, s] = jwt.split('.');

	const header = JSON.parse(Buffer.from(h, 'base64url').toString());
	const payload = JSON.parse(Buffer.from(p, 'base64url').toString());
	assert.equal(header.alg, 'RS256');
	assert.equal(header.typ, 'JWT');
	assert.equal(payload.iss, '12345');
	const now = Math.floor(Date.now() / 1000);
	assert.ok(payload.iat <= now - 50 && payload.iat >= now - 70, 'iat backdated ~60s');
	assert.ok(payload.exp > now && payload.exp <= now + 600, 'exp under 10 min');

	const verified = crypto.verify('RSA-SHA256', Buffer.from(`${h}.${p}`), publicKey, Buffer.from(s, 'base64url'));
	assert.ok(verified, 'JWT signature verifies against public key');
	console.log('✅ Test 1: App JWT well-formed and signature verifies');
}

// ---------- Test 2: PKCS#1 key gives an actionable error ----------
{
	const { privateKey } = crypto.generateKeyPairSync('rsa', { modulusLength: 2048 });
	const pkcs1 = privateKey.export({ type: 'pkcs1', format: 'pem' });
	const auth = new GitHubAuth({ GITHUB_APP_ID: 1, GITHUB_APP_PRIVATE_KEY: pkcs1 }, null);
	await assert.rejects(() => auth.buildAppJWT(), /PKCS#8/);
	console.log('✅ Test 2: PKCS#1 key rejected with conversion hint');
}

// ---------- Test 3: PAT takes precedence; installation token flow + KV cache ----------
{
	const { privateKey } = crypto.generateKeyPairSync('rsa', { modulusLength: 2048 });
	const pem = privateKey.export({ type: 'pkcs8', format: 'pem' });

	// PAT precedence
	const patAuth = new GitHubAuth({ GITHUB_TOKEN: 'ghp_test' }, null);
	assert.equal(await patAuth.getToken('o', 'r'), 'ghp_test');

	// App flow with mocked GitHub endpoints
	const kv = mockKV();
	const calls = [];
	globalThis.fetch = async (url, opts = {}) => {
		calls.push(url);
		if (url.endsWith('/repos/o/r/installation')) {
			assert.match(opts.headers.Authorization, /^Bearer eyJ/);
			return { ok: true, json: async () => ({ id: 777 }) };
		}
		if (url.endsWith('/app/installations/777/access_tokens')) {
			assert.equal(opts.method, 'POST');
			return { ok: true, json: async () => ({ token: 'ghs_installation_token' }) };
		}
		return { ok: false, status: 404, text: async () => 'not found' };
	};

	const appAuth = new GitHubAuth({ GITHUB_APP_ID: 1, GITHUB_APP_PRIVATE_KEY: pem }, kv);
	assert.equal(await appAuth.getToken('o', 'r'), 'ghs_installation_token');
	assert.equal(calls.length, 2, 'installation lookup + token mint');

	// Second call must come from KV cache, no fetches
	assert.equal(await appAuth.getToken('o', 'r'), 'ghs_installation_token');
	assert.equal(calls.length, 2, 'cached token used, no extra API calls');
	console.log('✅ Test 3: PAT precedence, installation token flow, KV caching');
}

// ---------- Test 4: vote toggle creates/updates GitHub ledger ----------
{
	const kv = mockKV();
	const gh = mockGitHub();
	const vm = new VoteManager(kv, gh, '');

	let r = await vm.toggleVote(42, 'device-A');
	assert.deepEqual({ voted: r.voted, count: r.voteCount }, { voted: true, count: 1 });
	assert.equal(gh.comments.length, 1, 'ledger comment created');
	assert.match(gh.comments[0].body, /1 vote/);
	assert.match(gh.comments[0].body, /indiefeedback:votes:v1/);

	r = await vm.toggleVote(42, 'device-B');
	assert.equal(r.voteCount, 2);
	assert.equal(gh.comments.length, 1, 'same ledger comment updated, not duplicated');
	assert.match(gh.comments[0].body, /2 votes/);

	r = await vm.toggleVote(42, 'device-A'); // un-vote
	assert.deepEqual({ voted: r.voted, count: r.voteCount }, { voted: false, count: 1 });

	assert.equal(await vm.hasVoted(42, 'device-B'), true);
	assert.equal(await vm.hasVoted(42, 'device-A'), false);
	assert.equal(await vm.getVoteCount(42), 1);

	// Ledger comment is identified (so the API hides it from app users)
	assert.ok(VoteManager.isLedgerComment(gh.comments[0]));
	assert.ok(!VoteManager.isLedgerComment({ body: 'regular comment' }));

	// Raw device IDs must never appear in the repo
	assert.ok(!gh.comments[0].body.includes('device-A') && !gh.comments[0].body.includes('device-B'));
	console.log('✅ Test 4: toggle vote creates/updates/anonymizes GitHub ledger');
}

// ---------- Test 5: legacy KV-only votes migrate via `extra` ----------
{
	const kv = mockKV();
	const gh = mockGitHub();
	// Pre-ledger state: 5 votes in KV, device-L voted (raw-ID key)
	await kv.put('votecount:42', '5');
	await kv.put('vote:42:device-L', '{"legacy":true}');

	const vm = new VoteManager(kv, gh, '');
	assert.equal(await vm.hasVoted(42, 'device-L'), true, 'legacy vote visible');

	// New device votes: count preserves the 5 legacy votes
	let r = await vm.toggleVote(42, 'device-N');
	assert.deepEqual({ voted: r.voted, count: r.voteCount }, { voted: true, count: 6 });
	assert.match(gh.comments[0].body, /"extra":5/);

	// Legacy device un-votes: extra decrements, no double-count
	r = await vm.toggleVote(42, 'device-L');
	assert.deepEqual({ voted: r.voted, count: r.voteCount }, { voted: false, count: 5 });
	assert.match(gh.comments[0].body, /"extra":4/);
	assert.equal(await vm.hasVoted(42, 'device-L'), false);
	console.log('✅ Test 5: legacy KV votes migrate losslessly via extra counter');
}

// ---------- Test 6: KV loss self-heals from the ledger ----------
{
	const kv = mockKV();
	const gh = mockGitHub();
	const vm = new VoteManager(kv, gh, '');
	await vm.toggleVote(7, 'device-A');
	await vm.toggleVote(7, 'device-B');

	// Simulate total KV loss
	kv.store.clear();
	assert.equal(await vm.getVoteCount(7), 0, 'KV empty');

	// Detail view path: comments were fetched anyway; sync heals KV
	const synced = await vm.syncFromComments(7, gh.comments, 'device-A');
	assert.equal(synced.voteCount, 2);
	assert.equal(synced.hasVoted, true);
	assert.equal(await vm.getVoteCount(7), 2, 'KV healed');
	console.log('✅ Test 6: vote data self-heals from GitHub after KV loss');
}

// ---------- Test 7: per-app namespacing keeps tenants isolated ----------
{
	const kv = mockKV();
	const vmA = new VoteManager(kv, mockGitHub(), 'appa:');
	const vmB = new VoteManager(kv, mockGitHub(), 'appb:');
	await vmA.toggleVote(1, 'device-X');
	assert.equal(await vmA.getVoteCount(1), 1);
	assert.equal(await vmB.getVoteCount(1), 0, 'other tenant unaffected');
	assert.equal(await vmB.hasVoted(1, 'device-X'), false);
	console.log('✅ Test 7: tenants isolated by KV key prefix');
}

console.log('\nAll worker unit tests passed.');

// ---------- Report: labels and assigns feedback items only ----------
{
	function mockIssues(labels, { assignFails = false } = {}) {
		const calls = { labels: [], assignees: [] };
		return {
			calls,
			async getIssue() { return { labels: labels.map((name) => ({ name })) }; },
			async addLabels(n, l) { calls.labels.push([n, l]); },
			async addAssignees(n, a) {
				if (assignFails) throw new Error('422 cannot assign');
				calls.assignees.push([n, a]);
			},
		};
	}

	const feedback = mockIssues(['user-feedback', 'bug']);
	assert.equal(await reportIssue(feedback, 7, 'owner'), true);
	assert.deepEqual(feedback.calls.labels, [[7, [REPORTED_LABEL]]]);
	assert.deepEqual(feedback.calls.assignees, [[7, ['owner']]]);

	const devIssue = mockIssues(['enhancement']);
	assert.equal(await reportIssue(devIssue, 8, 'owner'), false);
	assert.equal(devIssue.calls.labels.length, 0, 'a non-feedback issue is never labelled');

	const orgRepo = mockIssues(['user-feedback'], { assignFails: true });
	assert.equal(await reportIssue(orgRepo, 9, 'some-org'), true, 'label still counts when assignment fails');
	assert.deepEqual(orgRepo.calls.labels, [[9, [REPORTED_LABEL]]]);
	console.log('✅ Report: feedback items labelled + assigned; other issues refused; assignment failure tolerated');
}

// ---------- Only feedback items are reachable through the routes ----------
{
	const { default: worker } = await import('../src/index.js');
	const issue = (number, labels, repo = 'o/r') => ({
		number, title: `Issue ${number}`, body: 'private text', state: 'open', comments: 0,
		labels: labels.map((name) => ({ name })), html_url: `https://github.com/${repo}/issues/${number}`,
		repository_url: `https://api.github.com/repos/${repo}`,
		created_at: '2026-01-01T00:00:00Z', updated_at: '2026-01-01T00:00:00Z',
	});
	const issues = { 7: issue(7, ['user-feedback']), 8: issue(8, ['enhancement']) };
	let writes = [];
	const reply = (data, status = 200) => new Response(JSON.stringify(data), { status });
	globalThis.fetch = async (url, opts = {}) => {
		const path = String(url).replace('https://api.github.com', '');
		if (opts.method && opts.method !== 'GET') {
			writes.push(`${opts.method} ${path}`);
			return reply({ id: 1, html_url: 'x', user: { login: 'bot' }, body: '' }, 201);
		}
		if (path.startsWith('/search/issues')) {
			return reply({ items: [issues[7], issues[8], issue(9, ['user-feedback'], 'o/other')] });
		}
		if (/\/comments$/.test(path)) return reply([]);
		const n = path.match(/^\/repos\/o\/r\/issues\/(\d+)$/)?.[1];
		return issues[n] ? reply(issues[n]) : reply({ message: 'Not Found' }, 404);
	};
	const call = async (path, body) => {
		writes = [];
		const env = {
			FEEDBACK_CACHE: mockKV(), GITHUB_TOKEN: 't', RATE_LIMIT_PER_HOUR: '1000',
			APPS: '{"demo":{"owner":"o","repo":"r"}}',
		};
		const res = await worker.fetch(new Request(`https://w.test${path}${path.includes('?') ? '&' : '?'}app=demo`,
			body ? { method: 'POST', body: JSON.stringify(body) } : {}), env, {});
		return { status: res.status, text: await res.text(), writes };
	};
	const device = { deviceID: 'device-1234' };

	// Feedback items keep working
	assert.equal((await call('/feedback/7')).status, 200);
	assert.equal((await call('/feedback/7/comment', { ...device, comment: 'hi' })).status, 201);
	assert.equal((await call('/feedback/7/vote', device)).status, 200);
	assert.equal((await call('/feedback/7/report', device)).status, 200);

	// Other issues, and issues that don't exist, give the same answer and no writes
	const missing = await call('/feedback/99');
	assert.equal(missing.status, 404);
	for (const [path, body] of [
		['/feedback/8'],
		['/feedback/8/comment', { ...device, comment: 'hi' }],
		['/feedback/8/vote', device],
		['/feedback/8/report', device],
	]) {
		const r = await call(path, body);
		assert.equal(r.status, 404, `${path} must be refused`);
		assert.equal(r.text, missing.text, `${path} must not reveal that the issue exists`);
		assert.deepEqual(r.writes, [], `${path} must not write to GitHub`);
	}

	// Search returns this repo's feedback items only, whatever GitHub sends back
	const found = JSON.parse((await call('/feedback/search?q=issue')).text);
	assert.deepEqual(found.items.map((i) => i.id), [7]);
	console.log('✅ Routes: only feedback items can be read, commented on, voted for or found');
}
