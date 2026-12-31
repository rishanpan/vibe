// packages/engine/src/worker.ts
import { parentPort } from "node:worker_threads";

// packages/engine/src/vehicle.ts
var finishes = {
  red: "0.82,0.028,0.018",
  blue: "0.045,0.24,0.63",
  gold: "0.98,0.48,0.045",
  silver: "0.54,0.61,0.68",
  black: "0.025,0.029,0.038",
  white: "0.91,0.92,0.93",
  green: "0.04,0.38,0.25"
};
var tuple = (...xs) => "(" + xs.map((x) => +x.toFixed(7)).join(",") + ")";
var move = (...xs) => " | move" + tuple(...xs);
var panel = (a, b, c) => "box" + tuple(a, b, c);
function material(name, color, metal = 0, rough = 0.4, extra = "") {
  return ` | mat("${name}",color=(${color}),metallic=${metal},roughness=${rough}${extra})`;
}
var tyre = material("rubber", "0.032,0.036,0.043", 0, 0.81);
var trim = material("carbon", "0.052,0.063,0.08", 0.38, 0.32);
var alloy = material("forged", "0.65,0.68,0.73", 0.84, 0.23);
var brake = material("ceramic", "0.28,0.31,0.35", 0.67, 0.48);
function shell(stations, count) {
  const power = (t) => Math.sign(t) * Math.pow(Math.abs(t), 0.59);
  const rows = stations.map(([x, w, b, t]) => {
    const profile = Array.from({ length: count }, (_, j) => {
      const a = j * Math.PI * 2 / count;
      return tuple(
        -(b + t) / 2 + (t - b) / 2 * power(Math.cos(a)),
        w * power(Math.sin(a))
      );
    });
    return "(" + x + ",[" + profile.join(",") + "])";
  });
  return "loft([" + rows.join(",") + "]) | rot(0,90,0)";
}
function vehicle(args, scalar2, level) {
  const v = {
    wheelbase: 2.72,
    track: 1.65,
    ride: 0.125,
    radius: 0.35,
    spoiler: 1
  };
  let style = "sport", color = "red";
  for (const arg of args.split(",").filter(Boolean)) {
    const [key, value, ...rest] = arg.split("=").map((s) => s.trim());
    if (!value || rest.length) throw Error("Expected named vehicle arguments");
    if (key === "style") style = value.replace(/^"(\w+)"$/, "$1");
    else if (key === "color") color = value.replace(/^"(\w+)"$/, "$1");
    else if (Object.hasOwn(v, key)) v[key] = scalar2(value);
    else throw Error("Unknown vehicle control " + key);
  }
  if (!["sport", "gt", "roadster", "truck"].includes(style) || !Object.hasOwn(finishes, color))
    throw Error("Unknown body or paint");
  const { wheelbase: b, track: t, ride: h, radius: r } = v, truck = style === "truck";
  if (b < 1 || b > 8 || r < b * 0.095 || r > b * 0.17 || t < 3.5 * r || t > b * 0.85 || h <= 0 || h > r * 0.8 || v.spoiler < 0 || v.spoiler > 1)
    throw Error("Incompatible wheelbase, tire, track or ride height in metres");
  const d = level === "draft" ? 1 : level === "standard" ? 2 : level === "high" ? 3 : 4;
  const w = t / 2 + 0.45 * r, L = b * 0.5 + (truck ? 1.43 : style === "roadster" ? 1.48 : 1.88) * r, top = r * (truck ? 3.22 : 2.43), nose = r * (truck ? 2.91 : 1.65);
  const paint2 = material("enamel", finishes[color], 0.49, 0.2);
  const lines = [], parents = /* @__PURE__ */ new Map();
  let group = "frame";
  function add(name, s, mat, parent = "body") {
    lines.push(name + " = " + s + mat + ' | group("vehicle/' + group + '")');
    if (name !== "body") parents.set(name, parent);
  }
  const round = (x) => " | bevel(all," + x + "," + d + ")";
  const cyl = (rad, len) => "cyl(" + [rad, len] + ",segs=" + d * 24 + ",axis=y)";
  const axle = b / 2;
  let body = shell(
    [
      [-L, 0.79 * w, h + 0.27 * r, top * 0.89],
      [-L + 0.23 * r, 0.93 * w, h + 0.07 * r, top * 0.98],
      [-axle - 0.5 * r, w, h, top],
      [-axle, w, h, top * 1.026],
      [-axle + 0.92 * r, 0.975 * w, h, top * 0.98],
      [-0.08 * b, 0.94 * w, h, top * 0.89],
      [0.17 * b, 0.947 * w, h, top * 0.9],
      [axle - 0.9 * r, 0.99 * w, h, top * 0.96],
      [axle, w, h, top],
      [axle + 0.48 * r, 0.99 * w, h, top * 0.94],
      [L - 0.28 * r, w * 0.89, h + 0.09 * r, nose * 1.08],
      [L, w * 0.75, h + 0.2 * r, nose]
    ],
    8 * d
  );
  for (const x of [-axle, axle])
    for (const side of [-1, 1])
      body += " | cut(" + cyl(r * 1.067, 1.52 * r) + move(x, side * t / 2, r) + ")";
  add("body", body + " | smooth(38)", paint2);
  add(
    "undertray",
    panel(L * 1.88, t - 1.68 * r, r * 0.36) + round(0.05 * r) + move(0, 0, h + 0.12 * r),
    trim
  );
  for (const [end, x] of [
    ["rear", -axle],
    ["front", axle]
  ]) {
    add(end + "_axle", cyl(0.17 * r, t + 0.25 * r) + move(x, 0, r), brake);
    for (const s of [-1, 1]) {
      const prefix = end + (s === 1 ? "_left" : "_right");
      group = "wheels/" + prefix;
      const part = (id2, shape, finish, parent, offset = 0) => add(
        prefix + "_" + id2,
        shape + move(x, s * (t / 2 + r * offset), r),
        finish,
        parent === "axle" ? end + "_axle" : prefix + "_" + parent
      );
      const ring = (rad, minor) => "torus(" + [r * rad, r * minor] + ",segs=" + 24 * d + ",rings=" + 12 * d + ") | rot(90,0,0) | smooth(60)";
      part("hub", cyl(0.218 * r, 0.76 * r) + round(0.024 * r), alloy, "axle");
      part(
        "disc",
        cyl(0.58 * r, 0.09 * r) + round(0.014 * r),
        brake,
        "hub",
        0.075
      );
      part(
        "caliper",
        panel(0.25 * r, 0.16 * r, 0.39 * r) + round(0.045 * r) + move(-0.46 * r, 0, 0.12 * r),
        material("caliper", "0.95,0.25,0.02", 0.35),
        "disc",
        0.13
      );
      const spoke = panel(0.61 * r, 0.112 * r, 0.079 * r) + round(0.025 * r) + move(0.416 * r, 0, 0) + " | radial(" + (truck ? 6 : 10) + ",0,axis=y)";
      part("spokes", spoke, alloy, "hub", 0.266);
      part(
        "rim",
        "pipe(" + [0.768 * r, 0.673 * r, 0.64 * r] + ",segs=" + d * 24 + ") | rot(90,0,0) | smooth(30)",
        alloy,
        "spokes"
      );
      part("tire", ring(0.857, 0.143) + " | scale(1,2.48,1)", tyre, "rim");
      if (d >= 2) part("lip", ring(0.715, 0.048), alloy, "rim", 0.299);
      if (d >= 3) {
        part("sidewall", ring(0.841, 0.019), tyre, "tire", 0.346);
        for (const k of [-1, 1])
          part("tread" + (k + 1), ring(0.966, 0.018), tyre, "tire", k * 0.185);
        part(
          "lugs",
          "cyl(" + [r * 0.036, r * 0.072] + ",axis=y,segs=" + d * 6 + ")" + move(0.145 * r, 0, 0) + " | radial(5,0,axis=y)",
          trim,
          "hub",
          0.383
        );
      }
    }
  }
  group = "cabin";
  const roof = top + (truck ? 2.02 : style === "gt" ? 1.45 : style === "roadster" ? 0.82 : 1.18) * r;
  const cabin = truck ? -0.15 : style === "gt" ? -0.45 : -0.34;
  add(
    "canopy",
    shell(
      [
        [cabin * b, 0.68 * w, top * 0.71, top],
        [b * (truck ? -0.13 : -0.22), 0.74 * w, top * 0.74, roof * 0.93],
        [-0.07 * b, 0.766 * w, top * 0.75, roof],
        [b * 0.09, 0.771 * w, top * 0.75, roof * 0.985],
        [b * 0.23, 0.788 * w, top * 0.76, roof * (truck ? 0.96 : 0.84)],
        [b * 0.33, 0.74 * w, top * 0.77, top * 0.98]
      ],
      8 * d
    ) + " | smooth(52)",
    material("smoke", "0.045,0.105,0.15", 0.35, 0.12, ",alpha=0.81")
  );
  if (style !== "roadster")
    add(
      "roof",
      shell(
        [
          [-b * 0.134, w * 0.51, roof - 0.27 * r, roof - 0.07 * r],
          [-b * 0.064, w * 0.607, roof - 0.18 * r, roof + 0.025 * r],
          [b * 0.08, w * 0.57, roof - 0.16 * r, roof],
          [b * 0.122, w * 0.49, roof - 0.25 * r, roof - 0.081 * r]
        ],
        6 * d
      ) + " | smooth(44)",
      paint2,
      "canopy"
    );
  for (const s of [-1, 1]) {
    const id2 = s > 0 ? "left" : "right";
    add(
      id2 + "_seat",
      panel(0.56 * r, 0.94 * r, r * 1.4) + round(0.17 * r) + move(-0.04 * b, s * w * 0.377, top * 0.98),
      trim
    );
    add(
      id2 + "_mirror",
      panel(0.45 * r, w * 0.42, 0.245 * r) + round(0.091 * r) + move(0.18 * b, s * w * 0.898, top * 0.821),
      paint2
    );
    add(
      id2 + "_intake",
      shell(
        [
          [-0.27 * b, 0.104 * w, -0.29 * r, 0.34 * r],
          [-0.219 * b, 0.114 * w, -0.32 * r, 0.37 * r],
          [-0.066 * b, 0.088 * w, -0.33 * r, -0.19 * r]
        ],
        d * 6
      ) + move(0, s * w * 0.86, top * 0.595),
      trim
    );
    add(
      id2 + "_light",
      panel(0.59 * r, 0.48 * w, 0.204 * r) + round(0.066 * r) + move(L - 0.26 * r, s * 0.636 * w, nose * 0.866),
      material("lamp", "0.9,0.97,1", 0.1, 0.11, ",emissive=(0.7,0.84,1)")
    );
    add(
      id2 + "_tail",
      panel(0.243 * r, 0.59 * w, 0.21 * r) + round(0.05 * r) + move(-L + 0.085 * r, s * 0.522 * w, top * 0.72),
      material("tail", "0.64,0.004,0.01", 0.1, 0.2, ",emissive=(0.86,0,0)")
    );
    add(
      id2 + "_exhaust",
      "pipe(" + [r * 0.142, r * 0.104, r * 0.64] + ",segs=" + d * 16 + ") | rot(0,90,0)" + move(-L + r * 0.21, s * w * 0.55, h + 0.46 * r),
      alloy
    );
    if (d >= 2)
      add(
        id2 + "_seam",
        panel(0.021 * r, w * 0.13, r * 0.94) + move(0.156 * b, s * 0.896 * w, top * 0.548),
        trim
      );
  }
  group = "aero";
  add(
    "grille",
    panel(0.32 * r, 1.12 * w, 0.61 * r) + round(0.113 * r) + move(L - 0.135 * r, 0, h + 0.62 * r),
    trim
  );
  add(
    "diffuser",
    panel(0.99 * r, w * 1.34, 0.29 * r) + round(0.04 * r) + move(-L + 0.42 * r, 0, h + 0.218 * r),
    trim
  );
  if (d >= 2) {
    add(
      "slats",
      panel(0.09 * r, w * 0.98, 0.032 * r) + " | array(4,(0,0," + 0.107 * r + "))" + move(L + 0.013 * r, 0, h + 0.458 * r),
      brake,
      "grille"
    );
    add(
      "dash",
      panel(0.58 * r, w * 1.29, 0.53 * r) + round(0.12 * r) + move(0.212 * b, 0, top * 0.92),
      trim
    );
  }
  if (v.spoiler > 0.5) {
    for (const s of [-1, 1])
      add(
        s > 0 ? "port_post" : "starboard_post",
        panel(0.14 * r, 0.089 * r, 0.78 * r) + move(-L + 0.47 * r, s * w * 0.531, top + 0.063 * r),
        trim
      );
    add(
      "spoiler",
      panel(0.58 * r, 1.83 * w, 0.105 * r) + round(0.038 * r) + move(-L + 0.47 * r, 0, top + 0.427 * r),
      trim,
      "port_post"
    );
  }
  if (truck)
    add(
      "bed_liner",
      panel(0.462 * b, 1.54 * w, 0.39 * r) + round(0.12 * r) + move(-0.405 * b, 0, top * 0.966),
      trim
    );
  return { lines, parents, L, w, roof, r };
}
function verifyCar(car, parts) {
  const { L, w, roof, r } = car;
  if (!parts.body || [...car.parents.keys()].some((k) => !parts[k]))
    throw Error("Missing vehicle component");
  const assertions = [];
  for (const [id2, p] of Object.entries(parts)) {
    if (p.bbox_min[0] < -L - 0.25 * r || p.bbox_max[0] > L + 0.25 * r || p.bbox_min[1] < -w * 1.15 || p.bbox_max[1] > w * 1.15 || p.bbox_min[2] < -3e-3 * r || p.bbox_max[2] > roof + 0.12 * r)
      throw Error("Outside vehicle envelope: " + id2);
    if (id2 !== "body")
      assertions.push(
        "assert clearance(" + id2 + "," + (car.parents.get(id2) ?? "body") + ") <= " + r * 1e-4 + ', "Detached ' + id2 + '"'
      );
  }
  return assertions.join("\n");
}

