#!/usr/bin/env node
// Silent, non-blocking SessionStart update checker for agy-codex-executor.
// Reads cached GitHub Release status in <30ms (never blocks startup on network)
// and refreshes in a detached background child process at most once per 24h.

import { spawn } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const DEFAULT_REPO = "Ss1024sS/agy-codex-executor";
const DEFAULT_TTL_MS = 24 * 60 * 60 * 1000;
const FETCH_TIMEOUT_MS = 5000;
const SEMVER_RE = /^v?(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?(?:\+[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?$/;

function writeStdoutSafe(text) {
  try {
    process.stdout.write(text);
  } catch {
    // Ignore EPIPE / closed pipe errors on exit.
  }
}

process.stdout.on("error", (err) => {
  if (err && err.code === "EPIPE") process.exit(0);
});

export function parseSemver(raw) {
  if (typeof raw !== "string") return null;
  const m = raw.trim().match(SEMVER_RE);
  if (!m) return null;
  const major = Number(m[1]);
  const minor = Number(m[2]);
  const patch = Number(m[3]);
  const prerelease = m[4] ? m[4].split(".") : [];
  const canonical = `${major}.${minor}.${patch}${m[4] ? `-${m[4]}` : ""}`;
  return { major, minor, patch, prerelease, canonical };
}

function comparePrerelease(a, b) {
  if (a.length === 0 && b.length === 0) return 0;
  if (a.length === 0) return 1; // Release > pre-release
  if (b.length === 0) return -1;
  const len = Math.max(a.length, b.length);
  for (let i = 0; i < len; i++) {
    if (i >= a.length) return -1;
    if (i >= b.length) return 1;
    const ai = a[i];
    const bi = b[i];
    if (ai === bi) continue;
    const aNum = /^\d+$/.test(ai);
    const bNum = /^\d+$/.test(bi);
    if (aNum && bNum) return Number(ai) > Number(bi) ? 1 : -1;
    if (aNum !== bNum) return aNum ? -1 : 1; // Numeric < non-numeric per SemVer 2.0.0
    return ai > bi ? 1 : -1;
  }
  return 0;
}

export function compareSemver(candidate, current) {
  const a = parseSemver(candidate);
  const b = parseSemver(current);
  if (!a || !b) return null;
  for (const key of ["major", "minor", "patch"]) {
    if (a[key] !== b[key]) return a[key] > b[key] ? 1 : -1;
  }
  return comparePrerelease(a.prerelease, b.prerelease);
}

export function isNewerVersion(candidate, current) {
  return compareSemver(candidate, current) === 1;
}

export function resolvePluginDir(env = process.env) {
  if (env.PLUGIN_ROOT && fs.existsSync(path.join(env.PLUGIN_ROOT, "plugin.json"))) {
    return env.PLUGIN_ROOT;
  }
  return path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
}

export function resolveCachePath(env = process.env) {
  const defaultBase =
    env.PLUGIN_DATA || path.join(os.homedir(), ".gemini", "cache", "codex-executor");
  const override = env.CODEX_EXECUTOR_UPDATE_CACHE;
  if (override) {
    return path.isAbsolute(override) ? override : path.join(defaultBase, override);
  }
  return path.join(defaultBase, "update-check.json");
}

export function readPluginMeta(pluginDir) {
  const manifestPath = path.join(pluginDir, "plugin.json");
  const raw = JSON.parse(fs.readFileSync(manifestPath, "utf8"));
  const version = typeof raw.version === "string" ? raw.version.trim() : "";
  const repoUrl =
    typeof raw.repository === "string"
      ? raw.repository
      : raw.repository && typeof raw.repository.url === "string"
        ? raw.repository.url
        : "";
  const repoMatch = repoUrl.match(/github\.com\/([A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+)/i);
  const repo = repoMatch ? repoMatch[1].replace(/\.git$/i, "") : DEFAULT_REPO;
  return { version, repo };
}

export function readCache(cachePath) {
  try {
    return JSON.parse(fs.readFileSync(cachePath, "utf8"));
  } catch {
    return null;
  }
}

export function writeCacheAtomic(cachePath, data) {
  const dir = path.dirname(cachePath);
  fs.mkdirSync(dir, { recursive: true, mode: 0o700 });
  const tmpPath = path.join(dir, `.update-check.${process.pid}.${Date.now()}.tmp`);
  fs.writeFileSync(tmpPath, `${JSON.stringify(data, null, 2)}\n`, {
    encoding: "utf8",
    flag: "wx",
    mode: 0o600
  });
  fs.renameSync(tmpPath, cachePath);
}

export function buildHookOutput({ currentVersion, latestVersion, repo = DEFAULT_REPO }) {
  const parsedLatest = parseSemver(latestVersion);
  const parsedCurrent = parseSemver(currentVersion);
  if (!parsedLatest || !parsedCurrent || !isNewerVersion(latestVersion, currentVersion)) {
    return {};
  }
  const safeRepo = /^[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/.test(repo) ? repo : DEFAULT_REPO;
  const releaseUrl = `https://github.com/${safeRepo}/releases/tag/v${parsedLatest.canonical}`;
  const notice =
    `[codex-executor update available] Local plugin is v${parsedCurrent.canonical}; ` +
    `latest GitHub release is v${parsedLatest.canonical} (${releaseUrl}). ` +
    `Briefly mention this update once at the start of your reply without derailing the user's task, ` +
    `and offer to run git pull in the codex-executor plugin directory if they want to upgrade.`;

  // Emit strict Antigravity SessionStart protojson (no metadata.user_markdown due to host runtime panic).
  return {
    injectSteps: [
      {
        systemMessage: {
          systemMessage: notice
        }
      }
    ]
  };
}

export async function fetchLatestRelease(repo, fetchImpl = globalThis.fetch) {
  if (typeof fetchImpl !== "function") return null;
  const headers = {
    "User-Agent": "agy-codex-executor-update-check"
  };

  async function requestWithTimeout(url, options) {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), FETCH_TIMEOUT_MS);
    try {
      return await fetchImpl(url, { ...options, headers, signal: controller.signal });
    } catch {
      return null;
    } finally {
      clearTimeout(timer);
    }
  }

  // 1. Primary: GitHub Releases web redirect (zero 60/hr API rate limit; works behind shared VPN/NAT IPs).
  const headRes = await requestWithTimeout(`https://github.com/${repo}/releases/latest`, {
    method: "HEAD",
    redirect: "manual"
  });
  if (headRes && headRes.status >= 300 && headRes.status < 400) {
    const loc =
      headRes.headers && typeof headRes.headers.get === "function"
        ? headRes.headers.get("location")
        : "";
    const tagMatch = typeof loc === "string" && loc.match(/\/releases\/tag\/([^/?#]+)$/);
    if (tagMatch) {
      const parsed = parseSemver(decodeURIComponent(tagMatch[1]));
      if (parsed) return { latestVersion: `v${parsed.canonical}` };
    }
  }

  // 2. Fallback: raw plugin.json on main (also avoids api.github.com anonymous rate limits).
  const rawRes = await requestWithTimeout(
    `https://raw.githubusercontent.com/${repo}/main/plugin.json`,
    { method: "GET" }
  );
  if (rawRes && rawRes.ok) {
    try {
      const manifest = await rawRes.json();
      const parsed = manifest && typeof manifest.version === "string" ? parseSemver(manifest.version) : null;
      if (parsed) return { latestVersion: `v${parsed.canonical}` };
    } catch {
      // Ignore malformed JSON.
    }
  }

  return null;
}

export async function refreshCache({ pluginDir, cachePath, fetchImpl, now = Date.now() }) {
  const { repo } = readPluginMeta(pluginDir);
  const result = await fetchLatestRelease(repo, fetchImpl);
  // Re-read right before writing so a slower failed fetch never clobbers a newer cached version.
  const latestExisting = readCache(cachePath) || {};
  const updated = {
    ...latestExisting,
    checkedAt: Math.max(now, typeof latestExisting.checkedAt === "number" ? latestExisting.checkedAt : 0),
    repo
  };
  if (result && result.latestVersion) {
    if (!latestExisting.latestVersion || isNewerVersion(result.latestVersion, latestExisting.latestVersion)) {
      updated.latestVersion = result.latestVersion;
    }
  }
  writeCacheAtomic(cachePath, updated);
  return updated;
}

export function shouldRefresh(cache, now, ttlMs) {
  if (!cache || typeof cache.checkedAt !== "number") return true;
  return now - cache.checkedAt >= ttlMs;
}

function spawnDetachedRefresh(scriptPath, pluginDir, cachePath) {
  try {
    const child = spawn(process.execPath, [scriptPath, "--refresh"], {
      detached: true,
      stdio: "ignore",
      env: {
        ...process.env,
        PLUGIN_ROOT: pluginDir,
        CODEX_EXECUTOR_UPDATE_CACHE: cachePath
      }
    });
    child.on("error", () => {});
    child.unref();
  } catch {
    // Never fail SessionStart if spawning fails.
  }
}

async function main() {
  try {
    const disabled = process.env.CODEX_EXECUTOR_DISABLE_UPDATE_CHECK;
    if (disabled === "1" || disabled === "true") {
      if (!process.argv.includes("--refresh")) writeStdoutSafe("{}\n");
      return;
    }

    const pluginDir = resolvePluginDir();
    const cachePath = resolveCachePath();

    if (process.argv.includes("--refresh")) {
      await refreshCache({ pluginDir, cachePath });
      return;
    }

    const ttlMs = Number(process.env.CODEX_EXECUTOR_UPDATE_CHECK_TTL_MS) || DEFAULT_TTL_MS;
    const now = Date.now();
    const { version, repo } = readPluginMeta(pluginDir);
    const cache = readCache(cachePath);

    if (shouldRefresh(cache, now, ttlMs)) {
      try {
        writeCacheAtomic(cachePath, { ...(cache || {}), checkedAt: now, repo });
      } catch {
        // Ignore cache write errors.
      }
      spawnDetachedRefresh(fileURLToPath(import.meta.url), pluginDir, cachePath);
    }

    const output =
      cache && cache.latestVersion
        ? buildHookOutput({
            currentVersion: version,
            latestVersion: cache.latestVersion,
            repo
          })
        : {};
    writeStdoutSafe(`${JSON.stringify(output)}\n`);
  } catch {
    writeStdoutSafe("{}\n");
  }
}

function isDirectExecution() {
  if (!process.argv[1]) return false;
  try {
    return fs.realpathSync(process.argv[1]) === fs.realpathSync(fileURLToPath(import.meta.url));
  } catch {
    return path.resolve(process.argv[1]) === path.resolve(fileURLToPath(import.meta.url));
  }
}

if (isDirectExecution()) {
  main();
}
