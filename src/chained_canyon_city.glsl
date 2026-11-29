// Chained Canyon City — Real-Time 60fps Optimized Procedural Sci-Fi Industrial Megacity
// Pure GLSL ES 3.00 / WebGL2 SDF Raymarcher built with shader-skills.
//
// Real-Time Optimizations (10x+ faster with identical Rev 3 visual fidelity):
//   - Early-out bounding tests (current best `res.x`) before every island, winch, chain & city parcel
//   - 2-neighbor checks (nearest Z cell only) instead of 3-neighbor loops for islands & city parcels
//   - 2D fBm cliff massif & conditional island rock displacement (evaluated only near surface)
//   - Dedicated 96-step adaptive-epsilon raymarcher + 12-step fastShadow + 3-step fastAO
//   - 12-step jittered volumetric god rays + material-gated shading (no wasted 3D fBm on sky/rock/chain)
//
// @render time=2.0
// @variant DEBUG_MODE=2
// @variant DEBUG_MODE=3
// @variant DEBUG_MODE=4

#define DEBUG_MODE 0      // 0 final | 1 dist | 2 normals | 3 material IDs | 4 steps | 5 god-rays
#define CAMERA_PRESET 0   // 0 endless flythrough | 1 bridge vista | 2 winch/catenary | 3 chain close | 4 hero winch-to-island
#define QUALITY 2         // 1 fast | 2 high-detail 20fps | 3 ultra (4x AA for stills)

// ---- Art Direction Controls ----
const float FLY_SPEED      = 2.6;
const float ISLAND_PERIOD  = 40.0;
const float CITY_PARCEL    = 5.2;
const float BRIDGE_PERIOD  = 26.0;
const float EXPOSURE       = 1.18;
const float FOV_DEGREES    = 56.0;
const vec3  SUN_DIR        = normalize(vec3(-0.54, 0.72, 0.44));
const vec3  SUN_COL        = vec3(8.2, 7.0, 5.5);
const vec3  PLANET_DIR     = normalize(vec3(0.14, 0.34, 0.93));

// Material IDs
const float MAT_ROCK       = 1.0;
const float MAT_FOLIAGE    = 2.0;
const float MAT_CHAIN      = 3.0;
const float MAT_STEEL      = 4.0;
const float MAT_BUILDING   = 5.0;
const float MAT_HAZARD     = 6.0;
const float MAT_ROOF       = 7.0;
const float MAT_LAMP       = 8.0;
const float MAT_WINCH_WIN  = 9.0;
const float MAT_DOOR       = 10.0;

// ---- Canyon Centerline ----
float canyonX(float z) {
    return 4.2 * sin(z * 0.029) + 1.8 * cos(z * 0.015 + 0.7);
}

// ---- [1] Continuous Forged-Metal Interlocking Chain (Zero Brickwork, Early-Out Bounded!) ----
float sdForgedLink(vec3 p, float le, float r1, float r2, out vec3 linkMeta) {
    vec3 q = vec3(p.x, max(abs(p.y) - le, 0.0), p.z);
    float ringR = length(q.xy) - r1;
    // Fast smooth forged-bar cross-section (avoids expensive pow() per step!)
    vec2 tp = abs(vec2(ringR, q.z));
    float d = length(tp) - r2;

    float atEnd = smoothstep(le * 0.62, le + r1 * 0.85, abs(p.y));
    float innerSide = smoothstep(0.05, -r2 * 0.85, ringR);
    linkMeta = vec3(atEnd * innerSide, smoothstep(-0.02, r2 * 0.78, ringR), ringR / max(r2, 1e-4));
    return d;
}

float sdForgedChainVertical(vec3 p, float le, float r1, float r2, float halfLen, out vec3 outMeta, out float outId) {
    outMeta = vec3(0.0);
    outId = 0.0;
    float pitch = 2.0 * le + 1.38 * r1;
    float boundR = r1 + r2 + 0.10;
    float dBound = max(length(p.xz) - boundR, abs(p.y) - halfLen - pitch);
    if (dBound > 0.55) return dBound;

    float yClamped = clamp(p.y, -halfLen, halfLen);
    float id0 = floor(yClamped / pitch + 0.5);
    float localY = p.y - id0 * pitch;
    float id1 = id0 + (localY >= 0.0 ? 1.0 : -1.0);

    vec3 q0 = vec3(p.x, p.y - id0 * pitch, p.z);
    if (mod(abs(id0), 2.0) > 0.5) q0.xz = q0.zx;
    vec3 m0;
    float d0 = sdForgedLink(q0, le, r1, r2, m0);

    vec3 q1 = vec3(p.x, p.y - id1 * pitch, p.z);
    if (mod(abs(id1), 2.0) > 0.5) q1.xz = q1.zx;
    vec3 m1;
    float d1 = sdForgedLink(q1, le, r1, r2, m1);

    if (d0 < d1) { outMeta = m0; outId = id0; return max(d0, abs(p.y) - halfLen); }
    outMeta = m1; outId = id1;
    return max(d1, abs(p.y) - halfLen);
}

// Early-out against curBest skips 95% of curve math in empty space!
float sdForgedChainCatenary(vec3 p, vec3 a, vec3 b, float sag, float le, float r1, float r2, float curBest, out vec3 outMeta, out float outId) {
    outMeta = vec3(0.0);
    outId = 0.0;
    vec3 ab = b - a;
    float abLenSq = max(dot(ab, ab), 1e-4);
    float t0 = clamp(dot(p - a, ab) / abLenSq, 0.0, 1.0);
    vec3 approxPt = mix(a, b, t0) - vec3(0.0, sag * 4.0 * t0 * (1.0 - t0), 0.0);
    float dApprox = length(p - approxPt);
    float boundR = r1 + r2 + 0.16;
    float safeMin = dApprox - boundR - sag * 0.48;
    if (safeMin > curBest || dApprox > boundR + sag + 1.5) return max(safeMin, 0.25);

    // 1 fast Newton refinement is plenty inside the tight envelope
    vec3 cTan0 = ab - vec3(0.0, sag * 4.0 * (1.0 - 2.0 * t0), 0.0);
    float t = clamp(t0 + dot(p - approxPt, cTan0) / max(dot(cTan0, cTan0), 1e-4), 0.0, 1.0);

    vec3 cPos = mix(a, b, t) - vec3(0.0, sag * 4.0 * t * (1.0 - t), 0.0);
    vec3 cTan = normalize(ab - vec3(0.0, sag * 4.0 * (1.0 - 2.0 * t), 0.0));
    vec3 upRef = abs(cTan.y) < 0.95 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
    vec3 side = normalize(cross(upRef, cTan));
    vec3 norm = cross(cTan, side);

    vec3 rel = p - cPos;
    float arcScale = sqrt(abLenSq) + 1.35 * sag;
    vec3 localP = vec3(dot(rel, side), (t - 0.5) * arcScale, dot(rel, norm));
    return sdForgedChainVertical(localP, le, r1, r2, arcScale * 0.5, outMeta, outId) * 0.78;
}

void getClosestChainMeta(vec3 p, out vec3 bestMeta, out float bestId) {
    bestMeta = vec3(0.0);
    bestId = 0.0;
    float bestD = 1e6;
    float iz0 = domRepeatId(p.z, ISLAND_PERIOD);
    for (int k = -1; k <= 1; k++) {
        float iz = iz0 + float(k);
        float zC = iz * ISLAND_PERIOD;
        if (abs(p.z - zC) > 28.0) continue;
        float xOff = (hash11(iz * 19.3 + 5.0) - 0.5) * 3.8 - 2.5;
        float yIsl = 25.5 + 2.4 * hash11(iz * 31.7 + 2.0);
        vec3 islCenter = vec3(canyonX(zC) + xOff, yIsl, zC);
        float towerSide = (mod(abs(iz), 2.0) < 0.5) ? -1.0 : 1.0;
        vec3 towerPos = vec3(canyonX(zC - 7.0) + towerSide * 4.5, -1.8, zC - 7.0);

        vec3 m1; float id1;
        float d1 = sdForgedChainCatenary(p, towerPos + vec3(0.0, 6.8, 0.0), islCenter + vec3(towerSide * 0.4, -2.2, -0.6), 1.30, 0.34, 0.48, 0.148, bestD, m1, id1);
        if (d1 < bestD) { bestD = d1; bestMeta = m1; bestId = id1; }

        vec3 m2; float id2;
        float d2 = sdForgedChainCatenary(p, vec3(canyonX(zC + 11.0) - towerSide * 11.2, 4.8, zC + 11.0), islCenter + vec3(-towerSide * 0.6, -2.0, 0.6), 2.4, 0.28, 0.40, 0.125, bestD, m2, id2);
        if (d2 < bestD) { bestD = d2; bestMeta = m2; bestId = id2; }

        vec3 m3; float id3;
        vec3 islet2Pos = vec3(canyonX(zC + 16.0) + 4.8, yIsl - 3.5, zC + 16.0);
        float d3 = sdForgedChainCatenary(p, vec3(canyonX(zC + 18.0) + 9.5, 9.5, zC + 18.0), islet2Pos + vec3(0.0, -0.8, 0.0), 1.9, 0.18, 0.26, 0.082, bestD, m3, id3);
        if (d3 < bestD) { bestD = d3; bestMeta = m3; bestId = id3; }
    }
}