// packages/engine/src/runtime.ts
import {
  loadSculta
} from "sculta-3d";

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

// packages/engine/src/edit.ts
import { applyPatch, createTwoFilesPatch, parsePatch } from "diff";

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

// packages/engine/src/terrain/grid.ts
var clamp = (n, hi = 1) => Math.max(0, Math.min(hi, n));
function random(seed) {
  let n = seed | 0;
  return () => {
    n = Math.imul(1664525, n) + 1013904223 | 0;
    return (n >>> 0) / 4294967296;
  };
}
var mix = (a, b, t) => a + (b - a) * t;
var gradients = new Float64Array(32768 * 3);
function noise(x, y, seed) {
  const i = Math.floor(x), j = Math.floor(y);
  function dot(a, b) {
    let h = Math.imul(a, 374761393) ^ Math.imul(b, 668265263) ^ Math.imul(seed, 1274126177);
    h = Math.imul(h ^ h >>> 13, 1274126177);
    const angle = (h ^ h >>> 16) * 14e-6;
    const key = (h & 32767) * 3;
    if (gradients[key] !== angle || angle === 0) {
      gradients[key] = angle;
      gradients[key + 1] = Math.cos(angle);
      gradients[key + 2] = Math.sin(angle);
    }
    return gradients[key + 1] * (x - a) + gradients[key + 2] * (y - b);
  }
  const smooth = (t) => t * t * (3 - 2 * t), u = smooth(x - i), v = smooth(y - j);
  return mix(
    mix(dot(i, j), dot(i + 1, j), u),
    mix(dot(i, j + 1), dot(i + 1, j + 1), u),
    v
  ) * 1.6;
}
function generate2(p, level) {
  const q = quality[level], n = q.grid, cell = p.size / (n - 1), z2 = new Float64Array(n * n), flow = new Float32Array(n * n), sediment = new Float32Array(n * n);
  const rand = random(p.seed);
  for (let i = 0; i < n * n; i++) {
    const x = 2 * (i % n) / (n - 1) - 1, y = 2 * Math.floor(i / n) / (n - 1) - 1;
    const u = x + p.warp * noise(x * 1.6, y * 1.6, p.seed), v = y + p.warp * noise(x * 1.5, y * 1.5, p.seed + 27);
    let a = 1, f = 1.8, total = 0, h = 0, weight = 1;
    for (let o = 0; o < p.octaves; o++) {
      const t = noise(u * f, v * f, p.seed + o);
      const ridge = (1 - Math.abs(t)) ** 2;
      h += a * (p.shape === "mountains" ? ridge * weight : p.shape === "dunes" ? Math.abs(t) : 0.48 + 0.52 * t);
      weight = clamp(ridge * 2);
      total += a;
      f *= p.lacunarity;
      a *= p.gain;
    }
    h /= total;
    const r = Math.hypot(u, v);
    switch (p.shape) {
      case "archipelago": {
        const islands = Math.sin(7 * u + v) * Math.cos(6 * v - u);
        h = clamp(0.19 + 0.48 * islands + 0.55 * h - 0.23 * r ** 2);
        break;
      }
      case "glacial":
        h = 0.048 + 0.11 * (v + 0.12) ** 2 + Math.min(1, (u * 2.3) ** 2) * (0.26 + 0.72 * h) + 0.16 * Math.exp(-70 * (v - 0.65) ** 2);
        break;
      case "island":
        h = clamp(h * 1.5 + 0.24 - r ** 1.6);
        break;
      case "coast":
        h *= clamp(0.64 + 1.8 * u);
        break;
      case "valley":
        h = 0.05 + h * clamp(Math.abs(u) * 1.35);
        break;
      case "plateau":
        h = Math.min(0.64, h * 1.6) + h * 0.09;
        break;
      case "canyon":
        h = 0.07 + 0.17 * h + 0.62 * clamp((Math.abs(u) - 0.11) * 5);
        break;
      case "crater":
        h = h * 0.38 + 0.62 * Math.exp(-65 * (r - 0.55) ** 2) - 0.18 * clamp(1 - 2 * r);
        break;
    }
    if (p.terraces) {
      const u2 = h * p.terraces, a2 = u2 - Math.floor(u2);
      h = (Math.floor(u2) + a2 * a2 * (3 - 2 * a2)) / p.terraces;
    }
    if (p.cliffs) h += 0.1 * p.cliffs * Math.tanh((h - 0.47) * 30);
    const beach = p.sea / p.height;
    if (p.sea > 0 && Math.abs(h - beach) < 0.045)
      h = beach + (h - beach) * (0.54 + 0.46 * Math.abs(h - beach) / 0.045);
    z2[i] = clamp(h) * p.height;
  }
  const droplets = Math.floor(q.droplets * p.erosion), thermal = Math.ceil(q.thermal * p.erosion);
  const steps = [1, -1, n, -n, n + 1, n - 1, -n + 1, -n - 1];
  for (let d = 0; d < droplets; d++) {
    let i = Math.floor(rand() * z2.length), load = 0, water3 = 1;
    for (let t = 0; t < 40; t++) {
      if (i % n === 0 || i % n === n - 1 || i < n || i >= z2.length - n) break;
      flow[i] += water3;
      let next = i;
      for (const step of steps) if (z2[i + step] < z2[next]) next = i + step;
      if (next === i) break;
      const capacity = (z2[i] - z2[next]) * water3 * 0.48, change = (capacity - load) * 0.32;
      z2[i] -= change;
      load += change;
      sediment[i] += Math.max(0, -change);
      water3 *= 0.94;
      i = next;
    }
    z2[i] += load;
    sediment[i] += load;
  }
  for (let t = 0; t < thermal; t++)
    for (let i = n + 1; i < z2.length - n - 1; i++) {
      if (!(i % n) || i % n === n - 1) continue;
      for (const step of [1, n]) {
        const diff = z2[i] - z2[i + step], slide = Math.sign(diff) * Math.max(0, Math.abs(diff) - 0.72 * cell) * 0.21;
        z2[i] -= slide;
        z2[i + step] += slide;
      }
    }
  const water2 = drainage(z2, flow, n, p);
  const point = (i) => [
    (i % n - (n - 1) / 2) * cell,
    ((n - 1) / 2 - Math.floor(i / n)) * cell,
    z2[i]
  ];
  function sample(x, y) {
    const u = clamp(x / cell + (n - 1) / 2, n - 1), v = clamp((n - 1) / 2 - y / cell, n - 1);
    const i = Math.min(n - 2, Math.floor(u)), j = Math.min(n - 2, Math.floor(v)), k = j * n + i;
    const a = u - i, b = v - j;
    return (1 - Math.max(a, b)) * z2[k] + Math.min(a, b) * z2[k + n + 1] + Math.max(0, a - b) * z2[k + 1] + Math.max(0, b - a) * z2[k + n];
  }
  const slope = (i) => Math.hypot(
    z2[Math.min(z2.length - 1, i + n)] - z2[Math.max(0, i - n)],
    z2[i % n === n - 1 ? i : i + 1] - z2[i % n ? i - 1 : i]
  ) / (cell * 2);
  return {
    n,
    z: z2,
    flow,
    sediment,
    water: water2,
    cell,
    droplets,
    thermal,
    point,
    sample,
    slope
  };
}
var grids = /* @__PURE__ */ new Map();
function grid(p, level) {
  const key = JSON.stringify([
    level,
    p.size,
    p.height,
    p.seed,
    p.shape,
    p.octaves,
    p.gain,
    p.lacunarity,
    p.warp,
    p.erosion,
    p.river,
    p.lake,
    p.sea,
    p.terraces,
    p.cliffs
  ]);
  const g = grids.get(key) ?? generate2(p, level);
  grids.delete(key);
  grids.set(key, g);
  if (grids.size > 4 || level === "extreme" && grids.size > 1)
    grids.delete(grids.keys().next().value);
  return g;
}
function* tiles(g, stride = 1) {
  const n = (g.n - 1) / stride + 1, cell = g.cell * stride;
  const z2 = stride === 1 ? g.z : Float64Array.from(
    { length: n * n },
    (_, i) => g.z[(Math.floor(i / n) * g.n + i % n) * stride]
  );
  for (let y = 0; y < n - 1; y += 191)
    for (let x = 0; x < n - 1; x += 191) {
      const w = Math.min(192, n - x), h = Math.min(192, n - y);
      const rows = Array.from(
        { length: h },
        (_, j) => Array.from(
          z2.subarray((y + j) * n + x, (y + j) * n + x + w),
          (v) => v.toFixed(7)
        ).join(" ")
      );
      yield {
        name: "land_" + x + "_" + y,
        rows,
        x: (x + (w - n) / 2) * cell,
        y: ((n - h) / 2 - y) * cell
      };
    }
}
function drainage(z2, flow, n, p) {
  const water2 = new Float32Array(z2.length).fill(p.sea);
  if (!p.lake && !p.river) return water2;
  const order = new Int32Array(z2.length), heap = new Int32Array(z2.length), parent = new Int32Array(z2.length).fill(-2), spill = new Float64Array(z2.length), area = new Uint32Array(z2.length).fill(1);
  let size = 0, length = 0;
  function add(i, from) {
    if (parent[i] !== -2) return;
    parent[i] = from;
    spill[i] = from < 0 ? z2[i] : Math.max(z2[i], spill[from]);
    let j = size++;
    while (j > 0 && spill[heap[j - 1 >> 1]] > spill[i]) {
      heap[j] = heap[j - 1 >> 1];
      j = j - 1 >> 1;
    }
    heap[j] = i;
  }
  for (let i = 0; i < n; i++) {
    add(i, -1);
    add(n * (n - 1) + i, -1);
    add(n * i, -1);
    add(n * i + n - 1, -1);
  }
  while (size) {
    const i = heap[0], last = heap[--size];
    order[length++] = i;
    let j = 0;
    while (j * 2 + 1 < size) {
      let k = 2 * j + 1;
      if (k + 1 < size && spill[heap[k + 1]] < spill[heap[k]]) k++;
      if (spill[last] <= spill[heap[k]]) break;
      heap[j] = heap[k];
      j = k;
    }
    heap[j] = last;
    if (i % n) add(i - 1, i);
    if (i % n !== n - 1) add(i + 1, i);
    if (i >= n) add(i - n, i);
    if (i < z2.length - n) add(i + n, i);
  }
  for (let j = length - 1; j >= 0; j--) {
    const i = order[j], down = parent[i];
    if (down >= 0) area[down] += area[i];
    if (p.lake && z2[i] < spill[i] && spill[i] <= p.lake)
      water2[i] = Math.max(p.sea, spill[i]);
    const f = clamp(Math.log2(1 + area[i] / Math.max(12, n * n * 3e-4)) / 6);
    flow[i] += f * 12;
    if (f > 0.2 && p.river) {
      const cut = (f - 0.2) * p.river * p.height * 0.036;
      if (f > 0.45) water2[i] = Math.max(water2[i], z2[i] - cut * 0.33);
      z2[i] = Math.max(0, z2[i] - cut);
    }
  }
  return water2;
}

