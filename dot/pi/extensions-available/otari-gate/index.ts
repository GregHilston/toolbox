/**
 * Otari sees public code only.
 *
 * Local models may use everything. Rationale: dot/pi/CLAUDE.md.
 */
import { execFileSync } from "node:child_process";
import { readFileSync, realpathSync } from "node:fs";
import { homedir } from "node:os";
import { basename, dirname, join, resolve, sep } from "node:path";

export interface GateConfig {
	publicRepos: string[];
	/** Readable from any repo, such as public skills. */
	publicFolders?: string[];
	connectorsApproved: boolean;
}

type Message = { role?: string; toolName?: string; toolCallId?: string; isError?: boolean; content?: unknown };
type Entry = { message?: Message };

const FILE_TOOLS = new Set(["read", "edit", "write"]);
const CORE_TOOLS = new Set([...FILE_TOOLS, "bash"]);
const CONNECTOR = /^mcp(_|$)/;
const REFUSED = "Otari models can't use ";
// T3 pastes these when an agent changes.
const HANDOFF = /^(Context handoff \(|Imported conversation history from before)/m;
const SECRET =
	/^(\.env(\..+)?|\.envrc|.*\.(pem|key|p12|pfx|jks|keystore|tfvars)|.*\.tfstate.*|id_(rsa|ed25519|ecdsa).*|\.netrc|\.npmrc|\.pypirc|\.git-credentials|credentials.*\.json|.*service-account.*\.json|kubeconfig.*)$/i;
const NOT_SECRET = /\.(example|sample|template|dist|pub)$/i;

export function loadConfig(path: string): GateConfig {
	try {
		const raw = JSON.parse(readFileSync(path, "utf8"));
		return {
			publicRepos: Array.isArray(raw.publicRepos) ? raw.publicRepos.map((r: string) => r.toLowerCase()) : [],
			publicFolders: Array.isArray(raw.publicFolders) ? raw.publicFolders.map(String) : [],
			connectorsApproved: raw.connectorsApproved === true,
		};
	} catch {
		// No config: Otari gets nothing.
		return { publicRepos: [], connectorsApproved: false };
	}
}

/** `owner/name` from any GitHub remote URL. */
export function repoSlug(url: string): string | undefined {
	return url.trim().match(/^(?:https:\/\/github\.com\/|(?:ssh:\/\/)?git@github\.com[:/])([^/]+\/[^/]+?)(?:\.git)?\/?$/i)?.[1]?.toLowerCase();
}

function originSlug(cwd: string): string | undefined {
	try {
		const url = execFileSync("git", ["-C", cwd, "config", "--get", "remote.origin.url"], {
			encoding: "utf8",
			timeout: 5000,
			stdio: ["ignore", "pipe", "ignore"],
		});
		return repoSlug(url);
	} catch {
		return undefined;
	}
}

/** Resolves links even when the file is new. */
function realPath(path: string): string {
	try {
		return realpathSync(path);
	} catch {
		const parent = dirname(path);
		return parent === path ? path : join(realPath(parent), basename(path));
	}
}

/** Why a file is off limits, if it is. */
export function fileProblem(path: string, cwd: string, folders: string[] = []): string | undefined {
	const clean = path.replace(/^@/, "").replace(/^~(?=$|\/)/, homedir());
	const real = realPath(resolve(cwd, clean));
	const roots = [cwd, ...folders.map((f) => f.replace(/^~(?=\/)/, homedir()))].map(realPath);
	const root = roots.find((r) => real === r || real.startsWith(r + sep));
	if (root === undefined) return "it is outside this repo";
	const parts = real.slice(root.length).split(sep);
	if (parts.includes("secrets")) return "it is in a secrets folder";
	if (parts.includes(".git")) return "it belongs to git";
	for (const name of [basename(clean), basename(real)]) {
		if (SECRET.test(name) && !NOT_SECRET.test(name)) return "it may hold secrets";
	}
	return undefined;
}

/** The home folder, ~/Git, or anything above them. */
export const tooBroad = (cwd: string) => `${join(homedir(), "Git")}${sep}`.startsWith(realPath(cwd).replace(/\/$/, "") + sep);

const textOf = (content: unknown): string =>
	typeof content === "string"
		? content
		: Array.isArray(content)
			? content.map((c) => (c?.type === "text" ? c.text : "")).join("\n")
			: "";

/** What made this chat private, if anything. */
export function privateReason(entries: Entry[], cwd: string, config: GateConfig): string | undefined {
	const paths = new Map<string, unknown>();
	for (const { message } of entries) {
		if (!message) continue;
		if (message.role === "user" && HANDOFF.test(textOf(message.content))) {
			return "it was moved here from another agent";
		}
		if (message.role === "assistant" && Array.isArray(message.content)) {
			for (const c of message.content) if (c?.type === "toolCall") paths.set(c.id, c.arguments?.path);
		}
		if (message.role !== "toolResult") continue;
		const name = String(message.toolName);
		if (config.connectorsApproved && CONNECTOR.test(name)) continue;
		if (!CORE_TOOLS.has(name)) {
			// A refused call showed the model nothing.
			if (message.isError && textOf(message.content).startsWith(REFUSED)) continue;
			return `it used the ${name} tool`;
		}
		const path = paths.get(message.toolCallId ?? "");
		if (FILE_TOOLS.has(name) && !message.isError && typeof path === "string" && fileProblem(path, cwd, config.publicFolders)) {
			return "it opened a private file";
		}
	}
	return undefined;
}

export default function otariGate(pi: any) {
	const agentDir = process.env.PI_CODING_AGENT_DIR ?? join(homedir(), ".pi", "agent");
	const config = loadConfig(join(agentDir, "otari-gate.json"));
	const slugs = new Map<string, string | undefined>();
	let lastNotice = "";

	const isPublic = (cwd: string) => {
		if (!slugs.has(cwd)) slugs.set(cwd, originSlug(cwd));
		const slug = slugs.get(cwd);
		return slug !== undefined && config.publicRepos.includes(slug);
	};
	const refusal = (ctx: any, extra: Entry[] = []): string | undefined => {
		if (ctx.model?.provider !== "otari") return undefined;
		const started = ctx.sessionManager.getHeader?.()?.cwd ?? ctx.cwd;
		if (!isPublic(ctx.cwd) || !isPublic(started)) return "Otari is only for listed public repos. Pick a local model.";
		const why = privateReason([...ctx.sessionManager.getEntries(), ...extra], ctx.cwd, config);
		return why && `This chat is private: ${why}. Start a new chat for Otari.`;
	};
	const notify = (ctx: any, text: string) => {
		if (text !== lastNotice) ctx.ui.notify(text, "error");
		lastNotice = text;
	};

	pi.on("model_select", (_event: unknown, ctx: any) => {
		lastNotice = "";
		const why = refusal(ctx);
		if (why) notify(ctx, why);
	});

	// Throwing here would not stop the request.
	pi.on("context", (event: any, ctx: any) => {
		const why = refusal(ctx, event.messages.map((message: Message) => ({ message })));
		if (!why) return undefined;
		notify(ctx, why);
		ctx.abort();
		return { messages: [] };
	});

	// Summaries and add-ons skip the context event.
	pi.on("before_provider_request", (event: any, ctx: any) => {
		const why = refusal(ctx);
		if (!why) return undefined;
		notify(ctx, why);
		ctx.abort();
		return { model: event.payload?.model, stream: event.payload?.stream, messages: [] };
	});

	// These summaries call the model directly.
	const cancel = (_event: unknown, ctx: any) => (refusal(ctx) ? { cancel: true } : undefined);
	pi.on("session_before_compact", cancel);
	pi.on("session_before_tree", cancel);

	pi.on("tool_call", (event: any, ctx: any) => {
		// bin/pi-sandboxed-shell refuses the same folders.
		if (FILE_TOOLS.has(event.toolName) && tooBroad(ctx.cwd)) {
			return { block: true, reason: "This folder holds too much. Ask the user to open one project." };
		}
		if (ctx.model?.provider !== "otari") return undefined;
		const name = String(event.toolName);
		if (config.connectorsApproved && CONNECTOR.test(name)) return undefined;
		if (!CORE_TOOLS.has(name)) {
			return { block: true, reason: `${REFUSED}${name} here. Tell the user to use a local model.` };
		}
		const folders = name === "read" ? config.publicFolders : [];
		const problem = FILE_TOOLS.has(name) && fileProblem(String(event.input?.path ?? ""), ctx.cwd, folders);
		return problem ? { block: true, reason: `Blocked: ${problem}. Carry on without it.` } : undefined;
	});
}
