/**
 * The worker's GitHub credentials can read every issue in the repo, including
 * private ones. Clients may only reach issues labelled `user-feedback`.
 */

export const FEEDBACK_LABEL = 'user-feedback';

export function isFeedbackItem(issue) {
	return issue.labels.some((l) => l.name === FEEDBACK_LABEL);
}

/**
 * @returns the issue, or null when it doesn't exist or isn't a feedback item
 *          (callers answer both the same way, so numbers can't be probed)
 */
export async function loadFeedbackItem(github, cache, app, issueNumber) {
	const cacheKey = `issue_${app.prefix}${issueNumber}`;
	let issue = await cache.get(cacheKey);
	if (!issue) {
		try {
			issue = await github.getIssue(issueNumber);
		} catch (e) {
			if (/^GitHub API error: (404|410)\b/.test(e.message)) return null;
			throw e;
		}
		// Cache for 2 minutes
		await cache.set(cacheKey, issue, 120);
	}
	return isFeedbackItem(issue) ? issue : null;
}
