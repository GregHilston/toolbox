/** Hooks the real-pi suite (tests/test_pi_fence.py) can't reach over rpc. */
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, writeFileSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";

import otariGate, { fileProblem, privateReason, repoSlug, tooBroad } from "../extensions-available/otari-gate/index.ts";

const config = { publicRepos: ["mozilla/blurts-server"], connectorsApproved: false };
const slack = [{ message: { role: "toolResult", toolName: "mcp", content: "x" } }];

function repo(): string {
	const dir = mkdtempSync(join(tmpdir(), "gate-"));
	execFileSync("git", ["init", "-q", dir]);
	execFileSync("git", ["-C", dir, "remote", "add", "origin", "git@github.com:mozilla/blurts-server.git"]);
	return dir;
}

function hooks(entries: unknown[], provider: string, cwd: string, extra = {}) {
	const agent = mkdtempSync(join(tmpdir(), "agent-"));
	writeFileSync(join(agent, "otari-gate.json"), JSON.stringify({ ...config, ...extra }));
	process.env.PI_CODING_AGENT_DIR = agent;
	const on: Record<string, (event: unknown, ctx: unknown) => any> = {};
	otariGate({ on: (name: string, handler: any) => (on[name] = handler) });
	const ctx = {
		cwd,
		model: { provider },
		abort() {},
		ui: { notify() {} },
		sessionManager: { getEntries: () => entries, getHeader: () => ({ cwd }) },
	};
	return (name: string, event: unknown = {}) => on[name](event, ctx);
}

test("a private chat can't be summarized by Otari", () => {
	const cwd = repo();
	for (const event of ["session_before_compact", "session_before_tree"]) {
		assert.deepEqual(hooks(slack, "otari", cwd)(event), { cancel: true }, event);
		assert.equal(hooks(slack, "omlx", cwd)(event), undefined, `${event} on a local model`);
		assert.equal(hooks([], "otari", cwd)(event), undefined, `${event} in a public chat`);
	}
});

test("a request that skips the context hook is emptied", () => {
	const send = hooks(slack, "otari", repo());
	const payload = send("before_provider_request", { payload: { model: "m", messages: ["secret"], tools: ["t"] } });
	assert.deepEqual(payload.messages, []);
	assert.equal(payload.tools, undefined);
});

test("only real GitHub remotes name a repo", () => {
	for (const url of ["git@github.com:Mozilla/fxa.git", "https://github.com/mozilla/fxa", "ssh://git@github.com/mozilla/fxa.git"]) {
		assert.equal(repoSlug(url), "mozilla/fxa", url);
	}
	for (const url of ["https://evil.example/mozilla/fxa", "https://github.com.evil.example/mozilla/fxa", "/tmp/mozilla/fxa", ""]) {
		assert.equal(repoSlug(url), undefined, url);
	}
});

test("files outside the repo, in .git or named like secrets are refused", () => {
	const cwd = repo();
	for (const path of ["../x", "~/x", "/etc/hosts", ".env", "a/.ENV.local", "secrets/x", ".git/config", "id_rsa", "@.env"]) {
		assert.ok(fileProblem(path, cwd), path);
	}
	for (const path of ["README.md", "src/new/file.ts", ".env.example", "src/environment.ts"]) {
		assert.equal(fileProblem(path, cwd), undefined, path);
	}
});

test("a public folder is readable from any repo, by read alone", () => {
	const [cwd, skills] = [repo(), mkdtempSync(join(tmpdir(), "skills-"))];
	writeFileSync(join(skills, "SKILL.md"), "x");
	assert.equal(fileProblem(join(skills, "SKILL.md"), cwd, [skills]), undefined);
	assert.ok(fileProblem(join(skills, "SKILL.md"), cwd));
	assert.ok(fileProblem(join(skills, ".env"), cwd, [skills]));
	const call = hooks([], "otari", cwd, { publicFolders: [skills] });
	assert.equal(call("tool_call", { toolName: "read", input: { path: join(skills, "SKILL.md") } }), undefined);
	assert.equal(call("tool_call", { toolName: "write", input: { path: join(skills, "SKILL.md") } }).block, true);
});

test("file tools stay out of the home folder, on any model", () => {
	for (const cwd of [homedir(), join(homedir(), "Git"), "/", dirname(homedir())]) {
		assert.ok(tooBroad(cwd), cwd);
		const call = hooks([], "omlx", cwd);
		assert.equal(call("tool_call", { toolName: "write", input: { path: "x" } }).block, true, cwd);
	}
	assert.equal(tooBroad(join(homedir(), "Git", "fxa")), false);
	assert.equal(tooBroad(repo()), false);
});

test("a refused tool call does not make a chat private", () => {
	const refused = { role: "toolResult", toolName: "mcp", isError: true, content: "Otari models can't use mcp here." };
	assert.equal(privateReason([{ message: refused }], repo(), config), undefined);
	assert.ok(privateReason([{ message: { ...refused, content: "Slack said: secret" } }], repo(), config));
});
