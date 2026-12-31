#!/usr/bin/env node
/**
 * Vibe Bundled Forgen Sidecar (v0.3.0-e5-templates)
 * Asset-first local 3D generator for Vibe:
 *   1. Real Forgen E5/v2 parametric & scanned templates (50 templates: nature v2
 *      pine/broadleaf/palm/bush/rock/boulder_cluster/cliff_face/grass_clump,
 *      E5 sculpted characters humanoid_base/mannequin/dog/horse/bird,
 *      architecture house/tower/bridge, props, furniture, aircraft & boats).
 *   2. Real Forgen 78-item library presets (vehicles amber-roadster/cobalt-tourer/
 *      city-shuttle/utility-pickup/scarlet-midship, signal-tower, harbor-lantern, etc.).
 *   3. Sculta procedural fallback only as last resort.
 *
 * Localhost-only (127.0.0.1), optional Bearer token auth.
 */

import http from "node:http";
import fs from "node:fs";
import path from "node:path";
import crypto from "node:crypto";
import { fileURLToPath } from "node:url";

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const HOST = "127.0.0.1";
const PORT = Number(process.env.VIBE_FORGEN_PORT || process.env.PORT || 41890);
const TOKEN = process.env.VIBE_FORGEN_TOKEN || "";
const OUT_ROOT = process.env.VIBE_FORGEN_OUT_DIR || path.join(__dirname, "out");

const engine = await import("./engine/engine.js");
const T = await import("./engine/templates.mjs");

// Load 78 library presets (vehicles, architecture, props, interiors)
let libraryItems = [];
try {
  const libPath = path.join(__dirname, "engine", "library", "index.json");
  if (fs.existsSync(libPath)) {
    libraryItems = JSON.parse(fs.readFileSync(libPath, "utf8"));
  }
} catch {}

const jobs = new Map();

function slugify(str) {
  return String(str || "asset")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "_")
    .replace(/^_+|_+$/g, "")
    .slice(0, 48) || "asset";
}

/**
 * Optionally tint/darken a glTF 2.0 binary GLB's materials (e.g. turning E5 sculpted
 * humanoid_base into a pale/charred dark horror stalker without losing sculpted normals).
 */
function recolorGlb(glbUint8, opts) {
  const buf = Buffer.from(glbUint8);
  if (buf.length < 20 || buf.readUInt32LE(0) !== 0x46546c67) return buf;
  const jsonLen = buf.readUInt32LE(12);
  if (buf.readUInt32LE(16) !== 0x4e4f534a) return buf;
  const gltf = JSON.parse(buf.subarray(20, 20 + jsonLen).toString("utf8"));
  const rest = buf.subarray(20 + jsonLen);

  if (Array.isArray(gltf.materials)) {
    for (const m of gltf.materials) {
      m.pbrMetallicRoughness = m.pbrMetallicRoughness || {};
      if (opts.baseColorFactor) {
        m.pbrMetallicRoughness.baseColorFactor = opts.baseColorFactor;
      }
      if (typeof opts.roughnessFactor === "number") {
        m.pbrMetallicRoughness.roughnessFactor = opts.roughnessFactor;
      }
      if (typeof opts.metallicFactor === "number") {
        m.pbrMetallicRoughness.metallicFactor = opts.metallicFactor;
      }
    }
  }

  let jsonBuf = Buffer.from(JSON.stringify(gltf), "utf8");
  const pad = (4 - (jsonBuf.length % 4)) % 4;
  if (pad) jsonBuf = Buffer.concat([jsonBuf, Buffer.alloc(pad, 0x20)]);
  const header = Buffer.alloc(20);
  header.writeUInt32LE(0x46546c67, 0);
  header.writeUInt32LE(2, 4);
  header.writeUInt32LE(20 + jsonBuf.length + rest.length, 8);
  header.writeUInt32LE(jsonBuf.length, 12);
  header.writeUInt32LE(0x4e4f534a, 16);
  return Buffer.concat([header, jsonBuf, rest]);
}

function hasKeyword(text, kw) {
  const words = text.toLowerCase();
  const re = new RegExp("\\b" + kw.replace(/[-/\\^$*+?.()|[\]{}]/g, "\\$&") + "\\b", "i");
  return re.test(words);
}

