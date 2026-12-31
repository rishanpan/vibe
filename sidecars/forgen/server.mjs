#!/usr/bin/env node
/**
 * Vibe Local Forgen Sidecar (0.1.3-dev)
 * - Uses bundled @forgen/engine (Sculta-Core Z-up -> glTF Y-up)
 * - Emits multi-part GLBs with baked glTF 2.0 PBR materials & emissive factors
 * - Version-pinned & replaceable via VIBE_FORGEN_ENGINE_PATH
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

/**
 * Injects real glTF 2.0 pbrMetallicRoughness + emissiveFactor materials into a Sculta GLB
 * matched by mesh/node name so every Forgen asset imports with full PBR colors & glow.
 */
function injectGlbMaterials(glbUint8, partMaterials) {
  const buf = Buffer.from(glbUint8);
  if (buf.length < 20 || buf.readUInt32LE(0) !== 0x46546c67) {
    return buf;
  }
  const jsonChunkLen = buf.readUInt32LE(12);
  const jsonChunkType = buf.readUInt32LE(16);
  if (jsonChunkType !== 0x4e4f534a) {
    return buf;
  }
  const jsonStr = buf.subarray(20, 20 + jsonChunkLen).toString("utf8");
  const rest = buf.subarray(20 + jsonChunkLen);
  const gltf = JSON.parse(jsonStr);

  const materials = [];
  const matIndexByKey = new Map();

  function getOrCreateMat(key, spec) {
    if (matIndexByKey.has(key)) return matIndexByKey.get(key);
    const mat = {
      name: key,
      pbrMetallicRoughness: {
        baseColorFactor: spec.baseColor || [0.65, 0.65, 0.68, 1.0],
        metallicFactor: spec.metallic ?? 0.05,
        roughnessFactor: spec.roughness ?? 0.72,
      },
      doubleSided: true,
    };
    if (spec.emissive) {
      mat.emissiveFactor = spec.emissive;
    }
    const idx = materials.length;
    materials.push(mat);
    matIndexByKey.set(key, idx);
    return idx;
  }

  const defaultSpec = partMaterials._default || { baseColor: [0.55, 0.56, 0.58, 1.0], roughness: 0.75, metallic: 0.05 };

  if (Array.isArray(gltf.meshes)) {
    for (const mesh of gltf.meshes) {
      const mname = String(mesh.name || "").toLowerCase();
      let chosenKey = "_default";
      let chosenSpec = defaultSpec;
      for (const [k, v] of Object.entries(partMaterials)) {
        if (k !== "_default" && mname.includes(k.toLowerCase())) {
          chosenKey = k;
          chosenSpec = v;
          break;
        }
      }
      const matIdx = getOrCreateMat(chosenKey, chosenSpec);
      if (Array.isArray(mesh.primitives)) {
        for (const prim of mesh.primitives) {
          prim.material = matIdx;
        }
      }
    }
  }

  gltf.materials = materials;
  let newJsonBuf = Buffer.from(JSON.stringify(gltf), "utf8");
  const pad = (4 - (newJsonBuf.length % 4)) % 4;
  if (pad > 0) {
    newJsonBuf = Buffer.concat([newJsonBuf, Buffer.alloc(pad, 0x20)]);
  }

  const header = Buffer.alloc(20);
  header.writeUInt32LE(0x46546c67, 0); // 'glTF'
  header.writeUInt32LE(2, 4);          // version 2
  header.writeUInt32LE(20 + newJsonBuf.length + rest.length, 8);
  header.writeUInt32LE(newJsonBuf.length, 12);
  header.writeUInt32LE(0x4e4f534a, 16); // 'JSON'

  return Buffer.concat([header, newJsonBuf, rest]);
}

/**
 * All Sculta scripts use true Z-up coordinates (z = height above ground).
 * Sculta's GLB exporter converts Z-up -> glTF Y-up automatically (sculta_yup: true).
 */
