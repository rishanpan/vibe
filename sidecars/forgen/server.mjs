#!/usr/bin/env node
/**
 * Vibe Local Forgen Sidecar
 * Version-pinned against @forgen/engine (replaceable via VIBE_FORGEN_ENGINE_PATH).
 * Runs strictly on 127.0.0.1 with optional per-session bearer token.
 */
import http from "node:http";
import fs from "node:fs";
import path from "node:path";
import crypto from "node:crypto";
import { fileURLToPath, pathToFileURL } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const PORT = Number(process.env.PORT || process.env.VIBE_FORGEN_PORT || 4173);
const HOST = "127.0.0.1";
const TOKEN = (process.env.VIBE_FORGEN_TOKEN || "").trim();
const ENGINE_PATH = process.env.VIBE_FORGEN_ENGINE_PATH || path.join(__dirname, "engine", "engine.js");
const OUT_ROOT = process.env.VIBE_FORGEN_OUT_DIR || path.join(process.cwd(), ".vibe-forgen-out");

fs.mkdirSync(OUT_ROOT, { recursive: true });

const engine = await import(pathToFileURL(ENGINE_PATH).href);
const jobs = new Map();

function slugify(s) {
  return String(s || "asset")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "_")
    .replace(/^_+|_+$/g, "")
    .slice(0, 48) || "asset";
}

function buildScultaScript(prompt, category) {
  const p = String(prompt || "").toLowerCase();
  const c = String(category || "").toLowerCase();

  if (p.includes("creature") || p.includes("entity") || p.includes("monster") || p.includes("stalker") || p.includes("horror")) {
    return `
# Procedural Forgen Unknown Horror Entity (gaunt silhouette, elongated limbs, glowing eyes)
torso = cylinder(0.24, 1.35, at=(0, 1.65, 0))
head = sphere(0.28, at=(0, 2.55, 0.08))
eyes = union([sphere(0.06, at=(-0.10, 2.60, 0.30)), sphere(0.06, at=(0.10, 2.60, 0.30))])
legs = union([cylinder(0.07, 1.15, at=(-0.18, 0.58, 0)), cylinder(0.07, 1.15, at=(0.18, 0.58, 0))])
arms = union([box(0.11, 1.25, 0.11, at=(-0.36, 1.65, 0.22)), box(0.11, 1.25, 0.11, at=(0.36, 1.65, 0.22))])
spines = union([box(0.08, 0.18, 0.28, at=(0, 1.45 + k * 0.22, -0.22)) for k in range(5)])
model = union([torso, head, eyes, legs, arms, spines])
`;
  }

  if (p.includes("palm") || (c === "nature" && p.includes("beach"))) {
    return `
# Procedural Forgen Tropical Palm Tree (curved trunk + coconuts + radial fronds)
trunk = union([cylinder(0.22 - 0.012 * i, 0.58, at=(0.04 * i * i / 8.0, 0.28 + i * 0.48, 0)) for i in range(10)])
coconuts = union([sphere(0.14, at=(0.45 + 0.18 * cos(k * 2.094), 4.88, 0.18 * sin(k * 2.094))) for k in range(3)])
fronds = union([box(1.9, 0.08, 0.36, at=(0.45 + 1.05 * cos(f * 0.7854), 5.05 - 0.18 * (f % 2), 1.05 * sin(f * 0.7854))) for f in range(8)])
model = union([trunk, coconuts, fronds])
`;
  }

  if (p.includes("car") || p.includes("roadster") || p.includes("sedan") || p.includes("vehicle") || c === "vehicle") {
    return `
# Procedural Forgen Sports Car (body, cabin, wheels, spoiler)
chassis = box(1.9, 0.52, 4.3, at=(0, 0.58, 0))
cabin = box(1.55, 0.46, 1.95, at=(0, 1.02, -0.15))
spoiler = box(1.82, 0.16, 0.25, at=(0, 0.96, -2.0))
wheels = union([cylinder(0.36, 0.26, at=(sx, 0.36, sz)) for sx in (-0.96, 0.96) for sz in (-1.32, 1.32)])
model = union([chassis, cabin, spoiler, wheels])
`;
  }

  if (p.includes("pine") || p.includes("tree")) {
    return `
trunk = cylinder(0.18, 1.6, at=(0, 0.8, 0))
foliage = union([cone(1.35 - i * 0.26, 1.15, at=(0, 1.8 + i * 0.8, 0)) for i in range(4)])
model = union([trunk, foliage])
`;
  }

  if (p.includes("building") || p.includes("tower") || p.includes("house") || c === "architecture") {
    return `
body = box(6.0, 10.0, 6.0, at=(0, 5.0, 0))
roof = box(6.3, 0.4, 6.3, at=(0, 10.2, 0))
model = union([body, roof])
`;
  }

  return `
body = box(1.4, 1.4, 1.4, at=(0, 0.7, 0))
cap = box(1.5, 0.16, 1.5, at=(0, 1.32, 0))
model = union([body, cap])
`;
}

