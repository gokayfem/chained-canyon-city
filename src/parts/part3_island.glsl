// PART 3 LOOKDEV: Hero Floating Rock Monolith + Jungle Crown + Waterfalls (Reference Images 1, 2, 3)
// Features:
//   - Asymmetrical craggy inverted mountain massif built from multi-lobe fractured rock volumes
//   - True 3D stepped sedimentary rock strata + vertical tectonic fissures + 5-octave limestone micro-bump
//   - Lush backlit tropical jungle canopy crowning the top & spilling over cliff ledges + hanging vines
//   - Multi-stream sunlit waterfalls pouring directly down the cliff face with billowing mist spray
//
// @render time=0.0

#define DEBUG_MODE 0

// Bright overhead-front-right daylight sun matching Image 2!
const vec3 SUN_DIR = normalize(vec3(0.52, 0.56, 0.64));
const vec3 SUN_COL = vec3(8.0, 7.2, 6.0);

const float MAT_ROCK    = 1.0;
const float MAT_FOLIAGE = 2.0;
const float MAT_STEEL   = 3.0;

// ---- Lipschitz-Safe 3D Sedimentary Rock Field (100% solid, zero holes, crisp stepped strata!) ----
float rockSlabField(vec3 p, float seed) {
    float tilt = fbm(p.xz * 0.14 + seed, 2) * 1.1;
    float yS = p.y * 1.85 + tilt;
    // Continuous sawtooth-like terraced strata (Lipschitz-bounded!)
    float slab = (sin(yS) + 0.35 * sin(yS * 2.0) + 0.14 * sin(yS * 4.0)) * 0.28;
    // Pure Cartesian 3D crags & ridges (never blows up near axis!)
    float crag = ridgedFbm(p.xz * 0.18 + vec2(seed * 3.0, p.y * 0.08), 3) * 1.35;
    float macro = fbm(p * 0.24 + seed, 3, 2.0, 0.5) * 1.15;
    return slab + crag + macro;
}

vec2 sdHeroFloatingIsland(vec3 p, float seed) {
    vec3 q = p;
    float dSphere = length(q) - 14.5;
    if (dSphere > 2.5) return vec2(dSphere, MAT_ROCK);

    // Asymmetrical multi-lobe inverted cliff massif (Image 2!)
    float core  = sdCappedCone(q, 5.8, 1.6, 6.8);
    float lobe1 = sdCappedCone(q - vec3(-2.6, 0.7, 1.2), 4.6, 1.1, 4.4);
    float lobe2 = sdCappedCone(q - vec3(2.8, 0.4, -1.4), 4.8, 0.9, 4.6);
    float keel  = sdCappedCone(q - vec3(0.4, -4.6, 0.5), 2.8, 0.35, 2.4);
    float base  = smin(smin(core, lobe1, 1.4), smin(lobe2, keel, 1.4), 1.4);

    float disp = rockSlabField(q, seed);
    float dRock = (base - disp + 1.05) * 0.46;
    vec2 res = vec2(dRock, MAT_ROCK);

    // Lush tropical jungle canopy crowning the top & spilling over cliff lips
    if (q.y > 2.0) {
        float bush = billowFbm(q.xz * 0.42 + seed * 3.1, 3) * 1.8 + voronoi(q.xz * 1.15, 0.9).x * 0.45;
        float dCrown = (sdEllipsoid(q - vec3(0.0, 6.2, 0.0), vec3(7.4, 2.4, 7.2)) - bush * 0.58) * 0.68;
        if (dCrown < res.x) res = vec2(dCrown, MAT_FOLIAGE);
    }

    // Hanging trailing jungle vines from underside ledges (Image 1 & 2)
    if (q.y < 1.5 && q.y > -10.5 && length(q.xz) < 6.4) {
        vec2 vId = domRepeatId(q.xz, vec2(1.15));
        float vSeed = hash12(vId + seed * 17.0);
        if (vSeed > 0.62) {
            vec2 vLoc = q.xz - vId * 1.15 + (hash22(vId * 3.1) - 0.5) * 0.52;
            float vLen = 2.4 + 4.4 * hash12(vId * 9.7);
            float vTop = -2.2 - 1.8 * hash12(vId * 5.3);
            float dVine = sdCapsule(vec3(vLoc.x, q.y, vLoc.y), vec3(0.0, vTop, 0.0), vec3(0.0, vTop - vLen, 0.0), 0.032);
            if (dVine < res.x) res = vec2(dVine, MAT_FOLIAGE);
        }
    }

    return res;
}

vec2 map(vec3 p) {
    return sdHeroFloatingIsland(p, 7.0);
}

