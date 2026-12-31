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
        q[:, 0] -= x * torso_mask * (0.40 * waist_band + 0.16 * chest_band)
        q[:, 2] -= (z - j_pelvis[2]) * torso_mask * (0.46 * waist_band + 0.20 * chest_band)
        # Suck the belly inward under the ribcage
        belly = torso_mask * np.exp(-((y - (j_pelvis[1] + 0.16)) / 0.13) ** 2) * smoothstep(j_pelvis[2] - 0.02, j_pelvis[2] + 0.06, z)
        q[:, 2] -= belly * 0.045

        # Prominent ribcage ridges on front/sides of chest
        rib_mask = torso_mask * chest_band * smoothstep(0.02, 0.09, np.abs(x)) * smoothstep(-0.04, 0.06, z - j_spine1[2])
        rib_wave = np.sin((y - j_spine2[1]) * 145.0) * 0.022
        q[:, 0] += np.sign(x) * rib_mask * rib_wave
        q[:, 2] += rib_mask * rib_wave * 0.7

        # Protruding spine vertebrae along the back
        spine_mask = torso_mask * smoothstep(0.055, 0.012, np.abs(x)) * smoothstep(0.02, -0.05, z - j_spine1[2])
        vertebrae = (0.5 + 0.5 * np.sin((y - j_pelvis[1]) * 160.0)) ** 2 * 0.030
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
            q -= (q - c_th) * (th_mask * 0.32 * knee_keep)[:, None]
            q -= (q - c_sh) * (sh_mask * 0.30 * knee_keep)[:, None]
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
            q -= (q - c_ua) * (ua_m * 0.34)[:, None]
            q -= (q - c_fa) * (fa_m * 0.36)[:, None]

            # Elongate entire arm along arm_u (projection past shoulder)
            proj = np.dot(q - j_sh, arm_u)
            arm_stretch = np.clip(proj, 0.0, 1.4) * 0.62 * is_a
            # Also drop arms more downward (-Y) and slightly inward so they hang past knees
            hang_dir = np.array([sign * 0.10, -0.985, 0.12])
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

        # 4b. Lengthen the legs: everything below the pelvis drops, knees stay knobbly
        leg_len = smoothstep(j_pelvis[1] + 0.02, j_pelvis[1] - 0.25, y) * (1.0 - is_arm)
        q[:, 1] -= leg_len * 0.16 * np.clip((j_pelvis[1] - y) / max(j_pelvis[1] - 0.0, 0.1), 0.0, 1.0) * 1.0

        # 5. Elongate neck & sculpt unsettling gaunt/wrong head & face
        head_mask = (1.0 - is_arm) * smoothstep(j_neck[1] - 0.04, j_neck[1] + 0.06, y)
        # Stretch neck upward slightly
        neck_stretch = smoothstep(j_neck[1] - 0.05, j_head[1] - 0.02, y) * (1.0 - is_arm) * 0.20
        q[:, 1] += neck_stretch
        # Thin the neck
        neck_band = (1.0 - is_arm) * np.exp(-((y - (j_neck[1] + 0.05)) / 0.075) ** 2)
        q[:, 0] -= x * neck_band * 0.36
        q[:, 2] -= (z - j_neck[2]) * neck_band * 0.30
        # Visible sternocleidomastoid tendons: two ridges on the front of the neck
        for sx in [-1.0, 1.0]:
            td = np.abs(x - sx * 0.028) + np.abs(y - (j_neck[1] + 0.06)) * 0.35
            tm = neck_band * smoothstep(0.022, 0.004, td) * smoothstep(j_neck[2] - 0.01, j_neck[2] + 0.03, z)
            q[:, 2] += tm * 0.010

        # Narrow cranium slightly and elongate jaw/face vertically for uncanny proportions
        face_mask = (1.0 - is_arm) * smoothstep(j_head[1] - 0.08, j_head[1] + 0.02, y)
        q[:, 0] -= x * face_mask * 0.16
        # Stretch lower face / jaw slightly downward
        jaw_stretch = face_mask * smoothstep(j_l_eye[1], j_jaw[1] - 0.04, y) * smoothstep(0.04, 0.14, z - j_head[2])
        q[:, 1] -= jaw_stretch * 0.035

        # Deepen eye sockets inward (-Z) so eyes sit in dark, hollow pits
        for j_eye in [j_l_eye, j_r_eye]:
            d_eye = np.linalg.norm(q - (j_eye + np.array([0.0, 0.085, 0.03])), axis=1)
            sock = smoothstep(0.055, 0.012, d_eye) * face_mask
            q[:, 2] -= sock * 0.040

        # Hollow out cheeks (cadaverous gauntness)
        for sx in [-1.0, 1.0]:
            cheek_pt = np.array([sx * 0.058, j_jaw[1] + 0.11, j_jaw[2] - 0.015])
            d_ch = np.linalg.norm(q - cheek_pt, axis=1)
            ch_m = smoothstep(0.065, 0.015, d_ch) * face_mask
            q[:, 0] -= sx * ch_m * 0.024
            q[:, 2] -= ch_m * 0.022

        # Depress & darken mouth cleft into an unsettling sunken slit
        mouth_pt = np.array([0.0, j_jaw[1] + 0.095, j_jaw[2] + 0.032])
        d_mo = np.sqrt(((q[:, 0] - mouth_pt[0]) / 0.042) ** 2 + ((q[:, 1] - mouth_pt[1]) / 0.026) ** 2 + ((q[:, 2] - mouth_pt[2]) / 0.045) ** 2)
        mo_m = smoothstep(1.0, 0.15, d_mo) * face_mask
        q[:, 2] -= mo_m * 0.026

        # 5b. Strip the healthy, feminine silhouette: flatten the breasts, narrow the wide hips
        # and flatten the buttocks so the pelvis reads as bare bone under skin.
        breast = torso_mask * np.exp(-((y - (j_spine1[1] - 0.06)) / 0.11) ** 2) * smoothstep(j_spine1[2] + 0.02, j_spine1[2] + 0.10, z)
        q[:, 2] -= breast * 0.075
        hip_band = (1.0 - is_arm) * smoothstep(j_pelvis[1] - 0.30, j_pelvis[1] - 0.20, y) * smoothstep(j_pelvis[1] + 0.20, j_pelvis[1] + 0.08, y)
        hip_cx = j_pelvis[0]
        q[:, 0] -= (x - hip_cx) * hip_band * 0.34
        back_hip = hip_band * smoothstep(j_pelvis[2] - 0.02, j_pelvis[2] - 0.09, z)
        q[:, 2] += back_hip * 0.045
        # Pelvic bone ridges: hip bones jut out at the front sides
        for sx in [-1.0, 1.0]:
            hb = hip_band * np.exp(-(((x - hip_cx) - sx * 0.075) / 0.035) ** 2) * np.exp(-((y - (j_pelvis[1] + 0.03)) / 0.05) ** 2) * smoothstep(j_pelvis[2], j_pelvis[2] + 0.08, z)
            q[:, 2] += hb * 0.012

        # 5c. Gaunt skull: hollow temples, sunken cheeks already done, bony brow ridge, flattened nose
        skull = face_mask
        for sx in [-1.0, 1.0]:
            tp = np.array([j_head[0] + sx * 0.075, j_l_eye[1] + 0.06, j_head[2] + 0.02])
            dt = np.linalg.norm(q - tp, axis=1)
            q[:, 0] -= sx * smoothstep(0.06, 0.01, dt) * skull * 0.014
        # nose: pull the tip back toward the face so it reads eroded rather than healthy
        nose_c = np.array([j_mouth[0], j_l_eye[1] - 0.045, 0.0])
        dn = np.sqrt(((q[:, 0] - j_mouth[0]) / 0.022) ** 2 + ((q[:, 1] - (j_l_eye[1] - 0.05)) / 0.035) ** 2)
        nose_m = smoothstep(1.0, 0.2, dn) * skull * smoothstep(j_head[2] + 0.12, j_head[2] + 0.17, z)
        q[:, 2] -= nose_m * 0.016

        # 5d. Stretched, slack jaw. The face is pitched down by the hunch, so open the mouth by
        # rotating the mandible about the jaw joint (axis = across the face) instead of sliding in Y.
        fwd = np.array([0.0, 0.30, 0.954])          # face forward direction (down-forward)
        up_f = np.array([0.0, 0.954, -0.30])        # face up direction
        rel = q - j_jaw
        h_f = rel @ up_f                            # height along the face, 0 at jaw joint
        d_f = rel @ fwd                             # depth toward the front of the face
        lateral = np.abs(x - j_jaw[0])
        # mandible: below the lip line (~0.13 above jaw joint along the face), front half of the head, between the ears
        mand = skull * smoothstep(0.150, 0.128, h_f) * smoothstep(0.02, 0.09, d_f) * smoothstep(0.085, 0.060, lateral)
        # fade toward the jaw hinge so the cheeks stay attached
        mand *= smoothstep(-0.02, 0.05, d_f + 0.05)
        ang_j = -0.72 * mand                        # negative: chin swings down and back
        c_, s_ = np.cos(ang_j), np.sin(ang_j)
        h2 = h_f * c_ - d_f * s_
        d2 = h_f * s_ + d_f * c_
        q += np.outer(h2 - h_f, up_f) + np.outer(d2 - d_f, fwd)
        # stretch the mandible downward a little more for a too-long chin
        q += np.outer(-mand * 0.018, up_f)

        # 6. Hunched spine / forward kyphosis curve above waist
        hunch_t = smoothstep(j_pelvis[1] + 0.15, j_head[1] + 0.15, q[:, 1])
        q[:, 2] += (hunch_t ** 1.35) * 0.30
        q[:, 1] -= (hunch_t ** 1.8) * 0.15
        # Slight lateral lean of the upper body and a twist of the shoulders
        lean = (hunch_t ** 1.5)
        q[:, 0] += lean * 0.045
        ang = lean * 0.16
        cx = q[:, 0].copy(); cz = q[:, 2].copy()
        piv_z = j_spine1[2]
        q[:, 0] = cx * np.cos(ang) + (cz - piv_z) * np.sin(ang)
        q[:, 2] = -cx * np.sin(ang) + (cz - piv_z) * np.cos(ang) + piv_z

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
    eye_def[:, 2] += 0.0125  # sit in the socket opening so the eye itself is visible

    joints_def = {name: j_def_arr[i] for i, name in enumerate(joint_names)}

    def morph_raw(raw_pts):
        qq = np.array(raw_pts, dtype=np.float64).copy()
        qq[:, 1] -= y_min
        qq *= scale_base
        qq = apply_morph(qq)
        qq[:, 1] -= min_y
        return qq

    return p_def, joints_def, joint_names, eye_def, morph_raw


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
    base = np.tile(np.array([0.50, 0.49, 0.475, 1.0], dtype=np.float32), (n, 1))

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
        base[:, :3] *= (1.0 - 0.78 * sm)[:, None]

    # Cracked lips: short radial splits around the mouth, dark in the cracks
    lip_c = joints["Jaw"] + np.array([0.0, 0.045, 0.045])
    rel = verts - lip_c
    ang = np.arctan2(rel[:, 1], rel[:, 0])
    rad = np.sqrt(rel[:, 0] ** 2 + (rel[:, 1] * 0.8) ** 2)
    ring = smoothstep(0.028, 0.040, rad) * smoothstep(0.085, 0.055, rad) * smoothstep(lip_c[2] - 0.03, lip_c[2] + 0.01, verts[:, 2])
    splits = np.clip(1.0 - np.abs(np.sin(ang * 9.0 + np.sin(ang * 3.0))) * 6.0, 0.0, 1.0)
    splits2 = np.clip(1.0 - np.abs(np.sin(ang * 14.0 + 1.3)) * 8.0, 0.0, 1.0) * 0.7
    crack = ring * np.maximum(splits, splits2)
    base[:, 0] *= (1.0 - 0.72 * crack)
    base[:, 1] *= (1.0 - 0.78 * crack)
    base[:, 2] *= (1.0 - 0.76 * crack)
    lip = ring * 0.55
    base[:, 1] *= (1.0 - 0.18 * lip)
    base[:, 2] *= (1.0 - 0.22 * lip)

    # Darkened mouth hollow
    mouth_c = joints["Jaw"] + np.array([0.0, 0.045, 0.045])
    dm = np.linalg.norm(verts - mouth_c, axis=1)
    mm = smoothstep(0.065, 0.018, dm)
    base[:, :3] *= (1.0 - 0.85 * mm)[:, None]

    # Darken armpits & rib recesses slightly
    rib_shadow = np.clip(-np.sin((verts[:, 1] - joints["Spine"][1]) * 145.0), 0.0, 1.0) * smoothstep(joints["Hips"][1], joints["Chest"][1], verts[:, 1]) * smoothstep(joints["Neck"][1], joints["Chest"][1], verts[:, 1])
    base[:, :3] *= (1.0 - 0.18 * rib_shadow)[:, None]

    return np.clip(base, 0.02, 1.0).astype(np.float32)


