/**
 * Vote Manager
 * Handles vote tracking using Cloudflare KV storage
 * Stores votes per device per issue to prevent duplicate voting
 */

export class VoteManager {
    constructor(kv) {
        this.kv = kv;
        this.VOTE_KEY_PREFIX = 'vote:';
        this.VOTE_COUNT_PREFIX = 'votecount:';
    }

    /**
     * Get the KV key for a device's vote on an issue
     */
    getVoteKey(issueNumber, deviceID) {
        return `${this.VOTE_KEY_PREFIX}${issueNumber}:${deviceID}`;
    }

    /**
     * Get the KV key for total vote count on an issue
     */
    getVoteCountKey(issueNumber) {
        return `${this.VOTE_COUNT_PREFIX}${issueNumber}`;
    }

    /**
     * Check if a device has voted on an issue
     */
    async hasVoted(issueNumber, deviceID) {
        const key = this.getVoteKey(issueNumber, deviceID);
        const vote = await this.kv.get(key);
        return vote !== null;
    }

    /**
     * Toggle vote for a device on an issue
     * Returns: { voted: boolean, voteCount: number }
     */
    async toggleVote(issueNumber, deviceID) {
        const voteKey = this.getVoteKey(issueNumber, deviceID);
        const countKey = this.getVoteCountKey(issueNumber);

        // Check current vote status
        const currentVote = await this.kv.get(voteKey);
        const hasVoted = currentVote !== null;

        // Get current vote count
        let voteCount = parseInt(await this.kv.get(countKey) || '0', 10);

        if (hasVoted) {
            // Remove vote
            await this.kv.delete(voteKey);
            voteCount = Math.max(0, voteCount - 1);
            await this.kv.put(countKey, voteCount.toString());

            return {
                voted: false,
                voteCount: voteCount
            };
        } else {
            // Add vote with timestamp
            const voteData = JSON.stringify({
                timestamp: new Date().toISOString(),
                deviceID: deviceID
            });
            await this.kv.put(voteKey, voteData);

            voteCount += 1;
            await this.kv.put(countKey, voteCount.toString());

            return {
                voted: true,
                voteCount: voteCount
            };
        }
    }

    /**
     * Get vote count for an issue
     */
    async getVoteCount(issueNumber) {
        const countKey = this.getVoteCountKey(issueNumber);
        const count = await this.kv.get(countKey);
        return parseInt(count || '0', 10);
    }

    /**
     * Initialize vote count from GitHub reactions (one-time migration)
     * Call this when first fetching issues from GitHub
     */
    async initializeVoteCount(issueNumber, githubReactionCount) {
        const countKey = this.getVoteCountKey(issueNumber);
        const existingCount = await this.kv.get(countKey);

        // Only initialize if not already set
        if (existingCount === null) {
            await this.kv.put(countKey, githubReactionCount.toString());
        }
    }

    /**
     * Get voting status for multiple issues for a specific device
     * Returns map of issueNumber -> hasVoted
     */
    async getBatchVoteStatus(issueNumbers, deviceID) {
        const results = {};

        // Fetch all vote keys in parallel
        const promises = issueNumbers.map(async (issueNumber) => {
            const hasVoted = await this.hasVoted(issueNumber, deviceID);
            results[issueNumber] = hasVoted;
        });

        await Promise.all(promises);
        return results;
    }

    /**
     * Get vote counts for multiple issues
     * Returns map of issueNumber -> voteCount
     */
    async getBatchVoteCounts(issueNumbers) {
        const results = {};

        const promises = issueNumbers.map(async (issueNumber) => {
            const count = await this.getVoteCount(issueNumber);
            results[issueNumber] = count;
        });

        await Promise.all(promises);
        return results;
    }

    /**
     * Delete all votes for an issue (cleanup when issue is deleted)
     */
    async deleteAllVotesForIssue(issueNumber) {
        const countKey = this.getVoteCountKey(issueNumber);
        await this.kv.delete(countKey);

        // Note: We can't easily delete all vote:{issueNumber}:* keys
        // without listing them, but they'll expire naturally or can be
        // cleaned up with a maintenance script
    }
}
