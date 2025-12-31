/**
 * IndieFeedback Worker
 * Cloudflare Worker that proxies GitHub API for feedback system
 * https://github.com/rshankras/IndieFeedback
 */

import { Router } from './router';
import { GitHubClient } from './github';
import { RateLimiter } from './ratelimiter';
import { CacheManager } from './cache';
import { VoteManager } from './votemanager';

const router = new Router();

// CORS headers for iOS app
const corsHeaders = {
	'Access-Control-Allow-Origin': '*', // TODO: Restrict to your app domain in production
	'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
	'Access-Control-Allow-Headers': 'Content-Type, Authorization',
};

/**
 * Main request handler
 */
export default {
	async fetch(request, env, ctx) {
		// Handle CORS preflight
		if (request.method === 'OPTIONS') {
			return new Response(null, { headers: corsHeaders });
		}

		try {
			// Initialize services
			const github = new GitHubClient(env.GITHUB_TOKEN, env.REPO_OWNER, env.REPO_NAME);
			const rateLimiter = new RateLimiter(env.FEEDBACK_CACHE, parseInt(env.RATE_LIMIT_PER_HOUR || '30'));
			const cache = new CacheManager(env.FEEDBACK_CACHE);
			const voteManager = new VoteManager(env.FEEDBACK_CACHE);

			// Parse request
			const url = new URL(request.url);
			const path = url.pathname;
			const method = request.method;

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

			// Check rate limit (except for health check)
			if (path !== '/health' && deviceID) {
				const rateLimitResult = await rateLimiter.checkLimit(deviceID);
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
			}

			// Route handling
			let response;

			// Health check
			if (path === '/health' && method === 'GET') {
				response = await handleHealth();
			}
			// List feedback
			else if (path === '/feedback/list' && method === 'GET') {
				response = await handleListFeedback(url, github, cache, voteManager, deviceID);
			}
			// Create feedback
			else if (path === '/feedback/submit' && method === 'POST') {
				response = await handleSubmitFeedback(request, github, cache);
			}
			// Vote on feedback
			else if (path.match(/^\/feedback\/\d+\/vote$/) && method === 'POST') {
				const issueNumber = parseInt(path.split('/')[2]);
				response = await handleVote(request, issueNumber, github, voteManager);
			}
			// Add comment
			else if (path.match(/^\/feedback\/\d+\/comment$/) && method === 'POST') {
				const issueNumber = parseInt(path.split('/')[2]);
				response = await handleAddComment(request, issueNumber, github);
			}
			// Get issue details
			else if (path.match(/^\/feedback\/\d+$/) && method === 'GET') {
				const issueNumber = parseInt(path.split('/')[2]);
				response = await handleGetIssue(url, issueNumber, github, cache, voteManager, deviceID);
			}
			// Get roadmap
			else if (path === '/roadmap' && method === 'GET') {
				response = await handleGetRoadmap(github, cache);
			}
			// Get changelog
			else if (path === '/changelog' && method === 'GET') {
				response = await handleGetChangelog(url, github, cache);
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
 * Health check endpoint
 */
async function handleHealth() {
	return jsonResponse(
		{
			status: 'ok',
			version: '1.0.0',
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
 * Invalidate all feedback list cache entries
 */
async function invalidateFeedbackCache(cache) {
	// Clear common cache keys for feedback lists
	const statuses = ['all', 'open', 'closed', 'planned', 'in-progress', 'completed', 'released'];
	const pages = [1, 2, 3]; // Clear first 3 pages
	const perPages = [20, 50]; // Common page sizes

	const deletePromises = [];

	for (const status of statuses) {
		for (const page of pages) {
			for (const perPage of perPages) {
				const cacheKey = `feedback_list_${status}_${page}_${perPage}`;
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
async function handleListFeedback(url, github, cache, voteManager, deviceID) {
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
	const cacheKey = `feedback_list_${status}_${page}_${perPage}`;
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

		// Cache for 2 minutes (reduced from 5 minutes)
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
	const items = issues.map((issue) => {
		// Determine status from labels or issue state
		const statusLabel = issue.labels.find((l) => l.name.startsWith('status:'));
		const status = statusLabel ? statusLabel.name.replace('status:', '') : issue.state;

		return {
			id: issue.number,
			title: issue.title,
			description: stripMetadata(issue.body),
			type: issue.labels.find((l) => l.name === 'bug') ? 'bug' : 'feature',
			status: status,
			votes: voteCounts[issue.number] || 0,
			hasVoted: voteStatus[issue.number] || false,
			createdAt: issue.created_at,
			updatedAt: issue.updated_at,
			url: issue.html_url,
			commentCount: issue.comments,
		};
	});

	const response = {
		items,
		totalCount: items.length,
		page,
		perPage,
	};

	return jsonResponse(response, 200, corsHeaders);
}

/**
 * Submit new feedback (create GitHub issue)
 */
async function handleSubmitFeedback(request, github, cache) {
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
		issueBody += `- iOS Version: ${metadata.iosVersion || 'N/A'}\n`;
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
	await invalidateFeedbackCache(cache);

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
 * Vote on feedback (uses KV storage for tracking)
 */
async function handleVote(request, issueNumber, github, voteManager) {
	const body = await request.json();

	if (!body.deviceID) {
		return jsonResponse({ error: 'Missing deviceID' }, 400, corsHeaders);
	}

	const { deviceID } = body;

	// Toggle vote in KV storage
	const result = await voteManager.toggleVote(issueNumber, deviceID);

	// Also add/remove GitHub reaction for visibility (optional)
	try {
		if (result.voted) {
			await github.createReaction(issueNumber, '+1');
		} else {
			// Note: Can't easily remove specific reaction without ID
			// GitHub reactions will accumulate but KV count is accurate
		}
	} catch (e) {
		console.error('Failed to sync GitHub reaction:', e);
		// Don't fail the request if GitHub reaction fails
	}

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
async function handleAddComment(request, issueNumber, github) {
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
 * Get issue details
 */
async function handleGetIssue(url, issueNumber, github, cache, voteManager, deviceID) {
	// Try cache first
	const cacheKey = `issue_${issueNumber}`;
	const cached = await cache.get(cacheKey);

	let issue;
	if (cached) {
		issue = cached;
	} else {
		issue = await github.getIssue(issueNumber);
		// Cache for 2 minutes
		await cache.set(cacheKey, issue, 120);
	}

	// Get comments and vote data in parallel
	const [comments, voteCount, hasVoted] = await Promise.all([
		github.getComments(issueNumber),
		voteManager.getVoteCount(issueNumber),
		deviceID ? voteManager.hasVoted(issueNumber, deviceID) : Promise.resolve(false),
	]);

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
		comments: comments.map((c) => ({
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
async function handleGetRoadmap(github, cache) {
	// Try cache first
	const cacheKey = 'roadmap';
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
async function handleGetChangelog(url, github, cache) {
	const version = url.searchParams.get('version');

	// Try cache first
	const cacheKey = version ? `changelog_${version}` : 'changelog_all';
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