def _tileable_noise(sz, freq, rng):
    g = rng.random((freq, freq)).astype(np.float32)
    ys = np.linspace(0, freq, sz, endpoint=False)
    xs = np.linspace(0, freq, sz, endpoint=False)
    y0 = np.floor(ys).astype(int); x0 = np.floor(xs).astype(int)
    fy = (ys - y0)[:, None]; fx = (xs - x0)[None, :]
    fy = fy * fy * (3 - 2 * fy); fx = fx * fx * (3 - 2 * fx)
    y1 = (y0 + 1) % freq; x1 = (x0 + 1) % freq
    a = g[np.ix_(y0, x0)]; b = g[np.ix_(y0, x1)]
    c = g[np.ix_(y1, x0)]; d = g[np.ix_(y1, x1)]
    return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy


def make_procedural_skin_textures(out_dir=None):
    """Tileable 1024px dead-skin detail: pores, fine wrinkles, veins."""
    sz = 1024
    rng = np.random.default_rng(404)
    macro = sum(_tileable_noise(sz, f, rng) * a for f, a in [(4, 0.5), (8, 0.3), (16, 0.2)])
    meso = sum(_tileable_noise(sz, f, rng) * a for f, a in [(32, 0.5), (64, 0.3), (128, 0.2)])
    pores = _tileable_noise(sz, 160, rng)
    micro = _tileable_noise(sz, 220, rng)

    wr1 = 1.0 - np.abs(_tileable_noise(sz, 24, rng) * 0.7 + _tileable_noise(sz, 48, rng) * 0.3 - 0.5) * 2.0
    wr2 = 1.0 - np.abs(_tileable_noise(sz, 40, rng) - 0.5) * 2.0
    wrinkles = np.clip(wr1 ** 6.0 * 0.8 + wr2 ** 10.0 * 0.5, 0.0, 1.0)

    vn = _tileable_noise(sz, 5, rng) * 0.6 + _tileable_noise(sz, 11, rng) * 0.4
    veins = np.clip(1.0 - np.abs(vn - 0.5) * 16.0, 0.0, 1.0) ** 1.5
    vn2 = _tileable_noise(sz, 9, rng) * 0.55 + _tileable_noise(sz, 19, rng) * 0.45
    veins = np.maximum(veins, np.clip(1.0 - np.abs(vn2 - 0.52) * 22.0, 0.0, 1.0) ** 1.5 * 0.7)

    # creases: broader, deeper wrinkle grooves plus fine crackle, so the skin reads dry and aged
    cr = 1.0 - np.abs(_tileable_noise(sz, 12, rng) * 0.6 + _tileable_noise(sz, 20, rng) * 0.4 - 0.5) * 2.0
    creases = np.clip(cr ** 4.0, 0.0, 1.0)
    alb = 0.86 + (macro - 0.5) * 0.16 + (meso - 0.5) * 0.08
    r = alb - veins * 0.20 - wrinkles * 0.22 - creases * 0.12
    g = alb - veins * 0.15 - wrinkles * 0.22 - creases * 0.12
    b = alb - veins * 0.06 - wrinkles * 0.22 - creases * 0.12
    albedo_arr = np.clip(np.stack([r, g, b], axis=-1), 0.0, 1.0)
    buf_a = io.BytesIO()
    Image.fromarray((albedo_arr * 255).astype(np.uint8), mode="RGB").save(buf_a, format="PNG", optimize=True)

    h = (meso - 0.5) * 0.25 - (pores - 0.5) * 0.35 - (micro - 0.5) * 0.08 - wrinkles * 3.0 - creases * 2.0 + veins * 1.6
    dx = (np.roll(h, -1, axis=1) - np.roll(h, 1, axis=1))
    dy = (np.roll(h, -1, axis=0) - np.roll(h, 1, axis=0))
    strength = 7.0
    nx = -dx * strength
    ny = dy * strength
    nz = np.ones_like(h)
    nl = np.sqrt(nx * nx + ny * ny + nz * nz) + 1e-8
    norm_arr = np.stack([(nx / nl) * 0.5 + 0.5, (ny / nl) * 0.5 + 0.5, (nz / nl) * 0.5 + 0.5], axis=-1)
    buf_n = io.BytesIO()
    Image.fromarray((norm_arr * 255).astype(np.uint8), mode="RGB").save(buf_n, format="PNG", optimize=True)

    rough = np.clip(0.78 + (meso - 0.5) * 0.10 + wrinkles * 0.04 - veins * 0.03 + (micro - 0.5) * 0.03, 0.70, 0.86)
    mr_arr = np.stack([np.zeros_like(rough), rough, np.zeros_like(rough)], axis=-1)
    buf_mr = io.BytesIO()
    Image.fromarray((mr_arr * 255).astype(np.uint8), mode="RGB").save(buf_mr, format="PNG", optimize=True)

    if out_dir:
        os.makedirs(out_dir, exist_ok=True)
        for name, data in [("skin_detail_albedo.png", buf_a.getvalue()), ("skin_detail_normal.png", buf_n.getvalue()), ("skin_detail_rough.png", buf_mr.getvalue())]:
            with open(os.path.join(out_dir, name), "wb") as f:
                f.write(data)
    return buf_a.getvalue(), buf_n.getvalue(), buf_mr.getvalue()


