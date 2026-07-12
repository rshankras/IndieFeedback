/**
 * Vote Manager
 *
 * Source of truth: a bot-maintained "ledger" comment on each GitHub issue.
 * KV acts as a write-through cache for fast reads (list views never hit
 * the GitHub API for votes).
 *
 * Ledger comment format:
 *   🗳️ **3 votes** — maintained by IndieFeedback
 *   <!-- indiefeedback:votes:v1 {"devices":["a1b2..."],"extra":0} -->
 *
 * - devices: SHA-256 prefixes (16 hex chars) of device IDs — anonymous,
 *   stable, and safe to expose in a public repo
 * - extra: votes that predate the ledger (migrated from KV-only counts)
 *   whose device hashes are unknown
 *
 * If the KV namespace is ever lost, counts self-heal from the ledger
 * whenever an issue's comments are fetched (see syncFromComments).
 *
 * Concurrency note: two simultaneous votes on the same issue can race on
 * the ledger comment (last write wins). For feedback-scale traffic this
 * is an acceptable trade-off for having zero infrastructure.
 */

const LEDGER_MARKER = '<!-- indiefeedback:votes:v1 ';

export class VoteManager {
	/**
	 * @param kv        - KV namespace (cache)
	 * @param github    - GitHubClient bound to this app's repo
	 * @param keyPrefix - per-app namespace for KV keys ('' = default app,
	 *                    which keeps pre-multi-tenant keys working)
	 */
	constructor(kv, github, keyPrefix = '') {
		this.kv = kv;
		this.github = github;
		this.prefix = keyPrefix;
	}

	voteKey(issueNumber, deviceHash) {
		return `vote:${this.prefix}${issueNumber}:${deviceHash}`;
	}

	countKey(issueNumber) {
		return `votecount:${this.prefix}${issueNumber}`;
	}

	ledgerKey(issueNumber) {
		return `voteledger:${this.prefix}${issueNumber}`;
	}

	// Pre-ledger versions stored votes under the raw device ID (default app only)
	legacyVoteKey(issueNumber, deviceID) {
		return `vote:${issueNumber}:${deviceID}`;
	}

	/**
	 * True if a comment is a vote ledger (so it can be hidden from app users).
	 */
	static isLedgerComment(comment) {
		return typeof comment.body === 'string' && comment.body.includes(LEDGER_MARKER.trim());
	}

	/**
	 * Toggle vote for a device on an issue.
	 * Returns: { voted: boolean, voteCount: number }
	 */
	async toggleVote(issueNumber, deviceID) {
		const deviceHash = await hashDevice(deviceID);
		const ledger = await this.loadLedger(issueNumber);

		const index = ledger.devices.indexOf(deviceHash);
		let voted;

		if (index !== -1) {
			// Remove existing vote
			ledger.devices.splice(index, 1);
			await this.kv.delete(this.voteKey(issueNumber, deviceHash));
			voted = false;
		} else if (this.prefix === '' && (await this.kv.get(this.legacyVoteKey(issueNumber, deviceID))) !== null) {
			// Device voted before the ledger existed: its vote lives in `extra`
			ledger.extra = Math.max(0, ledger.extra - 1);
			await this.kv.delete(this.legacyVoteKey(issueNumber, deviceID));
			voted = false;
		} else {
			ledger.devices.push(deviceHash);
			await this.kv.put(this.voteKey(issueNumber, deviceHash), '1');
			voted = true;
		}

		const voteCount = ledger.devices.length + ledger.extra;
		await this.saveLedger(issueNumber, ledger);
		await this.kv.put(this.countKey(issueNumber), voteCount.toString());

		return { voted, voteCount };
	}

	/**
	 * Load the ledger for an issue: KV cache first, then a scan of the
	 * issue's comments. If no ledger exists yet, seed `extra` from any
	 * pre-ledger KV count so existing totals are preserved.
	 */
	async loadLedger(issueNumber) {
		const cached = await this.kv.get(this.ledgerKey(issueNumber), { type: 'json' });
		if (cached) return cached;

		const comments = await this.github.getComments(issueNumber);
		const fromComments = this.parseLedgerFromComments(comments);
		if (fromComments) return fromComments;

		// First vote on this issue: migrate any KV-only count into `extra`
		const legacyCount = parseInt((await this.kv.get(this.countKey(issueNumber))) || '0', 10);
		return { commentId: null, devices: [], extra: legacyCount };
	}