function matchLibraryPreset(prompt) {
  const p = String(prompt || "").toLowerCase();
  const directMap = [
    [["sports car", "roadster", "convertible", "supercar", "racing car", "race car"], "amber-roadster"],
    [["midship", "ferrari", "coupe"], "scarlet-midship"],
    [["sedan", "tourer", "city car", "car"], "cobalt-tourer"],
    [["bus", "shuttle", "van"], "city-shuttle"],
    [["pickup", "truck"], "utility-pickup"],
    [["tugboat", "tug"], "harbor-tug"],
    [["rover", "sci-fi vehicle", "mars rover"], "orbital-rover"],
    [["drone", "quadcopter"], "survey-drone"],
    [["signal tower", "watchtower", "stone tower", "castle tower"], "signal-tower"],
    [["loggia", "courtyard", "arcade", "colonnade"], "court-loggia"],
    [["lantern", "harbor lantern"], "harbor-lantern"],
    [["trunk", "chest", "treasure chest"], "travel-trunk"],
    [["cabin", "cottage"], "garden-cabin"],
    [["pavilion", "gazebo"], "hill-pavilion"],
    [["canal bridge", "stone bridge"], "canal-crossing"],
  ];
  for (const [keys, id] of directMap) {
    if (keys.some((k) => hasKeyword(p, k))) {
      const hit = libraryItems.find((it) => it.id === id);
      if (hit) return hit;
    }
  }
  return null;
}

function matchRealTemplate(prompt, category) {
  const p = String(prompt || "").toLowerCase();
  const explicit = [
    [["street lamp", "lamp post", "streetlight", "lamppost"], "street_lamp"],
    [["palm", "coconut"], "palm_tree"],
    [["pine", "spruce", "fir", "conifer", "evergreen"], "pine_tree"],
    [["oak", "maple", "broadleaf", "birch", "deciduous", "forest tree", "tree"], "broadleaf_tree"],
    [["bush", "shrub", "hedge", "foliage"], "bush"],
    [["grass", "tuft", "meadow"], "grass_clump"],
    [["boulder cluster", "rock cluster", "boulders"], "boulder_cluster"],
    [["cliff", "crag"], "cliff_face"],
    [["rock", "boulder", "stone"], "rock"],
    [["horror", "entity", "creature", "stalker", "monster", "humanoid", "character", "person", "knight", "guard", "npc"], "humanoid_base"],
    [["mannequin", "statue"], "mannequin"],
    [["robot", "mech", "android"], "robot_humanoid"],
    [["horse", "steed"], "quadruped_horse"],
    [["dog", "wolf", "hound"], "quadruped_dog"],
    [["bird", "eagle", "hawk", "raven"], "bird"],
    [["tower", "keep", "turret"], "tower"],
    [["house", "building", "medieval house", "tavern"], "house"],
    [["bridge"], "bridge"],
    [["barrel", "drum"], "barrel"],
    [["crate", "box"], "crate"],
    [["bench", "park bench"], "bench"],
    [["hydrant"], "fire_hydrant"],
    [["fence"], "fence_segment"],
    [["signpost", "sign post", "road sign"], "sign_post"],
    [["speedboat", "boat"], "speedboat"],
    [["sailboat", "yacht"], "sailboat"],
    [["helicopter"], "helicopter"],
    [["fighter jet", "jet"], "fighter_jet"],
  ];
  for (const [keys, id] of explicit) {
    if (keys.some((k) => hasKeyword(p, k))) {
      const hit = T.templates.find((t) => t.id === id);
      if (hit) return hit;
    }
  }
  if (typeof T.pickTemplate === "function") {
    const picked = T.pickTemplate(prompt);
    if (picked) return picked;
  }
  return null;
}