def make_eye_spheres(eye_def, head_bone_idx):
    """Build two recessed small wet eyeballs attached 100% to the Head bone."""
    verts = []
    norms = []
    tris = []
    uvs = []
    r = 0.0172
    lat_n, lon_n = 10, 14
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



def _compact_group(verts, faces):
    v_map = {}
    cv = []
    ct = []
    for tri in faces:
        out = []
        for vi, ti in tri:
            if vi not in v_map:
                v_map[vi] = len(cv)
                cv.append(verts[vi])
            out.append(v_map[vi])
        ct.append(out)
    return np.array(cv, dtype=np.float64), np.array(ct, dtype=np.uint32)


def _rigid(n, bone):
    j0 = np.zeros((n, 4), dtype=np.uint16)
    j0[:, 0] = bone
    w0 = np.zeros((n, 4), dtype=np.float32)
    w0[:, 0] = 1.0
    return j0, w0


def _merge(parts):
    vs, ns, ts, js, ws = [], [], [], [], []
    off = 0
    for v, t, bone in parts:
        vs.append(v)
        ns.append(compute_normals(v, t))
        ts.append(t + off)
        j0, w0 = _rigid(len(v), bone)
        js.append(j0)
        ws.append(w0)
        off += len(v)
    v = np.concatenate(vs).astype(np.float32)
    return (v, np.concatenate(ns), np.zeros((len(v), 2), np.float32), np.concatenate(ts).astype(np.uint32), np.concatenate(js), np.concatenate(ws))


