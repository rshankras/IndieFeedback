/**
 * Reports (App Store guideline 1.2): a user flags a post or comment as
 * objectionable. The issue gets the `reported` label and is assigned to the
 * repo owner, so GitHub notifies them. Other users still see the post until
 * the developer acts; the app hides it for the person who reported it.
 */

export const REPORTED_LABEL = 'reported';

/**
 * @returns false when the issue is not a feedback item (only `user-feedback`
 *          issues can be reported, so the route can't label other issues)
 */
export async function reportIssue(github, issueNumber, assignee) {
	const issue = await github.getIssue(issueNumber);
	if (!issue.labels.some((l) => l.name === 'user-feedback')) {
		return false;
	}

	await github.addLabels(issueNumber, [REPORTED_LABEL]);

	// Assignment only adds the notification; the label is the record.
	// It fails when the owner can't be assigned (an organisation login).
	if (assignee) {
		try {
			await github.addAssignees(issueNumber, [assignee]);
		} catch (e) {
			console.error(`Could not assign report on #${issueNumber}: ${e.message}`);
		}
	}
	return true;
}