// ---- Shimmering Multi-Stream Waterfalls Pouring Directly Over the Cliff Face (Image 2!) ----
vec3 evalIslandWaterfalls(vec3 ro, vec3 rd, float maxT) {
    vec3 accum = vec3(0.0);
    // 3 waterfall curtains hugging the front/side cliff face (z = 4.6..5.4)
    for (int i = 0; i < 3; i++) {
        float fi = float(i);
        float zPlane = 4.2 + fi * 0.65;
        if (abs(rd.z) < 0.04) continue;
        float t = (zPlane - ro.z) / rd.z;
        if (t < 1.0 || t > maxT + 2.5) continue;

        vec3 hp = ro + rd * t;
        float xCenter = (fi - 1.0) * 3.1 + 0.5;
        float dx = hp.x - xCenter;
        if (abs(dx) < 1.8 && hp.y > -12.5 && hp.y < 5.6) {
            // Multiple delicate foamy water ribbons + mist widening downward
            float ribbons = 0.0;
            for (int r = 0; r < 3; r++) {
                float rx = (float(r) - 1.0) * 0.42;
                float w = exp(-pow((dx - rx) / (0.14 + 0.08 * smoothstep(4.0, -10.0, hp.y)), 2.0));
                float n1 = fbm(vec2((dx - rx) * 11.0, hp.y * 0.72 + iTime * 3.4 + fi * 5.0 + float(r) * 3.0), 3);
                float n2 = fbm(vec2((dx - rx) * 24.0, hp.y * 1.8 + iTime * 5.5), 2);
                ribbons += w * smoothstep(-0.08, 0.50, n1 + n2 * 0.35);
            }
            float mistSpray = exp(-pow(dx / 1.15, 2.0)) * smoothstep(2.5, -10.5, hp.y) * 0.38;
            float vFade = smoothstep(-12.5, -4.0, hp.y) * smoothstep(5.6, 3.8, hp.y);
            // Only visible in front of or just below the cliff face
            float depthFade = smoothstep(maxT + 2.0, maxT - 0.8, t);
            float alpha = (ribbons * 0.75 + mistSpray) * vFade * depthFade;
            vec3 wfCol = mix(srgbToLinear(vec3(0.76, 0.86, 0.94)), vec3(2.2, 2.22, 2.25), 0.72);
            accum += wfCol * alpha * 0.58;
        }
    }
    return accum;
}