def make_teeth(verts, g_faces, morph_raw, joints_def, joint_names):
    head = joint_names.index("Head")
    jaw = joint_names.index("Jaw")
    parts = []
    up_v, up_t = _compact_group(verts, g_faces["helper-upper-teeth"])
    up = morph_raw(up_v)
    # Slightly irregular, longer teeth: stretch downward from the gum line
    top = up[:, 1].max()
    up[:, 1] = top - (top - up[:, 1]) * 1.35
    parts.append((up, up_t, head))
    lo_v, lo_t = _compact_group(verts, g_faces["helper-lower-teeth"])
    lo = morph_raw(lo_v)
    bot = lo[:, 1].min()
    lo[:, 1] = bot + (lo[:, 1] - bot) * 1.35
    parts.append((lo, lo_t, jaw))
    return _merge(parts)


def _ribbon(points, widths, side):
    """Flat strip following a polyline. Returns verts (2 per point) and tris."""
    pts = np.asarray(points)
    n = len(pts)
    v = []
    for i in range(n):
        v.append(pts[i] - side * widths[i] * 0.5)
        v.append(pts[i] + side * widths[i] * 0.5)
    t = []
    for i in range(n - 1):
        a = 2 * i
        t.append([a, a + 1, a + 2])
        t.append([a + 1, a + 3, a + 2])
    return np.array(v), np.array(t, dtype=np.uint32)