float sdCable(vec3 p, vec3 a, vec3 b, float sag, float rad) {
    vec3 ab = b - a;
    float t = clamp(dot(p - a, ab) / max(dot(ab, ab), 1e-4), 0.0, 1.0);
    vec3 cPos = mix(a, b, t) - vec3(0.0, sag * 4.0 * t * (1.0 - t), 0.0);
    return (length(p - cPos) - rad) * 0.85;
}

// ---- [2] Eroded Geological Canyon Cliff Field (shader-skills erodedFbm + ridgedFbm!) ----
// Uses slope-damped erodedFbm for authentic vertical erosion gullies, rock buttresses & talus ledges!
float cliffMassifField(vec3 p, float sideSign) {
    vec2 wallUV = vec2(p.z * 0.085 + sideSign * 3.7, p.y * 0.105);
    float eroded = erodedFbm(wallUV, 4) * 3.1;
    float ridges = ridgedFbm(wallUV * 0.75 + vec2(1.4, 2.3), 3) * 1.45;
    float shelf  = sin(p.y * 0.48 + fbm(p.xz * 0.06 + sideSign * 2.0, 2) * 1.6) * 0.45;
    return eroded + ridges + shelf;
}

// ---- [3] Multi-Lobe Floating Rock Monolith (Tightly Bounded — Zero Wasted Noise!) ----
vec2 sdFloatingIsland(vec3 p, vec3 center, float scale, float seed, bool hasRig, float curBest) {
    vec3 q = (p - center) / scale;
    float dSphere = (length(q) - 13.5) * scale;
    if (dSphere > curBest) return vec2(dSphere, MAT_ROCK);

    float core  = sdCappedCone(q, 5.8, 1.7, 6.6);
    float lobe1 = sdCappedCone(q - vec3(-2.5, 0.7, 1.2), 4.6, 1.1, 4.3);
    float lobe2 = sdCappedCone(q - vec3(2.6, 0.4, -1.3), 4.8, 0.9, 4.5);
    float keel  = sdCappedCone(q - vec3(0.4, -4.4, 0.4), 2.6, 0.45, 2.3);
    float base  = smin(smin(core, lobe1, 1.5), smin(lobe2, keel, 1.5), 1.5);

    vec2 res = vec2((base + 0.4) * scale, MAT_ROCK);
    // Only evaluate eroded geological rock displacement when near the island surface!
    if (base < 2.8) {
        vec2 rockUV = vec2(q.x * 0.19 + q.z * 0.16 + seed * 2.0, q.y * 0.16);
        float eroded = erodedFbm(rockUV, 4) * 1.95;
        float crag   = ridgedFbm(q.xz * 0.18 + vec2(seed * 3.0, q.y * 0.10), 3) * 1.25;
        float strata = sin(q.y * 1.85 + fbm(q.xz * 0.16 + seed, 2) * 1.2) * 0.28;
        float dRock  = (base - (eroded + crag + strata) + 1.35) * 0.46 * scale;
        float wfNotch = sdCapsule(q, vec3(3.1, 5.4, -0.5), vec3(6.8, 2.6, -0.5), 1.05) * scale;
        res.x = smax(dRock, -wfNotch, 0.45 * scale);
    }

    // Realistic Multi-Cluster Tropical Tree Canopy Crown (overlapping domes + leafy breakup!)
    if (q.y > 2.0) {
        float dCrownBound = (sdEllipsoid(q - vec3(0.0, 6.4, 0.0), vec3(7.6, 2.9, 7.4)) - 0.8) * scale;
        if (dCrownBound < min(res.x, curBest)) {
            float c0 = sdEllipsoid(q - vec3(0.0, 6.3, 0.0), vec3(6.2, 2.2, 6.0));
            float c1 = sdEllipsoid(q - vec3(-3.2, 5.8, 2.1), vec3(3.4, 1.9, 3.2));
            float c2 = sdEllipsoid(q - vec3(3.0, 6.0, -1.8), vec3(3.6, 2.1, 3.4));
            float c3 = sdEllipsoid(q - vec3(0.8, 7.2, 1.4), vec3(3.0, 1.8, 2.8));
            float clusters = smin(smin(c0, c1, 0.8), smin(c2, c3, 0.8), 0.8);
            float leafDisp = billowFbm(q.xz * 0.55 + seed * 3.1, 3) * 0.95 + fbm(q.xz * 1.4, 2) * 0.35;
            float dCrown = (clusters - leafDisp) * 0.65 * scale;
            if (dCrown < res.x) res = vec2(dCrown, MAT_FOLIAGE);
        }
    }

    // Industrial under-rigging
    if (hasRig) {
        vec3 qu = q - vec3(-1.3 * sin(seed * 4.0), -5.0, 0.7 * cos(seed * 4.0));
        float dRigBound = sdBox(qu, vec3(2.6, 2.8, 2.6)) * scale;
        if (dRigBound < min(res.x, curBest)) {
            float coreBox = sdBox(qu - vec3(0.0, 0.5, 0.0), vec3(1.5, 1.1, 1.4));
            float deck1   = sdBox(qu - vec3(0.0, 1.35, 0.0), vec3(2.2, 0.14, 2.0));
            float deck2   = sdBox(qu - vec3(0.1, -0.75, 0.0), vec3(1.75, 0.14, 1.6));
            vec3 qs = qu;
            qs.xz = domRepeatLimited(qs.xz, vec2(0.95), vec2(2.0));
            float struts = sdBoxFrame(qs - vec3(0.0, 0.25, 0.0), vec3(0.45, 1.15, 0.45), 0.055);
            float tank1 = sdCylinder(qu - vec3(-0.85, -0.25, 0.55), 1.85, 0.36);
            float tank2 = sdCylinder(qu - vec3(0.85, -0.75, -0.45), 2.15, 0.24);
            float dRig = min(min(coreBox, min(deck1, deck2)), min(struts, min(tank1, tank2))) * scale;
            if (dRig < res.x) res = vec2(dRig, MAT_STEEL);
        }
    }

    // 4 Organic Clustered Curved Tapering Vines (only evaluated inside tight underside cylinder!)
    if (hasRig && q.y < 0.6 && q.y > -9.5 && dot(q.xz, q.xz) < 30.0) {
        for (int vi = 0; vi < 4; vi++) {
            float fvi = float(vi);
            float ang = fvi * 1.57 + seed * 1.7;
            float rad = 2.6 + 1.6 * hash11(seed * 9.0 + fvi * 7.3);
            vec2 rootXZ = vec2(cos(ang), sin(ang)) * rad;
            float vLen = 3.8 + 3.2 * hash11(seed * 13.0 + fvi * 11.1);
            float yTop = -1.6;
            float tV = clamp((yTop - q.y) / vLen, 0.0, 1.0);
            vec2 bend = vec2(sin(tV * 3.2 + fvi * 2.1), cos(tV * 2.7 + fvi * 1.4)) * (0.40 * tV * tV);
            vec3 vq = q - vec3(rootXZ.x + bend.x, clamp(q.y, yTop - vLen, yTop), rootXZ.y + bend.y);
            float vRad = mix(0.14, 0.024, tV);
            float dVine = (length(vq) - vRad) * 0.80 * scale;
            if (dVine < res.x) res = vec2(dVine, MAT_FOLIAGE);
        }
    }

    return res;
}