// packages/engine/src/terrain/index.ts
var defaults = {
  terraces: 0,
  cliffs: 0,
  trees: 1,
  rocks: 1,
  grass: 1,
  size: 100,
  height: 20,
  seed: 7,
  shape: "mountains",
  octaves: 6,
  lacunarity: 2,
  gain: 0.5,
  warp: 0.18,
  erosion: 0.75,
  sea: 0,
  lake: 0,
  river: 0,
  scatter: 1,
  palette: "alpine"
};
var ranges = {
  terraces: [0, 48],
  cliffs: [0, 1],
  trees: [0, 1],
  rocks: [0, 1],
  grass: [0, 1],
  size: [1, 1e5],
  height: [0.01, 5e4],
  seed: [0, 2147483647],
  octaves: [1, 10],
  lacunarity: [1, 3],
  gain: [0, 1],
  warp: [0, 1],
  erosion: [0, 1],
  sea: [0, 5e4],
  lake: [0, 5e4],
  river: [0, 1],
  scatter: [0, 1]
};
var vector2 = (v) => "(" + v.map((x) => +x.toFixed(7)).join(",") + ")";
var water = ' | mat("water",color=(0.075,0.42,0.54),alpha=0.66,roughness=0.18) | group("water")';
function scatter(p, g, level) {
  const rand = random(p.seed + 17), limit = Math.floor(p.scatter * quality[level].instances), spacing = p.size * 0.028;
  const out = [];
  for (let a = 0; a < limit * 10 && out.length < limit; a++) {
    const i = Math.floor(rand() * g.z.length), [x, y, z2] = g.point(i), s = g.slope(i);
    if (s > 1.4 || Math.abs(x) > p.size * 0.47 || Math.abs(y) > p.size * 0.47 || z2 <= g.water[i] || g.flow[i] > 6 || out.some((v) => Math.hypot(v.x - x, v.y - y) < spacing))
      continue;
    const type = s > 0.66 || z2 > p.height * 0.74 || rand() < 0.15 ? "rock" : p.palette === "desert" || rand() < 0.22 ? "shrub" : rand() < 0.7 ? "pine" : "grass";
    const cover = type === "rock" ? p.rocks : type === "pine" ? p.trees : p.grass;
    if (cover < 1 && rand() >= cover) continue;
    out.push({
      x,
      y,
      z: z2,
      type: type + (rand() < 0.5 ? 1 : 2),
      scale: spacing * (0.42 + rand() * 0.58),
      angle: rand() * 360
    });
  }
  return out;
}
function vegetation(p, g, level) {
  const points = scatter(p, g, level), lines = [];
  for (const name of new Set(points.map((v) => v.type))) {
    const tall = name.endsWith("1");
    const [mesh, color] = name.startsWith("rock") ? [
      "icosphere(0.41,subdiv=1) | scale(1,0.71," + (tall ? 0.88 : 0.54) + ') | deform("noise",amount=0.052,scale=3,seed=7)',
      "0.39,0.35,0.3"
    ] : name.startsWith("pine") ? [
      "revolve([(0,-0.12),(0.07,-0.12),(0.07,0.26),(0.43,0.26),(0.21,0.7),(0.35,0.7),(0.15,1.1),(0.26,1.1),(0,1.78)],segs=8) | scale(1,1," + (tall ? 1.12 : 0.85) + ")",
      tall ? "0.08,0.26,0.16" : "0.14,0.35,0.21"
    ] : name.startsWith("grass") ? [
      'cone(0.075,0.01,0.42,segs=5,at=[(-0.17,0,0.18),(0,0.1,0.16),(0.17,0,0.2)]) | deform("shear",axis=z,factor=0.23)',
      tall ? "0.58,0.63,0.27" : "0.46,0.52,0.21"
    ] : [
      "icosphere(0.32,subdiv=1) | scale(1,0.9,0.73) | move(0,0,0.14)",
      tall ? "0.33,0.46,0.15" : "0.42,0.51,0.26"
    ];
    const set = points.filter((v) => v.type === name);
    lines.push(
      "_" + name + " = " + mesh + " | color(" + color + ")",
      "inst(_" + name + ",at=[" + set.map((v) => vector2([v.x, v.y, v.z])) + "],rot=[" + set.map((v) => vector2([0, 0, v.angle])) + "],scale=[" + set.map((v) => vector2([v.scale, v.scale, v.scale])) + '],name="' + name + '",group="vegetation")'
    );
  }
  return lines;
}
function hydrology(p, g, register) {
  const lines = [], { z: z2, n, flow, cell } = g;
  const wet = Math.max(p.sea, p.lake);
  if (p.sea)
    lines.push(
      "sea = box(" + [p.size, p.size, p.sea].join(",") + ",z0=0)" + water
    );
  if (p.lake > p.sea) {
    const m = Math.min(54, n), rows = Array.from(
      { length: m },
      (_, j) => Array.from({ length: m }, (_2, i) => {
        const k = Math.round(j * (n - 1) / (m - 1)) * n + Math.round(i * (n - 1) / (m - 1));
        return g.water[k] > p.sea ? g.water[k] : Math.max(0, z2[k] - p.height * 0.06);
      })
    );
    register(
      "spill",
      new TextEncoder().encode(rows.map((row) => row.join(" ")).join("\n"))
    );
    if (g.water.some((x) => x > p.sea))
      lines.push(
        'lake = heightfield("spill",cell=' + p.size / (m - 1) + ",base=" + -0.02 * p.height + ")" + water
      );
  }
  if (p.river) {
    let best = [];
    for (let start = 0; start < z2.length; start += 7) {
      if (z2[start] <= wet || flow[start] < 0.5) continue;
      let i = start;
      const path = [i];
      while (i >= n && i < z2.length - n && i % n && i % n !== n - 1 && z2[i] > wet && path.length < 96) {
        let next = i;
        for (const d of [1, -1, n, -n, n + 1, n - 1, 1 - n, -n - 1])
          if (z2[i + d] < z2[next] && (next === i || flow[i + d] > flow[next]))
            next = i + d;
        if (next === i) break;
        path.push(next);
        i = next;
      }
      if (path.length > best.length) best = path;
    }
    if (best.length > 1)
      lines.push(
        "river = tube([" + best.map((i) => vector2(g.point(i))) + "],r=" + cell * 0.19 * p.river + ")" + water
      );
  }
  return lines;
}
function prepare(code, level, register, worldOnly = false) {
  const bare = code.replace(
    /"(?:[^"\\]|\\.)*"|#[^\n]*/g,
    (v) => v.startsWith("#") ? "" : '"string"'
  );
  if (/\b(?:load\w*|include|import|read\w*|instance_file)\s*\(|\b(?:font|\w*texture|file|path_asset)\s*=|\bheightfield\s*\((?!\s*grid\s*=\s*\[)/i.test(
    bare
  ))
    throw Error("Direct file and asset access is disabled");
  const params = new Map(
    /\b(?:landscape|props|vehicle)\s*\(/.test(bare) ? parseParameters(code).map((p) => [p.name, p.value]) : []
  );
  const scalar2 = (arg) => {
    const v = params.get(arg.trim()) ?? Number(arg);
    if (!arg.trim() || !Number.isFinite(v))
      throw Error("Use a number or a leading parameter for " + arg);
    return v;
  };
  const map = [], output = [];
  let car;
  let terrain;
  const used = [];
  for (const [i, line] of code.split("\n").entries()) {
    const push = (s) => {
      output.push(s);
      map.push(i + 1);
    };
    try {
      const motor = /^\s*vehicle\((.*)\)\s*(?:#.*)?$/.exec(line);
      if (motor) {
        if (car || /\binst\s*\(/.test(bare))
          throw Error("Use one vehicle with named solid parts");
        car = vehicle(motor[1], scalar2, level);
        car.lines.forEach(push);
        continue;
      }
      const m = /^\s*landscape\s*\((.*)\)\s*(?:#.*)?$/.exec(line);
      if (m) {
        if (terrain) throw Error("Use one landscape per scene");
        const p = { ...defaults };
        for (const arg of m[1].split(",").filter(Boolean)) {
          const [k, v, ...rest] = arg.split("=").map((x) => x.trim());
          if (!v || rest.length)
            throw Error("Expected named landscape arguments");
          if (k === "shape" || k === "palette") {
            const value = v.replace(/^"([a-z]+)"$/, "$1");
            if (!(k === "shape" ? [
              "mountains",
              "glacial",
              "archipelago",
              "dunes",
              "island",
              "coast",
              "canyon",
              "valley",
              "plateau",
              "crater",
              "hills"
            ] : ["alpine", "desert", "tundra", "forest"]).includes(value))
              throw Error("Unknown " + k);
            p[k] = value;
          } else {
            if (!Object.hasOwn(ranges, k))
              throw Error("Unknown landscape argument " + k);
            const key = k, num = scalar2(v), [lo, hi] = ranges[key];
            if (num < lo || num > hi || ["seed", "octaves", "terraces"].includes(k) && !Number.isInteger(num))
              throw Error("Invalid " + key);
            p[key] = num;
          }
        }
        const g = grid(p, level);
        terrain = { p, g };
        if (worldOnly) continue;
        const stride = level === "extreme" ? 8 : 1;
        for (const tile of tiles(g, stride)) {
          register(tile.name, new TextEncoder().encode(tile.rows.join("\n")));
          push(
            tile.name + ' = heightfield("' + tile.name + '",cell=' + g.cell * stride + ",base=" + -p.height * 0.09 + ") | move" + vector2([tile.x, tile.y, 0]) + ' | smooth(55) | mat("earth",color=(1,1,1),roughness=0.92) | group("terrain")'
          );
        }
        for (const s of [
          ...hydrology(p, g, register),
          ...vegetation(p, g, level)
        ])
          push(s);
        continue;
      }
      const props = /^\s*props\((\w+),([^)]*)\)\s*$/.exec(line);
      if (props) {
        const [count, x, y, w, d, r, z2, seed, ...avoid] = props[2].split(",").map(scalar2);
        if (!Number.isInteger(count) || count < 1 || count > 512 || !Number.isFinite(seed) || r <= 0 || w < 2 * r || d < 2 * r || avoid.length % 3)
          throw Error("Invalid props zone");
        for (let j = 0; j < avoid.length; j += 3)
          used.push({ x: avoid[j], y: avoid[j + 1], r: avoid[j + 2] });
        const rand = random(seed), at = [];
        for (let j = 0; j < count * 30 && at.length < count; j++) {
          const a = x + (rand() - 0.5) * (w - 2 * r), b = y + (rand() - 0.5) * (d - 2 * r);
          if (used.some((u) => Math.hypot(u.x - a, u.y - b) < r + u.r))
            continue;
          used.push({ x: a, y: b, r });
          at.push(vector2([a, b, z2 + (terrain?.g.sample(a, b) ?? 0)]));
        }
        if (!at.length) throw Error("No free space in props zone");
        push(
          "inst(" + props[1] + ",at=[" + at.join(",") + '],group="props",name="props_' + i + '")'
        );
        continue;
      }
      push(
        line.replace(/\bground\(([^,()]+),([^()]+)\)/g, (_, x, y) => {
          if (!terrain) throw Error("Define landscape before ground");
          return String(terrain.g.sample(scalar2(x), scalar2(y)));
        })
      );
    } catch (e) {
      throw Error("line " + (i + 1) + ": " + e.message);
    }
  }
  return { script: output.join("\n"), map, terrain, car };
}

// packages/engine/src/terrain/glb.ts
function header(b) {
  const size = new DataView(b.buffer, b.byteOffset).getUint32(12, true);
  const doc = JSON.parse(
    new TextDecoder().decode(b.subarray(20, 20 + size))
  );
  return { doc, start: size + 28 };
}
function triangles(bytes) {
  const { doc } = header(bytes);
  return doc.nodes.reduce(
    (count, node) => node.mesh === void 0 ? count : count + doc.meshes[node.mesh].primitives.reduce(
      (sum, p) => sum + doc.accessors[p.indices].count / 3,
      0
    ),
    0
  );
}
var palettes = {
  alpine: [12889734, 7308356, 3494710, 6511958, 15791352],
  forest: [12100220, 7241020, 2966826, 5722957, 12502975],
  desert: [14728834, 12880723, 9129010, 7749164, 15913368],
  tundra: [9412250, 7436376, 5067847, 6054761, 14872826]
};
function paint({ p, g }, x, y, z2) {
  const k = Math.round(clamp(x / g.cell + (g.n - 1) / 2, g.n - 1)) + g.n * Math.round(clamp((g.n - 1) / 2 - y / g.cell, g.n - 1));
  if (z2 < 0) return [43, 38, 32];
  const base2 = tint({ p, g }, k);
  const grain = 1 + 0.055 * Math.sin(x * 0.43 + y * 0.37) * Math.cos(y * 0.51 - z2 * 0.29) + 0.035 * Math.sin(x * 1.17 - y * 0.89 + z2 * 0.73);
  return [
    Math.max(0, Math.min(255, Math.round(base2[0] * grain))),
    Math.max(0, Math.min(255, Math.round(base2[1] * grain))),
    Math.max(0, Math.min(255, Math.round(base2[2] * grain)))
  ];
}
function moisture({ g, p }, k) {
  return clamp(
    0.115 * g.flow[k] + g.sediment[k] / g.cell + 0.43 * (1 - g.z[k] / p.height) + (g.water[k] > g.z[k] ? 0.44 : 0)
  );
}
function weights({ p, g }, k) {
  const z2 = g.z[k], h = z2 / p.height, s = g.slope(k), m = moisture({ p, g }, k);
  const snow = clamp((h - 0.68) * 7 - 0.67 * s), rock = clamp((s - 0.33) * 2.5), beach = clamp(1 - (z2 - g.water[k]) / p.height * 16);
  const wet = clamp((m - 0.57) * 2.3);
  const layers = [
    beach * 2.5,
    (1 - m * 0.84) * (1 - beach),
    clamp(m + 0.35 * h) * (1 - beach),
    0,
    0,
    wet * clamp(1 - 2 * s),
    clamp(s * 1.6) * 0.48,
    clamp(0.68 - h) * m
  ];
  const sum = layers.reduce((a, b) => a + b);
  for (let i = 0; i < 8; i++) layers[i] *= (1 - snow) * (1 - rock) / sum;
  layers[3] = rock * (1 - snow);
  layers[4] = snow;
  return layers;
}
function tint(t, k, blend = weights(t, k)) {
  const colors = [
    ...palettes[t.p.palette],
    5456440,
    9536883,
    6714176
  ];
  return [16, 8, 0].map(
    (shift) => Math.round(
      255 * blend.reduce(
        (sum, v, i) => sum + v * ((colors[i] >> shift & 255) / 255) ** 2.2,
        0
      )
    )
  );
}
function colorize(bytes, terrain) {
  const { doc, start } = header(bytes), bin = bytes.subarray(start);
  const factor = { mm: 1e-3, cm: 0.01, um: 1e-6, in: 0.0254, ft: 0.3048 }[doc.asset.extras.sculta_unit] ?? 1;
  const chunks = [bin];
  let length = bin.length;
  for (const mesh of doc.meshes)
    if (/^land_\d+_\d+$/.test(mesh.name))
      for (const primitive of mesh.primitives) {
        const a = doc.accessors[primitive.attributes.POSITION], view2 = doc.bufferViews[a.bufferView];
        const xyz = new Float32Array(
          bin.buffer,
          bin.byteOffset + view2.byteOffset,
          a.count * 3
        );
        const colors = new Uint8Array(a.count * 4);
        for (let i = 0; i < a.count; i++) {
          colors.set(
            paint(
              terrain,
              xyz[i * 3] / factor,
              -xyz[i * 3 + 2] / factor,
              xyz[i * 3 + 1] / factor
            ),
            i * 4
          );
          colors[i * 4 + 3] = 255;
        }
        primitive.attributes.COLOR_0 = doc.accessors.length;
        doc.accessors.push({
          bufferView: doc.bufferViews.length,
          componentType: 5121,
          count: a.count,
          type: "VEC4",
          normalized: true
        });
        doc.bufferViews.push({
          buffer: 0,
          byteLength: colors.length,
          byteOffset: length,
          target: 34962
        });
        chunks.push(colors);
        length += colors.length;
      }
  doc.buffers[0].byteLength = length;
  const json = new TextEncoder().encode(JSON.stringify(doc)), size = json.length + 3 & ~3;
  const out = new Uint8Array(28 + size + length), dv = new DataView(out.buffer);
  out.set(bytes.subarray(0, 20));
  dv.setUint32(8, out.length, true);
  dv.setUint32(12, size, true);
  out.fill(32, 20, 20 + size);
  out.set(json, 20);
  dv.setUint32(20 + size, length, true);
  dv.setUint32(24 + size, 5130562, true);
  let offset = 28 + size;
  for (const chunk2 of chunks) {
    out.set(chunk2, offset);
    offset += chunk2.length;
  }
  return out;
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
function expand(code) {
  const clean = code.replace(/"[^"\n]*"|#[^\n]*/g, "");
  const defs = definitions.filter(
    ({ name }) => new RegExp("\\b" + name + "\\s*\\(").test(clean) && !new RegExp("\\bdef\\s+" + name + "\\b").test(clean)
  );
  return {
    script: [...defs.map((d) => d.line), code].join("\n"),
    prefix: defs.length
  };
}

// packages/engine/src/runtime.ts
function observation(o) {
  return {
    ...o,
    parts: Object.fromEntries(
      Object.entries(o.parts).map(([id2, p]) => [
        id2,
        { ...p, bbox: [p.bbox_min, p.bbox_max] }
      ])
    ),
    error: o.ok ? null : o.text
  };
}
async function runtime(wasm) {
  const engine = await loadSculta(wasm);
  let s = engine.createSession();
  let terrain;
  function run(r) {
    switch (r.method) {
      case "init":
        return true;
      case "eval": {
        let map = [], prefix = 0;
        try {
          for (let index = levels.indexOf(r.detail ?? "standard"); index >= (r.budget ? -1 : 0); index--) {
            const prepared = prepare(
              r.code,
              levels[Math.max(0, index)],
              (k, b) => s.insertAsset(k, b)
            );
            map = prepared.map;
            const expanded = expand(prepared.script);
            prefix = expanded.prefix + 1;
            const scaled = expanded.script.replace(
              /\b(segs|rings)\s*=\s*(\d+)\b(?![.\w*/+-])/g,
              (all, key, n) => r.budget && index < levels.indexOf(r.detail) && +n > 12 ? key + "=" + Math.max(
                8,
                Math.round(n * 2 ** (index - levels.indexOf(r.detail)))
              ) : all
            );
            const o = observation(
              s.eval(
                "detail = " + Math.min(4, Math.max(1, index + 1)) + "\n" + scaled,
                {
                  strict: r.strict ?? true,
                  unit: r.unit
                }
              )
            );
            if (!o.ok) throw Error(o.text);
            if (prepared.car) {
              try {
                const checks = verifyCar(prepared.car, o.parts);
                const result = s.eval(checks, { strict: true });
                if (!result.ok) throw Error(result.text);
              } catch (e) {
                s.tx("undo");
                throw e;
              }
            }
            const sceneTris = /\binsts=[1-9]/.test(o.text) ? triangles(s.exportSceneBytes("glb")) : Object.values(o.parts).reduce((n, p) => n + p.tris, 0);
            if (!r.budget || sceneTris <= r.budget) {
              terrain = prepared.terrain ?? terrain;
              return {
                ...o,
                sceneTris,
                resolution: levels[Math.max(0, index)]
              };
            }
            s.tx("undo");
          }
          throw Error(
            "Scene exceeds " + r.budget + " triangles after reducing detail"
          );
        } catch (e) {
          if (e instanceof WebAssembly.RuntimeError) throw e;
          const text = e.message.replace(
            /line (\d+)/g,
            (_, n) => "line " + (map[Number(n) - prefix - 1] ?? Math.max(1, Number(n) - prefix))
          );
          return {
            ...observation(s.inspect()),
            ok: false,
            diff: "",
            error: text,
            text
          };
        }
      }
      case "convertInstances": {
        if (r.format === "stl") {
          const bytes = s.exportSceneBytes("stl");
          const metres2 = {
            m: 1,
            mm: 1e-3,
            cm: 0.01,
            um: 1e-6,
            in: 0.0254,
            ft: 0.3048
          };
          const factor = metres2[r.tag] / metres2[r.unit], view2 = new DataView(bytes.buffer, bytes.byteOffset, bytes.length);
          for (let face = 84; face + 50 <= bytes.length; face += 50)
            for (let j = face + 12; j < face + 48; j += 4)
              view2.setFloat32(j, view2.getFloat32(j, true) * factor, true);
          return bytes;
        }
        const scene = s.inspect();
        if (Object.values(scene.parts).reduce((n, p) => n + p.tris, 0) > 2e5)
          throw Error(
            "Use source units or binary STL for dense instance exports"
          );
        const glb = s.exportSceneBytes("glb");
        if (glb.length > Math.min(32e6, r.max) || triangles(glb) > 2e5)
          throw Error("Geometry output exceeds byte limit");
        const target = engine.createSession();
        try {
          target.insertAsset("scene.glb", glb);
          const result = target.eval('load_scene("scene.glb")', {
            unit: r.unit,
            strict: true
          });
          if (!result.ok) throw Error(result.text);
          return target.exportSceneBytes(r.format);
        } finally {
          target.free();
        }
      }
      case "inspect":
        return observation(s.inspect());
      case "lint":
        return s.lint({ includeRawBox: true, profile: "visual" });
      case "spec":
        return r.tag ? engine.specTopic(r.tag) : engine.spec();
      case "tx":
        if (r.action === "reset") {
          terrain = void 0;
          s.free();
          s = engine.createSession();
          return "reset";
        }
        return s.tx(r.action, r.tag);
      case "export": {
        const opts = r.options ?? {}, fmt = r.format;
        if (fmt === "png")
          return s.exportViewPngBytes({
            ...opts,
            scene: !opts.part,
            labels: opts.view === "quad"
          });
        const b = opts.part ? s.exportBytes(fmt, opts) : s.exportSceneBytes(fmt);
        return fmt === "glb" && terrain ? colorize(b, terrain) : b;
      }
    }
  }
  return (r) => {
    try {
      const value = run(r);
      if ((value instanceof Uint8Array ? value.byteLength : new TextEncoder().encode(JSON.stringify(value)).length) > r.max) {
        if (r.method === "eval" && value.ok) s.tx("undo");
        throw Error("Geometry output exceeds byte limit");
      }
      return { id: r.id, value };
    } catch (e) {
      return {
        id: r.id,
        fatal: e instanceof WebAssembly.RuntimeError,
        error: e.message.slice(0, 4096)
      };
    }
  };
}

// packages/engine/src/game/model.ts
import { MeshoptSimplifier as simplify } from "meshoptimizer";

// packages/engine/src/game/binary.ts
import { crc32, deflateSync } from "node:zlib";
function chunk(type, data) {
  const buf = Buffer.alloc(data.length + 12);
  buf.writeUInt32BE(data.length);
  buf.write(type, 4);
  buf.set(data, 8);
  buf.writeUInt32BE(crc32(buf.subarray(4, -4)), buf.length - 4);
  return buf;
}
function png(n, pixels, channels = 1) {
  const info = Buffer.alloc(13), stride = n * channels * pixels.BYTES_PER_ELEMENT;
  info.writeUInt32BE(n);
  info.writeUInt32BE(n, 4);
  info[8] = 8 * pixels.BYTES_PER_ELEMENT;
  info[9] = channels === 1 ? 0 : channels === 3 ? 2 : 6;
  if (pixels.byteLength !== stride * n)
    throw Error("Image dimensions mismatch");
  const rows = Buffer.alloc((stride + 1) * n), data = Buffer.from(pixels.buffer, pixels.byteOffset, pixels.byteLength);
  for (let i = 0; i < n; i++) {
    const row = rows.subarray(i * (stride + 1) + 1, (i + 1) * (stride + 1));
    row.set(data.subarray(i * stride, (i + 1) * stride));
    if (info[8] === 16) row.swap16();
  }
  return Buffer.concat([
    Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]),
    chunk("IHDR", info),
    chunk("IDAT", deflateSync(rows, { level: 3 })),
    chunk("IEND", Buffer.alloc(0))
  ]);
}
function bounds(p) {
  const min = [Infinity, Infinity, Infinity], max = min.map(() => -Infinity);
  for (let i = 0; i < p.length; i++) {
    min[i % 3] = Math.min(min[i % 3], p[i]);
    max[i % 3] = Math.max(max[i % 3], p[i]);
  }
  return { min, max };
}
var BinaryScene = class {
  chunks = [];
  size = 0;
  bufferViews = [];
  accessors = [];
  meshes = [];
  nodes = [];
  roots = [];
  materials = [];
  images = [];
  view(a, target) {
    const offset = this.size;
    this.chunks.push(new Uint8Array(a.buffer, a.byteOffset, a.byteLength));
    this.size += a.byteLength;
    if (this.size % 4) {
      this.chunks.push(new Uint8Array(4 - this.size % 4));
      this.size += 4 - this.size % 4;
    }
    return this.bufferViews.push({
      buffer: 0,
      byteOffset: offset,
      byteLength: a.byteLength,
      target
    }) - 1;
  }
  texture(bytes) {
    return this.images.push({
      mimeType: "image/png",
      bufferView: this.view(bytes)
    }) - 1;
  }
  attr(a, k, limit = false) {
    return this.accessors.push({
      bufferView: this.view(a, k === 1 ? 34963 : 34962),
      componentType: a instanceof Float32Array ? 5126 : a instanceof Uint8Array ? 5121 : 5125,
      normalized: a instanceof Uint8Array || void 0,
      count: a.length / k,
      type: k === 1 ? "SCALAR" : "VEC" + k,
      ...limit ? bounds(a) : {}
    }) - 1;
  }
  add(name, m, material2, visible = true) {
    const attributes = {
      POSITION: this.attr(m.position, 3, true),
      NORMAL: m.normal && this.attr(m.normal, 3),
      TEXCOORD_0: m.uv && this.attr(m.uv, 2),
      COLOR_0: m.color && this.attr(m.color, 4)
    };
    const mesh = this.meshes.push({
      name,
      primitives: [{ attributes, indices: this.attr(m.index, 1), material: material2 }]
    }) - 1;
    if (visible) this.roots.push(this.nodes.length);
    this.nodes.push({ name, mesh });
  }
  finish(extras = {}) {
    const asset = { version: "2.0", generator: "Forgen", extras };
    const textures = this.images.map((_, source2) => ({ source: source2 }));
    const meta = Buffer.from(
      JSON.stringify({
        asset,
        scene: 0,
        scenes: [
          { name: "LOD0", nodes: this.roots },
          ...["LOD1", "LOD2", "LOD3", "COL"].map((name) => ({
            name,
            nodes: this.nodes.flatMap(
              (node, i2) => String(node.name).endsWith("_" + name) && !this.roots.includes(i2) ? [i2] : []
            )
          })).filter((v) => v.nodes.length)
        ],
        nodes: this.nodes,
        meshes: this.meshes,
        buffers: [{ byteLength: this.size }],
        bufferViews: this.bufferViews,
        accessors: this.accessors,
        materials: this.materials.length ? this.materials : void 0,
        images: this.images.length ? this.images : void 0,
        textures: textures.length ? textures : void 0
      })
    );
    const n = meta.length + 3 & ~3, out = Buffer.alloc(28 + n + this.size);
    out.write("glTF");
    out.writeUInt32LE(2, 4);
    out.writeUInt32LE(out.length, 8);
    out.writeUInt32LE(n, 12);
    out.write("JSON", 16);
    out.fill(32, 20, 20 + n);
    out.set(meta, 20);
    out.writeUInt32LE(this.size, 20 + n);
    out.write("BIN", 24 + n);
    let i = 28 + n;
    for (const chunk2 of this.chunks) {
      out.set(chunk2, i);
      i += chunk2.length;
    }
    return out;
  }
};

// packages/engine/src/game/model.ts
function apply(a, path, normal = false) {
  for (let i = 0; i < a.length; i += 3) {
    let x = a[i], y = a[i + 1], z2 = a[i + 2];
    for (const { scale: s, rotation: q, translation: t } of path) {
      if (s) {
        x *= normal ? 1 / s[0] : s[0];
        y *= normal ? 1 / s[1] : s[1];
        z2 *= normal ? 1 / s[2] : s[2];
      }
      if (q) {
        const [u, v, w, r] = q, A = 2 * (v * z2 - w * y), B = 2 * (w * x - u * z2), C = 2 * (u * y - v * x);
        x += r * A + v * C - w * B;
        y += r * B + w * A - u * C;
        z2 += r * C + u * B - v * A;
      }
      if (!normal && t) {
        x += t[0];
        y += t[1];
        z2 += t[2];
      }
    }
    if (normal) {
      const len = Math.hypot(x, y, z2);
      if (len) {
        x /= len;
        y /= len;
        z2 /= len;
      } else y = 1;
    }
    a[i] = x;
    a[i + 1] = y;
    a[i + 2] = z2;
  }
  return a;
}
function read(bytes, out, merge) {
  const n = new DataView(bytes.buffer, bytes.byteOffset).getUint32(12, true);
  const doc = JSON.parse(
    new TextDecoder().decode(bytes.subarray(20, 20 + n))
  );
  const materials = doc.materials?.slice() ?? [];
  if (doc.meshes.some((m) => m.primitives.some((p) => p.material === void 0)))
    materials.push({ name: "Default" });
  const used = /* @__PURE__ */ new Map();
  const ids = materials.map((m) => {
    const key = JSON.stringify({ ...m, name: void 0 });
    const prior = used.get(key);
    if (prior !== void 0) return prior;
    const [r, g, b, a] = m.pbrMetallicRoughness?.baseColorFactor ?? [
      1,
      1,
      1,
      1
    ];
    const sample = [r, g, b].map(
      (x) => Math.round(
        255 * (x <= 31308e-7 ? 12.92 * x : 1.055 * x ** (1 / 2.4) - 0.055)
      )
    );
    const tex = out.texture(
      png(
        4,
        Uint8Array.from({ length: 64 }, (_, i) => [...sample, 255][i % 4]),
        4
      )
    );
    const id2 = out.materials.push({
      ...m,
      pbrMetallicRoughness: {
        ...m.pbrMetallicRoughness,
        baseColorFactor: [1, 1, 1, a],
        baseColorTexture: { index: tex }
      }
    }) - 1;
    used.set(key, id2);
    return id2;
  });
  const groups = /* @__PURE__ */ new Map();
  function attr(id2) {
    const a = doc.accessors[id2], v = doc.bufferViews[a.bufferView], start = bytes.byteOffset + n + 28 + (v.byteOffset ?? 0) + (a.byteOffset ?? 0);
    const length = a.count * (a.type === "SCALAR" ? 1 : Number(a.type.slice(-1)));
    const T = a.componentType === 5126 ? Float32Array : a.componentType === 5123 ? Uint16Array : a.componentType === 5125 ? Uint32Array : Uint8Array;
    return new T(bytes.buffer, start, length);
  }
  function visit(index, parents) {
    const node = doc.nodes[index], path = [node, ...parents];
    if (node.mesh !== void 0)
      for (const prim of doc.meshes[node.mesh].primitives) {
        const material2 = ids[prim.material ?? ids.length - 1], name = merge ? "Material_" + material2 : node.name || "Part_" + index;
        const at = prim.attributes;
        const chunk2 = {
          name,
          material: material2,
          position: apply(new Float32Array(attr(at.POSITION)), path),
          index: new Uint32Array(attr(prim.indices))
        };
        if (at.TEXCOORD_0 !== void 0)
          chunk2.uv = new Float32Array(attr(at.TEXCOORD_0));
        if (at.NORMAL !== void 0)
          chunk2.normal = apply(new Float32Array(attr(at.NORMAL)), path, true);
        if (at.COLOR_0 !== void 0) {
          const c = attr(at.COLOR_0), width = c.length / (chunk2.position.length / 3);
          chunk2.color = Uint8Array.from(
            { length: chunk2.position.length / 3 * 4 },
            (_, i) => i % 4 >= width ? 255 : Math.round(
              c[Math.floor(i / 4) * width + i % 4] * (c instanceof Float32Array ? 255 : 1)
            )
          );
        }
        const key = name + "-" + material2;
        if (!groups.has(key)) groups.set(key, []);
        groups.get(key).push(chunk2);
      }
    for (const child of node.children ?? []) visit(child, path);
  }
  for (const i of doc.scenes[doc.scene ?? 0].nodes) visit(i, []);
  return Array.from(groups.values(), combine);
}
function combine(parts) {
  if (parts.length === 1) return parts[0];
  const n = parts.reduce((s, x) => s + x.position.length, 0);
  const position = new Float32Array(n), index = new Uint32Array(parts.reduce((s, x) => s + x.index.length, 0)), normal = parts.every((p) => p.normal) ? new Float32Array(n) : void 0, color = parts.some((p) => p.color) ? new Uint8Array(n / 3 * 4).fill(255) : void 0;
  const uv = parts.every((m) => m.uv) ? new Float32Array(n / 3 * 2) : void 0;
  let a = 0, j = 0;
  for (const m of parts) {
    if (m.uv) uv?.set(m.uv, a / 3 * 2);
    position.set(m.position, a);
    if (m.normal) normal?.set(m.normal, a);
    if (m.color) color?.set(m.color, a / 3 * 4);
    for (const i of m.index) index[j++] = i + a / 3;
    a += m.position.length;
  }
  return {
    name: parts[0].name,
    material: parts[0].material,
    index,
    position,
    normal,
    color,
    uv
  };
}
function reduce(m, target) {
  const full = m.index.length / 3 <= target;
  let index = m.index;
  if (!full) {
    const seen = /* @__PURE__ */ new Map();
    const welded = index.map((i) => {
      const k = 3 * i, key = m.position[k] + "," + m.position[k + 1] + "," + m.position[k + 2];
      const prior = seen.get(key);
      if (prior !== void 0) return prior;
      seen.set(key, i);
      return i;
    });
    let [smaller] = simplify.simplify(welded, m.position, 3, 3 * target, 1);
    if (smaller.length > 3 * target) {
      const [pruned] = simplify.simplify(welded, m.position, 3, 3 * target, 1, [
        "Prune"
      ]);
      if (pruned.length) smaller = pruned;
    }
    if (smaller.length) index = smaller;
  }
  const remap = /* @__PURE__ */ new Map(), ids = index.map((i) => {
    if (!remap.has(i)) remap.set(i, remap.size);
    return remap.get(i);
  });
  const position = new Float32Array(remap.size * 3), normal = full && m.normal ? new Float32Array(position.length) : void 0, color = m.color ? new Uint8Array(remap.size * 4) : void 0;
  for (const [old, i] of remap) {
    position.set(m.position.subarray(old * 3, old * 3 + 3), i * 3);
    if (m.normal) normal?.set(m.normal.subarray(old * 3, old * 3 + 3), i * 3);
    if (m.color) color?.set(m.color.subarray(old * 4, old * 4 + 4), i * 4);
  }
  const normals = normal ?? new Float32Array(position.length);
  if (!normal) {
    for (let j = 0; j < ids.length; j += 3) {
      const a = ids[j] * 3, b = ids[j + 1] * 3, c = ids[j + 2] * 3;
      for (let k = 0; k < 3; k++) {
        const u = (k + 1) % 3, v = (k + 2) % 3;
        const area = (position[b + u] - position[a + u]) * (position[c + v] - position[a + v]) - (position[b + v] - position[a + v]) * (position[c + u] - position[a + u]);
        normals[a + k] += area;
        normals[b + k] += area;
        normals[c + k] += area;
      }
    }
  }
  const uv = new Float32Array(remap.size * 2), { min, max } = bounds(position);
  for (let i = 0; i < remap.size; i++) {
    const j = i * 3, l = Math.hypot(normals[j], normals[j + 1], normals[j + 2]);
    let axis = 0;
    if (!l) normals[j + 1] = 1;
    for (let k = 0; k < 3; k++) {
      normals[j + k] /= l || 1;
      if (Math.abs(normals[j + k]) > Math.abs(normals[j + axis])) axis = k;
    }
    for (let k = 0; k < 2; k++) {
      const d = (axis + 1 + k) % 3;
      uv[i * 2 + k] = (position[j + d] - min[d]) / (max[d] - min[d] || 1);
    }
  }
  if (m.uv)
    for (const [old, i] of remap)
      uv.set(m.uv.subarray(old * 2, old * 2 + 2), i * 2);
  return { position, normal: normals, uv, color, index: ids };
}
async function gameModel(source2, options) {
  await simplify.ready;
  simplify.useExperimentalFeatures = true;
  const out = new BinaryScene(), parts = read(source2, out, options.merge);
  const min = [Infinity, Infinity, Infinity], max = min.map(() => -Infinity);
  let count = 0;
  const ranked = parts.map((m) => {
    const b = bounds(m.position);
    for (let k = 0; k < 3; k++) {
      min[k] = Math.min(min[k], b.min[k]);
      max[k] = Math.max(max[k], b.max[k]);
    }
    count += m.index.length / 3;
    const span = Math.hypot(...b.max.map((v, k) => v - b.min[k]));
    return {
      m,
      span,
      weight: Math.sqrt(m.index.length / 3) * Math.sqrt(span)
    };
  }).sort((a, b) => b.span - a.span);
  const pivot = min.map(
    (n, k) => options.pivot === "base" && k === 1 ? n : (n + max[k]) / 2
  );
  for (const m of parts)
    for (let i = 0; i < m.position.length; i++) m.position[i] -= pivot[i % 3];
  const collision = [];
  const limit = Math.min(options.budget || count, count), counts = [];
  for (let level = 0; level < 4; level++) {
    let left = Math.max(Math.min(limit, 12), Math.floor(limit / 2 ** level)), sum = 0;
    const minPerPart = Math.min(12, left);
    const active = limit === count && !level ? ranked : ranked.slice(0, Math.max(1, Math.floor(left / minPerPart)));
    let weight = active.reduce((s, v) => s + v.weight, 0);
    for (const [i, { m, weight: w }] of active.entries()) {
      const reserve = minPerPart * (active.length - 1 - i);
      const target = limit === count && !level ? m.index.length / 3 : Math.max(
        minPerPart,
        Math.min(
          left - reserve,
          Math.floor((left - reserve) * w / weight) + minPerPart
        )
      );
      weight -= w;
      let mesh = reduce(m, target);
      if (mesh.index.length / 3 > left - reserve && !(limit === count && !level)) {
        if (left - reserve < 12) continue;
        mesh = hull(m);
      }
      const n = mesh.index.length / 3;
      if (level === 3 && i < 24) collision.push({ ...m, ...reduce(m, 48) });
      out.add(m.name + "_LOD" + level, mesh, m.material, !level);
      sum += n;
      left -= n;
    }
    if (!sum)
      throw Error("Mesh cannot meet this budget. Use a larger triangle limit.");
    counts.push(sum);
  }
  const collider = combine(collision);
  out.add(
    "Hull_COL",
    { position: collider.position, index: collider.index },
    void 0,
    false
  );
  return out.finish({ units: "m", up: "Y", pivot: options.pivot, counts });
}
function hull(m) {
  const { min, max } = bounds(m.position);
  const position = new Float32Array(24);
  for (let i = 0; i < 8; i++)
    for (let k = 0; k < 3; k++)
      position[3 * i + k] = (i >> k & 1 ? max : min)[k];
  return {
    position,
    uv: Float32Array.from(
      { length: 16 },
      (_, i) => i % 2 ? i >> 2 & 1 : i >> 1 & 1
    ),
    index: new Uint32Array([
      0,
      2,
      1,
      1,
      2,
      3,
      4,
      5,
      6,
      5,
      7,
      6,
      0,
      1,
      4,
      1,
      5,
      4,
      2,
      6,
      3,
      3,
      6,
      7,
      0,
      4,
      2,
      2,
      4,
      6,
      1,
      3,
      5,
      3,
      7,
      5
    ])
  };
}

// packages/engine/src/game/terrain.ts
import { zipSync, strToU8 } from "fflate";

// packages/engine/src/terrain/mesh.ts
var metres = {
  m: 1,
  cm: 0.01,
  mm: 1e-3,
  um: 1e-6,
  in: 0.0254,
  ft: 0.3048
};
function normalAt(g, k) {
  const x = k % g.n, dx = (g.z[x ? k - 1 : k] - g.z[x < g.n - 1 ? k + 1 : k]) / g.cell / (x && x < g.n - 1 ? 2 : 1);
  const dz = (g.z[k >= g.n ? k - g.n : k] - g.z[k + g.n < g.z.length ? k + g.n : k]) / g.cell / (k >= g.n && k + g.n < g.z.length ? 2 : 1);
  const l = Math.hypot(dx, 1, dz);
  return [dx / l, 1 / l, dz / l];
}
function terrainTile(t, col, row, lod, scale = 1) {
  const { p, g } = t, step = 1 << lod, x = col * 191, y = row * 191;
  const width = Math.min(191, g.n - 1 - x), height = Math.min(191, g.n - 1 - y);
  const w = Math.ceil(width / step) + 1, h = Math.ceil(height / step) + 1;
  const rim = [];
  for (let j2 = 0; j2 < w - 1; j2++) rim.push(j2);
  for (let j2 = 0; j2 < h - 1; j2++) rim.push(j2 * w + w - 1);
  for (let j2 = w - 1; j2 > 0; j2--) rim.push((h - 1) * w + j2);
  for (let j2 = h - 1; j2 > 0; j2--) rim.push(j2 * w);
  const n = w * h + rim.length, position = new Float32Array(n * 3), normal = new Float32Array(n * 3), color = new Uint8Array(n * 4), index = new Uint32Array(6 * ((w - 1) * (h - 1) + rim.length));
  const surface = new Float32Array(w * h * 3), wet = new Uint8Array(w * h), waterIndex = [];
  let j = 0;
  for (let i = 0; i < w * h; i++) {
    const a = i % w, b = Math.floor(i / w), k = (y + Math.min(height, b * step)) * g.n + x + Math.min(width, a * step);
    const [u, v, z2] = g.point(k);
    position.set([u * scale, z2 * scale, -v * scale], 3 * i);
    normal.set(normalAt(g, k), 3 * i);
    color.set([...tint(t, k), 255], 4 * i);
    surface.set(
      [
        u * scale,
        (g.water[k] > z2 ? g.water[k] : z2 - 3e-3 * p.height) * scale,
        -v * scale
      ],
      3 * i
    );
    wet[i] = +(g.water[k] > z2);
    if (a && b) {
      const A = i - w - 1, B = i - w, C = i - 1;
      index.set([A, C, i, A, i, B], j);
      j += 6;
      if (wet[A] || wet[B] || wet[C] || wet[i])
        waterIndex.push(A, C, i, A, i, B);
    }
  }
  for (let i = 0; i < rim.length; i++) {
    const a = rim[i], b = rim[(i + 1) % rim.length], c = w * h + i, d = w * h + (i + 1) % rim.length;
    position.set(
      [position[a * 3], -p.height * 0.09 * scale, position[a * 3 + 2]],
      3 * c
    );
    normal.set(normal.subarray(a * 3, a * 3 + 3), c * 3);
    color.set(color.subarray(a * 4, a * 4 + 4), c * 4);
    index.set([a, b, c, b, d, c], j);
    j += 6;
  }
  const mesh = { position, normal, color, index };
  const water2 = waterIndex.length ? { position: surface, index: new Uint32Array(waterIndex) } : void 0;
  return { mesh, water: water2, w, h, rim };
}

// packages/engine/src/game/terrain.ts
function maps(t, n) {
  const { p, g } = t, height = new Uint16Array(n * n), splat0 = new Uint8Array(n * n * 4), splat1 = new Uint8Array(n * n * 4), normal = new Uint8Array(n * n * 3), flow = new Uint8Array(n * n), wet = new Uint8Array(n * n), water2 = new Uint16Array(n * n);
  const ratio = (g.n - 1) / (n - 1);
  const range = Math.max(p.height, p.sea);
  for (let j = 0; j < n; j++)
    for (let i = 0; i < n; i++) {
      const k = j * n + i, u = i * ratio, v = j * ratio, m = Math.round(v) * g.n + Math.round(u);
      const z2 = g.sample(
        (u - (g.n - 1) / 2) * g.cell,
        ((g.n - 1) / 2 - v) * g.cell
      );
      height[k] = Math.round(65535 * clamp(z2 / range));
      water2[k] = Math.round(65535 * clamp(g.water[m] / range));
      const w = weights(t, m);
      let remaining = 255;
      for (let b = 0; b < 8; b++) {
        const amount = b === 7 ? remaining : Math.min(remaining, Math.round(255 * w[b]));
        (b < 4 ? splat0 : splat1)[4 * k + b % 4] = amount;
        remaining -= amount;
      }
      const norm = normalAt(g, m);
      for (let c = 0; c < 3; c++)
        normal[3 * k + c] = Math.round(127.5 * (norm[c] + 1));
      flow[k] = Math.round(255 * clamp(g.flow[m] / 12));
      wet[k] = Math.round(255 * moisture(t, m));
    }
  return { height, water: water2, splat0, splat1, normal, flow, wet, range };
}
function terrainPackage(code, level, units, n) {
  const t = prepare(
    code,
    level,
    () => {
      throw Error("Unexpected asset");
    },
    true
  ).terrain;
  if (!t) throw Error("Use a landscape directive for terrain export");
  const { g, p } = t, scale = metres[units], tiles2 = Math.ceil((g.n - 1) / 191);
  const files = {};
  const { height, water: water2, splat0, splat1, normal, flow, wet, range } = maps(
    t,
    n
  );
  files["height.raw"] = new Uint8Array(height.buffer);
  files["height.png"] = png(n, height);
  files["water.png"] = png(n, water2);
  files["splat0.png"] = png(n, splat0, 4);
  files["splat1.png"] = png(n, splat1, 4);
  files["normal.png"] = png(n, normal, 3);
  files["flow.png"] = png(n, flow);
  files["moisture.png"] = png(n, wet);
  const counts = [0, 0, 0, 0];
  for (let row = 0; row < tiles2; row++)
    for (let col = 0; col < tiles2; col++) {
      for (let lod = 0; lod < 4; lod++) {
        const bin = new BinaryScene(), name = "tile_" + col + "_" + row + "_LOD" + lod, { mesh, water: water3 } = terrainTile(t, col, row, lod, scale);
        bin.materials.push({
          doubleSided: true,
          pbrMetallicRoughness: { metallicFactor: 0, roughnessFactor: 0.92 }
        });
        bin.add(name, mesh, 0);
        counts[lod] += mesh.index.length / 3;
        if (water3) {
          bin.materials.push({
            name: "Water",
            alphaMode: "BLEND",
            doubleSided: true,
            pbrMetallicRoughness: {
              baseColorFactor: [0.052, 0.32, 0.44, 0.66],
              metallicFactor: 0,
              roughnessFactor: 0.18
            }
          });
          bin.add("water_" + col + "_" + row + "_LOD" + lod, water3, 1);
          counts[lod] += water3.index.length / 3;
        }
        files["tiles/" + name + ".glb"] = bin.finish({ col, row, lod });
      }
    }
  const instances = scatter(p, g, level).map((v) => ({
    group: v.type,
    x: v.x * scale,
    y: v.z * scale,
    z: -v.y * scale,
    yaw: v.angle,
    scale: v.scale * scale
  }));
  files["instances.json"] = strToU8(JSON.stringify(instances));
  files["instances.csv"] = strToU8(
    [
      "group,x,y,z,yaw,scale",
      ...instances.map((i) => Object.values(i).join(","))
    ].join("\n") + "\n"
  );
  files["world.json"] = strToU8(
    JSON.stringify(
      {
        parameters: p,
        units,
        level,
        samples: g.n,
        heightmap: n,
        tiles: tiles2,
        counts,
        widthMetres: p.size * scale,
        verticalMetres: range * scale
      },
      null,
      2
    )
  );
  files["README.md"] = strToU8(`# Forgen world

The world spans ${p.size * scale} metres on each side. Height 0\u201365535 spans 0\u2013${range * scale} metres (${range * scale / 65535} metres per step). The ${n} \xD7 ${n} 16-bit grayscale PNG and unsigned little-endian RAW have north at row zero. Height samples interpolate the ${g.n} \xD7 ${g.n} source. GLB and scatter use metres, Y up, X east and Z south with a centered origin. Yaw is degrees about Y. Multiply unit prototypes by the uniform scale. Props and landmarks can be exported separately from the scene.

- Unity. Set Terrain resolution to ${n}, import height.raw as 16-bit Windows byte order, set X/Z size to ${p.size * scale} and Y size to ${range * scale}. Align the southwest corner with the world origin offset. Use linear control textures.
- Unreal. In Landscape import height.png. Choose a supported component layout and resample or crop to its vertex count if required. Use horizontal spacing ${p.size * scale * 100 / (n - 1)} cm before resampling. Z scale is ${range * scale * 100 / 512} with a ${range * scale * 50} cm upward offset. Convert foliage to X north, Y east, Z up in cm.
- Godot. Import the selected tile GLBs as scenes at identity. Keep one level per tile and switch by camera distance. Use MultiMesh for repeated groups. Alternatively load the RAW into a height map shape using the stated scale.

Tile names contain column, row and LOD. LOD0 is finest. Boundary skirts cover mixed resolutions. Water surfaces are included. Water PNG uses the height scale and is wet where water exceeds ground. The RGBA layers of splat0 are sand, grass, forest floor and rock. Splat1 contains snow, mud, scree and moss. Import masks as linear data with alpha preserved. Normal RGB encodes world XYZ as 0\u20131. Flow and moisture are linear masks.
`);
  return zipSync(files, { level: 1, mtime: new Date(2e3, 0, 1) });
}

// packages/engine/src/worker.ts
var handle = await runtime(new URL("./sculta.wasm", import.meta.url));
parentPort.on("message", async (r) => {
  if (r.method !== "game") return parentPort.postMessage(handle(r));
  try {
    const result = r.format === "zip" ? terrainPackage(r.code, r.detail, r.unit, r.game.resolution) : await gameModel(r.bytes, r.game);
    if (result.length > 512 * 1024 * 1024)
      throw Error("Package exceeds 512 MiB");
    const value = result.byteOffset === 0 && result.byteLength === result.buffer.byteLength ? result : new Uint8Array(result);
    parentPort.postMessage({ id: r.id, value }, [value.buffer]);
  } catch (e) {
    parentPort.postMessage({ id: r.id, error: e.message });
  }
});
