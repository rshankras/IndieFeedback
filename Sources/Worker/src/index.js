/**
 * IndieFeedback Worker
 * Cloudflare Worker that proxies GitHub API for feedback system
 * https://github.com/rshankras/IndieFeedback
 *
 * Multi-tenant: one deployment can serve many apps. Requests carry an
 * optional `?app=<id>` parameter that maps to a repo via the APPS config
 * var; requests without it fall back to REPO_OWNER/REPO_NAME.
 */

import { GitHubClient } from './github.js';
import { GitHubAuth } from './auth.js';
import { RateLimiter } from './ratelimiter.js';
import { CacheManager } from './cache.js';
import { VoteManager } from './votemanager.js';
import { reportIssue } from './report.js';
import { isFeedbackItem, loadFeedbackItem } from './feedbackitem.js';

/**
 * Main request handler
 */
export default {
	async fetch(request, env, ctx) {
		const corsHeaders = {
			'Access-Control-Allow-Origin': env.ALLOWED_ORIGIN || '*',
			'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
			'Access-Control-Allow-Headers': 'Content-Type, Authorization, X-API-Secret',
		};

		// Handle CORS preflight
		if (request.method === 'OPTIONS') {
			return new Response(null, { headers: corsHeaders });
		}

		try {
			// Parse request
			const url = new URL(request.url);
			const path = url.pathname;
			const method = request.method;

			// Health check (no auth, no rate limit)
			if (path === '/health' && method === 'GET') {
				return handleHealth(corsHeaders);
			}

			// Optional shared-secret authentication: if the API_SECRET secret
			// is set, every request (except /health) must carry it
			if (env.API_SECRET && request.headers.get('X-API-Secret') !== env.API_SECRET) {
				return jsonResponse({ error: 'Unauthorized' }, 401, corsHeaders);
			}

			// Resolve which app (GitHub repo) this request targets
			const app = resolveApp(url, env);
			if (!app) {
				return jsonResponse({ error: 'Unknown app' }, 404, corsHeaders);
			}

			// Extract device ID from query or body
			let deviceID = url.searchParams.get('deviceID');
			if (!deviceID && (method === 'POST' || method === 'PUT')) {
				try {
					const body = await request.clone().json();
					deviceID = body.deviceID;
				} catch (e) {
					// Body might not be JSON
				}
			}

			// Rate limit by device ID, falling back to client IP so
			// anonymous requests can't bypass the limiter
			const rateLimiter = new RateLimiter(env.FEEDBACK_CACHE, parseInt(env.RATE_LIMIT_PER_HOUR || '30'));
			const limitID = deviceID || request.headers.get('CF-Connecting-IP') || 'anonymous';
			const rateLimitResult = await rateLimiter.checkLimit(`${app.prefix}${limitID}`);
			if (!rateLimitResult.allowed) {
				return jsonResponse(
					{
						error: 'Rate limit exceeded',
						retryAfter: rateLimitResult.retryAfter,
					},
					429,
					corsHeaders
				);
			}

			// Initialize services for this app's repo
			const auth = new GitHubAuth(env, env.FEEDBACK_CACHE);
			const github = new GitHubClient(auth.tokenProvider(app.owner, app.repo), app.owner, app.repo);
			const cache = new CacheManager(env.FEEDBACK_CACHE);
			const voteManager = new VoteManager(env.FEEDBACK_CACHE, github, app.prefix);

			// Every route that names an issue goes through this check first
			const itemMatch = path.match(/^\/feedback\/(\d+)(?:\/|$)/);
			const item = itemMatch ? await loadFeedbackItem(github, cache, app, parseInt(itemMatch[1])) : null;
			if (itemMatch && !item) {
				return jsonResponse({ error: 'Not found' }, 404, corsHeaders);
			}

			// Route handling
			let response;

			// List feedback
			if (path === '/feedback/list' && method === 'GET') {
				response = await handleListFeedback(url, app, github, cache, voteManager, deviceID, corsHeaders);
			}
			// Search feedback (duplicate detection while composing)
			else if (path === '/feedback/search' && method === 'GET') {
				response = await handleSearchFeedback(url, app, github, cache, voteManager, deviceID, corsHeaders);
			}
			// Create feedback
			else if (path === '/feedback/submit' && method === 'POST') {
				response = await handleSubmitFeedback(request, app, github, cache, corsHeaders);
			}
			// Vote on feedback
			else if (path.match(/^\/feedback\/\d+\/vote$/) && method === 'POST') {
				const issueNumber = parseInt(path.split('/')[2]);
				response = await handleVote(request, issueNumber, voteManager, corsHeaders);
			}
			// Add comment
			else if (path.match(/^\/feedback\/\d+\/comment$/) && method === 'POST') {
				const issueNumber = parseInt(path.split('/')[2]);
				response = await handleAddComment(request, issueNumber, github, corsHeaders);
			}
			// Report a post or comment
			else if (path.match(/^\/feedback\/\d+\/report$/) && method === 'POST') {
				const issueNumber = parseInt(path.split('/')[2]);
				response = await handleReport(request, issueNumber, app, github, corsHeaders);
			}
			// Get issue details
			else if (path.match(/^\/feedback\/\d+$/) && method === 'GET') {
				response = await handleGetIssue(item, github, voteManager, deviceID, corsHeaders);
			}
			// Get roadmap
			else if (path === '/roadmap' && method === 'GET') {
				response = await handleGetRoadmap(app, github, cache, corsHeaders);
			}
			// Get changelog
			else if (path === '/changelog' && method === 'GET') {
				response = await handleGetChangelog(url, app, github, cache, corsHeaders);
			}
			// Not found
			else {
				response = jsonResponse({ error: 'Not found' }, 404, corsHeaders);
			}

			return response;
		} catch (error) {
			console.error('Worker error:', error);
			return jsonResponse(
				{
					error: 'Internal server error',
					message: error.message,
				},
				500,
				corsHeaders
			);
		}
	},
};

