/**
 * GitHub API Client
 * Handles all interactions with GitHub REST API
 */

export class GitHubClient {
	/**
	 * @param auth - a token string, or an async function returning a token
	 *               (see GitHubAuth.tokenProvider for GitHub App support)
	 */
	constructor(auth, owner, repo) {
		this.auth = auth;
		this.owner = owner;
		this.repo = repo;
		this.baseUrl = 'https://api.github.com';
	}

	async getToken() {
		return typeof this.auth === 'function' ? await this.auth() : this.auth;
	}

	/**
	 * Make authenticated request to GitHub API
	 */
	async request(endpoint, options = {}) {
		const url = `${this.baseUrl}${endpoint}`;
		const headers = {
			Authorization: `Bearer ${await this.getToken()}`,
			Accept: 'application/vnd.github.v3+json',
			'User-Agent': 'IndieFeedback-Worker',
			...options.headers,
		};

		const response = await fetch(url, {
			...options,
			headers,
		});

		if (!response.ok) {
			const error = await response.text();
			throw new Error(`GitHub API error: ${response.status} ${error}`);
		}

		return response.json();
	}

	/**
	 * List issues
	 */
	async listIssues(params = {}) {
		const query = new URLSearchParams({
			state: params.state || 'open',
			labels: params.labels || '',
			sort: params.sort || 'created',
			direction: params.direction || 'desc',
			page: params.page || 1,
			per_page: params.per_page || 30,
			...(params.milestone && { milestone: params.milestone }),
		});

		return this.request(`/repos/${this.owner}/${this.repo}/issues?${query}`);
	}

	/**
	 * Get single issue
	 */
	async getIssue(issueNumber) {
		return this.request(`/repos/${this.owner}/${this.repo}/issues/${issueNumber}`);
	}

	/**
	 * Create issue
	 */
	async createIssue(data) {
		return this.request(`/repos/${this.owner}/${this.repo}/issues`, {
			method: 'POST',
			body: JSON.stringify(data),
		});
	}

	/**
	 * Update issue
	 */
	async updateIssue(issueNumber, data) {
		return this.request(`/repos/${this.owner}/${this.repo}/issues/${issueNumber}`, {
			method: 'PATCH',
			body: JSON.stringify(data),
		});
	}

	/**
	 * Add labels to an issue (labels that don't exist yet are created)
	 */
	async addLabels(issueNumber, labels) {
		return this.request(`/repos/${this.owner}/${this.repo}/issues/${issueNumber}/labels`, {
			method: 'POST',
			body: JSON.stringify({ labels }),
		});
	}

	/**
	 * Assign people to an issue
	 */
	async addAssignees(issueNumber, assignees) {
		return this.request(`/repos/${this.owner}/${this.repo}/issues/${issueNumber}/assignees`, {
			method: 'POST',
			body: JSON.stringify({ assignees }),
		});
	}

	/**
	 * Get reactions for an issue
	 */
	async getReactions(issueNumber) {
		const reactions = await this.request(
			`/repos/${this.owner}/${this.repo}/issues/${issueNumber}/reactions`,
			{
				headers: {
					Accept: 'application/vnd.github.squirrel-girl-preview+json',
				},
			}
		);

		// Note: GitHub doesn't store custom metadata like deviceID
		// We'll need to track this separately or use comment patterns
		return reactions.map((r) => ({
			id: r.id,
			content: r.content,
			user: r.user.login,
			createdAt: r.created_at,
		}));
	}

	/**
	 * Create reaction on an issue
	 */
	async createReaction(issueNumber, content, deviceID) {
		// GitHub reactions: +1, -1, laugh, confused, heart, hooray, rocket, eyes
		const validReactions = ['+1', '-1', 'laugh', 'confused', 'heart', 'hooray', 'rocket', 'eyes'];

		if (!validReactions.includes(content)) {
			content = '+1'; // Default to thumbs up
		}

		return this.request(`/repos/${this.owner}/${this.repo}/issues/${issueNumber}/reactions`, {
			method: 'POST',
			headers: {
				Accept: 'application/vnd.github.squirrel-girl-preview+json',
			},
			body: JSON.stringify({ content }),
		});
	}

	/**
	 * Delete reaction
	 */
	async deleteReaction(issueNumber, reactionId) {
		const response = await fetch(
			`${this.baseUrl}/repos/${this.owner}/${this.repo}/issues/${issueNumber}/reactions/${reactionId}`,
			{
				method: 'DELETE',
				headers: {
					Authorization: `Bearer ${await this.getToken()}`,
					Accept: 'application/vnd.github.squirrel-girl-preview+json',
				},
			}
		);

		return response.ok;
	}

	/**
	 * Get comments for an issue
	 */
	async getComments(issueNumber) {
		return this.request(`/repos/${this.owner}/${this.repo}/issues/${issueNumber}/comments`);
	}

	/**
	 * Create comment on an issue
	 */
	async createComment(issueNumber, body) {
		return this.request(`/repos/${this.owner}/${this.repo}/issues/${issueNumber}/comments`, {
			method: 'POST',
			body: JSON.stringify({ body }),
		});
	}

	/**
	 * Update an existing comment
	 */
	async updateComment(commentId, body) {
		return this.request(`/repos/${this.owner}/${this.repo}/issues/comments/${commentId}`, {
			method: 'PATCH',
			body: JSON.stringify({ body }),
		});
	}

	/**
	 * List milestones
	 */
	async listMilestones() {
		return this.request(`/repos/${this.owner}/${this.repo}/milestones?state=open&sort=due_on&direction=asc`);
	}

	/**
	 * Get single milestone
	 */
	async getMilestone(milestoneNumber) {
		return this.request(`/repos/${this.owner}/${this.repo}/milestones/${milestoneNumber}`);
	}

	/**
	 * List releases
	 */
	async listReleases() {
		return this.request(`/repos/${this.owner}/${this.repo}/releases`);
	}

	/**
	 * Get single release
	 */
	async getRelease(tagName) {
		return this.request(`/repos/${this.owner}/${this.repo}/releases/tags/${tagName}`);
	}

	/**
	 * Search issues (for duplicate detection)
	 */
	async searchIssues(query) {
		const searchQuery = encodeURIComponent(`repo:${this.owner}/${this.repo} ${query} is:issue`);
		return this.request(`/search/issues?q=${searchQuery}`);
	}
}