def _scalp_strands(body_v, body_n, hc, count, rng, length_range, width, back_only=True):
    """Strands rooted on the back/top of the scalp that fall down the back and sides, never over the face."""
    rel = body_v - hc
    mask = (rel[:, 1] > 0.06) & (rel[:, 2] < -0.005) & (body_n[:, 1] > -0.3)
    if not back_only:
        mask = (rel[:, 1] > 0.10) & (np.abs(rel[:, 0]) > 0.045) & (rel[:, 2] < 0.05)
    idx = np.where(mask)[0]
    pick = rng.choice(idx, size=min(count, len(idx)), replace=False)
    out = []
    for k in pick:
        n0 = body_n[k]
        root = body_v[k] + n0 * 0.002
        length = rng.uniform(*length_range)
        segs = 10
        pts = [root]
        # start lying back along the skull, then fall
        d = np.array([n0[0] * 0.4, 0.15, -0.8])
        d /= np.linalg.norm(d) + 1e-9
        sway = rng.normal(0, 1.0, 3) * np.array([0.010, 0.002, 0.006])
        for sgi in range(1, segs + 1):
            f = sgi / segs
            fall = np.array([n0[0] * 0.25, -1.0, -0.18])
            d = d * (1.0 - 0.45 * f) + fall * (0.45 * f + 0.1) + sway * f
            d /= np.linalg.norm(d) + 1e-9
            pts.append(pts[-1] + d * (length / segs))
        side = np.cross(d, np.array([0.0, 0.0, 1.0]))
        if np.linalg.norm(side) < 1e-4:
            side = np.array([1.0, 0.0, 0.0])
        side /= np.linalg.norm(side) + 1e-9
        widths = np.linspace(width, width * 0.12, segs + 1) * rng.uniform(0.7, 1.3)
        v, t = _ribbon(pts, widths, side)
        out.append((v, np.concatenate([t, t[:, ::-1]])))
    return out


def make_hair(body_v, body_n, joints_def, joint_names, count=60):
    """Sparse, stringy, matted hair hanging from the back of the scalp, face left bare."""
    head = joint_names.index("Head")
    hc = joints_def["Head"]
    rng = np.random.default_rng(77)
    parts = []
    for v, t in _scalp_strands(body_v, body_n, hc, count, rng, (0.10, 0.34), 0.0030):
        parts.append((v, t, head))
    # a few longer strands at the sides, falling past the jaw beside the face
    for v, t in _scalp_strands(body_v, body_n, hc, 26, rng, (0.24, 0.52), 0.0024, back_only=False):
        parts.append((v, t, head))
    return _merge(parts)


def make_cloth(body_v, joints_def, joint_names):
    """Torn, filthy remnants: a few ragged strips of a shirt hanging from one shoulder and the hips."""
    hips = joint_names.index("Hips")
    chest = joint_names.index("Chest")
    hp = joints_def["Hips"]
    cp = joints_def["Chest"]
    rng = np.random.default_rng(19)
    parts = []

    def strip(top, out, length, w0, bone, sway=0.02):
        segs = 7
        pts = [top]
        drift = rng.normal(0, sway, 3) * np.array([1.0, 0.0, 1.0])
        for sgi in range(1, segs + 1):
            f = sgi / segs
            step = np.array([0.0, -length / segs, 0.0]) + out * (length / segs) * 0.05 * (1.0 - f) + drift * f * 0.5
            pts.append(pts[-1] + step)
        side = np.cross(out, np.array([0.0, 1.0, 0.0]))
        if np.linalg.norm(side) < 1e-4:
            side = np.array([1.0, 0.0, 0.0])
        side /= np.linalg.norm(side)
        widths = np.linspace(w0, w0 * rng.uniform(0.35, 0.7), segs + 1)
        widths[-1] *= rng.uniform(0.2, 0.7)
        # ragged notches along the strip
        widths[3] *= rng.uniform(0.6, 1.0)
        v, t = _ribbon(pts, widths, side)
        parts.append((v, np.concatenate([t, t[:, ::-1]]), bone))

    # hip rags: only a few, asymmetric, hanging at the sides and back
    band_y = hp[1] + 0.04
    ring = body_v[(np.abs(body_v[:, 1] - band_y) < 0.035) & (np.abs(body_v[:, 0] - hp[0]) < 0.20)]
    cx, cz = hp[0], hp[2]
    for ang_deg, length, w0 in [(150, 0.40, 0.035), (195, 0.30, 0.028), (250, 0.46, 0.032), (300, 0.24, 0.025), (60, 0.28, 0.026)]:
        ang = math.radians(ang_deg) + rng.uniform(-0.12, 0.12)
        dx = math.cos(ang); dz = math.sin(ang)
        proj = (ring[:, 0] - cx) * dx + (ring[:, 2] - cz) * dz
        sel = ring[proj > 0.6 * proj.max()]
        lat = np.abs(-(ring[:, 0] - cx) * dz + (ring[:, 2] - cz) * dx)
        cand = np.where((proj > 0.5 * proj.max()) & (lat < 0.05))[0]
        r = float(proj[cand].max()) + 0.003 if len(cand) else float(proj.max()) * 0.8
        top = np.array([cx + dx * r, band_y + rng.uniform(-0.01, 0.02), cz + dz * r])
        strip(top, np.array([dx, 0.0, dz]), length, w0, hips)

    # torn shirt remnant over the left shoulder, hanging down the back and chest
    sh = joints_def["Shoulder_L"]
    for off, length, w0, fwd in [(-0.02, 0.30, 0.022, -1.0), (0.03, 0.18, 0.018, -0.8), (0.0, 0.38, 0.020, -0.6)]:
        top = np.array([sh[0] - 0.01, sh[1] + 0.045, sh[2] + off])
        strip(top, np.array([0.3, 0.0, fwd]), length, w0, chest, sway=0.03)
    return _merge(parts)



