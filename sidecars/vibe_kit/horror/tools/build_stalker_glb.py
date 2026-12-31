#!/usr/bin/env python3
"""
Builds a rigged, skinned glTF 2.0 (.glb) horror creature ("The Hollow Stalker")
by deforming the CC0 1.0 MakeHuman anatomical base mesh (mh_base.obj).

Source mesh license: CC0 1.0 Universal (MakeHuman base.obj, Sept 2020).
Output: sidecars/vibe_kit/horror/assets/stalker_creature.glb
"""

import json
import math
import os
import struct
import sys
import numpy as np
from PIL import Image, ImageFilter
import io

MH_OBJ = "/workspace/sculta3d/integrate/e5-assets/mh_base.obj"
OUT_GLB = sys.argv[1] if len(sys.argv) > 1 else "/workspace/vibe-horror/sidecars/vibe_kit/horror/assets/stalker_creature.glb"


def parse_obj(path):
    verts = []
    uvs = []
    groups_faces = {}
    groups_verts = {}
    cur = "default"
    with open(path, "r") as f:
        for line in f:
            if line.startswith("v "):
                parts = line.split()
                verts.append([float(parts[1]), float(parts[2]), float(parts[3])])
            elif line.startswith("vt "):
                parts = line.split()
                uvs.append([float(parts[1]), 1.0 - float(parts[2])])
            elif line.startswith("g "):
                cur = line.strip()[2:]
                groups_faces.setdefault(cur, [])
                groups_verts.setdefault(cur, set())
            elif line.startswith("f "):
                toks = line.split()[1:]
                face = []
                for t in toks:
                    sp = t.split("/")
                    vi = int(sp[0]) - 1
                    ti = int(sp[1]) - 1 if len(sp) > 1 and sp[1] else 0
                    face.append((vi, ti))
                    groups_verts.setdefault(cur, set()).add(vi)
                # fan triangulate
                for i in range(1, len(face) - 1):
                    groups_faces.setdefault(cur, []).append((face[0], face[i], face[i + 1]))
    return np.array(verts, dtype=np.float64), np.array(uvs, dtype=np.float64), groups_faces, groups_verts