/**
 * Resolve the target app from the `?app=` parameter.
 *
 * Multi-tenant: define apps in wrangler.toml as a JSON var, e.g.
 *   APPS = '{"myapp": {"owner": "you", "repo": "MyApp"}}'
 *
 * Single-tenant (and pre-multi-tenant deployments): requests without
 * `?app=` use REPO_OWNER/REPO_NAME, with un-prefixed KV keys so existing
 * cached data and votes keep working.
 */
function resolveApp(url, env) {
	const appID = url.searchParams.get('app');

	if (appID) {
		// App IDs become KV key prefixes — keep them simple
		if (!/^[a-zA-Z0-9_-]+$/.test(appID)) {
			return null;
		}
		let apps = {};
		try {
			apps = env.APPS ? JSON.parse(env.APPS) : {};
		} catch (e) {
			console.error('Invalid APPS configuration JSON:', e);
			return null;
		}
		const config = apps[appID];
		if (!config || !config.owner || !config.repo) {
			return null;
		}
		return { id: appID, owner: config.owner, repo: config.repo, prefix: `${appID}:` };
	}

	if (env.REPO_OWNER && env.REPO_NAME) {
		return { id: null, owner: env.REPO_OWNER, repo: env.REPO_NAME, prefix: '' };
	}

	return null;
}

/**
 * Health check endpoint
 */
function handleHealth(corsHeaders) {
	return jsonResponse(
		{
			status: 'ok',
			version: '2.1.0',
			timestamp: new Date().toISOString(),
		},
		200,
		corsHeaders
	);
}

/**
 * Remove metadata section from issue body for app display
 */
function stripMetadata(body) {
	if (!body) return body;
	// Remove everything after the metadata separator
	const metadataSeparator = '\n\n---\n**Metadata:**';
	const index = body.indexOf(metadataSeparator);
	if (index !== -1) {
		return body.substring(0, index).trim();
	}
	return body;
}

/**
 * Invalidate all feedback list cache entries for an app
 */
async function invalidateFeedbackCache(cache, prefix) {
	// Clear common cache keys for feedback lists
	const statuses = ['all', 'open', 'closed', 'planned', 'in-progress', 'completed', 'released'];
	const pages = [1, 2, 3]; // Clear first 3 pages
	const perPages = [20, 50]; // Common page sizes

	const deletePromises = [];

	for (const status of statuses) {
		for (const page of pages) {
			for (const perPage of perPages) {
				const cacheKey = `feedback_list_${prefix}${status}_${page}_${perPage}`;
				deletePromises.push(cache.delete(cacheKey));
			}
		}
	}

	await Promise.all(deletePromises);
	console.log('🗑️ Invalidated feedback list cache');
}