def write_glb(out_path, body_data, eye_data, joints_def, joint_names, textures, extras=None):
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

    extra_prims = []
    for ex in (extras or []):
        xp, xn, xu, xt, xj, xw, xmat = ex
        extra_prims.append({
            "attributes": {
                "POSITION": add_accessor(xp, 5126, "VEC3", target=34962, include_minmax=True),
                "NORMAL": add_accessor(xn, 5126, "VEC3", target=34962),
                "TEXCOORD_0": add_accessor(xu, 5126, "VEC2", target=34962),
                "JOINTS_0": add_accessor(xj, 5123, "VEC4", target=34962),
                "WEIGHTS_0": add_accessor(xw, 5126, "VEC4", target=34962),
            },
            "indices": add_accessor(xt.reshape(-1).astype(np.uint32), 5125, "SCALAR", target=34963),
            "material": xmat,
        })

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
                "name": "StalkerMilkyEye",
                "pbrMetallicRoughness": {
                    "baseColorFactor": [0.62, 0.62, 0.60, 1.0],
                    "metallicFactor": 0.0,
                    "roughnessFactor": 0.62,
                },
            },
            {
                "name": "StalkerTeeth",
                "pbrMetallicRoughness": {
                    "baseColorFactor": [0.46, 0.41, 0.31, 1.0],
                    "metallicFactor": 0.0,
                    "roughnessFactor": 0.55,
                },
            },
            {
                "name": "StalkerHair",
                "pbrMetallicRoughness": {
                    "baseColorFactor": [0.045, 0.038, 0.034, 1.0],
                    "metallicFactor": 0.0,
                    "roughnessFactor": 0.82,
                },
                "doubleSided": True,
            },
            {
                "name": "StalkerMouthCavity",
                "pbrMetallicRoughness": {
                    "baseColorFactor": [0.012, 0.004, 0.004, 1.0],
                    "metallicFactor": 0.0,
                    "roughnessFactor": 1.0,
                },
                "doubleSided": True,
            },
            {
                "name": "StalkerTornCloth",
                "pbrMetallicRoughness": {
                    "baseColorFactor": [0.16, 0.15, 0.135, 1.0],
                    "metallicFactor": 0.0,
                    "roughnessFactor": 0.92,
                },
                "doubleSided": True,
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
                ] + extra_prims,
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


def sculpt_skull(pos, eye_def, joints):
    """Turn the smooth egg head into a gaunt skull: heavy brow ridge that throws
    the eyes into shadow, sunken temples, jutting cheekbones over hollow cheeks,
    and a pinched, eroded nose. Offsets are small so the skin stays smooth."""
    Q = np.asarray(pos, dtype=np.float64).copy()
    ex = float(np.mean([e[0] for e in eye_def]))
    ey = float(np.mean([e[1] for e in eye_def]))
    ez = float(np.mean([e[2] for e in eye_def]))
    front = smoothstep(ez - 0.07, ez - 0.02, Q[:, 2])
    # brow ridge: a band above the eyes pushed forward and slightly down
    brow = np.exp(-((Q[:, 1] - (ey + 0.024)) / 0.017) ** 2) * np.exp(-((Q[:, 0] - ex) / 0.085) ** 2) * front
    Q[:, 2] += brow * 0.017
    Q[:, 1] -= brow * 0.003
    # forehead above the brow slopes back a touch so the ridge stands out
    fh = smoothstep(ey + 0.035, ey + 0.075, Q[:, 1]) * smoothstep(ey + 0.17, ey + 0.10, Q[:, 1]) * front
    Q[:, 2] -= fh * 0.006
    for e in eye_def:
        sx = 1.0 if e[0] > ex else -1.0
        # sunken temples beside the brow
        tp = np.array([e[0] + sx * 0.052, ey + 0.030, ez - 0.035])
        dt = np.linalg.norm(Q - tp, axis=1)
        Q[:, 0] -= sx * smoothstep(0.045, 0.008, dt) * 0.009
        # cheekbone: ridge below and outside the eye, pushed out and forward
        cb = np.array([e[0] + sx * 0.022, ey - 0.036, ez - 0.005])
        dc = np.sqrt(((Q[:, 0] - cb[0]) / 0.030) ** 2 + ((Q[:, 1] - cb[1]) / 0.016) ** 2)
        cm = smoothstep(1.0, 0.2, dc) * front
        Q[:, 0] += sx * cm * 0.016
        Q[:, 2] += cm * 0.012
        # hollow under the cheekbone
        hc = np.array([e[0] + sx * 0.012, ey - 0.078, ez - 0.010])
        dh = np.sqrt(((Q[:, 0] - hc[0]) / 0.030) ** 2 + ((Q[:, 1] - hc[1]) / 0.026) ** 2)
        hm = smoothstep(1.0, 0.15, dh) * front
        Q[:, 0] -= sx * hm * 0.020
        Q[:, 2] -= hm * 0.020
    # deeper sockets: sink the skin immediately around each eye
    for e in eye_def:
        ds = np.sqrt(((Q[:, 0] - e[0]) / 0.030) ** 2 + ((Q[:, 1] - e[1]) / 0.024) ** 2)
        smk = smoothstep(1.0, 0.25, ds) * front
        Q[:, 2] -= smk * 0.007
    # nose: pinch the bridge, flare nothing; keep it thin and bony
    nb = np.sqrt(((Q[:, 0] - ex) / 0.014) ** 2 + ((Q[:, 1] - (ey - 0.030)) / 0.030) ** 2)
    Q[:, 0] = ex + (Q[:, 0] - ex) * (1.0 - 0.18 * smoothstep(1.0, 0.2, nb) * front)
    return Q