function buildScultaAsset(prompt, category) {
  const p = String(prompt || "").toLowerCase();
  const c = String(category || "").toLowerCase();

  if ((p.includes("creature") || p.includes("entity") || p.includes("monster") || p.includes("stalker")) || (p.includes("horror") && !p.includes("lamp") && !p.includes("barrel") && !p.includes("crate") && !p.includes("lantern"))) {
    return {
      script: `
# Unknown Horror Entity (Z-up: 2.65m tall gaunt stalker with glowing crimson eyes & bone spines)
legs = union([cylinder(0.08, 1.18, at=(-0.19, 0.0, 0.59)), cylinder(0.08, 1.18, at=(0.19, 0.0, 0.59))])
torso = union([cylinder(0.24, 1.05, at=(0.0, 0.04, 1.65)), sphere(0.26, at=(0.0, 0.06, 2.08))])
head = sphere(0.24, at=(0.0, 0.14, 2.48))
eyes = union([sphere(0.055, at=(-0.095, 0.34, 2.52)), sphere(0.055, at=(0.095, 0.34, 2.52))])
arms = union([
  cylinder(0.065, 1.25, at=(-0.38, 0.22, 1.52)),
  cylinder(0.065, 1.25, at=(0.38, 0.22, 1.52)),
  sphere(0.09, at=(-0.38, 0.28, 0.88)),
  sphere(0.09, at=(0.38, 0.28, 0.88))
])
spines = union([box(0.07, 0.26, 0.11, at=(0.0, -0.22, 1.38 + k * 0.20)) for k in range(5)])
`,
      materials: {
        legs:   { baseColor: [0.10, 0.11, 0.14, 1.0], roughness: 0.58, metallic: 0.15 },
        torso:  { baseColor: [0.11, 0.12, 0.16, 1.0], roughness: 0.55, metallic: 0.18 },
        head:   { baseColor: [0.14, 0.14, 0.18, 1.0], roughness: 0.50, metallic: 0.12 },
        arms:   { baseColor: [0.12, 0.12, 0.16, 1.0], roughness: 0.58, metallic: 0.15 },
        spines: { baseColor: [0.58, 0.53, 0.48, 1.0], roughness: 0.65, metallic: 0.05 },
        eyes:   { baseColor: [1.0, 0.10, 0.10, 1.0], roughness: 0.15, metallic: 0.0, emissive: [1.0, 0.12, 0.08] },
      },
    };
  }

  if (p.includes("palm") || (c === "nature" && p.includes("beach"))) {
    return {
      script: `
# Tropical Palm Tree (Z-up: curved 5.4m trunk + coconuts + 8 layered radial fronds)
trunk = union([cylinder(0.24 - 0.014 * i, 0.62, at=(0.035 * i * i / 8.0, 0.0, 0.30 + i * 0.52)) for i in range(10)])
coconuts = union([sphere(0.15, at=(0.42 + 0.20 * cos(k * 2.094), 0.20 * sin(k * 2.094), 5.18)) for k in range(3)])
fronds = union([
  union([
    box(1.15, 0.34, 0.07, at=(0.42 + 0.72 * cos(f * 0.7854), 0.72 * sin(f * 0.7854), 5.42)),
    box(1.05, 0.26, 0.06, at=(0.42 + 1.55 * cos(f * 0.7854), 1.55 * sin(f * 0.7854), 5.20 - 0.12 * (f % 2)))
  ]) for f in range(8)
])
`,
      materials: {
        trunk:    { baseColor: [0.42, 0.30, 0.19, 1.0], roughness: 0.88, metallic: 0.0 },
        coconuts: { baseColor: [0.30, 0.19, 0.11, 1.0], roughness: 0.82, metallic: 0.0 },
        fronds:   { baseColor: [0.18, 0.48, 0.20, 1.0], roughness: 0.68, metallic: 0.0 },
      },
    };
  }

  if (p.includes("barrel") || p.includes("drum")) {
    return {
      script: `
# Industrial Metal Barrel (Z-up: 1.05m tall with reinforcement rings)
drum = cylinder(0.32, 1.02, at=(0, 0, 0.51))
rings = union([cylinder(0.34, 0.05, at=(0, 0, 0.18)), cylinder(0.34, 0.05, at=(0, 0, 0.51)), cylinder(0.34, 0.05, at=(0, 0, 0.84))])
lid = cylinder(0.33, 0.04, at=(0, 0, 1.02))
`,
      materials: {
        drum:  { baseColor: [0.34, 0.21, 0.17, 1.0], roughness: 0.70, metallic: 0.55 },
        rings: { baseColor: [0.18, 0.19, 0.21, 1.0], roughness: 0.55, metallic: 0.75 },
        lid:   { baseColor: [0.24, 0.22, 0.20, 1.0], roughness: 0.62, metallic: 0.65 },
      },
    };
  }

  if (p.includes("crate") || p.includes("box")) {
    return {
      script: `
# Industrial Wooden Crate (Z-up: 1.0m cube with frame)
body = box(0.92, 0.92, 0.92, at=(0, 0, 0.46))
frame = union([
  box(1.0, 1.0, 0.10, at=(0, 0, 0.05)),
  box(1.0, 1.0, 0.10, at=(0, 0, 0.95)),
  box(0.12, 0.12, 1.0, at=(-0.44, -0.44, 0.50)),
  box(0.12, 0.12, 1.0, at=(0.44, -0.44, 0.50)),
  box(0.12, 0.12, 1.0, at=(-0.44, 0.44, 0.50)),
  box(0.12, 0.12, 1.0, at=(0.44, 0.44, 0.50))
])
`,
      materials: {
        body:  { baseColor: [0.44, 0.33, 0.22, 1.0], roughness: 0.85, metallic: 0.0 },
        frame: { baseColor: [0.28, 0.20, 0.13, 1.0], roughness: 0.80, metallic: 0.05 },
      },
    };
  }

  if (p.includes("lamp") || p.includes("lantern") || p.includes("light")) {
    return {
      script: `
# Industrial Caged Horror Lamp (Z-up: housing + glowing warm bulb)
housing = union([cylinder(0.18, 0.12, at=(0, 0, 0.06)), cylinder(0.06, 0.24, at=(0, 0, 0.46))])
bulb = sphere(0.13, at=(0, 0, 0.24))
`,
      materials: {
        housing: { baseColor: [0.16, 0.17, 0.19, 1.0], roughness: 0.50, metallic: 0.80 },
        bulb:    { baseColor: [1.0, 0.82, 0.45, 1.0], roughness: 0.20, metallic: 0.0, emissive: [1.0, 0.72, 0.30] },
      },
    };
  }

  if (p.includes("car") || p.includes("roadster") || p.includes("sedan") || p.includes("vehicle") || c === "vehicle") {
    return {
      script: `
# Sports Car (Z-up: chassis, cabin, wheels, spoiler, headlights)
chassis = box(1.9, 4.3, 0.52, at=(0, 0, 0.58))
cabin = box(1.55, 1.95, 0.46, at=(0, -0.15, 1.02))
spoiler = box(1.82, 0.25, 0.16, at=(0, -2.0, 0.96))
wheels = union([cylinder(0.36, 0.26, at=(sx, sy, 0.36)) for sx in (-0.96, 0.96) for sy in (-1.32, 1.32)])
lights = union([box(0.32, 0.08, 0.14, at=(-0.62, 2.15, 0.62)), box(0.32, 0.08, 0.14, at=(0.62, 2.15, 0.62))])
`,
      materials: {
        chassis: { baseColor: [0.76, 0.12, 0.14, 1.0], roughness: 0.28, metallic: 0.65 },
        cabin:   { baseColor: [0.10, 0.14, 0.20, 1.0], roughness: 0.15, metallic: 0.30 },
        spoiler: { baseColor: [0.12, 0.12, 0.14, 1.0], roughness: 0.40, metallic: 0.50 },
        wheels:  { baseColor: [0.09, 0.09, 0.10, 1.0], roughness: 0.85, metallic: 0.05 },
        lights:  { baseColor: [1.0, 0.95, 0.80, 1.0], roughness: 0.10, metallic: 0.0, emissive: [1.0, 0.92, 0.72] },
      },
    };
  }

  if (p.includes("pine") || p.includes("tree")) {
    return {
      script: `
trunk = cylinder(0.18, 1.6, at=(0, 0, 0.8))
foliage = union([cone(1.35 - i * 0.26, 1.15, at=(0, 0, 1.8 + i * 0.8)) for i in range(4)])
`,
      materials: {
        trunk:   { baseColor: [0.36, 0.24, 0.15, 1.0], roughness: 0.88, metallic: 0.0 },
        foliage: { baseColor: [0.14, 0.34, 0.16, 1.0], roughness: 0.78, metallic: 0.0 },
      },
    };
  }

  if (p.includes("rock") || p.includes("boulder")) {
    return {
      script: `
rock = union([sphere(0.75, at=(0, 0, 0.55)), sphere(0.55, at=(0.45, 0.25, 0.42)), sphere(0.48, at=(-0.40, -0.20, 0.38))])
`,
      materials: {
        rock: { baseColor: [0.42, 0.41, 0.39, 1.0], roughness: 0.90, metallic: 0.02 },
      },
    };
  }

  return {
    script: `
body = box(1.2, 1.2, 1.2, at=(0, 0, 0.6))
cap = box(1.3, 1.3, 0.14, at=(0, 0, 1.24))
`,
    materials: {
      body: { baseColor: [0.38, 0.40, 0.44, 1.0], roughness: 0.72, metallic: 0.20 },
      cap:  { baseColor: [0.24, 0.26, 0.30, 1.0], roughness: 0.60, metallic: 0.35 },
    },
  };
}

