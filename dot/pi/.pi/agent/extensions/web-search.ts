/**
 * Web search for the model, via DeepSeek Search.
 *
 * Paid API on pi's DeepSeek key; see docs/web-search.md.
 *
 * Token efficiency is the point. We return `n. title\n   url\n   snippet` and
 * nothing else, capped, because this replaced a paid Brave tool that was chosen
 * for exactly that discipline.
 */

import { readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

import type { ExtensionAPI } from "@mariozechner/pi-coding-agent";

const SEARCH_URL = "https://api.deepseek.com/v1/tools/search";
const SECRETS_PATH = join(process.env.TOOLBOX_HOME ?? join(homedir(), "Git", "toolbox"), "nixos", "secrets", ".env");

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

function apiKey(): string | undefined {
	if (process.env.DEEPSEEK_API_KEY) return process.env.DEEPSEEK_API_KEY;
	// PI WEB sessions skip .zshrc, so the env lacks the key.
	try {
		return /^(?:export )?DEEPSEEK_API_KEY=(.+)$/mu.exec(readFileSync(SECRETS_PATH, "utf8"))?.[1]?.replace(/^["']|["']$/gu, "");
	} catch {
		return undefined;
	}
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
		// Search appends a "#<n>" chunk marker.
		const url = (r.url ?? "").replace(/#\d+$/u, "");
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
			"To read a result in full, call web_fetch on its URL.",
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
					type: "integer",
					description: `Maximum results to return. Default ${MAX_RESULTS}, max ${MAX_RESULTS}.`,
				},
			},
			required: ["query"],
		} as never,
		executionMode: "parallel",
		async execute(_toolCallId: string, params: {query: string; count?: number}, signal?: AbortSignal) {
			const key = apiKey();
			if (!key) throw new Error("DEEPSEEK_API_KEY not set on this host");
			const limit = Math.max(1, Math.min(Math.trunc(Number(params.count)) || MAX_RESULTS, MAX_RESULTS));

			const query = params.query.slice(0, 128);

			// Hung requests otherwise block the agent loop.
			const timeout = AbortSignal.timeout(REQUEST_TIMEOUT_MS);
			const abort = signal ? AbortSignal.any([signal, timeout]) : timeout;

			let response: Response;
			try {
				response = await fetch(SEARCH_URL, {
					method: "POST",
					signal: abort,
					headers: {Authorization: `Bearer ${key}`, "Content-Type": "application/json"},
					body: JSON.stringify({query, count: limit}),
				});
			} catch (error) {
				throw new Error(`DeepSeek Search request failed: ${error}`);
			}
			if (!response.ok) {
				const hint = response.status === 402 ? " Top up; check with deepseek-preflight.py." : "";
				throw new Error(`DeepSeek Search returned HTTP ${response.status}: ${(await response.text()).slice(0, 200)}${hint}`);
			}

			const body = (await response.json()) as {results?: SearchResult[]};
			const results = (body.results ?? []).slice(0, limit);
			const text = formatResults(query, results);
			return {
				content: [{type: "text" as const, text}],
				details: {query, count: results.length},
			};
		},
	});
}