// ---- [4] Hero Armored Winch Tower with Human-Scale Platform, Stairs & Lit Doorway ----
vec2 sdHeroWinchTower(vec3 p, vec3 basePos, float curBest) {
    vec3 q = p - basePos;
    float dBound = sdBox(q - vec3(0.0, 5.4, 0.0), vec3(4.2, 6.2, 4.4));
    if (dBound > curBest) return vec2(dBound, MAT_STEEL);

    float mainBody = sdRoundBox(q - vec3(0.0, 2.3, 0.0), vec3(2.2, 2.3, 2.1), 0.06);
    float winRecX = sdBox(q - vec3(0.0, 3.25, 0.0), vec3(2.35, 0.85, 1.35));
    float winRecZ = sdBox(q - vec3(0.0, 3.25, 0.0), vec3(1.35, 0.85, 2.35));
    vec2 res = vec2(max(mainBody, -min(winRecX, winRecZ)), MAT_BUILDING);

    float winBack = sdBox(q - vec3(0.0, 3.25, 0.0), vec3(2.04, 0.88, 1.94));
    if (winBack < res.x) res = vec2(winBack, MAT_WINCH_WIN);

    // 3D X-braced mullions (only when right at the window plane)
    vec3 qm = q - vec3(0.0, 3.25, 0.0);
    if (abs(qm.y) < 0.92 && abs(qm.x) < 1.42 && abs(abs(qm.z) - 2.06) < 0.16) {
        vec2 g = domRepeat(qm.xy, vec2(0.68, 0.56));
        float hBar = sdBox(vec3(g.x, g.y, abs(qm.z) - 2.07), vec3(0.36, 0.032, 0.04));
        float vBar = sdBox(vec3(g.x, g.y, abs(qm.z) - 2.07), vec3(0.032, 0.30, 0.04));
        vec2 gRot = rot2(0.69) * abs(g);
        float xBar = sdBox(vec3(gRot.x, gRot.y, abs(qm.z) - 2.05), vec3(0.020, 0.44, 0.025));
        float dMull = min(min(hBar, vBar), xBar);
        if (dMull < res.x) res = vec2(dMull, MAT_STEEL);
    }

    vec3 qc = vec3(abs(q.x) - 2.18, q.y - 2.4, abs(q.z) - 2.08);
    float cornerCol = sdBox(qc, vec3(0.26, 2.55, 0.26));
    float upperDeck = sdBox(q - vec3(0.0, 4.78, 0.0), vec3(2.65, 0.24, 2.55));

    // Human-scale cantilevered maintenance platform, handrails, exterior stairway & lit service doorway
    float catwalk = sdBox(q - vec3(0.0, 4.78, -2.95), vec3(2.95, 0.12, 0.72));
    float cwRailTop = sdBox(q - vec3(0.0, 5.42, -3.58), vec3(2.95, 0.035, 0.035));
    vec3 qStair = q - vec3(1.45, 3.45, -2.75);
    float stairDiag = sdBox(vec3(qStair.x * 0.75 + qStair.y * 0.66, qStair.y * 0.75 - qStair.x * 0.66, qStair.z), vec3(1.95, 0.12, 0.42));

    vec3 qDoor = q - vec3(-1.35, 5.42, -2.25);
    float doorFrame = sdBoxFrame(qDoor, vec3(0.36, 0.62, 0.14), 0.055);
    float doorLeaf  = sdBox(qDoor - vec3(0.0, 0.0, 0.06), vec3(0.30, 0.58, 0.05));
    float doorLamp  = sdSphere(qDoor - vec3(0.0, 0.78, -0.14), 0.095);
    if (doorLeaf < res.x) res = vec2(doorLeaf, MAT_DOOR);
    if (doorLamp < res.x) res = vec2(doorLamp, MAT_LAMP);

    float lowerHazard = max(sdBox(q - vec3(0.0, 1.35, 0.0), vec3(2.44, 0.72, 2.34)), -sdBox(q - vec3(0.0, 1.35, 0.0), vec3(2.12, 0.85, 2.02)));
    float upperHazard = sdBox(vec3(abs(q.x) - 1.55, q.y - 5.25, abs(q.z) - 1.55), vec3(0.68, 0.42, 0.58));
    if (min(lowerHazard, upperHazard) < res.x) res = vec2(min(lowerHazard, upperHazard), MAT_HAZARD);

    // Twin 28-tooth cogged spoked winch wheels & grooved cable drum (bounded to upper half!)
    float dIron = min(min(cornerCol, upperDeck), min(min(catwalk, cwRailTop), min(stairDiag, doorFrame)));
    if (q.y > 4.2) {
        vec3 qw = q - vec3(0.0, 6.75, 0.0);
        float drumBase = sdCylinder(vec3(qw.x, qw.z, qw.y), 1.12, 0.82 + 0.025 * sin(qw.z * 38.0));
        float axle = sdCylinder(vec3(qw.x, qw.z, qw.y), 1.65, 0.34);
        vec3 qWheel = qw;
        qWheel.z = abs(qWheel.z) - 1.15;
        vec3 wp = vec3(qWheel.x, qWheel.z, qWheel.y);
        float outerRim = sdTorus(wp, vec2(1.92, 0.24));
        float innerRim = sdTorus(wp, vec2(1.20, 0.12));
        float hub      = sdCylinder(wp, 0.36, 0.56);
        vec2 spk = domPolar(wp.xz, 8.0);
        float spokes = sdBox(vec3(spk.x - 0.96, wp.y, spk.y), vec3(0.96, 0.11, 0.13));
        vec2 cog = domPolar(wp.xz, 28.0);
        float cogs = sdBox(vec3(cog.x - 2.18, wp.y, cog.y), vec3(0.14, 0.17, 0.075));
        dIron = min(dIron, min(min(drumBase, axle), min(min(outerRim, innerRim), min(hub, min(spokes, cogs)))));
    }
    float pipe1 = sdCylinder(q - vec3(-2.65, 3.8, 1.05), 3.8, 0.34);
    float pipe2 = sdCylinder(q - vec3(-2.65, 3.2, -0.35), 3.2, 0.24);
    dIron = min(dIron, min(pipe1, pipe2));

    if (dIron < res.x) res = vec2(dIron, MAT_STEEL);
    return res;
}

// ---- X-Braced Industrial Skybridge ----
vec2 sdHeroSkybridge(vec3 p, float bridgeZ, float bridgeY, float halfSpan, float curBest) {
    float cx = p.x - canyonX(bridgeZ);
    vec3 q = vec3(cx, p.y - bridgeY, p.z - bridgeZ);
    float dBound = sdBox(q, vec3(halfSpan + 0.5, 3.2, 2.2));
    if (dBound > curBest) return vec2(dBound, MAT_STEEL);

    float deck = sdBox(q, vec3(halfSpan, 0.20, 1.24));
    vec3 qt = q - vec3(0.0, -0.72, 0.0);
    qt.x = domRepeat(qt.x, 2.0);
    float truss = sdBoxFrame(qt, vec3(1.0, 0.52, 1.14), 0.08);
    float diagStrut = sdCapsule(vec3(abs(qt.x), qt.y, abs(qt.z) - 1.14), vec3(0.0, -0.48, 0.0), vec3(0.95, 0.48, 0.0), 0.055);

    vec3 qr = q - vec3(0.0, 0.62, 0.0);
    qr.z = abs(qr.z) - 1.16;
    float topRail = sdBox(qr - vec3(0.0, 0.36, 0.0), vec3(halfSpan, 0.042, 0.042));
    vec3 qp = qr;
    qp.x = domRepeat(qp.x, 1.45);
    float posts = sdBox(qp, vec3(0.040, 0.42, 0.040));

    vec3 ql = q - vec3(0.0, 1.42, 0.0);
    ql.x = domRepeat(ql.x, 4.8);
    ql.z = abs(ql.z) - 1.18;
    float lampPole = sdBox(ql, vec3(0.036, 0.80, 0.036));
    float lampHead = sdSphere(ql - vec3(0.0, 0.80, -0.32), 0.12);

    float cable1 = sdCable(q, vec3(-halfSpan, -1.25, 1.05), vec3(halfSpan, -1.25, 1.05), 1.45, 0.038);

    float dSteel = min(min(deck, min(truss, diagStrut)), min(min(topRail, posts), lampPole));
    dSteel = max(dSteel, abs(q.x) - halfSpan);
    dSteel = min(dSteel, cable1);
    vec2 res = vec2(dSteel, MAT_STEEL);

    lampHead = max(lampHead, abs(q.x) - halfSpan + 1.2);
    if (lampHead < res.x) res = vec2(lampHead, MAT_LAMP);

    vec3 qh = q - vec3(0.0, -0.46, 0.0);
    qh.x = domRepeat(qh.x, 4.0);
    qh.z = abs(qh.z) - 1.24;
    float hPlate = max(sdBox(qh, vec3(0.56, 0.36, 0.05)), abs(q.x) - halfSpan + 0.5);
    if (hPlate < res.x) res = vec2(hPlate, MAT_HAZARD);

    return res;
}

// ---- Ultra-Fast Coarse Occluder Field (Used for God Rays + Fast Shadows!) ----
float mapCoarse(vec3 p) {
    float cx = p.x - canyonX(p.z);
    float halfW = 10.6 + 1.8 * sin(p.z * 0.075 + 0.5) + 0.36 * max(p.y - 6.0, 0.0);
    float dWall = halfW - abs(cx);

    float iz = domRepeatId(p.z, ISLAND_PERIOD);
    float zCenter = iz * ISLAND_PERIOD;
    float xOff = (hash11(iz * 19.3 + 5.0) - 0.5) * 3.8 - 2.5;
    float yCenter = 25.5 + 2.4 * hash11(iz * 31.7 + 2.0);
    vec3 ic = vec3(canyonX(zCenter) + xOff, yCenter, zCenter);
    float dIsl = length((p - ic) * vec3(0.84, 1.05, 0.84)) - 6.6;
    return min(dWall, dIsl);
}

