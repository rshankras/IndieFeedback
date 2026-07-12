/**
 * GitHub Authentication
 *
 * Two supported modes, checked in order:
 *
 * 1. Personal Access Token — set the GITHUB_TOKEN secret. Simple, but classic
 *    tokens are broad-scoped and fine-grained ones expire.
 *
 * 2. GitHub App (recommended) — set GITHUB_APP_ID and GITHUB_APP_PRIVATE_KEY
 *    secrets. The worker signs a short-lived JWT with the App's private key
 *    (which never expires), exchanges it for a 1-hour installation token, and
 *    caches that token in KV for ~55 minutes. Nothing ever needs manual
 *    renewal, and the credential can only touch issues on repos where the
 *    App is installed.
 *
 * Note: GitHub downloads App private keys in PKCS#1 format, but WebCrypto
 * requires PKCS#8. Convert once before setting the secret:
 *   openssl pkcs8 -topk8 -inform PEM -outform PEM -nocrypt -in app.pem -out app-pkcs8.pem
 *   wrangler secret put GITHUB_APP_PRIVATE_KEY < app-pkcs8.pem
 */

export class GitHubAuth {
	constructor(env, kv) {
		this.env = env;
		this.kv = kv;
	}

	/**
	 * Returns an async token provider bound to a repo, for GitHubClient.
	 */
	tokenProvider(owner, repo) {
		return () => this.getToken(owner, repo);
	}

	async getToken(owner, repo) {
		if (this.env.GITHUB_TOKEN) {
			return this.env.GITHUB_TOKEN;
		}
		if (!this.env.GITHUB_APP_ID || !this.env.GITHUB_APP_PRIVATE_KEY) {
			throw new Error(
				'No GitHub credentials configured. Set the GITHUB_TOKEN secret, or GITHUB_APP_ID + GITHUB_APP_PRIVATE_KEY for GitHub App auth.'
			);
		}
		return this.getInstallationToken(owner, repo);
	}

	/**
	 * Mint (or reuse from KV) an installation token for the repo.
	 * Installation tokens live 1 hour; we cache for 55 minutes.
	 */
	async getInstallationToken(owner, repo) {
		const cacheKey = `ghtoken:${owner}/${repo}`;
		if (this.kv) {
			const cached = await this.kv.get(cacheKey);
			if (cached) return cached;
		}

		const jwt = await this.buildAppJWT();
		const installationID = await this.getInstallationID(owner, repo, jwt);

		const response = await fetch(`https://api.github.com/app/installations/${installationID}/access_tokens`, {
			method: 'POST',
			headers: this.appHeaders(jwt),
		});
		if (!response.ok) {
			throw new Error(`GitHub App token exchange failed: ${response.status} ${await response.text()}`);
		}
		const data = await response.json();

		if (this.kv) {
			await this.kv.put(cacheKey, data.token, { expirationTtl: 55 * 60 });
		}
		return data.token;
	}

	/**
	 * Look up which installation of the App covers this repo.
	 * The ID is stable, so cache it for a day.
	 */
	async getInstallationID(owner, repo, jwt) {
		const cacheKey = `ghinst:${owner}/${repo}`;
		if (this.kv) {
			const cached = await this.kv.get(cacheKey);
			if (cached) return cached;
		}

		const response = await fetch(`https://api.github.com/repos/${owner}/${repo}/installation`, {
			headers: this.appHeaders(jwt),
		});
		if (!response.ok) {
			throw new Error(
				`GitHub App is not installed on ${owner}/${repo} (${response.status}). Install it via the App's settings page.`
			);
		}
		const data = await response.json();

		if (this.kv) {
			await this.kv.put(cacheKey, String(data.id), { expirationTtl: 24 * 60 * 60 });
		}
		return data.id;
	}

	appHeaders(jwt) {
		return {
			Authorization: `Bearer ${jwt}`,
			Accept: 'application/vnd.github+json',
			'User-Agent': 'IndieFeedback-Worker',
		};
	}

	/**
	 * Build the App JWT (RS256, max 10 min lifetime per GitHub docs).
	 */
	async buildAppJWT() {
		const now = Math.floor(Date.now() / 1000);
		const header = { alg: 'RS256', typ: 'JWT' };
		// iat backdated 60s to tolerate clock drift; exp well under the 10 min cap
		const payload = { iat: now - 60, exp: now + 540, iss: String(this.env.GITHUB_APP_ID) };

		const unsigned = `${base64urlJSON(header)}.${base64urlJSON(payload)}`;
		const key = await importPrivateKey(this.env.GITHUB_APP_PRIVATE_KEY);
		const signature = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, new TextEncoder().encode(unsigned));
		return `${unsigned}.${base64url(new Uint8Array(signature))}`;
	}
}

/**
 * Import a PKCS#8 PEM private key for RS256 signing.
 */
async function importPrivateKey(pem) {
	if (/BEGIN RSA PRIVATE KEY/.test(pem)) {
		throw new Error(
			'GITHUB_APP_PRIVATE_KEY is in PKCS#1 format; WebCrypto needs PKCS#8. Convert it: ' +
				'openssl pkcs8 -topk8 -inform PEM -outform PEM -nocrypt -in app.pem -out app-pkcs8.pem'
		);
	}
	const body = pem
		.replace(/-----BEGIN PRIVATE KEY-----/, '')
		.replace(/-----END PRIVATE KEY-----/, '')
		.replace(/\s+/g, '');
	const der = Uint8Array.from(atob(body), (c) => c.charCodeAt(0));
	return crypto.subtle.importKey('pkcs8', der.buffer, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign']);
}

function base64urlJSON(obj) {
	return base64url(new TextEncoder().encode(JSON.stringify(obj)));
}

function base64url(bytes) {
	let binary = '';
	for (const byte of bytes) {
		binary += String.fromCharCode(byte);
	}
	return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}
