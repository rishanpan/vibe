// packages/shared/src/detail.ts
var levels = [
  "draft",
  "standard",
  "high",
  "ultra",
  "extreme"
];
var kinds = ["model", "space", "landscape", "engineering"];
var quality = {
  draft: {
    label: "Draft",
    tris: 2e4,
    grid: 60,
    passes: 0,
    cost: 5e-3,
    seconds: 30,
    deadline: 150,
    worker: 15,
    droplets: 400,
    thermal: 1,
    instances: 18
  },
  standard: {
    label: "Standard",
    tris: 8e4,
    grid: 124,
    passes: 1,
    cost: 0.015,
    seconds: 90,
    deadline: 360,
    worker: 24,
    droplets: 2400,
    thermal: 3,
    instances: 75
  },
  high: {
    label: "High",
    tris: 25e4,
    grid: 220,
    passes: 6,
    cost: 0.04,
    seconds: 210,
    deadline: 660,
    worker: 45,
    droplets: 9200,
    thermal: 5,
    instances: 240
  },
  extreme: {
    label: "Extreme",
    tris: 5e5,
    grid: 1529,
    passes: 8,
    cost: 0.08,
    seconds: 480,
    deadline: 900,
    worker: 180,
    droplets: 31e4,
    thermal: 9,
    instances: 500
  },
  ultra: {
    label: "Ultra",
    tris: 5e5,
    grid: 310,
    passes: 8,
    cost: 0.08,
    seconds: 360,
    deadline: 900,
    worker: 75,
    droplets: 21e3,
    thermal: 8,
    instances: 500
  }
};

// packages/shared/src/index.ts
import { z } from "zod";
var unit = z.enum(["m", "mm", "cm", "um", "in", "ft"]);
var format = z.enum([
  "glb",
  "gltf",
  "stl",
  "obj",
  "3mf",
  "step",
  "ply",
  "usdz",
  "svg",
  "png"
]);
var view = z.enum(["quad", "front", "right", "top", "iso"]);
var category = z.enum([
  "mechanical",
  "enclosure",
  "gear-mechanism",
  "prop",
  "product",
  "furniture",
  "interior",
  "architecture",
  "landscape",
  "vehicle",
  "assembly"
]);
var partName = z.string().regex(/^[A-Za-z_]\w{0,127}$/);
var vector = z.tuple([z.number(), z.number(), z.number()]);
var parameter = z.object({
  name: partName,
  value: z.number(),
  unit: z.string(),
  min: z.number(),
  max: z.number(),
  step: z.number().positive(),
  label: z.string(),
  group: z.string()
});
var stats = z.object({
  faces: z.number().int().positive(),
  tris: z.number().int().positive(),
  watertight: z.boolean(),
  size: vector,
  parts: z.number().int().positive()
});
var slug = z.string().regex(/^[a-z0-9]+(-[a-z0-9]+)*$/).max(90);
var script = z.string().min(1).max(524288).refine(
  (x) => new TextEncoder().encode(x).length <= 524288 && !!x.trim(),
  "Script must fit in 512 KiB"
);
var title = z.string().trim().min(1).max(120);
var prompt = z.string().trim().min(1).max(6e3);
var detail = z.enum(levels);
var kind = z.enum(kinds);
var source = z.strictObject({
  id: slug,
  title,
  prompt,
  category,
  detail: detail.default("standard"),
  tags: z.array(z.string().trim().min(1).max(48)).min(1).max(24),
  notes: z.string().trim().min(1).max(2e3),
  script
});
var entry = source.extend({
  parameters: z.array(parameter),
  preview: z.string(),
  stats,
  units: unit
});
var id = z.uuid();
var email = z.email().max(254).toLowerCase();
var projectInput = z.strictObject({ name: title });
var camera = z.strictObject({
  position: vector,
  target: vector,
  zoom: z.number().positive().max(1e4)
});
var base = z.object({
  parentId: id.nullable().optional(),
  label: title.optional(),
  camera: camera.optional()
});
var manual = base.extend({
  script,
  detail: detail.optional(),
  kind: kind.optional(),
  units: unit.optional()
}).strict();
var image = z.string().max(2796250).regex(/^data:image\/(png|jpeg|webp);base64,[A-Za-z0-9+/]+={0,2}$/);
var generate = base.extend({
  prompt,
  detail: detail.default("standard"),
  kind: kind.default("model"),
  budget: z.number().positive().max(1).optional(),
  image: image.optional(),
  runId: id.optional()
}).strict();
var edit = base.extend({
  instruction: prompt,
  detail: detail.optional(),
  budget: z.number().positive().max(1).optional(),
  runId: id.optional(),
  part: partName.optional(),
  parameters: z.record(partName, z.number()).optional()
}).strict();
var gameOptions = z.strictObject({
  pivot: z.enum(["center", "base"]).default("base"),
  merge: z.boolean().default(false),
  budget: z.union([z.literal(5e3), z.literal(2e4), z.literal(1e5), z.literal(0)]).default(2e4),
  resolution: z.union([z.literal(513), z.literal(1025), z.literal(2049), z.literal(4097)]).default(1025)
});
var exportInput = z.strictObject({
  format: z.union([format, z.literal("zip")]),
  game: gameOptions.optional(),
  part: partName.optional(),
  scene: z.boolean().optional(),
  units: unit.optional(),
  versionId: id.optional(),
  view: view.default("iso"),
  size: z.number().int().min(64).max(2048).default(1024),
  transparent: z.boolean().default(false)
}).refine(
  (x) => x.game ? !x.part && x.scene !== false && (x.format === "glb" || x.format === "zip") : x.format !== "zip" && !(x.part && x.scene) && !(x.scene === false && !x.part),
  "Choose a named part or scene"
);
var progress = z.enum([
  "planning",
  "retrieving references",
  "layout",
  "blockout",
  "proportions",
  "detailing",
  "pass dropped",
  "finishing",
  "close-up",
  "building",
  "checking",
  "reviewing preview",
  "refining",
  "done",
  "failed"
]);