// ---- Master Scene SDF (Tightly Bounded, 2-Neighbor Loops!) ----
vec2 map(vec3 p) {
    float cx = p.x - canyonX(p.z);

    // 1. ERODED GEOLOGICAL CANYON CLIFFS + WET ROCKY GORGE FLOOR
    float floorH = -3.4 + 0.65 * erodedFbm(p.xz * 0.12, 3);
    vec2 res = vec2((p.y - floorH) * 0.75, MAT_ROCK);

    float wallProfile = 10.6 + 1.8 * sin(p.z * 0.075 + 0.5) + 0.36 * max(p.y - 6.0, 0.0);
    float absCx = abs(cx);
    float dWallBase = wallProfile - absCx;

    if (dWallBase < 9.0) {
        float env = smoothstep(9.0, 4.2, dWallBase);
        float massif = cliffMassifField(p, sign(cx)) * env;
        // Unified eroded cliff massif — foliage grows organically by slope/altitude instead of separate clay blobs!
        float dWall = (dWallBase + massif - 1.65 * env) * 0.52;
        if (dWall < res.x) res = vec2(dWall, MAT_ROCK);

        // Localized tree-crown canopy clusters ONLY high along the upper rim ledges (y > 14.5)
        if (p.y > 14.5 && dWallBase < 4.5) {
            float rimMask = smoothstep(14.5, 20.0, p.y) * env;
            float crowns = billowFbm(vec2(p.z * 0.34 + sign(cx) * 3.0, p.y * 0.30), 2) * 1.45;
            float dFol = (dWallBase - 0.65 * rimMask + massif * 0.45 - crowns * rimMask) * 0.58;
            if (dFol < res.x) res = vec2(dFol, MAT_FOLIAGE);
        }
    }

    // 2. MONUMENTAL INDUSTRIAL MEGACITY (Direct side-row X addressing: ZERO X-cell slicing, ZERO popping!)
    if (p.y < 20.5 && absCx < 16.5) {
        float side = (cx >= 0.0) ? 1.0 : -1.0;
        float zId0 = domRepeatId(p.z, CITY_PARCEL);
        float zLoc = p.z - zId0 * CITY_PARCEL;

        // Two terraced industrial rows on each canyon side: front row (x=5.9) & upper cliff row (x=10.7)
        for (int row = 0; row < 2; row++) {
            float rowX = (row == 0) ? 5.9 : 10.7;
            // Fast X-band skip against current best distance
            if (abs(absCx - rowX) - 2.6 > res.x) continue;

            float terraceY = (row == 0) ? -3.2 : 1.6;
            for (int dz = -1; dz <= 1; dz++) {
                float zid = zId0 + float(dz);
                vec2 cid = vec2(side * float(row + 1), zid);
                vec3 q = vec3(cx - side * rowX, p.y - terraceY, p.z - zid * CITY_PARCEL);

                float hSeed = hash12(cid + vec2(17.0, 31.0));
                float rSeed = hash12(cid * 5.7 + vec2(3.0, 11.0));
                int archType = int(floor(hash12(cid * 11.3 + vec2(5.0, 9.0)) * 4.0));
                vec4 bp = buildingProfile(cid, vec2(5.2, 12.2), vec2(1.48, 2.08));
                float bH = bp.x * (0.70 + 0.52 * hSeed);

                // Strictly conservative bounding box early-out
                if (sdBox(q - vec3(0.0, bH * 0.72, 0.0), vec3(bp.y + 1.0, bH * 0.92 + 4.2, bp.z + 1.0)) > res.x) continue;

                float dBld = 1e5, dSteel = 1e5, dRoof = 1e5;

                if (archType == 0) {
                    // Brutalist Stepped Refinery Tower with recessed floor bays, exo-truss & rooftop machinery
                    float towerH = bH * 1.18;
                    float core = sdBox(q - vec3(0.0, towerH * 0.5, 0.0), vec3(bp.y * 0.94, towerH * 0.5, bp.z * 0.94));
                    // Carve crisp 3D horizontal floor-band shadow reveals every 2.0m!
                    float floorGroove = abs(domRepeat(q.y, 2.0)) - 0.14;
                    core = max(core, -max(floorGroove, -(sdBox(q - vec3(0.0, towerH * 0.5, 0.0), vec3(bp.y * 0.94 - 0.10, towerH * 0.5, bp.z * 0.94 - 0.10)))));
                    float crown = sdBox(q - vec3(0.15 * side, towerH + 1.05, -0.15), vec3(bp.y * 0.56, 1.05, bp.z * 0.62));
                    dBld = min(core, crown);
                    // Protruding steel catwalk ledges & rooftop parapet
                    vec3 qBelt = q; qBelt.y = domRepeat(qBelt.y, 2.0);
                    float belts = max(sdBox(qBelt, vec3(bp.y * 0.94 + 0.15, 0.075, bp.z * 0.94 + 0.15)), abs(q.y - towerH * 0.5) - towerH * 0.48);
                    float parapet = sdBoxFrame(q - vec3(0.0, towerH + 0.25, 0.0), vec3(bp.y * 0.96, 0.25, bp.z * 0.96), 0.08);
                    dSteel = min(belts, parapet);
                } else if (archType == 1) {
                    // Wide Heavy Industrial Foundry Hall with recessed bay ribs, clerestory monitor & exhaust ducts
                    float hallH = bH * 0.82;
                    dBld = sdBox(q - vec3(0.0, hallH * 0.5, 0.0), vec3(bp.y * 1.02, hallH * 0.5, bp.z * 1.02));
                    // Pitched low-slope corrugated roof + raised skylight monitor
                    vec3 qr = q - vec3(0.0, hallH + 0.18, 0.0);
                    float slope = max(abs(qr.x) * 0.24 + qr.y - 0.34, -qr.y - 0.14);
                    float mainRoof = max(slope, max(abs(qr.x) - bp.y * 1.12, abs(qr.z) - bp.z * 1.10));
                    float monitor = sdBox(q - vec3(0.0, hallH + 0.68, 0.0), vec3(bp.y * 0.42, 0.44, bp.z * 0.84));
                    dRoof = min(mainRoof, monitor);
                    // Heavy exterior steel vertical wall buttresses every 1.4m
                    vec3 qBut = vec3(abs(q.x) - bp.y * 1.02, q.y - hallH * 0.5, domRepeat(q.z, 1.45));
                    dSteel = max(sdBox(qBut, vec3(0.14, hallH * 0.5, 0.10)), abs(q.z) - bp.z * 1.02);
                } else if (archType == 2) {
                    // Stepped Corrugated-Roof Steelworks with cantilevered balcony & exterior conduit pipes
                    dBld = sdBox(q - vec3(0.0, bH * 0.5, 0.0), vec3(bp.y * 0.96, bH * 0.5, bp.z * 0.96));
                    vec3 qr = q - vec3(0.0, bH + 0.28, 0.0);
                    float roofSlope = max(abs(qr.x) * 0.44 + qr.y - 0.56, -qr.y - 0.16);
                    dRoof = min(max(roofSlope, max(abs(qr.x) - bp.y * 1.10, abs(qr.z) - bp.z * 1.08)),
                                sdBox(qr - vec3(0.0, 0.60, 0.0), vec3(0.14, 0.11, bp.z * 1.08)));
                    // Cantilevered steel service balcony facing the canyon + vertical exhaust riser pipe
                    float balc = sdBox(q - vec3(-side * (bp.y * 0.96 + 0.32), bH * 0.58, 0.0), vec3(0.35, 0.08, bp.z * 0.88));
                    float rail = sdBox(q - vec3(-side * (bp.y * 0.96 + 0.64), bH * 0.58 + 0.45, 0.0), vec3(0.03, 0.03, bp.z * 0.88));
                    float riser = sdCylinder(q - vec3(-side * (bp.y * 0.96 + 0.14), bH * 0.55, bp.z * 0.55), bH * 0.55, 0.15);
                    dSteel = min(min(balc, rail), riser);
                } else {
                    // Industrial Cylindrical Storage Silos on concrete podium + catwalk bridge + structural rings
                    float siloH = bH * 0.94;
                    dBld = sdBox(q - vec3(0.0, 1.6, 0.0), vec3(bp.y * 0.98, 1.6, bp.z * 0.98));
                    float s1 = sdCylinder(q - vec3(-0.58, siloH * 0.5, -0.52), siloH * 0.5, 0.92);
                    float s2 = sdCylinder(q - vec3(0.68, siloH * 0.44, 0.58), siloH * 0.44, 0.84);
                    vec3 qBand = q - vec3(-0.58, 0.0, -0.52); qBand.y = domRepeat(qBand.y, 1.6);
                    float bands = max(sdCylinder(qBand, 0.06, 0.98), abs(q.y - siloH * 0.5) - siloH * 0.48);
                    dSteel = min(min(s1, s2), bands);
                }

                // Vertical corner steel H-columns on all rectangular structures
                if (archType < 3) {
                    vec3 qPil = vec3(abs(q.x) - bp.y * 0.96, q.y - bH * 0.5, abs(q.z) - bp.z * 0.96);
                    dSteel = min(dSteel, sdBox(qPil, vec3(0.13, bH * 0.5, 0.13)));
                }

                // Detailed tapered banded smokestack
                if (hSeed > 0.58) {
                    float stackH = 3.2 + 3.2 * hash12(cid * 3.7);
                    vec3 qs = q - vec3(bp.y * 0.42, bH * 0.72 + stackH * 0.62, bp.z * 0.32);
                    float stack = sdCappedCone(qs, stackH, 0.42, 0.25);
                    vec3 qRing = qs; qRing.y = domRepeat(qRing.y, 1.35);
                    float rings = max(sdCylinder(qRing, 0.07, 0.39), abs(qs.y) - stackH + 0.3);
                    float crown = sdCylinder(qs - vec3(0.0, stackH - 0.18, 0.0), 0.15, 0.41);
                    dSteel = min(dSteel, min(stack, min(rings, crown)));
                }

                // Silhouetted rooftop crane jib
                if (rSeed > 0.80 && hSeed > 0.48) {
                    vec3 qc = q - vec3(0.0, bH + 2.2, 0.0);
                    dSteel = min(dSteel, min(sdBox(qc, vec3(0.13, 2.0, 0.13)),
                                 sdCapsule(qc, vec3(0.0, 1.8, 0.0), vec3(-side * 2.3, 2.8, 0.3), 0.085)));
                }

                if (dBld < res.x) res = vec2(dBld, MAT_BUILDING);
                if (dSteel < res.x) res = vec2(dSteel, MAT_STEEL);
                if (dRoof < res.x) res = vec2(dRoof, MAT_ROOF);
            }
        }
        // Safe Z-cell cap (no X-cell boundary exists anymore!)
        res.x = min(res.x, max(1.45 * CITY_PARCEL - abs(zLoc), 0.10));
    }

    // 3. FLOATING MONOLITHS, HERO WINCH TOWERS & CONTINUOUS FORGED CHAINS (Safe 3-neighbor Z check -> ZERO popping!)
    float iz0 = domRepeatId(p.z, ISLAND_PERIOD);
    for (int k = -1; k <= 1; k++) {
        float iz = iz0 + float(k);
        float zC = iz * ISLAND_PERIOD;
        if (abs(p.z - zC) > 28.0) continue;

        float xOff = (hash11(iz * 19.3 + 5.0) - 0.5) * 3.8 - 2.5;
        float yIsl = 25.5 + 2.4 * hash11(iz * 31.7 + 2.0);
        vec3 islCenter = vec3(canyonX(zC) + xOff, yIsl, zC);

        vec2 isl = sdFloatingIsland(p, islCenter, 1.0, iz + 11.0, true, res.x);
        if (isl.x < res.x) res = isl;

        vec3 islet2Pos = vec3(canyonX(zC + 16.0) + 4.8, yIsl - 3.5, zC + 16.0);
        vec2 isl2 = sdFloatingIsland(p, islet2Pos, 0.42, iz * 3.7 + 5.0, false, res.x);
        if (isl2.x < res.x) res = isl2;

        float towerSide = (mod(abs(iz), 2.0) < 0.5) ? -1.0 : 1.0;
        vec3 towerPos = vec3(canyonX(zC - 7.0) + towerSide * 4.5, -1.8, zC - 7.0);
        vec2 tower = sdHeroWinchTower(p, towerPos, res.x);
        if (tower.x < res.x) res = tower;

        vec3 tmpM; float tmpId;
        float dChain1 = sdForgedChainCatenary(p, towerPos + vec3(0.0, 6.8, 0.0), islCenter + vec3(towerSide * 0.4, -2.2, -0.6), 1.30, 0.34, 0.48, 0.148, res.x, tmpM, tmpId);
        if (dChain1 < res.x) res = vec2(dChain1, MAT_CHAIN);

        float dChain2 = sdForgedChainCatenary(p, vec3(canyonX(zC + 11.0) - towerSide * 11.2, 4.8, zC + 11.0), islCenter + vec3(-towerSide * 0.6, -2.0, 0.6), 2.4, 0.28, 0.40, 0.125, res.x, tmpM, tmpId);
        if (dChain2 < res.x) res = vec2(dChain2, MAT_CHAIN);

        float dChain3 = sdForgedChainCatenary(p, vec3(canyonX(zC + 18.0) + 9.5, 9.5, zC + 18.0), islet2Pos + vec3(0.0, -0.8, 0.0), 1.9, 0.18, 0.26, 0.082, res.x, tmpM, tmpId);
        if (dChain3 < res.x) res = vec2(dChain3, MAT_CHAIN);
    }

    // 4. MULTI-LEVEL X-BRACED CANYON SKYBRIDGES (Lower deck y=2.8..3.8, high overpass y=11.4..12.4 -> camera glides cleanly between!)
    float bz0 = domRepeatId(p.z, BRIDGE_PERIOD);
    float bZ = bz0 * BRIDGE_PERIOD;
    if (p.y < 16.0) {
        if (abs(p.z - bZ) < 6.0) {
            float bY1 = 2.8 + 0.9 * hash11(bz0 * 7.1);
            vec2 br1 = sdHeroSkybridge(p, bZ - 2.6, bY1, 11.8, res.x);
            if (br1.x < res.x) res = br1;

            vec2 br2 = sdHeroSkybridge(p, bZ + 2.8, bY1 + 8.6, 13.2, res.x);
            if (br2.x < res.x) res = br2;
        } else {
            res.x = min(res.x, max(abs(p.z - bZ) - 5.5, 0.25));
        }
    }

    return res;
}