def smoothstep(edge0, edge1, x):
    t = np.clip((x - edge0) / (edge1 - edge0 + 1e-8), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def point_to_segment_dist(pts, a, b):
    ab = b - a
    ab_len2 = float(np.dot(ab, ab)) + 1e-12
    ap = pts - a
    t = np.clip(np.dot(ap, ab) / ab_len2, 0.0, 1.0)
    closest = a + np.outer(t, ab)
    return np.linalg.norm(pts - closest, axis=1), t, closest


def deform_stalker(pts, joints_raw):
    """
    Deform MakeHuman body vertices (raw MH coords, height ~16.66 units, Y up, +Z forward)
    into a 2.42m tall, gaunt, hunched, elongated-limb horror creature.
    Returns deformed pts in meters (feet at y=0, facing +Z) and a dict of deformed joint positions.
    """
    p = pts.copy()
    # Ground y and scale to 2.42m tall (original body y in [-8.17, 8.49] => 16.66 units)
    y_min = -8.17
    scale_base = 2.42 / 16.66
    # Helper to convert a raw joint to normalized meters
    def to_m(v):
        out = v.copy()
        out[1] -= y_min
        return out * scale_base

    p[:, 1] -= y_min
    p *= scale_base

    # Extract key anatomical landmarks in meters (pre-morph)
    j_pelvis = to_m(joints_raw["joint-pelvis"])
    j_spine2 = to_m(joints_raw["joint-spine-2"])
    j_spine1 = to_m(joints_raw["joint-spine-1"])
    j_neck = to_m(joints_raw["joint-neck"])
    j_head = to_m(joints_raw["joint-head"])
    j_jaw = to_m(joints_raw["joint-jaw"])
    j_l_sh = to_m(joints_raw["joint-l-shoulder"])
    j_r_sh = to_m(joints_raw["joint-r-shoulder"])
    j_l_el = to_m(joints_raw["joint-l-elbow"])
    j_r_el = to_m(joints_raw["joint-r-elbow"])
    j_l_ha = to_m(joints_raw["joint-l-hand"])
    j_r_ha = to_m(joints_raw["joint-r-hand"])
    j_l_hip = to_m(joints_raw["joint-l-upper-leg"])
    j_r_hip = to_m(joints_raw["joint-r-upper-leg"])
    j_l_kn = to_m(joints_raw["joint-l-knee"])
    j_r_kn = to_m(joints_raw["joint-r-knee"])
    j_l_an = to_m(joints_raw["joint-l-ankle"])
    j_r_an = to_m(joints_raw["joint-r-ankle"])
    j_l_eye = to_m(joints_raw["joint-l-eye"])
    j_r_eye = to_m(joints_raw["joint-r-eye"])
    j_mouth = to_m(joints_raw["joint-mouth"])

    # Compute morph function so we can apply the exact same transform to both mesh vertices & joint positions
    def apply_morph(arr):
        q = arr.copy()
        x = q[:, 0]
        y = q[:, 1]
        z = q[:, 2]

        # 1. Identify arm regions (outside shoulders) vs torso/legs
        # Left arm (+X), Right arm (-X)
        arm_l_dir = j_l_ha - j_l_sh
        arm_l_len = np.linalg.norm(arm_l_dir)
        arm_l_u = arm_l_dir / (arm_l_len + 1e-8)

        arm_r_dir = j_r_ha - j_r_sh
        arm_r_len = np.linalg.norm(arm_r_dir)
        arm_r_u = arm_r_dir / (arm_r_len + 1e-8)

        d_l_arm, t_l_arm, c_l_arm = point_to_segment_dist(q, j_l_sh, j_l_ha + arm_l_u * 0.45)
        d_r_arm, t_r_arm, c_r_arm = point_to_segment_dist(q, j_r_sh, j_r_ha + arm_r_u * 0.45)

        is_l_arm = smoothstep(j_l_sh[0] - 0.04, j_l_sh[0] + 0.08, x) * smoothstep(0.28, 0.10, d_l_arm) * smoothstep(j_pelvis[1] - 0.15, j_l_sh[1] - 0.35, y)
        is_r_arm = smoothstep(-j_r_sh[0] - 0.04, -j_r_sh[0] + 0.08, -x) * smoothstep(0.28, 0.10, d_r_arm) * smoothstep(j_pelvis[1] - 0.15, j_r_sh[1] - 0.35, y)
        is_arm = np.clip(is_l_arm + is_r_arm, 0.0, 1.0)

        # 2. Emaciate torso & waist (starved, hollow abdomen, prominent ribs)
        torso_mask = (1.0 - is_arm) * smoothstep(j_pelvis[1] - 0.08, j_pelvis[1] + 0.08, y) * smoothstep(j_neck[1] + 0.02, j_neck[1] - 0.06, y)
        waist_y = 0.5 * (j_pelvis[1] + j_spine1[1])
        waist_band = np.exp(-((y - waist_y) / 0.17) ** 2)
        chest_band = np.exp(-((y - (j_spine1[1] + 0.05)) / 0.18) ** 2)

        # Pinch waist dramatically
        q[:, 0] -= x * torso_mask * (0.28 * waist_band + 0.10 * chest_band)
        q[:, 2] -= (z - j_pelvis[2]) * torso_mask * (0.34 * waist_band + 0.14 * chest_band)

        # Prominent ribcage ridges on front/sides of chest
        rib_mask = torso_mask * chest_band * smoothstep(0.02, 0.09, np.abs(x)) * smoothstep(-0.04, 0.06, z - j_spine1[2])
        rib_wave = np.sin((y - j_spine2[1]) * 145.0) * 0.0085
        q[:, 0] += np.sign(x) * rib_mask * rib_wave
        q[:, 2] += rib_mask * rib_wave * 0.7

        # Protruding spine vertebrae along the back
        spine_mask = torso_mask * smoothstep(0.055, 0.012, np.abs(x)) * smoothstep(0.02, -0.05, z - j_spine1[2])
        vertebrae = (0.5 + 0.5 * np.sin((y - j_pelvis[1]) * 160.0)) ** 2 * 0.020
        q[:, 2] -= spine_mask * vertebrae

        # 3. Emaciate legs (thin, spindly thighs and calves, bony knees)
        for j_hip, j_kn, j_an, sign in [(j_l_hip, j_l_kn, j_l_an, 1.0), (j_r_hip, j_r_kn, j_r_an, -1.0)]:
            leg_side = smoothstep(-0.02, 0.04, x * sign) * smoothstep(j_pelvis[1] + 0.06, j_pelvis[1] - 0.08, y)
            d_th, t_th, c_th = point_to_segment_dist(q, j_hip, j_kn)
            d_sh, t_sh, c_sh = point_to_segment_dist(q, j_kn, j_an)
            # Thin thigh & shin except around bony knee
            knee_keep = 1.0 - 0.55 * np.exp(-((y - j_kn[1]) / 0.06) ** 2)
            th_mask = leg_side * smoothstep(0.24, 0.04, d_th) * smoothstep(j_kn[1] - 0.04, j_kn[1] + 0.06, y)
            sh_mask = leg_side * smoothstep(0.18, 0.03, d_sh) * smoothstep(j_kn[1] + 0.04, j_kn[1] - 0.06, y) * smoothstep(j_an[1] - 0.02, j_an[1] + 0.06, y)
            q -= (q - c_th) * (th_mask * 0.34 * knee_keep)[:, None]
            q -= (q - c_sh) * (sh_mask * 0.32 * knee_keep)[:, None]
            # Bring legs slightly closer for a narrow uncanny stance
            q[:, 0] -= sign * leg_side * 0.045 * smoothstep(j_pelvis[1], j_an[1], y)

        # 4. Emaciate & elongate arms + stretch fingers into creepy claws
        for j_sh, j_el, j_ha, arm_u, is_a, sign in [
            (j_l_sh, j_l_el, j_l_ha, arm_l_u, is_l_arm, 1.0),
            (j_r_sh, j_r_el, j_r_ha, arm_r_u, is_r_arm, -1.0),
        ]:
            # Radial thinning around shoulder->elbow and elbow->hand
            d_ua, t_ua, c_ua = point_to_segment_dist(q, j_sh, j_el)
            d_fa, t_fa, c_fa = point_to_segment_dist(q, j_el, j_ha)
            ua_m = is_a * smoothstep(0.16, 0.02, d_ua) * smoothstep(1.0, 0.85, t_ua)
            fa_m = is_a * smoothstep(0.14, 0.02, d_fa) * smoothstep(0.0, 0.15, t_fa)
            q -= (q - c_ua) * (ua_m * 0.36)[:, None]
            q -= (q - c_fa) * (fa_m * 0.38)[:, None]

            # Elongate entire arm along arm_u (projection past shoulder)
            proj = np.dot(q - j_sh, arm_u)
            arm_stretch = np.clip(proj, 0.0, 1.2) * 0.38 * is_a
            # Also drop arms more downward (-Y) and slightly inward so they hang past knees
            hang_dir = np.array([sign * 0.18, -0.96, 0.20])
            hang_dir /= np.linalg.norm(hang_dir)
            q += np.outer(arm_stretch, hang_dir)

            # Extra finger elongation past wrist (proj > arm_l_len)
            wrist_proj = np.dot(j_ha - j_sh, arm_u)
            finger_excess = np.clip(proj - wrist_proj, 0.0, 0.5)
            finger_mask = is_a * smoothstep(wrist_proj - 0.02, wrist_proj + 0.03, proj)
            # Stretch fingers 1.35x extra (total ~2.35x normal finger length!) + slight claw curl
            claw_dir = np.array([sign * 0.10, -0.90, 0.42])
            claw_dir /= np.linalg.norm(claw_dir)
            q += np.outer(finger_excess * 1.45 * finger_mask, claw_dir)
            # Taper fingertips thin
            tip_t = smoothstep(0.04, 0.18, finger_excess) * finger_mask
            q[:, 0] -= sign * tip_t * 0.008

        # 5. Elongate neck & sculpt unsettling gaunt/wrong head & face
        head_mask = (1.0 - is_arm) * smoothstep(j_neck[1] - 0.04, j_neck[1] + 0.06, y)
        # Stretch neck upward slightly
        neck_stretch = smoothstep(j_neck[1] - 0.03, j_head[1] + 0.02, y) * (1.0 - is_arm) * 0.085
        q[:, 1] += neck_stretch
        # Thin the neck
        neck_band = (1.0 - is_arm) * np.exp(-((y - (j_neck[1] + 0.05)) / 0.075) ** 2)
        q[:, 0] -= x * neck_band * 0.28
        q[:, 2] -= (z - j_neck[2]) * neck_band * 0.22

        # Narrow cranium slightly and elongate jaw/face vertically for uncanny proportions
        face_mask = (1.0 - is_arm) * smoothstep(j_head[1] - 0.08, j_head[1] + 0.02, y)
        q[:, 0] -= x * face_mask * 0.10
        # Stretch lower face / jaw slightly downward
        jaw_stretch = face_mask * smoothstep(j_l_eye[1], j_jaw[1] - 0.04, y) * smoothstep(0.04, 0.14, z - j_head[2])
        q[:, 1] -= jaw_stretch * 0.035

        # Deepen eye sockets inward (-Z) so eyes sit in dark, hollow pits
        for j_eye in [j_l_eye, j_r_eye]:
            d_eye = np.linalg.norm(q - (j_eye + np.array([0.0, 0.085, 0.03])), axis=1)
            sock = smoothstep(0.055, 0.012, d_eye) * face_mask
            q[:, 2] -= sock * 0.032

        # Hollow out cheeks (cadaverous gauntness)
        for sx in [-1.0, 1.0]:
            cheek_pt = np.array([sx * 0.058, j_jaw[1] + 0.11, j_jaw[2] - 0.015])
            d_ch = np.linalg.norm(q - cheek_pt, axis=1)
            ch_m = smoothstep(0.065, 0.015, d_ch) * face_mask
            q[:, 0] -= sx * ch_m * 0.018
            q[:, 2] -= ch_m * 0.014

        # Depress & darken mouth cleft into an unsettling sunken slit
        mouth_pt = np.array([0.0, j_jaw[1] + 0.095, j_jaw[2] + 0.032])
        d_mo = np.sqrt(((q[:, 0] - mouth_pt[0]) / 0.042) ** 2 + ((q[:, 1] - mouth_pt[1]) / 0.026) ** 2 + ((q[:, 2] - mouth_pt[2]) / 0.045) ** 2)
        mo_m = smoothstep(1.0, 0.15, d_mo) * face_mask
        q[:, 2] -= mo_m * 0.026

        # 6. Hunched spine / forward kyphosis curve above waist
        hunch_t = smoothstep(j_pelvis[1] + 0.15, j_head[1] + 0.15, q[:, 1])
        q[:, 2] += (hunch_t ** 1.35) * 0.24
        q[:, 1] -= (hunch_t ** 1.8) * 0.12

        return q

    p_def = apply_morph(p)

    # Also compute deformed joint positions
    joint_names = [
        "Hips", "Spine", "Chest", "Neck", "Head", "Jaw",
        "Shoulder_L", "UpperArm_L", "Forearm_L", "Hand_L",
        "Shoulder_R", "UpperArm_R", "Forearm_R", "Hand_R",
        "Thigh_L", "Shin_L", "Foot_L",
        "Thigh_R", "Shin_R", "Foot_R",
    ]
    raw_map = {
        "Hips": j_pelvis,
        "Spine": j_spine2,
        "Chest": j_spine1,
        "Neck": j_neck,
        "Head": j_head,
        "Jaw": j_jaw,
        "Shoulder_L": to_m(joints_raw["joint-l-clavicle"]),
        "UpperArm_L": j_l_sh,
        "Forearm_L": j_l_el,
        "Hand_L": j_l_ha,
        "Shoulder_R": to_m(joints_raw["joint-r-clavicle"]),
        "UpperArm_R": j_r_sh,
        "Forearm_R": j_r_el,
        "Hand_R": j_r_ha,
        "Thigh_L": j_l_hip,
        "Shin_L": j_l_kn,
        "Foot_L": j_l_an,
        "Thigh_R": j_r_hip,
        "Shin_R": j_r_kn,
        "Foot_R": j_r_an,
    }
    j_arr = np.array([raw_map[k] for k in joint_names], dtype=np.float64)
    j_def_arr = apply_morph(j_arr)
    # Re-ground feet to y=0
    min_y = float(p_def[:, 1].min())
    p_def[:, 1] -= min_y
    j_def_arr[:, 1] -= min_y

    # Eye centers (recessed inside sockets)
    eye_raw = np.array([j_l_eye, j_r_eye], dtype=np.float64)
    eye_def = apply_morph(eye_raw)
    eye_def[:, 1] -= min_y
    eye_def[:, 2] -= 0.006  # recessed slightly inside the darkened socket

    joints_def = {name: j_def_arr[i] for i, name in enumerate(joint_names)}
    return p_def, joints_def, joint_names, eye_def


def compute_normals(verts, tris):
    v0 = verts[tris[:, 0]]
    v1 = verts[tris[:, 1]]
    v2 = verts[tris[:, 2]]
    fn = np.cross(v1 - v0, v2 - v0)
    vn = np.zeros_like(verts)
    np.add.at(vn, tris[:, 0], fn)
    np.add.at(vn, tris[:, 1], fn)
    np.add.at(vn, tris[:, 2], fn)
    lens = np.linalg.norm(vn, axis=1, keepdims=True) + 1e-12
    return (vn / lens).astype(np.float32)


def compute_skin_weights(verts, joints, joint_names):
    """
    Compute clean 4-bone skinning weights (JOINTS_0 uint16x4, WEIGHTS_0 float32x4)
    using anatomical bone-segment capsules.
    """
    idx = {name: i for i, name in enumerate(joint_names)}
    # Define bone segments (bone_idx, start_pos, end_pos, radius_scale, side_mask)
    j = joints
    def ext(a, b, f=0.35):
        return b + (b - a) * f

    segments = [
        (idx["Hips"], j["Hips"] - np.array([0, 0.12, 0]), j["Spine"], 1.15, 0),
        (idx["Spine"], j["Spine"], j["Chest"], 1.15, 0),
        (idx["Chest"], j["Chest"], j["Neck"], 1.20, 0),
        (idx["Neck"], j["Neck"], j["Head"], 0.85, 0),
        (idx["Head"], j["Head"], j["Head"] + np.array([0, 0.24, 0.04]), 1.10, 0),
        (idx["Jaw"], j["Jaw"] - np.array([0, 0.02, 0.02]), j["Jaw"] + np.array([0, -0.05, 0.07]), 0.65, 0),
        (idx["Shoulder_L"], j["Shoulder_L"], j["UpperArm_L"], 0.85, 1),
        (idx["UpperArm_L"], j["UpperArm_L"], j["Forearm_L"], 0.85, 1),
        (idx["Forearm_L"], j["Forearm_L"], j["Hand_L"], 0.80, 1),
        (idx["Hand_L"], j["Hand_L"], ext(j["Forearm_L"], j["Hand_L"], 0.95), 0.95, 1),
        (idx["Shoulder_R"], j["Shoulder_R"], j["UpperArm_R"], 0.85, -1),
        (idx["UpperArm_R"], j["UpperArm_R"], j["Forearm_R"], 0.85, -1),
        (idx["Forearm_R"], j["Forearm_R"], j["Hand_R"], 0.80, -1),
        (idx["Hand_R"], j["Hand_R"], ext(j["Forearm_R"], j["Hand_R"], 0.95), 0.95, -1),
        (idx["Thigh_L"], j["Thigh_L"], j["Shin_L"], 0.90, 1),
        (idx["Shin_L"], j["Shin_L"], j["Foot_L"], 0.85, 1),
        (idx["Foot_L"], j["Foot_L"], j["Foot_L"] + np.array([0, -0.06, 0.22]), 0.90, 1),
        (idx["Thigh_R"], j["Thigh_R"], j["Shin_R"], 0.90, -1),
        (idx["Shin_R"], j["Shin_R"], j["Foot_R"], 0.85, -1),
        (idx["Foot_R"], j["Foot_R"], j["Foot_R"] + np.array([0, -0.06, 0.22]), 0.90, -1),
    ]

    n = len(verts)
    num_bones = len(joint_names)
    weights = np.zeros((n, num_bones), dtype=np.float64)

    for b_idx, a, b, rad, side in segments:
        d, t, _ = point_to_segment_dist(verts, a, b)
        # Sharp inverse-distance falloff for crisp limb separation
        w = np.exp(-((d / (0.095 * rad)) ** 2.2))
        if side == 1:
            w *= smoothstep(-0.03, 0.03, verts[:, 0])
        elif side == -1:
            w *= smoothstep(-0.03, 0.03, -verts[:, 0])
        # Restrict Jaw to lower front face only
        if b_idx == idx["Jaw"]:
            jaw_y = j["Jaw"][1]
            jaw_z = j["Jaw"][2]
            w *= smoothstep(jaw_y + 0.045, jaw_y + 0.005, verts[:, 1]) * smoothstep(jaw_z - 0.04, jaw_z + 0.01, verts[:, 2]) * smoothstep(0.08, 0.03, np.abs(verts[:, 0]))
        weights[:, b_idx] = np.maximum(weights[:, b_idx], w)

    # Pick top 4 weights per vertex
    top4_idx = np.argsort(-weights, axis=1)[:, :4]
    top4_w = np.take_along_axis(weights, top4_idx, axis=1)
    s = top4_w.sum(axis=1, keepdims=True)
    # Fallback to Hips if zero
    zero_mask = (s[:, 0] < 1e-8)
    top4_w[zero_mask] = [1.0, 0.0, 0.0, 0.0]
    top4_idx[zero_mask] = [0, 0, 0, 0]
    s = top4_w.sum(axis=1, keepdims=True)
    top4_w = (top4_w / s).astype(np.float32)

    return top4_idx.astype(np.uint16), top4_w


def compute_vertex_colors(verts, joints, eye_def):
    """
    Pale, sickly ashen/grey-green clammy skin with darkened eye sockets,
    mouth cavity, rib shadows, bruised joints, and blackened claw tips.
    """
    n = len(verts)
    # Base pale corpse-ashen tone
    base = np.tile(np.array([0.52, 0.50, 0.47, 1.0], dtype=np.float32), (n, 1))

    # Subtle mottled noise based on 3D coords
    mottle = (
        0.5 * np.sin(verts[:, 0] * 31.0 + verts[:, 1] * 17.0) * np.cos(verts[:, 2] * 29.0)
        + 0.3 * np.sin(verts[:, 1] * 63.0 - verts[:, 0] * 47.0)
        + 0.2 * np.cos(verts[:, 2] * 83.0 + verts[:, 1] * 41.0)
    )
    base[:, 0] += mottle * 0.045
    base[:, 1] += mottle * 0.042
    base[:, 2] += mottle * 0.038

    # Darken lower legs/feet with grime
    grime = smoothstep(0.55, 0.0, verts[:, 1])
    base[:, :3] *= (1.0 - 0.52 * grime)[:, None]

    # Darken hands/claws (stained, necrotic)
    for hk in ["Hand_L", "Hand_R"]:
        dh = np.linalg.norm(verts - joints[hk], axis=1)
        hm = smoothstep(0.32, 0.08, dh) * smoothstep(joints[hk][1] + 0.08, joints[hk][1] - 0.14, verts[:, 1])
        base[:, 0] *= (1.0 - 0.55 * hm)
        base[:, 1] *= (1.0 - 0.62 * hm)
        base[:, 2] *= (1.0 - 0.60 * hm)

    # Deeply darkened hollow eye sockets
    for ep in eye_def:
        de = np.linalg.norm(verts - ep, axis=1)
        sm = smoothstep(0.055, 0.015, de)
        base[:, :3] *= (1.0 - 0.88 * sm)[:, None]

    # Darkened mouth hollow
    mouth_c = joints["Jaw"] + np.array([0.0, 0.045, 0.045])
    dm = np.linalg.norm(verts - mouth_c, axis=1)
    mm = smoothstep(0.065, 0.018, dm)
    base[:, :3] *= (1.0 - 0.85 * mm)[:, None]

    # Darken armpits & rib recesses slightly
    rib_shadow = np.clip(-np.sin((verts[:, 1] - joints["Spine"][1]) * 145.0), 0.0, 1.0) * smoothstep(joints["Hips"][1], joints["Chest"][1], verts[:, 1]) * smoothstep(joints["Neck"][1], joints["Chest"][1], verts[:, 1])
    base[:, :3] *= (1.0 - 0.18 * rib_shadow)[:, None]

    return np.clip(base, 0.02, 1.0).astype(np.float32)


def make_procedural_skin_textures():
    """Generate 512x512 clammy mottled skin albedo PNG and normal map PNG."""
    sz = 512
    rng = np.random.default_rng(404)
    # Multi-octave seamless-ish value noise
    grid = np.zeros((sz, sz), dtype=np.float32)
    for freq, amp in [(8, 0.45), (16, 0.25), (32, 0.16), (64, 0.09), (128, 0.05)]:
        small = rng.random((freq, freq), dtype=np.float32)
        im = Image.fromarray((small * 255).astype(np.uint8)).resize((sz, sz), Image.BICUBIC)
        grid += (np.asarray(im, dtype=np.float32) / 255.0) * amp

    # Vein-like ridges: abs(noise - 0.5) sharp dark lines
    veins = 1.0 - np.clip(np.abs(grid - 0.5) * 14.0, 0.0, 1.0)
    veins = veins ** 2.5

    # Albedo: pale cold sickly flesh with subtle bruised veins
    r = np.clip(0.58 + (grid - 0.5) * 0.22 - veins * 0.18, 0.08, 0.92)
    g = np.clip(0.56 + (grid - 0.5) * 0.20 - veins * 0.15, 0.08, 0.90)
    b = np.clip(0.52 + (grid - 0.5) * 0.18 - veins * 0.08, 0.08, 0.88)
    albedo_arr = np.stack([r, g, b], axis=-1)
    albedo_im = Image.fromarray((albedo_arr * 255).astype(np.uint8), mode="RGB")
    buf_a = io.BytesIO()
    albedo_im.save(buf_a, format="PNG", optimize=True)

    # Normal map from height (grid + veins)
    h = grid * 0.7 + veins * 0.35
    dx = np.roll(h, -1, axis=1) - np.roll(h, 1, axis=1)
    dy = np.roll(h, -1, axis=0) - np.roll(h, 1, axis=0)
    strength = 4.5
    nx = -dx * strength
    ny = -dy * strength
    nz = np.ones_like(h)
    nl = np.sqrt(nx * nx + ny * ny + nz * nz) + 1e-8
    norm_arr = np.stack([(nx / nl) * 0.5 + 0.5, (ny / nl) * 0.5 + 0.5, (nz / nl) * 0.5 + 0.5], axis=-1)
    norm_im = Image.fromarray((norm_arr * 255).astype(np.uint8), mode="RGB")
    buf_n = io.BytesIO()
    norm_im.save(buf_n, format="PNG", optimize=True)

    # MetallicRoughness (G=roughness wet 0.22..0.48, B=metallic 0.0)
    rough = np.clip(0.24 + grid * 0.28 - veins * 0.10, 0.18, 0.58)
    mr_arr = np.stack([np.zeros_like(rough), rough, np.zeros_like(rough)], axis=-1)
    mr_im = Image.fromarray((mr_arr * 255).astype(np.uint8), mode="RGB")
    buf_mr = io.BytesIO()
    mr_im.save(buf_mr, format="PNG", optimize=True)

    return buf_a.getvalue(), buf_n.getvalue(), buf_mr.getvalue()


def make_eye_spheres(eye_def, head_bone_idx):
    """Build two recessed small wet eyeballs attached 100% to the Head bone."""
    verts = []
    norms = []
    tris = []
    uvs = []
    r = 0.0145
    lat_n, lon_n = 8, 12
    for center in eye_def:
        base_v = len(verts)
        for i in range(lat_n + 1):
            phi = math.pi * i / lat_n
            for j in range(lon_n + 1):
                theta = 2.0 * math.pi * j / lon_n
                nx = math.sin(phi) * math.cos(theta)
                ny = math.cos(phi)
                nz = math.sin(phi) * math.sin(theta)
                verts.append([center[0] + r * nx, center[1] + r * ny, center[2] + r * nz])
                norms.append([nx, ny, nz])
                uvs.append([j / lon_n, i / lat_n])
        for i in range(lat_n):
            for j in range(lon_n):
                a = base_v + i * (lon_n + 1) + j
                b = a + lon_n + 1
                tris.append([a, b, a + 1])
                tris.append([b, b + 1, a + 1])
    v = np.array(verts, dtype=np.float32)
    n = np.array(norms, dtype=np.float32)
    t = np.array(tris, dtype=np.uint32)
    u = np.array(uvs, dtype=np.float32)
    j0 = np.zeros((len(v), 4), dtype=np.uint16)
    j0[:, 0] = head_bone_idx
    w0 = np.zeros((len(v), 4), dtype=np.float32)
    w0[:, 0] = 1.0
    return v, n, u, t, j0, w0


def write_glb(out_path, body_data, eye_data, joints_def, joint_names, textures):
    bin_buf = bytearray()
    buffer_views = []
    accessors = []

    def pad4():
        rem = len(bin_buf) % 4
        if rem:
            bin_buf.extend(bytes(4 - rem))

    def add_view(raw_bytes, target=None):
        pad4()
        offset = len(bin_buf)
        bin_buf.extend(raw_bytes)
        bv = {"buffer": 0, "byteOffset": offset, "byteLength": len(raw_bytes)}
        if target is not None:
            bv["target"] = target
        idx = len(buffer_views)
        buffer_views.append(bv)
        return idx

    def add_accessor(arr, comp_type, acc_type, target=None, include_minmax=False):
        raw = np.ascontiguousarray(arr).tobytes()
        bv_idx = add_view(raw, target=target)
        acc = {
            "bufferView": bv_idx,
            "componentType": comp_type,
            "count": len(arr),
            "type": acc_type,
        }
        if include_minmax:
            acc["min"] = [float(x) for x in arr.min(axis=0)]
            acc["max"] = [float(x) for x in arr.max(axis=0)]
        idx = len(accessors)
        accessors.append(acc)
        return idx

    # Embed textures
    albedo_png, normal_png, mr_png = textures
    img_a = add_view(albedo_png)
    img_n = add_view(normal_png)
    img_mr = add_view(mr_png)

    # Body primitive accessors
    bv_pos, bv_norm, bv_uv, bv_col, bv_tris, bv_j0, bv_w0 = body_data
    acc_b_pos = add_accessor(bv_pos, 5126, "VEC3", target=34962, include_minmax=True)
    acc_b_norm = add_accessor(bv_norm, 5126, "VEC3", target=34962)
    acc_b_uv = add_accessor(bv_uv, 5126, "VEC2", target=34962)
    acc_b_col = add_accessor(bv_col, 5126, "VEC4", target=34962)
    acc_b_j0 = add_accessor(bv_j0, 5123, "VEC4", target=34962)
    acc_b_w0 = add_accessor(bv_w0, 5126, "VEC4", target=34962)
    acc_b_idx = add_accessor(bv_tris.reshape(-1).astype(np.uint32), 5125, "SCALAR", target=34963)

    # Eye primitive accessors
    ev_pos, ev_norm, ev_uv, ev_tris, ev_j0, ev_w0 = eye_data
    acc_e_pos = add_accessor(ev_pos, 5126, "VEC3", target=34962, include_minmax=True)
    acc_e_norm = add_accessor(ev_norm, 5126, "VEC3", target=34962)
    acc_e_uv = add_accessor(ev_uv, 5126, "VEC2", target=34962)
    acc_e_j0 = add_accessor(ev_j0, 5123, "VEC4", target=34962)
    acc_e_w0 = add_accessor(ev_w0, 5126, "VEC4", target=34962)
    acc_e_idx = add_accessor(ev_tris.reshape(-1).astype(np.uint32), 5125, "SCALAR", target=34963)

    # Skeleton hierarchy
    parents = {
        "Hips": None,
        "Spine": "Hips",
        "Chest": "Spine",
        "Neck": "Chest",
        "Head": "Neck",
        "Jaw": "Head",
        "Shoulder_L": "Chest",
        "UpperArm_L": "Shoulder_L",
        "Forearm_L": "UpperArm_L",
        "Hand_L": "Forearm_L",
        "Shoulder_R": "Chest",
        "UpperArm_R": "Shoulder_R",
        "Forearm_R": "UpperArm_R",
        "Hand_R": "Forearm_R",
        "Thigh_L": "Hips",
        "Shin_L": "Thigh_L",
        "Foot_L": "Shin_L",
        "Thigh_R": "Hips",
        "Shin_R": "Thigh_R",
        "Foot_R": "Shin_R",
    }

    # Node 0: Root, Node 1: SkinnedMesh, Nodes 2..2+N-1: Skeleton joints
    nodes = [
        {"name": "StalkerRoot", "children": [1, 2]},
        {"name": "StalkerMesh", "mesh": 0, "skin": 0},
    ]
    j_node_idx = {name: 2 + i for i, name in enumerate(joint_names)}
    children_map = {name: [] for name in joint_names}
    for name in joint_names:
        par = parents[name]
        if par is not None:
            children_map[par].append(j_node_idx[name])

    # Inverse bind matrices (column-major 4x4 float32): translation by -world_joint_pos
    ibms = []
    for name in joint_names:
        pos = joints_def[name]
        par = parents[name]
        local_pos = pos if par is None else (pos - joints_def[par])
        node = {
            "name": name,
            "translation": [float(local_pos[0]), float(local_pos[1]), float(local_pos[2])],
        }
        if children_map[name]:
            node["children"] = children_map[name]
        nodes.append(node)

        # Column-major translation matrix T(-pos)
        m = np.eye(4, dtype=np.float32)
        m[3, 0] = -float(pos[0])
        m[3, 1] = -float(pos[1])
        m[3, 2] = -float(pos[2])
        ibms.append(m)

    ibms_arr = np.array(ibms, dtype=np.float32)
    acc_ibm = add_accessor(ibms_arr, 5126, "MAT4")

    gltf = {
        "asset": {"version": "2.0", "generator": "Vibe Horror Kit Stalker Builder"},
        "scene": 0,
        "scenes": [{"name": "StalkerScene", "nodes": [0]}],
        "nodes": nodes,
        "skins": [
            {
                "name": "StalkerSkeleton",
                "inverseBindMatrices": acc_ibm,
                "skeleton": 2,
                "joints": [j_node_idx[n] for n in joint_names],
            }
        ],
        "images": [
            {"mimeType": "image/png", "bufferView": img_a},
            {"mimeType": "image/png", "bufferView": img_n},
            {"mimeType": "image/png", "bufferView": img_mr},
        ],
        "samplers": [{"magFilter": 9729, "minFilter": 9987, "wrapS": 10497, "wrapT": 10497}],
        "textures": [
            {"sampler": 0, "source": 0},
            {"sampler": 0, "source": 1},
            {"sampler": 0, "source": 2},
        ],
        "materials": [
            {
                "name": "StalkerWetSkin",
                "pbrMetallicRoughness": {
                    "baseColorTexture": {"index": 0},
                    "metallicRoughnessTexture": {"index": 2},
                    "baseColorFactor": [0.92, 0.90, 0.88, 1.0],
                    "metallicFactor": 0.0,
                    "roughnessFactor": 0.85,
                },
                "normalTexture": {"index": 1, "scale": 1.15},
            },
            {
                "name": "StalkerEyeGlint",
                "pbrMetallicRoughness": {
                    "baseColorFactor": [0.08, 0.08, 0.09, 1.0],
                    "metallicFactor": 0.1,
                    "roughnessFactor": 0.06,
                },
                "emissiveFactor": [0.22, 0.24, 0.26],
            },
        ],
        "meshes": [
            {
                "name": "StalkerBodyMesh",
                "primitives": [
                    {
                        "attributes": {
                            "POSITION": acc_b_pos,
                            "NORMAL": acc_b_norm,
                            "TEXCOORD_0": acc_b_uv,
                            "COLOR_0": acc_b_col,
                            "JOINTS_0": acc_b_j0,
                            "WEIGHTS_0": acc_b_w0,
                        },
                        "indices": acc_b_idx,
                        "material": 0,
                    },
                    {
                        "attributes": {
                            "POSITION": acc_e_pos,
                            "NORMAL": acc_e_norm,
                            "TEXCOORD_0": acc_e_uv,
                            "JOINTS_0": acc_e_j0,
                            "WEIGHTS_0": acc_e_w0,
                        },
                        "indices": acc_e_idx,
                        "material": 1,
                    },
                ],
            }
        ],
        "accessors": accessors,
        "bufferViews": buffer_views,
        "buffers": [{"byteLength": len(bin_buf)}],
    }

    pad4()
    json_bytes = json.dumps(gltf, separators=(",", ":")).encode("utf-8")
    while len(json_bytes) % 4:
        json_bytes += b" "

    total_len = 12 + 8 + len(json_bytes) + 8 + len(bin_buf)
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    with open(out_path, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, total_len))
        f.write(struct.pack("<II", len(json_bytes), 0x4E4F534A))
        f.write(json_bytes)
        f.write(struct.pack("<II", len(bin_buf), 0x004E4942))
        f.write(bin_buf)

    print(f"Wrote {out_path}: {total_len/1024:.1f} KB, body_verts={len(bv_pos)}, body_tris={len(bv_tris)}, bones={len(joint_names)}")