def open_scream_mouth(pos, uv, col, tris, j0, w0):
    """Cut a tall screaming mouth into the closed lips.

    The MakeHuman lips are welded shut, so the opening is clipped out of the
    lip surface along a smooth outline. New boundary vertices inherit UVs,
    colours and skin weights from the edge they split.
    """
    cx, cy = 0.111, 2.338
    rx, ry = 0.040, 0.072
    zmin = 0.452

    def f(p):
        dx = (p[0] - cx) / rx
        dy = (p[1] - cy) / ry
        # slightly narrower toward the top, like a stretched scream
        taper = 1.0 - 0.18 * max(dy, 0.0)
        ang = np.arctan2(dy, dx)
        # torn, uneven lip edge instead of a clean oval
        jag = 1.0 + 0.085 * np.sin(ang * 6.0 + 0.8) + 0.05 * np.sin(ang * 11.0 + 2.3) + 0.03 * np.sin(ang * 17.0)
        return ((dx / max(taper, 0.4)) ** 2 + dy ** 2) / (jag * jag) - 1.0

    pos = [np.asarray(p, dtype=np.float64) for p in pos]
    uv = [np.asarray(p) for p in uv]
    col = [np.asarray(p) for p in col]
    j0 = [np.asarray(p) for p in j0]
    w0 = [np.asarray(p) for p in w0]

    def split(a, b, s):
        pos.append(pos[a] + (pos[b] - pos[a]) * s)
        uv.append(uv[a] + (uv[b] - uv[a]) * s)
        col.append(col[a] + (col[b] - col[a]) * s)
        # weights: blend then renormalise
        ww = {}
        for k in range(4):
            ww[int(j0[a][k])] = ww.get(int(j0[a][k]), 0.0) + float(w0[a][k]) * (1 - s)
            ww[int(j0[b][k])] = ww.get(int(j0[b][k]), 0.0) + float(w0[b][k]) * s
        items = sorted(ww.items(), key=lambda kv: -kv[1])[:4]
        tot = sum(v for _, v in items) or 1.0
        jj = np.zeros(4, dtype=j0[a].dtype)
        wv = np.zeros(4, dtype=w0[a].dtype)
        for k, (ji, wv_) in enumerate(items):
            jj[k] = ji
            wv[k] = wv_ / tot
        j0.append(jj)
        w0.append(wv)
        return len(pos) - 1

    out = []
    for t in tris:
        t = [int(i) for i in t]
        c = (pos[t[0]] + pos[t[1]] + pos[t[2]]) / 3.0
        if c[2] < zmin or abs(c[0] - cx) > rx * 1.8 or abs(c[1] - cy) > ry * 1.6:
            out.append(t)
            continue
        fv = [f(pos[i]) for i in t]
        if all(v < 0 for v in fv):
            continue
        if all(v >= 0 for v in fv):
            out.append(t)
            continue
        new = []
        for i in range(3):
            a = t[i]
            b = t[(i + 1) % 3]
            fa = f(pos[a])
            fb = f(pos[b])
            if fa >= 0:
                new.append(a)
            if (fa >= 0) != (fb >= 0):
                new.append(split(a, b, fa / (fa - fb)))
        for i in range(1, len(new) - 1):
            out.append([new[0], new[i], new[i + 1]])
    return (np.array(pos, dtype=np.float64), np.array(uv, dtype=np.float32), np.array(col, dtype=np.float32),
            np.array(out, dtype=np.uint32), np.array(j0, dtype=np.uint16), np.array(w0, dtype=np.float32))