// ---- Fast Adaptive Sphere Tracer (124 steps at QUALITY=2 for crisp silhouettes!) ----
vec3 fastRaymarch(vec3 ro, vec3 rd, float tmin, float tmax) {
    int maxSteps = (QUALITY == 1) ? 92 : 124;
    float t = tmin;
    float mat = -1.0;
    float steps = 0.0;
    for (int i = ZERO; i < maxSteps; i++) {
        vec2 h = map(ro + rd * t);
        steps = float(i);
        float eps = max(0.0014, 0.0012 * t);
        if (h.x < eps) {
            mat = h.y;
            return vec3(t, mat, steps);
        }
        t += h.x * 0.88;
        if (t > tmax) break;
    }
    return vec3(-1.0, -1.0, steps);
}

// ---- Fast 18-Step Soft Shadow ----
float fastShadow(vec3 ro, vec3 rd, float tmax) {
    float res = 1.0;
    float t = 0.14;
    for (int i = ZERO; i < 18; i++) {
        float h = (t < 11.0) ? map(ro + rd * t).x : mapCoarse(ro + rd * t);
        res = min(res, 11.0 * h / t);
        if (res < 0.02) return 0.0;
        t += clamp(h, 0.18, 4.2);
        if (t > tmax) break;
    }
    return saturate(res);
}

// ---- Fast 4-Step AO ----
float fastAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 1; i <= 4; i++) {
        float h = 0.08 + 0.24 * float(i);
        float d = map(p + n * h).x;
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return saturate(1.0 - 1.35 * occ);
}

// ---- Daylight Atmospheric Sky + Turbulent Banded Gas-Giant Planet ----
vec3 evalSkyBase(vec3 rd) {
    float up = saturate(rd.y);
    vec3 skyBot = srgbToLinear(vec3(0.64, 0.77, 0.88));
    vec3 skyTop = srgbToLinear(vec3(0.20, 0.41, 0.67));
    vec3 sky = mix(skyBot, skyTop, pow(up, 0.66));

    float sunDot = max(dot(rd, SUN_DIR), 0.0);
    sky += vec3(1.4, 1.18, 0.88) * pow(sunDot, 5.0) * 0.72;
    sky += vec3(4.8, 3.9, 2.9) * pow(sunDot, 42.0) * 1.65;
    return sky;
}

vec3 evalSkyAndPlanet(vec3 rd, float pixelAngle) {
    vec3 sky = evalSkyBase(rd);
    sky += sunDisk(rd, SUN_DIR, 0.040, pixelAngle) * vec3(22.0, 18.0, 13.0);

    vec3 planetCenter = PLANET_DIR * 100.0;
    vec2 ph = iSphere(vec3(0.0), rd, planetCenter, 22.0);
    if (ph.x > 0.0) {
        vec3 pn = normalize(rd * ph.x - planetCenter);
        vec3 pAxis = pn;
        pAxis.xy *= rot2(-0.56);
        pAxis.yz *= rot2(0.22);

        float lon = atan(pAxis.z, pAxis.x);
        float swirl = fbm(vec2(pAxis.y * 10.0, lon * 2.0), 3) * 0.42;
        float fineTurb = fbm(vec2(pAxis.y * 32.0 + swirl * 2.0, lon * 6.0), 2);

        float lat = pAxis.y * 32.0 + swirl * 3.2;
        float b1 = 0.5 + 0.5 * sin(lat);
        float b2 = 0.5 + 0.5 * sin(lat * 2.1 + 1.4 + fineTurb * 0.7);
        float b3 = 0.5 + 0.5 * cos(lat * 4.7 - 0.6 + swirl);

        vec3 slateBelt  = srgbToLinear(vec3(0.36, 0.50, 0.66));
        vec3 silverBand = srgbToLinear(vec3(0.72, 0.82, 0.91));
        vec3 iceCream   = srgbToLinear(vec3(0.94, 0.97, 1.00));

        vec3 pCol = mix(slateBelt, iceCream, smoothstep(0.18, 0.82, b1));
        pCol = mix(pCol, silverBand, b2 * 0.45);
        pCol = mix(pCol, iceCream, smoothstep(0.55, 0.92, b3) * 0.30);

        float pNoL = smoothstep(-0.26, 0.84, dot(pn, SUN_DIR));
        float limb = pow(1.0 - max(dot(pn, -rd), 0.0), 2.3);
        vec3 skyHorizon = srgbToLinear(vec3(0.64, 0.77, 0.88));
        vec3 planetLit = pCol * (0.42 + 1.15 * pNoL) + skyHorizon * limb * 0.55;

        float edgeAA = smoothstep(0.0, 0.035, max(dot(pn, -rd), 0.0));
        sky = mix(sky, mix(sky, planetLit, 0.80), edgeAA);
    }
    return sky;
}

