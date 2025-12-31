/**
 * Simple Router (for future expansion)
 * Currently using inline routing in index.js
 */

export class Router {
	constructor() {
		this.routes = new Map();
	}

	/**
	 * Add route
	 */
	add(method, path, handler) {
		const key = `${method}:${path}`;
		this.routes.set(key, handler);
	}

	/**
	 * Handle request
	 */
	async handle(request) {
		const url = new URL(request.url);
		const key = `${request.method}:${url.pathname}`;

		const handler = this.routes.get(key);
		if (handler) {
			return handler(request);
		}

		return new Response('Not found', { status: 404 });
	}
}