async function runJob(job) {
  try {
    job.status = "running";
    job.progress = 15;
    job.stage = "Selecting Forgen E5/v2 real template";

    let glbBuf = null;
    let totalTris = 0;
    let sourceTag = "forgen-e5-template";
    const pLow = String(job.prompt || "").toLowerCase();

    // 1. Custom script override if caller explicitly provided one
    if (job.script) {
      const sess = await engine.createSession();
      const evalRes = await engine.evalScript(sess, job.script);
      if (!evalRes || !evalRes.ok) throw new Error(evalRes?.error || "Sculta evalScript failed");
      glbBuf = Buffer.from(await engine.exportScene(sess, "glb"));
      for (const part of Object.values(evalRes.parts || {})) totalTris += Number(part?.tris || 0);
      sourceTag = "forgen-custom-script";
    }

    // 2. Check 78-item library presets FIRST for vehicles & specialty architecture
    if (!glbBuf) {
      const libHit = matchLibraryPreset(job.prompt);
      if (libHit && libHit.script) {
        job.stage = `Generating Forgen library preset: ${libHit.id}`;
        job.progress = 40;
        const sess = await engine.createSession();
        const evalRes = await engine.evalScript(sess, libHit.script);
        if (evalRes && evalRes.ok) {
          glbBuf = Buffer.from(await engine.exportScene(sess, "glb"));
          for (const part of Object.values(evalRes.parts || {})) totalTris += Number(part?.tris || 0);
          sourceTag = `forgen-library:${libHit.id}`;
        }
      }
    }

    // 3. Real Forgen E5/v2 parametric & scanned templates (50 templates!)
    if (!glbBuf) {
      const tmpl = matchRealTemplate(job.prompt, job.category);
      if (tmpl && typeof tmpl.generate === "function") {
        job.stage = `Generating Forgen E5 template: ${tmpl.id}`;
        job.progress = 45;
        const params = { ...(tmpl.defaults || {}) };
        // Scale tuning for natural realism
        if (tmpl.id === "palm_tree") { params.height = 8.5; params.seed = 42; }
        if (tmpl.id === "pine_tree") { params.height = 10.5; params.seed = 17; }
        if (tmpl.id === "broadleaf_tree") { params.height = 9.0; params.seed = 23; }
        if (tmpl.id === "humanoid_base" && (pLow.includes("horror") || pLow.includes("entity") || pLow.includes("stalker") || pLow.includes("creature"))) {
          params.height = 2.15;
        }
        const raw = tmpl.generate(params);
        if (typeof raw === "string") {
          const sess = await engine.createSession();
          const evalRes = await engine.evalScript(sess, raw);
          if (!evalRes || !evalRes.ok) throw new Error(evalRes?.error || ("Template eval failed: " + tmpl.id));
          glbBuf = Buffer.from(await engine.exportScene(sess, "glb"));
        } else if (raw && typeof raw.script === "string") {
          const sess = await engine.createSession();
          const evalRes = await engine.evalScript(sess, raw.script);
          if (!evalRes || !evalRes.ok) throw new Error(evalRes?.error || ("Template eval failed: " + tmpl.id));
          glbBuf = Buffer.from(await engine.exportScene(sess, "glb"));
        } else {
          glbBuf = Buffer.from(raw);
        }
        if (tmpl.id === "humanoid_base" && (pLow.includes("horror") || pLow.includes("entity") || pLow.includes("stalker") || pLow.includes("creature"))) {
          // Pale ash-charred stalker skin (dark desaturated, menacing, zero robot!)
          glbBuf = recolorGlb(glbBuf, { baseColorFactor: [0.16, 0.17, 0.19, 1.0], roughnessFactor: 0.82, metallicFactor: 0.04 });
        }
        totalTris = typeof tmpl.estimateTris === "function" ? Number(tmpl.estimateTris(params) || 0) : 0;
        sourceTag = `forgen-e5:${tmpl.id}`;
      }
    }

    // 4. Last-resort fallback: rock template (never a plain primitive box!)
    if (!glbBuf) {
      const fallback = T.templates.find((t) => t.id === "rock") || T.templates[0];
      glbBuf = Buffer.from(fallback.generate(fallback.defaults || {}));
      sourceTag = `forgen-e5:${fallback.id}`;
    }

    if (job.cancelled) return;
    job.progress = 85;
    job.stage = "Writing PBR GLB (LOD0 + LOD1)";

    const assetDir = path.join(job.outDir, job.slug);
    fs.mkdirSync(assetDir, { recursive: true });
    const lod0Path = path.join(assetDir, `${job.slug}_lod0.glb`);
    const lod1Path = path.join(assetDir, `${job.slug}_lod1.glb`);
    fs.writeFileSync(lod0Path, glbBuf);
    fs.writeFileSync(lod1Path, glbBuf);

    const meta = {
      prompt: job.prompt,
      category: job.category,
      detail: job.detail,
      slug: job.slug,
      source: sourceTag,
      tris: totalTris,
      bytes: glbBuf.length,
      up_axis: "Y",
      files: { lod0: lod0Path, lod1: lod1Path },
      license: "Generated (Forgen E5 Parametric/Scanned)",
      created_at: new Date().toISOString(),
    };
    fs.writeFileSync(path.join(assetDir, "metadata.json"), JSON.stringify(meta, null, 2));

    job.progress = 100;
    job.stage = "Done";
    job.status = "done";
    job.tris = totalTris;
    job.source = sourceTag;
    job.files = { lod0: lod0Path, lod1: lod1Path };
  } catch (err) {
    if (!job.cancelled) {
      job.status = "error";
      job.stage = "Error";
      job.error = String(err?.message || err);
    }
  }
}