def make_mouth_cavity(head_bone):
    """Dark throat behind the scream, plus irregular teeth."""
    cx, cy = 0.111, 2.338
    cc = np.array([cx, cy, 0.400])
    rr = np.array([0.042, 0.068, 0.040])
    nu, nv = 32, 20
    verts = []
    for i in range(nv + 1):
        th = np.pi * i / nv
        for j in range(nu):
            ph = 2 * np.pi * j / nu
            verts.append(cc + rr * np.array([np.sin(th) * np.cos(ph), np.cos(th), np.sin(th) * np.sin(ph)]))
    verts = np.array(verts)
    tris = []
    for i in range(nv):
        for j in range(nu):
            a = i * nu + j
            b = i * nu + (j + 1) % nu
            c = (i + 1) * nu + j
            d = (i + 1) * nu + (j + 1) % nu
            tris.append([a, c, b])
            tris.append([b, c, d])
    cavity = _merge([(verts, np.array(tris, dtype=np.uint32), head_bone)])

    rng = np.random.default_rng(7)
    parts_v = []
    parts_t = []
    off = 0

    def cone(base, tip, r, n=6):
        axis = tip - base
        axis = axis / np.linalg.norm(axis)
        tmp = np.array([1.0, 0.0, 0.0])
        u = np.cross(axis, tmp)
        u /= np.linalg.norm(u)
        v = np.cross(axis, u)
        ring = [base + r * (np.cos(2 * np.pi * k / n) * u + np.sin(2 * np.pi * k / n) * v) for k in range(n)]
        vs = np.array(ring + [tip])
        ts = np.array([[k, (k + 1) % n, n] for k in range(n)], dtype=np.uint32)
        return vs, ts

    # Teeth follow the lip outline: short, uneven, a few broken or missing, leaning
    # slightly inward. Long even spikes read as a comb, which kills the scare.
    rx, ry = 0.040, 0.072

    def lip_y(x, upper):
        dx = (x - cx) / rx
        taper = 1.0 - 0.18 * (1.0 if upper else 0.0)
        v = max(0.0, 1.0 - (dx / max(taper, 0.4)) ** 2)
        return cy + (1 if upper else -1) * ry * np.sqrt(v)

    upper = [(-0.0300, 0.0200, 0.0036), (-0.0215, 0.0300, 0.0039), (-0.0130, 0.0410, 0.0034), (-0.0050, 0.0250, 0.0038), (0.0035, 0.0150, 0.0032), (0.0115, 0.0370, 0.0035), (0.0200, 0.0270, 0.0039), (0.0285, 0.0180, 0.0034)]
    lower = [(-0.0260, 0.0170, 0.0034), (-0.0175, 0.0270, 0.0036), (-0.0090, 0.0120, 0.0030), (0.0000, 0.0230, 0.0035), (0.0090, 0.0300, 0.0036), (0.0175, 0.0140, 0.0032), (0.0260, 0.0210, 0.0034)]
    for dx, ln, r in upper:
        x = cx + dx
        yb = lip_y(x, True) + 0.003
        base = np.array([x, yb, 0.449])
        tip = np.array([x + rng.normal(0, 0.0012) + dx * 0.08, yb - ln, 0.455 + rng.normal(0, 0.001)])
        vs, ts = cone(base, tip, r, n=7)
        parts_v.append(vs)
        parts_t.append(ts + off)
        off += len(vs)
    for dx, ln, r in lower:
        x = cx + dx
        yb = lip_y(x, False) - 0.003
        base = np.array([x, yb, 0.446])
        tip = np.array([x + rng.normal(0, 0.0012), yb + ln, 0.452 + rng.normal(0, 0.001)])
        vs, ts = cone(base, tip, r, n=7)
        parts_v.append(vs)
        parts_t.append(ts + off)
        off += len(vs)
    tv = np.concatenate(parts_v)
    tt = np.concatenate(parts_t).astype(np.uint32)
    teeth = _merge([(tv, tt, head_bone)])
    return cavity, teeth


def open_eyelids(pos, eye_def, up=0.0135, dn=0.0095, back=0.0040):
    """Pull the eyelids back so the eyes stare wide instead of drooping half shut."""
    Q = np.asarray(pos, dtype=np.float64).copy()
    for e in eye_def:
        dx = Q[:, 0] - e[0]
        dy = Q[:, 1] - e[1]
        r = np.sqrt(dx * dx + dy * dy)
        front = Q[:, 2] > e[2] + 0.008
        wx = np.clip(1.0 - (np.abs(dx) - 0.009) / 0.007, 0.0, 1.0)
        wr = np.clip(1.0 - (r - 0.010) / 0.010, 0.0, 1.0)
        w = wx * wr * front
        upm = w * (dy > 0.001)
        dnm = w * (dy < -0.001)
        Q[:, 1] += upm * up - dnm * dn
        Q[:, 2] -= (upm + dnm) * back
    return Q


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

    bv_def, joints_def, joint_names, eye_def, morph_raw = deform_stalker(bv, joints_raw)
    bcol = compute_vertex_colors(bv_def, joints_def, eye_def)
    bj0, bw0 = compute_skin_weights(bv_def, joints_def, joint_names)
    bv_def, buv, bcol, btris, bj0, bw0 = open_scream_mouth(bv_def, buv, bcol, btris, bj0, bw0)
    bv_def = open_eyelids(bv_def, eye_def)
    bv_def = sculpt_skull(bv_def, eye_def, joints_def)
    bnorm = compute_normals(bv_def, btris)

    head_idx = joint_names.index("Head")
    eye_data = make_eye_spheres(eye_def, head_idx)
    asset_dir = os.path.dirname(OUT_GLB)
    textures = make_procedural_skin_textures(asset_dir)

    body_data = (bv_def.astype(np.float32), bnorm, buv, bcol, btris, bj0, bw0)
    extras = []
    # original teeth sit inside the closed mouth and poke through the chin, so replace them
    cavity, teeth = make_mouth_cavity(head_idx)
    extras.append(teeth + (2,))
    hair = make_hair(bv_def, bnorm, joints_def, joint_names)
    if hair is not None:
        extras.append(hair + (3,))
    cloth = make_cloth(bv_def, joints_def, joint_names)
    extras.append(cloth + (4,))
    extras.append(cavity + (5,))
    write_glb(OUT_GLB, body_data, eye_data, joints_def, joint_names, textures, extras)


if __name__ == "__main__":
    main()
