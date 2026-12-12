import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import { execFileSync, spawn } from "node:child_process";
import { fileURLToPath } from "node:url";
import {
  buildHookOutput,
  isNewerVersion,
  parseSemver,
  refreshCache,
  resolveCachePath,
  shouldRefresh
} from "../hooks/check-update.mjs";

const PLUGIN_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const SCRIPT_PATH = path.join(PLUGIN_ROOT, "hooks", "check-update.mjs");

test("semver parsing and pre-release precedence", () => {
  assert.equal(parseSemver("v1.6.1")?.canonical, "1.6.1");
  assert.equal(parseSemver("1.6.0-rc.1+build.9")?.canonical, "1.6.0-rc.1");
  assert.equal(parseSemver("v1.6.1-`rm -rf`"), null);
  assert.equal(parseSemver("invalid"), null);

  assert.equal(isNewerVersion("v1.7.0", "1.6.1"), true);
  assert.equal(isNewerVersion("1.6.1", "1.6.1-rc.1"), true);
  assert.equal(isNewerVersion("1.6.1-rc.10", "1.6.1-rc.2"), true);
  assert.equal(isNewerVersion("1.6.1-rc.1", "1.6.1"), false);
  assert.equal(isNewerVersion("1.6.1", "1.6.1"), false);
  assert.equal(isNewerVersion("1.5.0", "1.6.1"), false);
});

test("buildHookOutput emits strict SessionStart protojson without metadata.user_markdown", () => {
  const empty = buildHookOutput({
    currentVersion: "1.6.1",
    latestVersion: "v1.6.1"
  });
  assert.deepEqual(empty, {});

  const notice = buildHookOutput({
    currentVersion: "1.6.1",
    latestVersion: "v1.7.0",
    repo: "Ss1024sS/agy-codex-executor"
  });
  assert.deepEqual(Object.keys(notice), ["injectSteps"]);
  assert.equal(notice.injectSteps.length, 1);
  const sys = notice.injectSteps[0].systemMessage;
  assert.deepEqual(Object.keys(sys), ["systemMessage"]);
  assert.match(sys.systemMessage, /v1\.7\.0/);
  assert.match(
    sys.systemMessage,
    /https:\/\/github\.com\/Ss1024sS\/agy-codex-executor\/releases\/tag\/v1\.7\.0/
  );
});

test("resolveCachePath stays outside plugin repo even for relative overrides", () => {
  const rel = resolveCachePath({ PLUGIN_DATA: "/tmp/custom-data", CODEX_EXECUTOR_UPDATE_CACHE: "cache.json" });
  assert.equal(rel, "/tmp/custom-data/cache.json");
  const abs = resolveCachePath({ CODEX_EXECUTOR_UPDATE_CACHE: "/tmp/abs-cache.json" });
  assert.equal(abs, "/tmp/abs-cache.json");
});

test("refreshCache parses GitHub Releases 302 redirect and falls back to raw plugin.json", async () => {
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "codex-exec-test-"));
  const cachePath = path.join(tmpDir, "update-check.json");

  let redirectCalls = 0;
  const mockReleaseRedirect = async (url, opts) => {
    redirectCalls += 1;
    assert.equal(opts.method, "HEAD");
    assert.equal(opts.redirect, "manual");
    assert.match(url, /github\.com\/Ss1024sS\/agy-codex-executor\/releases\/latest$/);
    return {
      status: 302,
      headers: new Headers({
        location: "https://github.com/Ss1024sS/agy-codex-executor/releases/tag/v1.8.0"
      })
    };
  };
  const res1 = await refreshCache({
    pluginDir: PLUGIN_ROOT,
    cachePath,
    fetchImpl: mockReleaseRedirect,
    now: 1000
  });
  assert.equal(redirectCalls, 1);
  assert.equal(res1.latestVersion, "v1.8.0");
  assert.equal(shouldRefresh(res1, 1500, 1000), false);
  assert.equal(shouldRefresh(res1, 2500, 1000), true);

  let fallbackCalls = 0;
  const mockRawFallback = async (url) => {
    fallbackCalls += 1;
    if (url.includes("/releases/latest")) return { status: 404, headers: new Headers() };
    return {
      ok: true,
      status: 200,
      json: async () => ({ version: "1.9.0" })
    };
  };
  const res2 = await refreshCache({
    pluginDir: PLUGIN_ROOT,
    cachePath,
    fetchImpl: mockRawFallback,
    now: 2000
  });
  assert.equal(fallbackCalls, 2);
  assert.equal(res2.latestVersion, "v1.9.0");
  fs.rmSync(tmpDir, { recursive: true, force: true });
});

test("CLI handles cached notice, disable flag, symlinks, and EPIPE cleanly", async () => {
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "codex-exec-cli-"));
  const cachePath = path.join(tmpDir, "update-check.json");
  fs.writeFileSync(cachePath, JSON.stringify({ checkedAt: Date.now(), latestVersion: "v9.9.9" }));

  const out1 = execFileSync(process.execPath, [SCRIPT_PATH], {
    env: { ...process.env, PLUGIN_ROOT, CODEX_EXECUTOR_UPDATE_CACHE: cachePath },
    encoding: "utf8"
  });
  const parsed1 = JSON.parse(out1);
  assert.equal(parsed1.injectSteps.length, 1);
  assert.match(parsed1.injectSteps[0].systemMessage.systemMessage, /v9\.9\.9/);

  // Symlink invocation must still produce valid stdout
  const linkPath = path.join(tmpDir, "linked-check.mjs");
  fs.symlinkSync(SCRIPT_PATH, linkPath);
  const outLink = execFileSync(process.execPath, [linkPath], {
    env: {
      ...process.env,
      PLUGIN_ROOT,
      CODEX_EXECUTOR_UPDATE_CACHE: cachePath,
      CODEX_EXECUTOR_DISABLE_UPDATE_CHECK: "1"
    },
    encoding: "utf8"
  });
  assert.deepEqual(JSON.parse(outLink), {});

  // Closed stdout must not crash with EPIPE exit code 1
  const code = await new Promise((resolve) => {
    const child = spawn(process.execPath, [SCRIPT_PATH], {
      env: { ...process.env, PLUGIN_ROOT, CODEX_EXECUTOR_DISABLE_UPDATE_CHECK: "1" },
      stdio: ["ignore", "pipe", "pipe"]
    });
    child.stdout.destroy();
    child.on("close", resolve);
  });
  assert.equal(code, 0);
  fs.rmSync(tmpDir, { recursive: true, force: true });
});