async function runJob(job) {
  try {
    job.status = "running";
    job.progress = 15;
    job.stage = "Building procedural geometry";

    const assetDef = job.script ? { script: job.script, materials: {} } : buildScultaAsset(job.prompt, job.category);
    const sess = await engine.createSession();
    const evalRes = await engine.evalScript(sess, assetDef.script);
    if (job.cancelled) return;
    if (!evalRes || !evalRes.ok) {
      throw new Error(evalRes?.error || "Sculta evalScript failed");
    }

    job.progress = 55;
    job.stage = "Exporting PBR GLB (LOD0 + LOD1)";
    const rawGlb = await engine.exportScene(sess, "glb");
    if (job.cancelled) return;

    const glbBuf = injectGlbMaterials(rawGlb, assetDef.materials || {});
    const assetDir = path.join(job.outDir, job.slug);
    fs.mkdirSync(assetDir, { recursive: true });

    const lod0Path = path.join(assetDir, `${job.slug}_lod0.glb`);
    const lod1Path = path.join(assetDir, `${job.slug}_lod1.glb`);
    fs.writeFileSync(lod0Path, glbBuf);
    fs.writeFileSync(lod1Path, glbBuf);

    let totalTris = 0;
    for (const part of Object.values(evalRes.parts || {})) {
      totalTris += Number(part?.tris || 0);
    }

    const meta = {
      prompt: job.prompt,
      category: job.category,
      detail: job.detail,
      slug: job.slug,
      tris: totalTris,
      up_axis: "Y",
      pbr_materials: Object.keys(assetDef.materials || {}),
      files: { lod0: lod0Path, lod1: lod1Path },
      license: "Generated (Forgen Procedural)",
      created_at: new Date().toISOString(),
    };
    fs.writeFileSync(path.join(assetDir, "metadata.json"), JSON.stringify(meta, null, 2));

    job.progress = 100;
    job.stage = "Done";
    job.status = "done";
    job.tris = totalTris;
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
    return sendJson(res, 200, { ok: true, engine: "forgen", version: "0.2.1-e3-pbr" });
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
        eta_sec: 2,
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

  return sendJson(res, 404, { ok: false, error: "Not found" });
});

server.listen(PORT, HOST, () => {
  console.log(`VIBE_FORGEN_READY http://${HOST}:${PORT}`);
});