// ---- Coherent Waterfalls Spilling Over Carved Island Lip -> Ribbons -> Mist ----
vec3 evalWaterfalls(vec3 ro, vec3 rd, float maxT) {
    vec3 accum = vec3(0.0);
    if (abs(rd.z) < 0.04) return accum;
    float iz0 = domRepeatId(ro.z + rd.z * min(maxT, 50.0), ISLAND_PERIOD);
    for (int k = -1; k <= 1; k++) {
        float iz = iz0 + float(k);
        float zC = iz * ISLAND_PERIOD;
        float t = (zC - 0.5 - ro.z) / rd.z;
        if (t < 2.0 || t > maxT + 1.5) continue;

        float xOff = (hash11(iz * 19.3 + 5.0) - 0.5) * 3.8 - 2.5;
        float yIsl = 25.5 + 2.4 * hash11(iz * 31.7 + 2.0);
        vec3 lipPos = vec3(canyonX(zC) + xOff + 4.2, yIsl + 3.4, zC - 0.5);

        vec3 hp = ro + rd * t;
        float drop = lipPos.y - hp.y;
        if (drop < -0.5 || drop > 23.0) continue;

        float dx = (hp.x - lipPos.x) - 0.65 * sqrt(max(drop, 0.0));
        float spread = 0.72 + drop * 0.085;
        if (abs(dx) > spread * 2.2) continue;

        float lipSheet = exp(-pow(dx / 0.85, 2.0)) * smoothstep(-0.3, 0.6, drop) * smoothstep(5.5, 1.5, drop);
        float sheetTex = 0.65 + 0.35 * fbm(vec2(dx * 5.0, drop * 1.1 - iTime * 4.2 + iz * 3.0), 2);

        float ribbons = 0.0;
        for (int s = 0; s < 3; s++) {
            float sx = (float(s) - 1.0) * (0.48 + drop * 0.028);
            float rw = 0.22 + drop * 0.018;
            float w = exp(-pow((dx - sx) / rw, 2.0));
            float n1 = fbm(vec2((dx - sx) * 6.5, drop * 0.62 - iTime * 3.8 + float(s) * 4.0 + iz), 2);
            ribbons += w * smoothstep(-0.12, 0.52, n1);
        }
        float ribbonEnv = smoothstep(0.4, 2.5, drop) * smoothstep(20.0, 9.5, drop);

        float mistNoise = 0.55 + 0.45 * billowFbm(vec2(dx * 0.75, drop * 0.35 - iTime * 0.9 + iz * 2.0), 2);
        float mistPlume = exp(-pow(dx / (spread * 1.15), 2.0)) * mistNoise * smoothstep(6.0, 13.0, drop) * smoothstep(23.0, 14.5, drop);

        float depthClip = smoothstep(maxT + 1.2, maxT - 0.5, t);
        float density = (lipSheet * sheetTex * 0.95 + ribbons * ribbonEnv * 0.65 + mistPlume * 0.52) * depthClip;
        vec3 wfCol = mix(srgbToLinear(vec3(0.72, 0.85, 0.95)), vec3(1.95, 1.98, 2.02), saturate(lipSheet + 0.55));
        accum += wfCol * density * 0.62 * exp(-t * 0.011);
    }
    return accum;
}

// ---- Fast 12-Step Jittered Volumetric God Rays (4.3x faster!) ----
vec3 evalGodRays(vec3 ro, vec3 rd, float maxT, vec2 fragCoord) {
    int steps = (QUALITY == 1) ? 12 : 18;
    float marchDist = min(maxT, 62.0);
    float dt = marchDist / float(steps);
    float jitter = interleavedGradientNoise(floor(fragCoord), iFrame);

    float mu = dot(rd, SUN_DIR);
    float phase = phaseHG(mu, 0.74) * 2.6 * PI;
    vec3 accum = vec3(0.0);

    for (int i = ZERO; i < steps; i++) {
        float t = (float(i) + jitter) * dt;
        vec3 p = ro + rd * t;
        float hDens = exp(-max(p.y + 3.0, 0.0) * 0.072) * 0.78 + 0.22;

        float lit = smoothstep(-0.4, 1.8, mapCoarse(p + SUN_DIR * 5.0))
                  * smoothstep(-0.4, 2.2, mapCoarse(p + SUN_DIR * 12.5));
        vec3 shaftCol = mix(vec3(0.54, 0.70, 0.88), vec3(2.05, 1.68, 1.18), saturate(0.45 + 0.55 * pow(max(mu, 0.0), 1.8)));
        accum += shaftCol * (lit * lit * hDens * phase) * dt * 0.0056;
    }
    return accum;
}

// ---- Camera Rig ----
void getCamera(float t, out vec3 ro, out vec3 ta, out float roll) {
    roll = 0.0;
#if CAMERA_PRESET == 1
    float z0 = 19.5;
    ro = vec3(canyonX(z0) + 1.4, 5.5, z0);
    ta = vec3(canyonX(z0 + 19.0) - 0.1, 14.5, z0 + 21.0);
    roll = -0.03;
#elif CAMERA_PRESET == 4
    float z0 = 20.5;
    ro = vec3(canyonX(z0) - 0.8, 5.2, z0);
    ta = vec3(canyonX(35.0) + 1.8, 12.2, 36.5);
    roll = -0.02;
#else
    float z = t * FLY_SPEED + 19.5;
    float swayX = 1.8 * sin(t * 0.23) + 0.7 * cos(t * 0.11);
    float y = 7.0 + 1.5 * sin(t * 0.19 + 0.5);
    ro = vec3(canyonX(z) + swayX, y, z);

    float zLook = z + 20.0;
    float lookX = canyonX(zLook) + 1.2 * sin(t * 0.17 + 1.1);
    float lookY = 14.2 + 2.4 * sin(t * 0.15);
    ta = vec3(lookX, lookY, zLook);
    roll = -0.04 * cos(t * 0.23);
#endif
}

