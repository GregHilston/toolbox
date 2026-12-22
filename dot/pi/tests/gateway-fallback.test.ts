/**
 * What matters here: a live gateway changes nothing, a dead one moves to the
 * first machine that is up and has a key, a machine that can't answer says why,
 * and a machine picked by hand is never swapped for another.
 */

import assert from "node:assert/strict";
import { createServer } from "node:http";
import { after, test } from "node:test";

import gatewayFallback, {
	candidates,
	describe,
	looksLikeOutage,
	machineHealth,
	probeTwice,
	reachable,
} from "../.pi/agent/extensions/gateway-fallback.ts";

const closers: (() => void)[] = [];
after(() => closers.forEach((close) => close()));

/** A server answering every path with `status`, or never when 0. */
async function serve(status: number): Promise<string> {
	const server = createServer((_q, r) => status && r.writeHead(status).end());
	await new Promise<void>((ok) => server.listen(0, "127.0.0.1", ok));
	closers.push(() => (server.closeAllConnections(), server.close()));
	return `http://127.0.0.1:${(server.address() as { port: number }).port}/v1`;
}

async function closedPort(): Promise<string> {
	const url = await serve(200);
	closers.pop()?.();
	return url;
}

type M = { provider: string; id: string; name: string; baseUrl: string };
const model = (provider: string, baseUrl: string, id = "m"): M => ({ provider, id, name: `${provider}: ${id}`, baseUrl });

/** Loads the extension against a fake pi whose setModel emits like the real one. */
function harness(current: M, scoped: M[], opts: { noKey?: string[]; refuse?: string[] } = {}) {
	const handlers: Record<string, (event: unknown, ctx: unknown) => Promise<void>> = {};
	const notices: string[] = [];
	const ctx = {
		model: current,
		mode: "tui",
		scopedModels: scoped.map((m) => ({ model: m })),
		modelRegistry: {
			getApiKeyAndHeaders: async (m: M) =>
				opts.noKey?.includes(m.provider) ? { ok: false, error: "no key" } : { ok: true, apiKey: "k" },
		},
		ui: { notify: (message: string) => notices.push(message) },
	};
	const pick = async (m: M) => {
		ctx.model = m;
		await handlers.model_select({ model: m }, ctx);
	};
	gatewayFallback({
		on: (name: string, fn: (event: unknown, ctx: unknown) => Promise<void>) => (handlers[name] = fn),
		setModel: async (m: M) => {
			if (opts.refuse?.includes(m.provider)) return false;
			await pick(m);
			return true;
		},
	} as never);
	const failTurn = (errorMessage: string) =>
		handlers.message_end(
			{ message: { role: "assistant", provider: ctx.model.provider, model: ctx.model.id, stopReason: "error", errorMessage } },
			ctx,
		);
	return { ctx, notices, pick, failTurn, start: () => handlers.session_start({}, ctx) };
}

test("gateway up: nothing happens", async () => {
	const h = harness(model("litellm", await serve(401)), [model("moria", await serve(200))]);
	await h.start();
	assert.equal(h.ctx.model.provider, "litellm");
	assert.deepEqual(h.notices, []);
});