vec3 renderSample(vec2 coord) {
    vec2 uv = (2.0 * coord - iResolution.xy) / iResolution.y;
    vec3 ro = vec3(-1.5, -5.8, 17.5);
    vec3 ta = vec3(0.0, 0.6, 0.0);
    mat3 cam = cameraMatrix(ro, ta, 0.0);
    vec3 rd = cameraRay(cam, uv, fovToFocal(48.0));

    // Bright daylight sky matching Image 2
    vec3 sky = mix(srgbToLinear(vec3(0.76, 0.86, 0.94)), srgbToLinear(vec3(0.32, 0.54, 0.76)), saturate(rd.y * 0.9 + 0.15));
    sky += vec3(4.5, 4.0, 3.2) * pow(max(dot(rd, SUN_DIR), 0.0), 18.0);

    vec3 hit = raymarch(ro, rd, 0.1, 45.0, 0.85);
    float hitT = (hit.x > 0.0) ? hit.x : 45.0;
    vec3 col = sky;

    if (hit.x > 0.0) {
        vec3 p = ro + rd * hit.x;
        vec3 nGeom = calcNormal(p, 0.0025);
        float matId = hit.y;

        // Crisp 3D micro-normal relief (horizontal limestone cleavage + fine rock grain)
        vec3 n = nGeom;
        if (matId < 1.5) {
            float e = 0.03;
            float h0 = sin(p.y * 7.5 + fbm(p.xz * 0.4, 2) * 1.5) * 0.25 + fbm(p * 2.2, 3, 2.0, 0.52) * 0.45 + ridgedFbm(p.xz * 1.8 + p.y, 2) * 0.22;
            float hx = sin(p.y * 7.5 + fbm((p.xz + vec2(e, 0.0)) * 0.4, 2) * 1.5) * 0.25 + fbm((p + vec3(e, 0.0, 0.0)) * 2.2, 3, 2.0, 0.52) * 0.45 + ridgedFbm((p.xz + vec2(e, 0.0)) * 1.8 + p.y, 2) * 0.22;
            float hy = sin((p.y + e) * 7.5 + fbm(p.xz * 0.4, 2) * 1.5) * 0.25 + fbm((p + vec3(0.0, e, 0.0)) * 2.2, 3, 2.0, 0.52) * 0.45 + ridgedFbm(p.xz * 1.8 + (p.y + e), 2) * 0.22;
            float hz = sin(p.y * 7.5 + fbm((p.xz + vec2(0.0, e)) * 0.4, 2) * 1.5) * 0.25 + fbm((p + vec3(0.0, 0.0, e)) * 2.2, 3, 2.0, 0.52) * 0.45 + ridgedFbm((p.xz + vec2(0.0, e)) * 1.8 + p.y, 2) * 0.22;
            vec3 g = vec3(hx - h0, hy - h0, hz - h0) / e;
            g -= nGeom * dot(g, nGeom);
            n = normalize(nGeom - g * 0.14);
        } else {
            float e = 0.04;
            float h0 = billowFbm(p.xz * 2.8 + p.y * 2.2, 3) * 0.65 + voronoi(p.xz * 4.5 + p.y * 3.8, 0.95).x * 0.35;
            float hx = billowFbm((p.xz + vec2(e, 0.0)) * 2.8 + p.y * 2.2, 3) * 0.65 + voronoi((p.xz + vec2(e, 0.0)) * 4.5 + p.y * 3.8, 0.95).x * 0.35;
            float hy = billowFbm(p.xz * 2.8 + (p.y + e) * 2.2, 3) * 0.65 + voronoi(p.xz * 4.5 + (p.y + e) * 3.8, 0.95).x * 0.35;
            float hz = billowFbm((p.xz + vec2(0.0, e)) * 2.8 + p.y * 2.2, 3) * 0.65 + voronoi((p.xz + vec2(0.0, e)) * 4.5 + p.y * 3.8, 0.95).x * 0.35;
            vec3 g = vec3(hx - h0, hy - h0, hz - h0) / e;
            g -= nGeom * dot(g, nGeom);
            n = normalize(nGeom - g * 0.32);
        }

        float ao = calcAO(p, nGeom, 0.65);
        float sh = softShadow(p + nGeom * 0.05, SUN_DIR, 0.08, 22.0, 10.0);

        vec3 albedo;
        float rough = 0.85;
        if (matId < 1.5) {
            // Photorealistic warm grey-tan sedimentary limestone + dark shadow crevices + mossy ledges (Image 2!)
            float strataCol = 0.5 + 0.5 * sin(p.y * 5.0 + fbm(p.xz * 0.3, 2) * 2.0);
            float rockVar = fbm(p * 0.55, 3, 2.0, 0.5);
            vec3 darkCrevice = srgbToLinear(vec3(0.09, 0.095, 0.10));
            vec3 warmTan     = srgbToLinear(vec3(0.38, 0.35, 0.29));
            vec3 paleGrey    = srgbToLinear(vec3(0.28, 0.30, 0.29));
            albedo = mix(darkCrevice, warmTan, smoothstep(0.15, 0.85, strataCol * 0.65 + rockVar * 0.35));
            albedo = mix(albedo, paleGrey, smoothstep(-0.2, 0.5, fbm(p * 0.25, 2, 2.0, 0.5)) * 0.45);
            float moss = smoothstep(0.35, 0.72, n.y) * smoothstep(-1.0, 4.5, p.y);
            albedo = mix(albedo, srgbToLinear(vec3(0.09, 0.22, 0.06)), moss * 0.88);
            rough = mix(0.88, 0.72, moss);
        } else {
            // Lush sunlit tropical jungle canopy
            float lv = fbm(p * 1.4, 3, 2.0, 0.5);
            vec3 deepG = srgbToLinear(vec3(0.025, 0.085, 0.025));
            vec3 brightG = srgbToLinear(vec3(0.22, 0.38, 0.09));
            albedo = mix(deepG, brightG, saturate(0.42 + lv * 0.7 + n.y * 0.35));
            rough = 0.74;
        }

        vec3 direct = (matId > 1.5)
            ? albedo * (wrapDiffuse(n, SUN_DIR, 0.45) + pow(saturate(dot(rd, SUN_DIR)), 3.0) * 0.55) * SUN_COL * sh
            : shadePBR(n, -rd, SUN_DIR, albedo, rough, 0.0) * SUN_COL * sh;
        vec3 skyFill = srgbToLinear(vec3(0.45, 0.62, 0.82)) * 1.15;
        vec3 groundBounce = srgbToLinear(vec3(0.34, 0.30, 0.24)) * 0.55;
        vec3 ambient = albedo * hemisphereLight(n, skyFill, groundBounce) * ao * (0.4 + 0.6 * ao);

        col = direct + ambient;
        // Subtle sunlit daylight aerial haze
        col = mix(col, sky, distanceFog(max(hit.x - 10.0, 0.0), 0.008) * 0.45);
    }

    col += evalIslandWaterfalls(ro, rd, hitT);
    return col;
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec3 col = vec3(0.0);
    for (int i = ZERO; i < 4; i++) {
        vec3 s = renderSample(fragCoord + aaOffset(i));
        col += tonemapAgX(s * 1.12) * 0.25;
    }
    col = linearToSrgb(col) + ditherTPDF(fragCoord, iFrame);
    fragColor = vec4(col, 1.0);
}