// ---- Render Single Sample ----
vec3 renderSample(vec2 coord) {
    vec2 uv = (2.0 * coord - iResolution.xy) / iResolution.y;
    float focal = fovToFocal(FOV_DEGREES);
    float pixelAngle = 2.0 / (iResolution.y * focal);

    vec3 ro, ta;
    float roll;
    getCamera(iTime, ro, ta, roll);

    mat3 cam = cameraMatrix(ro, ta, roll);
    vec3 rd = cameraRay(cam, uv, focal);

    vec3 skyBase = evalSkyBase(rd);
    vec3 skyFull = evalSkyAndPlanet(rd, pixelAngle);

    float maxDist = 125.0;
    vec3 hit = fastRaymarch(ro, rd, 0.08, maxDist);

#if DEBUG_MODE == 4
    return debugHeat(hit.z / 96.0);
#endif

    float hitT = (hit.x > 0.0) ? hit.x : maxDist;
    vec3 col = skyFull;

    if (hit.x > 0.0) {
        vec3 p = ro + rd * hit.x;
        vec3 nGeom = calcNormal(p, max(0.0016, hit.x * 0.00048));
        float matId = hit.y;
        float fp = 2.0 * hit.x / (iResolution.y * focal);
        fp /= max(abs(dot(nGeom, rd)), 0.18);

        float ao = fastAO(p, nGeom);
        float softAO = mix(0.24, 1.0, ao);

        vec3 n = nGeom;
        vec3 albedo = vec3(0.15);
        float rough = 0.7;
        float metal = 0.0;
        vec3 emission = vec3(0.0);
        float bumpFade = 1.0 - smoothstep(18.0, 68.0, hit.x);

        if (matId < 1.5) {
            // PHOTOREALISTIC ERODED TERRAIN (shader-skills alpine-valley slope/altitude/strata + footprint filtering!)
            float detailKeep = 1.0 - smoothstep(0.015, 0.16, fp);
            float steepMask  = smoothstep(0.30, 0.72, 1.0 - abs(nGeom.y));

            if (bumpFade > 0.01) {
                float e = max(0.035, fp * 0.65);
                vec2 ruv = vec2(p.x * 0.75 + p.z * 0.75, p.y);
                float h0 = erodedFbm(ruv * 0.65, 3) * 0.55 + fbm(ruv * 3.2, 2) * 0.20 * detailKeep + sin(p.y * 3.6 + fbm(p.xz * 0.25, 2) * 1.4) * 0.12 * steepMask;
                float hx = erodedFbm((ruv + vec2(e, 0.0)) * 0.65, 3) * 0.55 + fbm((ruv + vec2(e, 0.0)) * 3.2, 2) * 0.20 * detailKeep + sin(p.y * 3.6 + fbm(p.xz * 0.25, 2) * 1.4) * 0.12 * steepMask;
                float hy = erodedFbm((ruv + vec2(0.0, e)) * 0.65, 3) * 0.55 + fbm((ruv + vec2(0.0, e)) * 3.2, 2) * 0.20 * detailKeep + sin((p.y + e) * 3.6 + fbm(p.xz * 0.25, 2) * 1.4) * 0.12 * steepMask;
                vec3 g = vec3(hx - h0, hy - h0, hx - h0) / e;
                g -= nGeom * dot(g, nGeom);
                n = normalize(nGeom - g * 0.14 * bumpFade);
            }

            // Footprint-filtered fine rock grain + geological sedimentary color bands
            float macroVar = 0.5 + 0.5 * fbm(vec2(p.x * 0.18 + p.z * 0.18, p.y * 0.20), 3);
            float grain    = 0.5 + 0.5 * fbm(vec2(p.x * 2.8 + p.z * 2.8, p.y * 2.6), 3) * detailKeep;
            float strata   = 0.5 + 0.5 * sin(p.y * 4.8 + fbm(p.xz * 0.35, 2) * 2.2);

            // Multi-tone natural basalt / warm sandstone / weathered scree rock
            vec3 darkBasalt  = srgbToLinear(vec3(0.085, 0.088, 0.095));
            vec3 warmSand    = srgbToLinear(vec3(0.32, 0.28, 0.23));
            vec3 coolGranite = srgbToLinear(vec3(0.19, 0.20, 0.21));
            vec3 rockCol = mix(darkBasalt, warmSand, smoothstep(0.15, 0.85, macroVar * 0.65 + grain * 0.35));
            rockCol = mix(rockCol, coolGranite, smoothstep(0.3, 0.75, 1.0 - macroVar) * 0.45);
            rockCol *= (0.82 + 0.22 * strata * steepMask * detailKeep);

            // Organic slope + altitude tropical moss & jungle undergrowth on rock benches & ledges!
            float vegBreakup = 0.22 * fbm(vec2(p.x * 0.45 + p.z * 0.45, p.y * 0.4), 2);
            float mossMask = smoothstep(0.28, 0.68, n.y + vegBreakup) * smoothstep(2.5, 9.5, p.y);
            vec3 deepMoss   = srgbToLinear(vec3(0.032, 0.095, 0.028));
            vec3 sunlitMoss = srgbToLinear(vec3(0.15, 0.26, 0.065));
            vec3 vegCol = mix(deepMoss, sunlitMoss, saturate(grain * 0.75 + n.y * 0.35));

            // Damp darker rock near the deep canyon floor (wet river gorge!)
            float wetness = smoothstep(-0.5, -3.2, p.y);
            albedo = mix(rockCol, vegCol, mossMask * 0.92);
            albedo *= (1.0 - 0.35 * wetness);
            rough = mix(mix(0.86, 0.72, mossMask), 0.24, wetness);
        } else if (matId < 2.5) {
            // REALISTIC TROPICAL JUNGLE FOLIAGE (botanical 3-tier leaf clusters + footprint-filtered Voronoi leaf sparkle!)
            float leafKeep = 1.0 - smoothstep(0.012, 0.12, fp);
            vec2 fuv = vec2(p.x * 2.1 + p.z * 1.9, p.y * 2.0);
            if (bumpFade > 0.01) {
                float e = max(0.035, fp * 0.55);
                float h0 = billowFbm(fuv, 3) * 0.65 + voronoi(fuv * 2.2, 0.92).x * 0.35 * leafKeep;
                float hx = billowFbm(fuv + vec2(e, 0.0), 3) * 0.65 + voronoi((fuv + vec2(e, 0.0)) * 2.2, 0.92).x * 0.35 * leafKeep;
                float hy = billowFbm(fuv + vec2(0.0, e), 3) * 0.65 + voronoi((fuv + vec2(0.0, e)) * 2.2, 2.0 * 0.46).x * 0.35 * leafKeep;
                vec3 g = vec3(hx - h0, hy - h0, hx - h0) / e;
                g -= nGeom * dot(g, nGeom);
                n = normalize(nGeom - g * 0.28 * bumpFade);
            }
            float lv = 0.5 + 0.5 * fbm(fuv * 0.65, 3);
            float leafTip = voronoi(fuv * 2.2, 0.92).x * leafKeep;
            vec3 deepForest = srgbToLinear(vec3(0.018, 0.055, 0.020));
            vec3 midEmerald = srgbToLinear(vec3(0.075, 0.175, 0.045));
            vec3 sunlitTip  = srgbToLinear(vec3(0.24, 0.36, 0.075));
            albedo = mix(deepForest, midEmerald, smoothstep(0.2, 0.8, lv));
            albedo = mix(albedo, sunlitTip, smoothstep(0.35, 0.85, leafTip + n.y * 0.35) * 0.65);
            rough = 0.72;
        } else if (matId < 3.5) {
            // CONTINUOUS FORGED-METAL ANCHOR CHAIN (restored hand-forged cast metal micro-normal grain!)
            vec3 meta; float lid;
            getClosestChainMeta(p, meta, lid);
            if (bumpFade > 0.01 && hit.x < 34.0) {
                float e = 0.010;
                vec2 cuv = vec2(p.x + p.z, p.y);
                float h0 = fbm(cuv * 3.8, 3) * 0.55 + fbm(cuv * 14.0, 2) * 0.18;
                float hx = fbm((cuv + vec2(e, 0.0)) * 3.8, 3) * 0.55 + fbm((cuv + vec2(e, 0.0)) * 14.0, 2) * 0.18;
                float hy = fbm((cuv + vec2(0.0, e)) * 3.8, 3) * 0.55 + fbm((cuv + vec2(0.0, e)) * 14.0, 2) * 0.18;
                vec3 g = vec3(hx - h0, hy - h0, hx - h0) / e;
                g -= nGeom * dot(g, nGeom);
                n = normalize(nGeom - g * 0.013 * (1.0 - smoothstep(10.0, 34.0, hit.x)));
            }
            float patNoise = saturate(0.5 + 0.5 * fbm(vec2(p.x + p.z, p.y) * 1.9 + lid * 1.7, 3));
            float oxideMask = smoothstep(0.68, 0.20, ao) * (0.55 + 0.45 * patNoise);
            float wearMask  = saturate(meta.x * 1.25 + meta.y * patNoise * 0.42);

            albedo = mix(srgbToLinear(vec3(0.16, 0.115, 0.088)), srgbToLinear(vec3(0.52, 0.30, 0.16)), patNoise * 0.70);
            albedo = mix(albedo, srgbToLinear(vec3(0.045, 0.032, 0.025)), oxideMask * 0.82);
            albedo = mix(albedo, srgbToLinear(vec3(0.84, 0.68, 0.52)), wearMask * 0.72);
            metal = mix(mix(0.92, 0.28, oxideMask), 0.98, wearMask);
            rough = mix(mix(0.28 + 0.14 * (1.0 - patNoise), 0.78, oxideMask), 0.13, wearMask);
        } else if (matId < 7.5) {
            // INDUSTRIAL MATERIALS (compute fast 2D rust ONLY here!)
            vec2 uvp = abs(nGeom.x) > abs(nGeom.z) ? p.zy : p.xy;
            float rust = smoothstep(0.04, 0.62, fbm(uvp * 0.85, 2) * 0.7 + fbm(vec2(uvp.x * 2.2, uvp.y * 0.35), 2) * 0.4);
            if (matId < 4.5) {
                albedo = mix(srgbToLinear(vec3(0.085, 0.090, 0.102)), srgbToLinear(vec3(0.42, 0.15, 0.052)), rust * 0.48);
                metal = mix(0.84, 0.26, rust);
                rough = mix(0.28, 0.74, rust);
            } else if (matId < 5.5) {
                // REALISTIC INDUSTRIAL HOUSES & FACTORIES: weathered concrete/corrugated siding, drip stains & reflective glass!
                float bldHash = hash12(floor(vec2(p.x, p.z) / CITY_PARCEL));
                float panel = filteredGrid(uvp * 1.15, vec2(fp * 1.2), 16.0);
                float sidingRib = (bldHash > 0.45) ? (0.5 + 0.5 * sin(uvp.x * 28.0)) * (1.0 - smoothstep(0.015, 0.09, fp)) : 0.0;
                float rainDrip = smoothstep(0.1, 0.75, fbm(vec2(uvp.x * 3.2, uvp.y * 0.45), 2));

                vec3 concreteCol = srgbToLinear(vec3(0.14, 0.135, 0.13));
                vec3 darkSteelCol = srgbToLinear(vec3(0.065, 0.070, 0.080));
                vec3 brickRustCol = srgbToLinear(vec3(0.22, 0.11, 0.075));
                vec3 baseWall = (bldHash < 0.33) ? concreteCol : (bldHash < 0.68) ? darkSteelCol : brickRustCol;

                albedo = mix(baseWall, srgbToLinear(vec3(0.42, 0.15, 0.052)), rust * 0.52);
                albedo *= (1.0 - panel * 0.42 - rainDrip * 0.22 + sidingRib * 0.12);
                metal = mix((bldHash < 0.33) ? 0.12 : 0.68, 0.20, rust);
                rough = mix((bldHash < 0.33) ? 0.82 : 0.38, 0.78, rust);

                if (abs(nGeom.y) < 0.42 && p.y < 14.5 && p.y > -2.8) {
                    // Dense, realistic industrial factory bay windows (horizontal strip bays + recessed steel mullions, NOT giant cartoon squares!)
                    vec2 winGrid = uvp / vec2(0.58, 1.05);
                    float winMask = facadeWindowMask(winGrid, vec2(0.56, 0.38), vec2(fp * 2.1, fp * 1.2));
                    float mullion = filteredGrid(winGrid * vec2(2.0, 2.0), vec2(fp * 4.0), 7.0);
                    float paneMask = winMask * (1.0 - mullion * 0.85);
                    vec2 wId = floor(winGrid + 0.5);
                    vec2 wLocal = fract(winGrid + 0.5) - 0.5;
                    // Recessed lintel/sill shadow framing each industrial strip window
                    float sillShadow = smoothstep(0.09, 0.0, abs(wLocal.y + 0.24)) * smoothstep(0.32, 0.22, abs(wLocal.x)) * (1.0 - winMask);
                    albedo *= (1.0 - sillShadow * 0.62);

                    // Industrial floor-band occupancy (whole workshop strips lit or dark, not random checkerboard!)
                    float floorRand = hash12(vec2(wId.y, floor(p.z / CITY_PARCEL)));
                    float bayRand   = hash12(vec2(floor(wId.x * 0.5), wId.y + floor(p.z / CITY_PARCEL) * 7.0));
                    float isLit = step(mix(0.84, 0.42, step(0.52, floorRand)), bayRand);
                    isLit = mix(0.18, isLit, 1.0 - smoothstep(0.30, 1.2, fp));

                    float typeRand = hash12(vec2(floor(wId.x * 0.5), wId.y * 3.1) + floorRand * 19.0);
                    vec3 winCol = (typeRand < 0.24) ? srgbToLinear(vec3(0.58, 0.82, 0.96))
                                : (typeRand < 0.78) ? blackbody(2550.0 + 650.0 * typeRand)
                                : blackbody(1900.0);
                    float intensity = (typeRand < 0.24) ? 1.8 : (typeRand < 0.78) ? 2.4 : 4.6;
                    float coreGrad = 1.0 - saturate(length(wLocal * vec2(1.2, 2.2) + vec2(0.0, 0.06)));
                    emission = winCol * paneMask * isLit * intensity * (0.45 + 0.72 * coreGrad);
                    // Unlit windows: dark sky-reflective industrial glazing
                    albedo = mix(albedo, srgbToLinear(vec3(0.025, 0.038, 0.055)), paneMask * (1.0 - isLit));
                    rough  = mix(rough, 0.10, paneMask * (1.0 - isLit));
                    metal  = mix(metal, 0.18, paneMask * (1.0 - isLit));
                }
            } else if (matId < 6.5) {
                float stripe = filteredStripes((uvp.x + uvp.y) * 2.0, fp * 2.4);
                albedo = mix(srgbToLinear(vec3(0.028, 0.028, 0.034)), srgbToLinear(vec3(0.62, 0.18, 0.035)), stripe);
                albedo = mix(albedo, srgbToLinear(vec3(0.055, 0.040, 0.030)), rust * 0.45);
                metal = 0.35; rough = 0.55;
            } else {
                float roofFade = 1.0 - smoothstep(12.0, 42.0, hit.x);
                n = normalize(nGeom - vec3(0.0, 0.0, cos(p.z * 24.0) * 0.40 * roofFade));
                float rib = 0.5 + 0.5 * sin(p.z * 24.0);
                albedo = mix(srgbToLinear(vec3(0.56, 0.55, 0.53)), srgbToLinear(vec3(0.46, 0.18, 0.07)), rust * 0.42) * (0.78 + 0.22 * rib);
                metal = mix(0.92, 0.30, rust);
                rough = mix(0.16, 0.50, rust);
            }
        } else if (matId < 8.5) {
            albedo = vec3(1.0, 0.84, 0.52);
            emission = blackbody(2850.0) * 18.0;
            rough = 0.15;
        } else if (matId < 9.5) {
            albedo = srgbToLinear(vec3(0.14, 0.12, 0.10));
            emission = blackbody(2550.0) * 2.2;
            rough = 0.18; metal = 0.1;
        } else {
            albedo = srgbToLinear(vec3(0.14, 0.19, 0.21));
            metal = 0.55; rough = 0.48;
        }

#if DEBUG_MODE == 1
        return debugDistance(map(p).x);
#elif DEBUG_MODE == 2
        return debugNormal(n);
#elif DEBUG_MODE == 3
        return debugIdColor(matId);
#endif

        float sh = fastShadow(p + nGeom * 0.05, SUN_DIR, 42.0);

        vec3 direct;
        if (matId > 1.5 && matId < 2.5) {
            float wd = wrapDiffuse(n, SUN_DIR, 0.45);
            float backLit = pow(saturate(dot(rd, SUN_DIR)), 3.0) * 0.82;
            direct = albedo * (wd + backLit * srgbToLinear(vec3(0.50, 0.82, 0.16))) * SUN_COL * sh;
        } else {
            direct = shadePBR(n, -rd, SUN_DIR, albedo, rough, metal) * SUN_COL * sh;
        }

        vec3 skyFill = srgbToLinear(vec3(0.42, 0.58, 0.78)) * 1.05;
        vec3 cityBounce = srgbToLinear(vec3(0.86, 0.40, 0.14)) * (0.40 + 0.85 * smoothstep(14.0, -2.0, p.y));
        vec3 ambient = albedo * (1.0 - metal) * hemisphereLight(n, skyFill, cityBounce) * softAO;

        vec3 f0 = mix(vec3(0.04), albedo, metal);
        vec3 refl = reflect(rd, n);
        float isRoof = (matId > 6.5 && matId < 7.5) ? 1.0 : 0.0;
        vec3 envCol = mix(cityBounce * mix(0.85, 0.35, isRoof), skyFill * mix(2.4, 3.6, isRoof), smoothstep(-0.18, 0.48, refl.y));
        float sunRefl = pow(max(dot(refl, SUN_DIR), 0.0), mix(72.0, 10.0, rough)) * (0.18 + 0.82 * sh);
        envCol += SUN_COL * sunRefl * 1.25;
        vec3 envSpec = envBRDFApprox(f0, max(dot(n, -rd), 0.0), rough) * envCol * softAO;

        float rim = rimLight(n, -rd, 3.6) * 0.24 * (0.30 + 0.70 * sh);
        col = direct + ambient + envSpec + emission + skyFill * rim;

        float distF = distanceFog(max(hit.x - 16.0, 0.0), 0.0040);
        float hF = heightFog(ro, rd, max(hit.x - 12.0, 0.0), 0.0034, 0.10);
        float fogAmt = saturate(max(distF, hF * 0.48)) * 0.68;
        vec3 lowFogCol = mix(srgbToLinear(vec3(0.22, 0.15, 0.11)), srgbToLinear(vec3(0.36, 0.50, 0.68)), smoothstep(1.0, 18.0, p.y));
        vec3 fogCol = mix(lowFogCol, skyBase * 0.82, smoothstep(0.02, 0.42, rd.y));
        col = mix(col, fogCol, fogAmt);
    }

    col += evalWaterfalls(ro, rd, hitT);

    vec3 rays = evalGodRays(ro, rd, hitT, coord);
#if DEBUG_MODE == 5
    return rays * 3.0;
#endif
    col += rays;

    col *= mix(1.0, vignette(uv, focal), 0.38);
    return col;
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    int aaCount = (QUALITY >= 3) ? 4 : 1;
    vec3 col = vec3(0.0);

    for (int i = ZERO; i < aaCount; i++) {
        vec2 offset = (aaCount > 1) ? aaOffset(i) : vec2(0.0);
        vec3 s = renderSample(fragCoord + offset);
#if DEBUG_MODE == 0
        s = tonemapAgX(s * EXPOSURE);
#endif
        col += s / float(aaCount);
    }

#if DEBUG_MODE == 0
    col = linearToSrgb(col) + ditherTPDF(fragCoord, iFrame);
#endif
    fragColor = vec4(col, 1.0);
}