def main():
    verts, uvs, g_faces, g_verts = parse_obj(MH_OBJ)
    # Extract joint centers from joint-* groups
    joints_raw = {}
    for g, vset in g_verts.items():
        if g.startswith("joint-") and vset:
            joints_raw[g] = verts[list(vset)].mean(axis=0)

    # Compact body mesh vertices + UVs
    body_faces = g_faces["body"]
    v_map = {}
    compact_v = []
    compact_uv = []
    compact_tris = []
    for tri in body_faces:
        out_tri = []
        for vi, ti in tri:
            key = (vi, ti)
            if key not in v_map:
                v_map[key] = len(compact_v)
                compact_v.append(verts[vi])
                compact_uv.append(uvs[ti] if ti < len(uvs) else [0.0, 0.0])
            out_tri.append(v_map[key])
        compact_tris.append(out_tri)

    bv = np.array(compact_v, dtype=np.float64)
    buv = np.array(compact_uv, dtype=np.float32)
    btris = np.array(compact_tris, dtype=np.uint32)

    bv_def, joints_def, joint_names, eye_def = deform_stalker(bv, joints_raw)
    bnorm = compute_normals(bv_def, btris)
    bcol = compute_vertex_colors(bv_def, joints_def, eye_def)
    bj0, bw0 = compute_skin_weights(bv_def, joints_def, joint_names)

    head_idx = joint_names.index("Head")
    eye_data = make_eye_spheres(eye_def, head_idx)
    textures = make_procedural_skin_textures()

    body_data = (bv_def.astype(np.float32), bnorm, buv, bcol, btris, bj0, bw0)
    write_glb(OUT_GLB, body_data, eye_data, joints_def, joint_names, textures)


if __name__ == "__main__":
    main()