function sendJson(res, code, data) {
  res.writeHead(code, { "Content-Type": "application/json" });
  res.end(JSON.stringify(data));
}

function readJsonBody(req) {
  return new Promise((resolve, reject) => {
    let raw = "";
    req.on("data", (c) => (raw += c));
    req.on("end", () => {
      try { resolve(raw ? JSON.parse(raw) : {}); } catch (e) { reject(e); }
    });
    req.on("error", reject);
  });
}

const server = http.createServer(async (req, res) => {
  if (TOKEN) {
    const auth = req.headers["authorization"] || "";
    if (auth !== `Bearer ${TOKEN}`) return sendJson(res, 401, { ok: false, error: "Unauthorized" });
  }
  const url = new URL(req.url || "/", `http://${HOST}:${PORT}`);

  if (req.method === "GET" && (url.pathname === "/health" || url.pathname === "/api/health")) {
    return sendJson(res, 200, {
      ok: true,
      engine: "forgen",
      version: "0.3.0-e5-templates",
      templates: T.templates.length,
      library: libraryItems.length,
    });
  }

  if (req.method === "GET" && url.pathname === "/api/templates") {
    return sendJson(res, 200, {
      ok: true,
      templates: T.templates.map((t) => ({ id: t.id, category: t.category, title: t.title })),
      library: libraryItems.map((it) => ({ id: it.id, category: it.category, title: it.title })),
    });
  }

  if (req.method === "POST" && url.pathname === "/api/generate") {
    try {
      const body = await readJsonBody(req);
      const id = "fg_" + crypto.randomBytes(6).toString("hex");
      const slug = slugify(body.slug || body.prompt || "asset");
      const job = {
        id,
        slug,
        prompt: String(body.prompt || ""),
        category: String(body.category || "prop"),
        detail: String(body.detail || "standard"),
        script: String(body.script || ""),
        outDir: (body.out_dir || body.output_dir) ? String(body.out_dir || body.output_dir) : OUT_ROOT,
        status: "queued",
        progress: 5,
        stage: "Queued",
        eta_sec: 1,
        tris: 0,
        source: "",
        files: {},
        cancelled: false,
        error: "",
      };
      jobs.set(id, job);
      runJob(job);
      return sendJson(res, 202, { ok: true, job_id: id, slug });
    } catch (e) {
      return sendJson(res, 400, { ok: false, error: String(e) });
    }
  }

  const jobMatch = url.pathname.match(/^\/api\/jobs\/([a-z0-9_]+)(\/cancel)?$/i);
  if (jobMatch) {
    const job = jobs.get(jobMatch[1]);
    if (!job) return sendJson(res, 404, { ok: false, error: "Job not found" });
    if (req.method === "POST" && jobMatch[2] === "/cancel") {
      job.cancelled = true;
      job.status = "cancelled";
      return sendJson(res, 200, { ok: true, status: "cancelled" });
    }
    if (req.method === "GET" && !jobMatch[2]) {
      return sendJson(res, 200, {
        ok: true,
        id: job.id,
        slug: job.slug,
        status: job.status,
        progress: job.progress,
        stage: job.stage,
        eta_sec: job.eta_sec,
        tris: job.tris,
        source: job.source,
        files: job.files,
        error: job.error,
      });
    }
  }

  return sendJson(res, 404, { ok: false, error: "Not found" });
});

server.listen(PORT, HOST, () => {
  console.log(`VIBE_FORGEN_READY http://${HOST}:${PORT} (templates=${T.templates.length}, library=${libraryItems.length})`);
});