async function runJob(job) {
  const lodLevels = [
    { name: "lod0", detail: job.detail || "standard", pct: 45 },
    { name: "lod1", detail: "draft", pct: 80 },
  ];
  const jobDir = path.join(job.outDir || OUT_ROOT, job.slug);
  fs.mkdirSync(jobDir, { recursive: true });
  const script = job.script && job.script.trim() ? job.script : buildScultaScript(job.prompt, job.category);

  try {
    job.status = "running";
    job.stage = "Compiling Sculta geometry";
    job.progress = 15;

    for (const lod of lodLevels) {
      if (job.cancelled) {
        job.status = "cancelled";
        job.stage = "Cancelled";
        return;
      }
      job.stage = `Generating ${lod.name.toUpperCase()} (${lod.detail})`;
      const sess = await engine.createSession({ detail: lod.detail });
      try {
        const evalRes = await engine.evalScript(sess, script);
        if (!evalRes || !evalRes.ok) {
          throw new Error(evalRes?.error || "Forgen evalScript failed");
        }
        const glbBuf = await engine.exportScene(sess, "glb");
        const outPath = path.join(jobDir, `${job.slug}_${lod.name}.glb`);
        fs.writeFileSync(outPath, Buffer.from(glbBuf));
        job.files[lod.name] = outPath;
        if (lod.name === "lod0") {
          job.tris = evalRes.sceneTris || 0;
        }
      } finally {
        sess.close();
      }
      job.progress = lod.pct;
    }

    job.stage = "Finalizing metadata";
    job.progress = 100;
    job.status = "done";
    job.eta_sec = 0;
  } catch (err) {
    job.status = "error";
    job.error = String(err?.message || err);
    job.stage = "Error";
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
      try {
        resolve(raw ? JSON.parse(raw) : {});
      } catch (e) {
        reject(e);
      }
    });
    req.on("error", reject);
  });
}

const server = http.createServer(async (req, res) => {
  if (TOKEN) {
    const auth = req.headers.authorization || "";
    if (auth !== `Bearer ${TOKEN}`) {
      return sendJson(res, 401, { ok: false, error: "Unauthorized" });
    }
  }

  const url = new URL(req.url || "/", `http://${HOST}:${PORT}`);

  if (req.method === "GET" && (url.pathname === "/health" || url.pathname === "/api/health")) {
    return sendJson(res, 200, { ok: true, engine: "forgen", version: "0.2.0-e3" });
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
        eta_sec: 4,
        tris: 0,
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
        files: job.files,
        error: job.error,
      });
    }
  }

  sendJson(res, 404, { ok: false, error: "Not found" });
});

server.listen(PORT, HOST, () => {
  console.log(`VIBE_FORGEN_READY http://${HOST}:${PORT}`);
});