test("gateway down: first machine up, with one notice naming the skipped", async () => {
	const h = harness(model("litellm", await closedPort()), [
		model("bree", await closedPort()),
		model("moria", await serve(200)),
	]);
	await h.start();
	assert.equal(h.ctx.model.provider, "moria");
	assert.equal(h.notices.length, 1);
	assert.match(h.notices[0], /switched to moria: m\. bree's LLM is off/);
});

test("gateway down: a machine with no key or that pi refuses is skipped", async () => {
	const up = await serve(200);
	const h = harness(
		model("litellm", await closedPort()),
		[model("bree", up), model("moria", up), model("dungeon", up)],
		{ noKey: ["bree"], refuse: ["moria"] },
	);
	await h.start();
	assert.equal(h.ctx.model.provider, "dungeon");
	assert.match(h.notices[0], /no API key for bree/);
	assert.doesNotMatch(h.notices[0], /llm on/);
});

test("gateway down, no machine usable: stays put and points at /model", async () => {
	const h = harness(model("litellm", await closedPort()), [model("bree", await closedPort())]);
	await h.start();
	assert.equal(h.ctx.model.provider, "litellm");
	assert.match(h.notices[0], /no machine can take over; pick with \/model/);
});

test("gateway dies mid-session: switches, and pi's own retry needs no prompt", async () => {
	const h = harness(model("litellm", await closedPort()), [model("moria", await serve(200))]);
	await h.failTurn("fetch failed");
	assert.equal(h.ctx.model.provider, "moria");
	assert.doesNotMatch(h.notices[0], /continue/);
});

test("a picked machine that is off is reported once and never swapped", async () => {
	const h = harness(model("litellm", await serve(200)), [model("moria", await serve(200))]);
	await h.pick(model("bree", await closedPort()));
	await h.failTurn("Connection error.");
	await h.failTurn("Connection error.");
	assert.equal(h.ctx.model.provider, "bree");
	assert.equal(h.notices.length, 1);
	assert.match(h.notices[0], /llm on/);
});

test("other providers are left alone", async () => {
	const h = harness(model("deepseek", await closedPort()), []);
	await h.start();
	await h.failTurn("fetch failed");
	assert.deepEqual(h.notices, []);
});

test("machineHealth tells the five states apart", async () => {
	assert.equal(await machineHealth(await serve(200)), "up");
	assert.equal(await machineHealth(await serve(503)), "loading");
	assert.equal(await machineHealth(await serve(500)), "failing");
	assert.equal(await machineHealth(await closedPort()), "off");
	assert.equal(await machineHealth(await serve(0), 50), "unreachable");
});

test("bree's advice fits the host", () => {
	assert.match(describe("bree", "http://127.0.0.1:8080/v1", "off"), /`llm on`/);
	assert.match(describe("bree", "http://100.1.1.1:8080/v1", "off"), /`ssh bree llm on`/);
	assert.doesNotMatch(describe("bree", "http://127.0.0.1:8080/v1", "unreachable"), /llm on/);
});

test("a pick made while the gateway is being probed stands", async () => {
	const h = harness(model("litellm", await serve(0)), [model("moria", await serve(200))]);
	const failing = h.failTurn("fetch failed");
	await h.pick(model("dungeon", await serve(200)));
	await failing;
	assert.equal(h.ctx.model.provider, "dungeon");
	assert.deepEqual(h.notices, []);
});

test("a machine that is off and has no key asks for the key, not `llm on`", async () => {
	const h = harness(model("bree", await closedPort()), [], { noKey: ["bree"] });
	await h.start();
	assert.match(h.notices[0], /no API key for bree/);
	assert.doesNotMatch(h.notices[0], /llm on/);
});

test("candidates: machines in scope order, never Strata", () => {
	const scoped = [["litellm", "a"], ["moria", "qwen3.8-flash-next-iq3_s"], ["moria", "fast"], ["bree", "q"]];
	const got = candidates(scoped.map(([p, id]) => ({ model: model(p, "", id) })));
	assert.deepEqual(got.map((m) => m.id), ["fast", "q"]);
});

test("probeTwice retries only after a failure", async () => {
	let calls = 0;
	assert.equal(await probeTwice("u", async () => (calls++, true)), true);
	assert.equal(calls, 1);
	calls = 0;
	assert.equal(await probeTwice("u", async () => (calls++, false)), false);
	assert.equal(calls, 2);
});

test("reachable: 4xx is up, 5xx and a closed port are down", async () => {
	assert.equal(await reachable(await serve(404)), true);
	assert.equal(await reachable(await serve(502)), false);
	assert.equal(await reachable(await closedPort()), false);
});

test("outage errors: connection and 5xx yes, 4xx no", () => {
	for (const e of ["Connection error.", "fetch failed", "502 Bad Gateway", "getaddrinfo ENOTFOUND llm.grehg2.xyz", "Request timed out", "terminated", "Stream ended without finish_reason"]) {
		assert.equal(looksLikeOutage(e), true, e);
	}
	for (const e of ["401 invalid api key", "400 oMLX memory guard: prompt too large", "context length exceeded", undefined]) {
		assert.equal(looksLikeOutage(e), false, String(e));
	}
});