/**
 * List feedback items (GitHub issues)
 */
async function handleListFeedback(url, app, github, cache, voteManager, deviceID, corsHeaders) {
	const status = url.searchParams.get('status') || 'all'; // open, closed, all, planned, in-progress, completed, released
	const page = parseInt(url.searchParams.get('page') || '1');
	const perPage = parseInt(url.searchParams.get('per_page') || '20');
	const bustCache = url.searchParams.get('bustCache'); // Cache buster parameter

	// Map custom statuses to GitHub state + labels
	let githubState = 'all';
	let statusLabel = null;

	if (status === 'open' || status === 'closed') {
		// Direct GitHub states
		githubState = status;
	} else if (status === 'planned' || status === 'in-progress' || status === 'completed' || status === 'released') {
		// Custom statuses using labels
		githubState = 'open'; // These are typically open issues with labels
		statusLabel = `status:${status}`;
	}

	// Try cache first (but don't cache voting status)
	const cacheKey = `feedback_list_${app.prefix}${status}_${page}_${perPage}`;
	let issues = await cache.get(cacheKey);

	// Skip cache if bustCache parameter is present or cache miss
	if (!issues || bustCache) {
		// Fetch from GitHub
		const labels = statusLabel ? `user-feedback,${statusLabel}` : 'user-feedback';

		issues = await github.listIssues({
			state: githubState,
			labels: labels,
			page,
			per_page: perPage,
			sort: 'created',
			direction: 'desc',
		});

		// Cache for 2 minutes
		await cache.set(cacheKey, issues, 120);
	}

	// Get issue numbers
	const issueNumbers = issues.map((i) => i.number);

	// Get vote counts and voting status in parallel
	const [voteCounts, voteStatus] = await Promise.all([
		voteManager.getBatchVoteCounts(issueNumbers),
		deviceID ? voteManager.getBatchVoteStatus(issueNumbers, deviceID) : Promise.resolve({}),
	]);

	// Build response with vote data (strip metadata from description)
	const items = issues.map((issue) => issueToItem(issue, voteCounts[issue.number], voteStatus[issue.number]));

	const response = {
		items,
		totalCount: items.length,
		page,
		perPage,
	};

	return jsonResponse(response, 200, corsHeaders);
}

/**
 * Map a GitHub issue to the API item shape
 */
function issueToItem(issue, votes, hasVoted) {
	// Determine status from labels or issue state
	const statusLabel = issue.labels.find((l) => l.name.startsWith('status:'));
	const status = statusLabel ? statusLabel.name.replace('status:', '') : issue.state;

	return {
		id: issue.number,
		title: issue.title,
		description: stripMetadata(issue.body),
		type: issue.labels.find((l) => l.name === 'bug') ? 'bug' : 'feature',
		status: status,
		votes: votes || 0,
		hasVoted: hasVoted || false,
		createdAt: issue.created_at,
		updatedAt: issue.updated_at,
		url: issue.html_url,
		commentCount: issue.comments,
	};
}

/**
 * Search feedback by text — used by the app for duplicate detection while
 * the user is typing ("this already exists — vote instead").
 * Results are capped small and cached briefly: the GitHub search API has
 * its own tight rate limit (~30 req/min).
 */