	parseLedgerFromComments(comments) {
		for (const comment of comments) {
			if (!VoteManager.isLedgerComment(comment)) continue;
			try {
				const start = comment.body.indexOf(LEDGER_MARKER) + LEDGER_MARKER.length;
				const end = comment.body.indexOf('-->', start);
				const data = JSON.parse(comment.body.substring(start, end).trim());
				return {
					commentId: comment.id,
					devices: Array.isArray(data.devices) ? data.devices : [],
					extra: Number.isInteger(data.extra) ? data.extra : 0,
				};
			} catch (e) {
				console.error('Failed to parse vote ledger comment:', e);
			}
		}
		return null;
	}

	/**
	 * Write the ledger back to GitHub and refresh the KV cache.
	 */
	async saveLedger(issueNumber, ledger) {
		const count = ledger.devices.length + ledger.extra;
		const plural = count === 1 ? 'vote' : 'votes';
		const body =
			`🗳️ **${count} ${plural}** — maintained by IndieFeedback, do not edit.\n\n` +
			`${LEDGER_MARKER}${JSON.stringify({ devices: ledger.devices, extra: ledger.extra })} -->`;

		if (ledger.commentId) {
			try {
				await this.github.updateComment(ledger.commentId, body);
			} catch (e) {
				// Ledger comment was deleted by hand — recreate it
				console.error('Vote ledger update failed, recreating:', e);
				const comment = await this.github.createComment(issueNumber, body);
				ledger.commentId = comment.id;
			}
		} else {
			const comment = await this.github.createComment(issueNumber, body);
			ledger.commentId = comment.id;
		}

		await this.kv.put(this.ledgerKey(issueNumber), JSON.stringify(ledger));
	}

	/**
	 * Refresh KV from an already-fetched comment list (called on issue
	 * detail views — makes vote data self-healing at zero extra API cost).
	 * Returns { voteCount, hasVoted } or null if no ledger comment exists.
	 */
	async syncFromComments(issueNumber, comments, deviceID) {
		const ledger = this.parseLedgerFromComments(comments);
		if (!ledger) return null;

		const voteCount = ledger.devices.length + ledger.extra;
		await this.kv.put(this.ledgerKey(issueNumber), JSON.stringify(ledger));
		await this.kv.put(this.countKey(issueNumber), voteCount.toString());

		let hasVoted = false;
		if (deviceID) {
			const deviceHash = await hashDevice(deviceID);
			hasVoted = ledger.devices.includes(deviceHash);
			if (!hasVoted && this.prefix === '') {
				hasVoted = (await this.kv.get(this.legacyVoteKey(issueNumber, deviceID))) !== null;
			}
		}
		return { voteCount, hasVoted };
	}

	/**
	 * Check if a device has voted on an issue (KV fast path).
	 */
	async hasVoted(issueNumber, deviceID) {
		const deviceHash = await hashDevice(deviceID);
		if ((await this.kv.get(this.voteKey(issueNumber, deviceHash))) !== null) {
			return true;
		}
		if (this.prefix === '') {
			return (await this.kv.get(this.legacyVoteKey(issueNumber, deviceID))) !== null;
		}
		return false;
	}

	/**
	 * Get vote count for an issue (KV fast path; ledger cache fallback).
	 */
	async getVoteCount(issueNumber) {
		const count = await this.kv.get(this.countKey(issueNumber));
		if (count !== null) return parseInt(count, 10);

		const ledger = await this.kv.get(this.ledgerKey(issueNumber), { type: 'json' });
		return ledger ? ledger.devices.length + ledger.extra : 0;
	}

	/**
	 * Get voting status for multiple issues for a specific device.
	 * Returns map of issueNumber -> hasVoted
	 */
	async getBatchVoteStatus(issueNumbers, deviceID) {
		const results = {};
		await Promise.all(
			issueNumbers.map(async (issueNumber) => {
				results[issueNumber] = await this.hasVoted(issueNumber, deviceID);
			})
		);
		return results;
	}

	/**
	 * Get vote counts for multiple issues.
	 * Returns map of issueNumber -> voteCount
	 */
	async getBatchVoteCounts(issueNumbers) {
		const results = {};
		await Promise.all(
			issueNumbers.map(async (issueNumber) => {
				results[issueNumber] = await this.getVoteCount(issueNumber);
			})
		);
		return results;
	}
}

/**
 * Anonymize a device ID: SHA-256, first 16 hex chars.
 */
async function hashDevice(deviceID) {
	const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(deviceID));
	return Array.from(new Uint8Array(digest))
		.map((b) => b.toString(16).padStart(2, '0'))
		.join('')
		.slice(0, 16);
}
