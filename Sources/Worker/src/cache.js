/**
 * Cache Manager
 * Handles caching of GitHub API responses to reduce API calls
 */

export class CacheManager {
	constructor(kvNamespace) {
		this.kv = kvNamespace;
	}

	/**
	 * Get cached data
	 */
	async get(key) {
		if (!this.kv) return null;

		try {
			const data = await this.kv.get(`cache:${key}`, { type: 'json' });
			return data;
		} catch (error) {
			console.error('Cache get error:', error);
			return null;
		}
	}

	/**
	 * Set cached data with TTL
	 */
	async set(key, value, ttlSeconds = 300) {
		if (!this.kv) return;

		try {
			await this.kv.put(`cache:${key}`, JSON.stringify(value), {
				expirationTtl: ttlSeconds,
			});
		} catch (error) {
			console.error('Cache set error:', error);
		}
	}

	/**
	 * Delete cached data
	 */
	async delete(key) {
		if (!this.kv) return;

		try {
			await this.kv.delete(`cache:${key}`);
		} catch (error) {
			console.error('Cache delete error:', error);
		}
	}

	/**
	 * Clear all cache (for testing/admin)
	 */
	async clear() {
		if (!this.kv) return;

		try {
			// List all cache keys
			const list = await this.kv.list({ prefix: 'cache:' });

			// Delete all
			await Promise.all(list.keys.map((key) => this.kv.delete(key.name)));
		} catch (error) {
			console.error('Cache clear error:', error);
		}
	}
}