async function handleSearchFeedback(url, app, github, cache, voteManager, deviceID, corsHeaders) {
	const q = (url.searchParams.get('q') || '').trim();
	const empty = { items: [], totalCount: 0, page: 1, perPage: 5 };
	if (q.length < 3 || q.length > 256) {
		return jsonResponse(empty, 200, corsHeaders);
	}

	const cacheKey = `search_${app.prefix}${q.toLowerCase()}`;
	let issues = await cache.get(cacheKey);
	if (!issues) {
		const result = await github.searchIssues(`${q} label:user-feedback`);
		// The query text can carry search qualifiers, so check the results too
		const repoURL = `/repos/${app.owner}/${app.repo}`.toLowerCase();
		issues = (result.items || [])
			.filter((i) => isFeedbackItem(i) && i.repository_url.toLowerCase().endsWith(repoURL))
			.slice(0, 5);
		await cache.set(cacheKey, issues, 60);
	}

	const issueNumbers = issues.map((i) => i.number);
	const [voteCounts, voteStatus] = await Promise.all([
		voteManager.getBatchVoteCounts(issueNumbers),
		deviceID ? voteManager.getBatchVoteStatus(issueNumbers, deviceID) : Promise.resolve({}),
	]);

	const items = issues.map((issue) => issueToItem(issue, voteCounts[issue.number], voteStatus[issue.number]));
	return jsonResponse({ items, totalCount: items.length, page: 1, perPage: 5 }, 200, corsHeaders);
}

/**
 * Submit new feedback (create GitHub issue)
 */
async function handleSubmitFeedback(request, app, github, cache, corsHeaders) {
	const body = await request.json();

	// Validate input
	if (!body.title || !body.deviceID) {
		return jsonResponse({ error: 'Missing required fields: title, deviceID' }, 400, corsHeaders);
	}

	const { deviceID, type, title, description, metadata } = body;

	// Create issue body with metadata
	let issueBody = description || '';
	if (metadata) {
		issueBody += `\n\n---\n**Metadata:**\n`;
		issueBody += `- App Version: ${metadata.appVersion || 'N/A'}\n`;
		issueBody += `- OS Version: ${metadata.iosVersion || 'N/A'}\n`;
		issueBody += `- Device: ${metadata.deviceModel || 'N/A'}\n`;
		issueBody += `- Device ID: ${deviceID.substring(0, 8)}...\n`;
		issueBody += `- Submitted: ${new Date().toISOString()}\n`;
	}

	// Determine labels
	const labels = ['user-feedback'];
	if (type === 'bug') {
		labels.push('bug');
	} else if (type === 'feature') {
		labels.push('enhancement');
	}

	// Create GitHub issue
	const issue = await github.createIssue({
		title,
		body: issueBody,
		labels,
	});

	// Invalidate feedback list cache so new issue appears immediately
	await invalidateFeedbackCache(cache, app.prefix);

	return jsonResponse(
		{
			success: true,
			issueNumber: issue.number,
			url: issue.html_url,
		},
		201,
		corsHeaders
	);
}

/**
 * Vote on feedback. The authoritative ledger lives in a bot-maintained
 * GitHub comment; KV caches it for fast reads.
 */
async function handleVote(request, issueNumber, voteManager, corsHeaders) {
	const body = await request.json();

	if (!body.deviceID) {
		return jsonResponse({ error: 'Missing deviceID' }, 400, corsHeaders);
	}

	const { deviceID } = body;

	const result = await voteManager.toggleVote(issueNumber, deviceID);

	return jsonResponse(
		{
			success: true,
			voted: result.voted,
			voteCount: result.voteCount,
		},
		200,
		corsHeaders
	);
}

/**
 * Add comment to feedback
 */
async function handleAddComment(request, issueNumber, github, corsHeaders) {
	const body = await request.json();

	if (!body.deviceID || !body.comment) {
		return jsonResponse({ error: 'Missing required fields: deviceID, comment' }, 400, corsHeaders);
	}

	const { deviceID, comment } = body;

	// Add device ID to comment (for tracking)
	const commentBody = `${comment}\n\n*— Submitted via app (${deviceID.substring(0, 8)}...)*`;

	const result = await github.createComment(issueNumber, commentBody);

	return jsonResponse(
		{
			success: true,
			commentID: result.id,
			url: result.html_url,
		},
		201,
		corsHeaders
	);
}

/**
 * Report a post or comment for the developer to review
 */
async function handleReport(request, issueNumber, app, github, corsHeaders) {
	const body = await request.json();

	if (!body.deviceID) {
		return jsonResponse({ error: 'Missing required field: deviceID' }, 400, corsHeaders);
	}

	const flagged = await reportIssue(github, issueNumber, app.owner);
	if (!flagged) {
		return jsonResponse({ error: 'Not a feedback item' }, 404, corsHeaders);
	}

	return jsonResponse({ success: true }, 200, corsHeaders);
}

