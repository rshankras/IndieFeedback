/**
 * Rate Limiter
 * Prevents abuse by limiting requests per device
 */

export class RateLimiter {
	constructor(kvNamespace, maxRequestsPerHour = 30) {
		this.kv = kvNamespace;
		this.maxRequests = maxRequestsPerHour;
		this.windowMs = 60 * 60 * 1000; // 1 hour in milliseconds
	}

	/**
	 * Check if device is within rate limit
	 */
	async checkLimit(deviceID) {
		if (!this.kv) {
			// If KV not configured, allow all requests
			return { allowed: true };
		}

		const key = `ratelimit:${deviceID}`;
		const now = Date.now();

		try {
			// Get existing rate limit data
			const data = await this.kv.get(key, { type: 'json' });

			if (!data) {
				// First request from this device
				await this.kv.put(
					key,
					JSON.stringify({
						count: 1,
						resetAt: now + this.windowMs,
					}),
					{ expirationTtl: Math.ceil(this.windowMs / 1000) }
				);
				return { allowed: true, remaining: this.maxRequests - 1 };
			}

			// Check if window has expired
			if (now > data.resetAt) {
				// Reset counter
				await this.kv.put(
					key,
					JSON.stringify({
						count: 1,
						resetAt: now + this.windowMs,
					}),
					{ expirationTtl: Math.ceil(this.windowMs / 1000) }
				);
				return { allowed: true, remaining: this.maxRequests - 1 };
			}

			// Check if limit exceeded
			if (data.count >= this.maxRequests) {
				const retryAfter = Math.ceil((data.resetAt - now) / 1000);
				return {
					allowed: false,
					retryAfter,
					resetAt: data.resetAt,
				};
			}

			// Increment counter
			await this.kv.put(
				key,
				JSON.stringify({
					count: data.count + 1,
					resetAt: data.resetAt,
				}),
				{ expirationTtl: Math.ceil((data.resetAt - now) / 1000) }
			);

			return {
				allowed: true,
				remaining: this.maxRequests - data.count - 1,
			};
		} catch (error) {
			console.error('Rate limiter error:', error);
			// On error, allow the request (fail open)
			return { allowed: true };
		}
	}

	/**
	 * Reset rate limit for a device (admin function)
	 */
	async resetLimit(deviceID) {
		if (!this.kv) return;
		const key = `ratelimit:${deviceID}`;
		await this.kv.delete(key);
	}
}