// packages/engine/src/edit.ts
import { applyPatch, createTwoFilesPatch, parsePatch } from "diff";
var number = String.raw`[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?`;
var scalar = new RegExp(
  String.raw`^(\s*([A-Za-z_]\w*)\s*=\s*)(${number})\s*(#.*)?$`
);
var annotation = new RegExp(
  String.raw`^#\s*@param\s+(\w+)\s+(\S+)\s+(${number})\.\.(${number})\s+"([^"]+)"(?:\s+step=(${number}))?(?:\s+group="([^"]+)")?\s*$`
);
function fields(code) {
  const result = [];
  let offset = 0, pending = "";
  for (const raw of code.split(/(?<=\n)/)) {
    const line = raw.trimEnd(), start = offset;
    offset += raw.length;
    if (!line.trim() || /^\s*units?\("[a-z]+"\)\s*(#.*)?$/.test(line)) continue;
    if (/^\s*#/.test(line)) {
      if (line.includes("@param")) pending = line.trim();
      continue;
    }
    const m = scalar.exec(line);
    if (!m) break;
    const [, prefix, name, literal, comment] = m, value = Number(literal);
    const note = comment?.includes("@param") ? comment : pending;
    pending = "";
    const a = annotation.exec(note);
    if (note && (!a || a[1] !== name))
      throw Error("Invalid annotation for " + name);
    const span = Math.max(1, Math.abs(value));
    const p = {
      name,
      value,
      unit: a?.[2] ?? "",
      min: a ? +a[3] : Math.min(0, value - span),
      max: a ? +a[4] : Math.max(0, value + span),
      step: a?.[6] ? +a[6] : Number.isInteger(value) ? 1 : span / 100,
      label: a?.[5] ?? name.replaceAll("_", " "),
      group: a?.[7] ?? "Parameters"
    };
    if (![value, p.min, p.max, p.step].every(Number.isFinite) || p.step <= 0 || p.min >= p.max || value < p.min || value > p.max || result.some((x) => x.parameter.name === name))
      throw Error("Invalid range or duplicate parameter " + name);
    result.push({
      parameter: p,
      start: start + prefix.length,
      end: start + prefix.length + literal.length
    });
  }
  return result;
}
function parseParameters(code) {
  return fields(code).map((x) => x.parameter);
}

// packages/engine/src/geometry.ts
function summarize(o) {
  const parts = Object.values(o.parts);
  if (!o.ok || !parts.length || o.boolean_approximate || parts.some(
    (p) => !p.watertight || p.non_manifold_edges || p.boundary_edges || p.nan_verts || !Number.isFinite(p.volume) || p.volume <= 0
  ))
    throw Error(o.ok ? "Expected a nonempty watertight solid" : o.text);
  const size = [0, 1, 2].map(
    (i) => Math.max(...parts.map((p) => p.bbox_max[i])) - Math.min(...parts.map((p) => p.bbox_min[i]))
  );
  return {
    faces: parts.reduce((n, p) => n + p.faces, 0),
    tris: o.sceneTris ?? parts.reduce((n, p) => n + p.tris, 0),
    parts: parts.length,
    watertight: true,
    size
  };
}

// packages/engine/macros/detail.sculta?raw
var detail_default = "# Fasteners seat on z=0. The shank extends below the seating plane.\ndef bolt(r,h) = cyl(1.7*r,1.18*r,segs=6,z0=0) | bevel(top_rim,0.16*r,detail) | add(cyl(r,h+0.1*r,z0=-h,segs=16*detail))\ndef hex_nut(r,h) = cyl(1.84*r,h,segs=6,z0=0) | bevel(top_rim,min(h,r)*0.13,detail) | cut(cyl(r,h*1.4,segs=16*detail,z0=-0.2*h))\ndef rivet(r,h) = revolve([(0,-h),(r*0.55,-h),(r*0.55,0),(r,0),(r,0.15*r),(r*0.86,r*0.37),(r*0.6,r*0.51),(0,r*0.58)],segs=16*detail) | smooth(46)\ndef screw_head(r,h) = cyl(r,h,segs=16*detail,z0=0) | bevel(top_rim,min(r,h)*0.18,detail) | cut(cyl(0.52*r,h,segs=6,z0=h*0.5))\ndef panel_groove(w,d,t) = box(w,d,t,z0=0) | bevel(vertical,t*0.8,detail) | cut(box(w-2*t,d-2*t,t*2))\ndef vent_slots(n,pitch,h) = box(0.42*pitch,3*pitch,h,at=[((i-(n-1)/2)*pitch,0,0) for i in range(n)]) | bevel(vertical,0.18*pitch,detail*2)\ndef knurled_band(r,h) = extrude2d([((r+0.04*r*(i%2))*cos(2*pi*i/(32*detail)),(r+0.04*r*(i%2))*sin(2*pi*i/(32*detail))) for i in range(32*detail)],0,h) | cut(cyl(0.84*r,2*h,segs=16*detail,z0=-0.5*h))\ndef rib_array(n,pitch,h) = box(pitch*0.4,pitch*4,h,at=[((i-(n-1)/2)*pitch,0,h/2) for i in range(n)]) | bevel(top_rim,min(pitch,h)*0.1,detail)\ndef hinge(r,w) = pipe(r,0.52*r,w,segs=16*detail) | rot(0,90,0) | add(box(w,r*3,r*0.44,at=(0,r*2.25,0)))\ndef handle(w,h,t) = box(w,t,h,z0=0) | bevel(top_rim,t*0.28,detail) | cut(box(w-2*t,t*2,2*(h-t)))\ndef trim_ring(r,t) = pipe(r,r-t,t,segs=24*detail,z0=0) | bevel(top_rim,0.24*t,detail)\n";

// packages/engine/macros/furniture.sculta?raw
var furniture_default = "# Floor origin at footprint centre. Bevels scale with the smaller dimension.\ndef table(w,d,h) = box(w,d,h*0.09,z0=h*0.91) | bevel(all,min(w,min(d,h))*0.018,detail) | add(cyl(h*0.04,h*0.94,segs=12*detail,at=[(i*w*0.42,j*d*0.38,h*0.47) for i in [-1,1] for j in [-1,1]]))\ndef chair(w,d,h) = box(w,d,h*0.1,z0=h*0.42) | bevel(all,h*0.022,detail) | add(box(w*0.082,d*0.082,h*0.46,at=[(i*w*0.39,j*d*0.39,h*0.23) for i in [-1,1] for j in [-1,1]])) | add(box(w,d*0.1,h*0.51,z0=h*0.49) | bevel(all,d*0.025,detail) | move(0,d*0.43,0))\ndef sofa(w,d,h) = box(w,d,h*0.5,z0=0) | bevel(all,h*0.09,2*detail) | add(box(w,d*0.24,h*0.61,at=(0,d*0.38,h*0.695)) | bevel(all,d*0.09,detail)) | add(box(w*0.1,d*0.84,h*0.32,at=[(i*w*0.45,-d*0.07,h*0.55) for i in [-1,1]]) | bevel(all,h*0.06,detail))\ndef shelves(w,d,h) = box(w*0.05,d,h,at=[(i*w*0.475,0,h*0.5) for i in [-1,1]]) | add(box(w*0.94,d*0.96,h*0.025,at=[(0,0,h*(0.045+i*0.226)) for i in range(5)])) | bevel(vertical,min(w,min(d,h))*0.01,detail)\ndef bed(w,d,h) = box(w,d,h*0.35,z0=0) | bevel(vertical,h*0.07,detail) | add(box(w*0.97,d*0.93,h*0.28,z0=h*0.32) | bevel(all,h*0.07,detail) | move(0,-d*0.03,0)) | add(box(w,d*0.055,h,at=(0,d*0.4725,h/2)) | bevel(all,h*0.025,detail))\ndef lamp(r,h) = revolve([(0,0),(r*0.76,0),(r*0.76,h*0.03),(r*0.12,h*0.05),(r*0.07,h*0.73),(r,h*0.73),(r*0.69,h),(0,h)],segs=24*detail) | smooth(38)\ndef plant(r,h) = cone(r*0.66,r,h*0.46,segs=16*detail,z0=0) | add(cyl(r*0.13,h*0.4,z0=h*0.42)) | add(icosphere(r,subdiv=2) | scale(1,1,h*0.28/r) | move(0,0,h*0.72))\ndef rug(w,d,t) = box(w,d,t,z0=0) | bevel(vertical,min(w,d)*0.08,detail*2)\ndef cabinet(w,d,h) = box(w,d,h,z0=0) | bevel(all,min(w,min(d,h))*0.025,detail) | cut(box(w*0.012,d*0.08,h*0.94,at=(0,-d*0.5,h/2)))\ndef window_frame(w,t,h) = box(w,t,h,z0=0) | cut(box(w*0.42,t*2,h*0.87,at=[(i*w*0.24,0,h/2) for i in [-1,1]])) | bevel(all,min(w,min(t,h))*0.08,detail)\ndef door(w,t,h) = box(w,t,h,z0=0) | cut(box(w*0.78,t*0.55,h*0.39,at=[(0,-t*0.5,h*i) for i in [0.26,0.74]])) | bevel(all,t*0.055,detail)\n";

// packages/engine/macros/landscape.sculta?raw
var landscape_default = "# Square samples, centred in XY. Heights and levels use the scene unit.\ndef terrain(size,res,height,seed,roughness=0.24) = heightfield(grid=[[0.5+0.84*(noise(i*3/res,j*3/res,0,seed)-0.5)+roughness*(noise(i*9/res,j*9/res,1,seed)-0.5) for i in range(res)] for j in range(res)],cell=size/(res-1),base=-height*0.18,z_scale=height)\ndef island(size,res,height,seed) = heightfield(grid=[[max(0.02,1-4.5*((i/(res-1)-0.5)*(i/(res-1)-0.5)+(j/(res-1)-0.5)*(j/(res-1)-0.5))+0.27*noise(i*7/res,j*7/res,1,seed)) for i in range(res)] for j in range(res)],cell=size/(res-1),base=-height*0.12,z_scale=height)\ndef mountain_ridge(size,res,height,seed) = heightfield(grid=[[0.08+max(0,1-2.6*abs(i/(res-1)-0.5+0.2*(noise(0,j*5/res,1,seed)-0.5)))*(0.45+0.8*noise(i*6/res,j*6/res,0,seed))+0.085*noise(i*13/res,j*13/res,1,seed) for i in range(res)] for j in range(res)],cell=size/(res-1),base=-height*0.12,z_scale=height)\ndef cliff(size,res,height,seed) = heightfield(grid=[[0.12+0.76*clamp((0.34-j/res+noise(i*4/res,0,0,seed)*0.24)*12,0,1)+0.09*noise(i*9/res,j*7/res,0,seed) for i in range(res)] for j in range(res)],cell=size/(res-1),base=-height*0.14,z_scale=height)\ndef water_plane(size,level,depth=0.1) = box(size,size,depth,z0=level-depth)\n# Distribute separated stones and conifers along a bank, centred around X.\ndef rock_bank(n,pitch,seed) = union([icosphere(pitch*(0.23+0.22*rand(i,seed+1)),subdiv=1) | scale(1,0.82,0.58+0.53*rand(i,seed+2)) | move((i-(n-1)/2)*pitch,pitch*1.7*(rand(i,seed)-0.5),0) for i in range(n)])\ndef pine_row(n,pitch,seed) = union([cone(pitch*(0.29+0.14*rand(i,seed+2)),0,pitch*(1.15+rand(i,seed+1)),segs=8,z0=0) | move((i-(n-1)/2)*pitch,pitch*1.3*(rand(i,seed)-0.5),0) for i in range(n)])\n";

// packages/engine/macros/scene.sculta?raw
var scene_default = "# Slabs end at zero. Walls, columns and stair runs start at zero.\ndef ground_slab(w,d,t) = box(w,d,t,z0=-t) | bevel(all,t*0.12,2)\ndef open_wall(w,t,h,gap,rise,sill=0) = box(w,t,h,z0=0) | cut(box(gap,t*2,rise+t*0.1,z0=sill-t*0.1))\ndef stairs(n,width,run,rise) = box(width,run,rise,at=[(0,i*run,(i+0.5)*rise) for i in range(n)]) | bevel(all,rise*0.045)\ndef column(r,h) = revolve([(0,0),(1.3*r,0),(1.3*r,h*0.06),(r,h*0.09),(r,h*0.91),(1.3*r,h*0.94),(1.3*r,h),(0,h)])\n";

// packages/engine/macros/engineering.sculta?raw
var engineering_default = "# Use bolt_circle as a through-hole cutter from z=0 to t.\ndef bolt_circle(n,pitch_r,hole_r,t) = cyl(hole_r,t*1.4,at=[(pitch_r*cos(2*pi*i/n),pitch_r*sin(2*pi*i/n),t/2) for i in range(n)])\ndef mounting_plate(w,d,t,margin,bore) = box(w,d,t,z0=0) | bevel(vertical,margin*0.48,4) | cut(cyl(bore,t*1.4,at=[(i*(w/2-margin),j*(d/2-margin),t/2) for i in [-1,1] for j in [-1,1]]))\ndef standoff(outer,bore,h) = pipe(outer,bore,h,z0=0) | bevel(top_rim,min(outer-bore,h)*0.12)\n# Stepped internal rebate seats a matching cover.\ndef enclosure(w,d,h,t) = box(w,d,h,z0=0) | bevel(vertical,t,3) | cut(box(w-2*t,d-2*t,h,z0=t)) | cut(box(w-t,d-t,t*2,z0=h-t))\ndef lid(w,d,t,clearance=0.2) = box(w-t-clearance,d-t-clearance,t,z0=0) | bevel(top_rim,t*0.15,2)\n";

// packages/engine/src/macros.ts
var definitions = [landscape_default, scene_default, engineering_default, detail_default, furniture_default].join("\n").split("\n").filter((x) => x.startsWith("def ")).map((line) => ({ name: line.slice(4, line.indexOf("(")), line }));
var macroDocs = definitions.map((x) => x.line.split(" = ")[0]).join("\n");

// packages/engine/src/index.ts
var Session = class {
  constructor(worker, opts) {
    this.worker = worker;
    this.opts = opts;
  }
  worker;
  opts;
  seq = 0;
  pending = /* @__PURE__ */ new Map();
  closed = false;
  receive = ({ id: id2, value, error, fatal }) => {
    if (fatal) {
      this.close(Error("Geometry engine trapped"));
      return;
    }
    const p = this.pending.get(id2);
    if (!p) return;
    clearTimeout(p.timer);
    this.pending.delete(id2);
    if (error) p.reject(Error(error));
    else p.resolve(value);
  };
  close = (error = Error("Session closed")) => {
    if (this.closed) return;
    this.closed = true;
    for (const p of this.pending.values()) {
      clearTimeout(p.timer);
      p.reject(error);
    }
    this.pending.clear();
    this.worker.terminate();
  };
  async call(request) {
    if (this.closed) throw Error("Session closed");
    if (this.pending.size >= 16) throw Error("Session queue full");
    const id2 = ++this.seq;
    return new Promise((resolve, reject) => {
      const timer = setTimeout(
        () => this.close(Error("Geometry operation timed out")),
        request.method === "init" ? 15e3 : this.opts.timeoutMs ?? quality[request.detail ?? this.opts.detail ?? "standard"].worker * 1e3
      );
      this.pending.set(id2, { resolve: (v) => resolve(v), reject, timer });
      this.worker.postMessage({
        ...request,
        id: id2,
        max: this.opts.maxOutputBytes ?? 100663296
      });
    });
  }
};
async function createSession(opts = {}) {
  let s;
  if (typeof window !== "undefined" || typeof process === "undefined") {
    const worker = new Worker(
      opts.workerUrl ?? new URL("./browser.js", import.meta.url),
      { type: "module" }
    );
    s = new Session(worker, opts);
    worker.onmessage = (e) => s.receive(e.data);
    worker.onerror = () => s.close(Error("Geometry worker failed"));
  } else {
    const moduleName = "node:worker_threads";
    const { Worker: NodeWorker } = await import(
      /* @vite-ignore */
      moduleName
    );
    const url = opts.workerUrl ?? (import.meta.url.endsWith(".ts") ? new URL("../../../dist/worker.js", import.meta.url) : new URL("./worker.js", import.meta.url));
    const worker = new NodeWorker(url, {
      resourceLimits: {
        maxOldGenerationSizeMb: opts.detail === "extreme" ? 384 : 112
      },
      execArgv: []
    });
    s = new Session(worker, opts);
    worker.on("message", s.receive).on("error", s.close).on("exit", () => s.close());
  }
  try {
    await s.call({ method: "init" });
    return s;
  } catch (e) {
    s.close();
    throw e;
  }
}
async function evalScript(s, code, unit2, detail2 = s.opts.detail ?? "standard", budget) {
  if (new TextEncoder().encode(code).length > (s.opts.maxScriptBytes ?? 524288))
    throw Error("Script exceeds byte limit");
  return s.call({
    method: "eval",
    code,
    detail: detail2,
    budget,
    unit: unit2 ?? s.opts.unit,
    strict: s.opts.strict
  });
}
var tx = (s, action2, tag) => s.call({ method: "tx", action: action2, tag });
async function renderPng(s, options = {}) {
  const size = options.size ?? 512;
  if (!Number.isInteger(size) || size < 64 || size > 2048)
    throw Error("Invalid render size");
  return s.call({
    method: "export",
    format: "png",
    options: { ...options, size, view: view.parse(options.view ?? "quad") }
  });
}

// packages/library/src/index.ts
async function verifyEntry(s, data) {
  const item = source.parse(data);
  await tx(s, "reset");
  const result = await evalScript(s, item.script, void 0, item.detail);
  const stats2 = summarize(result);
  const png = await renderPng(s, { view: "iso", size: 640, transparent: true });
  const verified = entry.parse({
    ...item,
    stats: stats2,
    units: unit.parse(result.text.match(/unit=(\w+)/)?.[1] ?? "m"),
    parameters: parseParameters(item.script),
    preview: "previews/" + item.id + ".png"
  });
  return { verified, png };
}

// scripts/library.ts
import Database from "better-sqlite3";
import { join } from "node:path";
import {
  readFile,
  readdir,
  writeFile,
  rename,
  mkdir,
  copyFile,
  cp
} from "node:fs/promises";
var root = "packages/library";
var dir = join(root, "entries");
var [action, candidate, details] = process.argv.slice(2);
var json = async (path) => JSON.parse(await readFile(path, "utf8"));
var serialize = (v) => JSON.stringify(v, null, 2) + "\n";
var session = await createSession();
try {
  if (action === "promote") {
    const path = process.env.DATABASE_PATH;
    if (!path || !details)
      throw Error(
        "Supply DATABASE_PATH, candidate UUID and editorial JSON file"
      );
    const db = new Database(path, { readonly: true, fileMustExist: true });
    const row = db.prepare("SELECT script,prompt FROM candidates WHERE id=?").get(id.parse(candidate));
    db.close();
    if (!row) throw Error("Candidate not found");
    const item = source.parse({ ...await json(details), ...row });
    await verifyEntry(session, item);
    await writeFile(join(dir, item.id + ".json"), serialize(item), {
      flag: "wx"
    });
  } else if (action !== "verify") throw Error("Expected verify or promote");
  const items = [];
  await mkdir(root + "/previews", { recursive: true });
  for (const file of (await readdir(dir)).sort()) {
    if (!file.endsWith(".json")) continue;
    const data = await json(join(dir, file));
    const src = entry.safeParse(data);
    const { verified, png } = await verifyEntry(
      session,
      src.success ? source.parse(
        Object.fromEntries(
          Object.keys(source.shape).map((k) => [k, data[k]])
        )
      ) : data
    );
    if (file !== verified.id + ".json") throw Error("Entry filename mismatch");
    await writeFile(join(root, verified.preview), png);
    await writeFile(join(dir, file), serialize(verified));
    items.push(verified);
    console.log(verified.id, verified.stats.faces);
  }
  if (items.length < 60) throw Error("Incomplete seed collection");
  await writeFile(root + "/index.tmp", serialize(items));
  await rename(root + "/index.tmp", root + "/index.json");
  await cp(root + "/previews", "dist/library/previews", { recursive: true });
  await copyFile(root + "/index.json", "dist/library/index.json");
  console.log("Strict verification complete", items.length);
} finally {
  session.close();
}