/**
 * Get issue details
 */
async function handleGetIssue(issue, github, voteManager, deviceID, corsHeaders) {
	const issueNumber = issue.number;

	// Get comments and (cached) vote data in parallel
	const [comments, kvVoteCount, kvHasVoted] = await Promise.all([
		github.getComments(issueNumber),
		voteManager.getVoteCount(issueNumber),
		deviceID ? voteManager.hasVoted(issueNumber, deviceID) : Promise.resolve(false),
	]);

	// The comments we just fetched may contain the vote ledger — use it as
	// the source of truth and refresh the KV cache (self-healing)
	const synced = await voteManager.syncFromComments(issueNumber, comments, deviceID);
	const voteCount = synced ? synced.voteCount : kvVoteCount;
	const hasVoted = synced ? synced.hasVoted : kvHasVoted;

	// Determine status from labels or issue state
	const statusLabel = issue.labels.find((l) => l.name.startsWith('status:'));
	const status = statusLabel ? statusLabel.name.replace('status:', '') : issue.state;

	const response = {
		id: issue.number,
		title: issue.title,
		description: stripMetadata(issue.body),
		type: issue.labels.find((l) => l.name === 'bug') ? 'bug' : 'feature',
		status: status,
		votes: voteCount,
		hasVoted: hasVoted,
		createdAt: issue.created_at,
		updatedAt: issue.updated_at,
		url: issue.html_url,
		comments: comments
			.filter((c) => !VoteManager.isLedgerComment(c))
			.map((c) => ({
				id: c.id,
				body: c.body,
				createdAt: c.created_at,
				author: c.user.login,
			})),
	};

	return jsonResponse(response, 200, corsHeaders);
}

/**
 * Get product roadmap (milestones)
 */
async function handleGetRoadmap(app, github, cache, corsHeaders) {
	// Try cache first
	const cacheKey = `${app.prefix}roadmap`;
	const cached = await cache.get(cacheKey);
	if (cached) {
		return jsonResponse(cached, 200, corsHeaders);
	}

	const milestones = await github.listMilestones();

	const roadmap = await Promise.all(
		milestones.map(async (milestone) => {
			const issues = await github.listIssues({
				milestone: milestone.number,
				state: 'all',
			});

			const completed = issues.filter((i) => i.state === 'closed').length;
			const total = issues.length;

			return {
				id: milestone.number,
				title: milestone.title,
				description: milestone.description,
				dueDate: milestone.due_on,
				progress: total > 0 ? Math.round((completed / total) * 100) : 0,
				openIssues: milestone.open_issues,
				closedIssues: milestone.closed_issues,
				state: milestone.state,
				url: milestone.html_url,
			};
		})
	);

	const response = { milestones: roadmap };

	// Cache for 1 hour
	await cache.set(cacheKey, response, 3600);

	return jsonResponse(response, 200, corsHeaders);
}

/**
 * Get changelog (releases)
 */
async function handleGetChangelog(url, app, github, cache, corsHeaders) {
	const version = url.searchParams.get('version');

	// Try cache first
	const cacheKey = version ? `${app.prefix}changelog_${version}` : `${app.prefix}changelog_all`;
	const cached = await cache.get(cacheKey);
	if (cached) {
		return jsonResponse(cached, 200, corsHeaders);
	}

	const releases = await github.listReleases();

	const changelog = releases
		.filter((r) => !version || r.tag_name === version)
		.map((release) => ({
			version: release.tag_name,
			name: release.name,
			description: release.body,
			publishedAt: release.published_at,
			url: release.html_url,
		}));

	const response = { releases: changelog };

	// Cache for 1 hour
	await cache.set(cacheKey, response, 3600);

	return jsonResponse(response, 200, corsHeaders);
}

/**
 * Helper: Create JSON response
 */
function jsonResponse(data, status = 200, additionalHeaders = {}) {
	return new Response(JSON.stringify(data, null, 2), {
		status,
		headers: {
			'Content-Type': 'application/json',
			...additionalHeaders,
		},
	});
}
