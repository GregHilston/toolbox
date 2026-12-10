/**
 * Web search for the model, via DeepSeek Search.
 *
 * SearXNG's upstream engines CAPTCHA'd our home IP, so it stopped returning
 * results. DeepSeek Search is a paid API on the key pi already uses; see
 * docs/web-search.md.
 *
 * Token efficiency is the point. We return `n. title\n   url\n   snippet` and
 * nothing else, capped, because this replaced a paid Brave tool that was chosen
 * for exactly that discipline.
 */

import type { ExtensionAPI } from "@mariozechner/pi-coding-agent";

const SEARCH_URL = "https://api.deepseek.com/v1/tools/search";

// Enough for the model to judge relevance and decide what to read in full;
// past this, results are near-duplicates and just burn context.
const MAX_RESULTS = 8;
const MAX_SNIPPET_CHARS = 280;
const MAX_OUTPUT_CHARS = 6000;
const REQUEST_TIMEOUT_MS = 15000;

interface SearchResult {
	title?: string;
	url?: string;
	snippet?: string;
}

function compact(text: string): string {
	return text.replace(/\s+/gu, " ").trim();
}

function formatResults(query: string, results: SearchResult[]): string {
	if (results.length === 0) {
		return `No results for "${query}". Try fewer or less specific terms.`;
	}
	const lines = results.map((r, i) => {
		const title = compact(r.title ?? "(untitled)");
		const url = r.url ?? "";
		const snippet = compact(r.snippet ?? "").slice(0, MAX_SNIPPET_CHARS);
		return `${i + 1}. ${title}\n   ${url}${snippet ? `\n   ${snippet}` : ""}`;
	});
	const out = `Results for "${query}":\n\n${lines.join("\n\n")}`;
	if (out.length <= MAX_OUTPUT_CHARS) return out;
	return `${out.slice(0, MAX_OUTPUT_CHARS - 80).trimEnd()}\n\n[truncated; narrow the query]`;
}

export default function webSearchExtension(pi: ExtensionAPI): void {
	pi.registerTool({
		name: "web_search",
		label: "Web Search",
		description:
			"Search the web through DeepSeek Search. Returns ranked title/URL/snippet results. Use for documentation, current facts, error messages, and anything outside the codebase or conversation. Never for weather: run `weather.py` in bash.",
		promptSnippet: "Search the web via DeepSeek Search",
		promptGuidelines: [
			"Use web_search when the answer is not in the codebase, the conversation, or your own knowledge — especially for current facts and library documentation.",
			"Never search for weather or a forecast: run `weather.py` in bash (`--days 7`, `--place \"Town, ST\"`).",
			"Keep queries short and specific. Operators such as site: and quoted phrases work.",
			"To read a result in full, fetch its URL with the bash tool afterwards.",
		],
		// Plain JSON Schema on purpose. TypeBox's Type.Object() produces exactly
		// this at runtime, but `typebox` ships inside pi's own node_modules and is
		// not resolvable from ~/.pi/agent/extensions — importing it would make this
		// file's loadability depend on pi's install layout.
		parameters: {
			type: "object",
			properties: {
				query: {type: "string", description: "Search query. Short and specific (max 128 chars)."},
				count: {
					type: "number",
					description: `Maximum results to return. Default ${MAX_RESULTS}, max ${MAX_RESULTS}.`,
				},
			},
			required: ["query"],
		} as never,
		executionMode: "parallel",
		async execute(_toolCallId: string, params: {query: string; count?: number}, signal?: AbortSignal) {
			const apiKey = process.env.DEEPSEEK_API_KEY;
			if (!apiKey) throw new Error("DEEPSEEK_API_KEY not set on this host");
			const limit = Math.max(1, Math.min(Number(params.count) || MAX_RESULTS, MAX_RESULTS));

			// Without our own timeout a hung request blocks the agent loop.
			const timeout = AbortSignal.timeout(REQUEST_TIMEOUT_MS);
			const abort = signal ? AbortSignal.any([signal, timeout]) : timeout;

			let response: Response;
			try {
				response = await fetch(SEARCH_URL, {
					method: "POST",
					signal: abort,
					headers: {Authorization: `Bearer ${apiKey}`, "Content-Type": "application/json"},
					body: JSON.stringify({query: params.query.slice(0, 128), count: limit}),
				});
			} catch (error) {
				throw new Error(`DeepSeek Search request failed: ${error}`);
			}
			if (!response.ok) {
				throw new Error(`DeepSeek Search returned HTTP ${response.status}: ${(await response.text()).slice(0, 200)}`);
			}

			const body = (await response.json()) as {results?: SearchResult[]};
			const results = (body.results ?? []).slice(0, limit);
			const text = formatResults(params.query, results);
			return {
				content: [{type: "text" as const, text}],
				details: {query: params.query, count: results.length},
			};
		},
	});
}
