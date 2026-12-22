/**
 * Says why a machine picked in /model can't answer, and falls back to one
 * when the litellm gateway on dungeon is down.
 * Subagents switch too: a worker on a dead gateway would only fail.
 * PI_FALLBACK_PROBE_URL forces the gateway probe target, for tests.
 */

import type { ExtensionAPI, ExtensionContext } from "@mariozechner/pi-coding-agent";

const GATEWAY_PROVIDER = "litellm";
const MACHINES = ["moria", "bree", "dungeon"];
// Strata: text only, minutes to first token.
const NEVER_AUTOMATIC = "qwen3.8-flash-next-iq3_s";
const PROBE_MS = 2000;

type Model = NonNullable<ExtensionContext["model"]>;
export type Health = "up" | "loading" | "off" | "failing" | "unreachable";

/** Any non-5xx response means up; Caddy answers 502 for a dead LiteLLM. */
export async function reachable(url: string, timeoutMs = PROBE_MS): Promise<boolean> {
	try {
		const res = await fetch(url, { signal: AbortSignal.timeout(timeoutMs) });
		return res.status < 500;
	} catch {
		return false;
	}
}

/** A second try keeps a cold tailnet connect from flipping the model. */
export async function probeTwice(
	url: string,
	probe: (url: string) => Promise<boolean> = reachable,
): Promise<boolean> {
	return (await probe(url)) || (await probe(url));
}

/** Loads no model. */
export async function machineHealth(baseUrl: string, timeoutMs = PROBE_MS, retries = 1): Promise<Health> {
	try {
		const res = await fetch(baseUrl.replace(/\/v1\/?$/, "/health"), { signal: AbortSignal.timeout(timeoutMs) });
		if (res.ok) return "up";
		return res.status === 503 ? "loading" : "failing";
	} catch (e) {
		if ((e as { cause?: { code?: string } }).cause?.code === "ECONNREFUSED") return "off";
		return retries > 0 ? machineHealth(baseUrl, timeoutMs, retries - 1) : "unreachable";
	}
}

export function describe(machine: string, baseUrl: string, health: Health): string {
	if (health === "loading") return `${machine} is loading its model; try again shortly`;
	if (health === "failing") return `${machine}'s model server is answering with errors`;
	if (health === "unreachable") return `${machine} is not answering (asleep, off or off the tailnet)`;
	if (machine !== "bree") return `${machine}'s model server is not running`;
	const command = baseUrl.includes("127.0.0.1") ? "llm on" : "ssh bree llm on";
	return `bree's LLM is off; run \`${command}\` (this also ends a factory hold)`;
}

export function candidates<M extends { provider: string; id: string }>(scoped: readonly { model: M }[]): M[] {
	return scoped.map((s) => s.model).filter((m) => MACHINES.includes(m.provider) && m.id !== NEVER_AUTOMATIC);
}

const CONNECTION_ERROR = /\b5\d\d\b|ECONNREFUSED|ENOTFOUND|EAI_AGAIN|fetch failed|connection|network|timed? ?out|socket|getaddrinfo|terminated|stream ended/i;

/** 4xx (auth, context, oMLX guards) is the request's fault, not the server's. */
export function looksLikeOutage(errorMessage: string | undefined): boolean {
	if (!errorMessage) return false;
	if (/\b4\d\d\b/.test(errorMessage) && !/\b5\d\d\b/.test(errorMessage)) return false;
	return CONNECTION_ERROR.test(errorMessage);
}

function same(a: Model | undefined, b: Model | undefined): boolean {
	return a?.provider === b?.provider && a?.id === b?.id;
}

export default function gatewayFallbackExtension(pi: ExtensionAPI): void {
	let falling = false;
	let lastNotice: string | undefined;

	// pi's retries fail alike: say it once.
	function notify(message: string, ctx: ExtensionContext): void {
		if (message === lastNotice) return;
		lastNotice = message;
		ctx.ui.notify(message, "warning");
		// headless modes drop notify()
		if (ctx.mode !== "tui") console.error(message);
	}

	/** Why this machine can't take a turn, or undefined when it can. */
	async function problem(model: Model, ctx: ExtensionContext): Promise<string | undefined> {
		// Key first: without one, `llm on` won't help.
		const auth = await ctx.modelRegistry.getApiKeyAndHeaders(model);
		if (!auth.ok || !auth.apiKey) return `no API key for ${model.provider}; run \`just secrets\` in toolbox's nixos/`;
		const health = await machineHealth(model.baseUrl);
		return health === "up" ? undefined : describe(model.provider, model.baseUrl, health);
	}

	async function fallBack(ctx: ExtensionContext): Promise<void> {
		const failed = ctx.model;
		const gatewayUrl = process.env.PI_FALLBACK_PROBE_URL ?? ctx.model?.baseUrl;
		if (!gatewayUrl || (await probeTwice(gatewayUrl))) return;
		const skipped: string[] = [];
		for (const model of candidates(ctx.scopedModels)) {
			const why = await problem(model, ctx);
			// Greg may pick one while we probe.
			if (!same(ctx.model, failed)) return;
			if (why) {
				skipped.push(why);
				continue;
			}
			falling = true;
			const switched = await pi.setModel(model).finally(() => (falling = false));
			if (!switched) {
				skipped.push(`pi refused ${model.provider}`);
				continue;
			}
			notify([`gateway on dungeon unreachable; switched to ${model.name}`, ...skipped].join(". "), ctx);
			return;
		}
		if (!same(ctx.model, failed)) return;
		notify(["gateway on dungeon unreachable and no machine can take over; pick with /model", ...skipped].join(". "), ctx);
	}

	async function check(model: Model | undefined, ctx: ExtensionContext): Promise<void> {
		if (!model || !MACHINES.includes(model.provider)) return;
		const why = await problem(model, ctx);
		if (why && same(ctx.model, model)) notify(why, ctx);
	}

	pi.on("session_start", async (_event, ctx) => {
		if (ctx.model?.provider === GATEWAY_PROVIDER) await fallBack(ctx);
		else await check(ctx.model, ctx);
	});

	pi.on("model_select", async (event, ctx) => {
		if (falling) return;
		lastNotice = undefined;
		await check(event.model, ctx);
	});

	pi.on("message_end", async (event, ctx) => {
		const m = event.message as { role?: string; provider?: string; model?: string; stopReason?: string; errorMessage?: string };
		if (m.role !== "assistant") return;
		if (m.stopReason !== "error") {
			lastNotice = undefined;
			return;
		}
		// The model may have changed since this turn began.
		if (m.provider !== ctx.model?.provider || m.model !== ctx.model?.id || !looksLikeOutage(m.errorMessage)) return;
		if (m.provider === GATEWAY_PROVIDER) await fallBack(ctx);
		else await check(ctx.model, ctx);
	});
}
