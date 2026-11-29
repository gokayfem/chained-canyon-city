// PART 1B LOOKDEV: Continuous Forged Cast-Metal Anchor Chain (NO Brickwork / NO Tile Grid!)
// Features:
//   - Open interlocking link proportions so sky & canyon light read clearly through every link
//   - Continuous hand-forged cast-iron & burnished bronze surface with broad curvature speculars
//   - Subtle macro-forged hammer undulations + fine cast-metal micro-grain (zero rectangular tiles!)
//   - Localized bright metallic contact wear where links rub & dark soot/oxidation in recesses
//
// @render time=0.0

#define DEBUG_MODE 0

const vec3 SUN_DIR = normalize(vec3(-0.55, 0.72, 0.42));
const vec3 SUN_COL = vec3(7.5, 6.2, 4.6);

// ---- Single Forged Metal Link SDF + Local Contact-Wear Mask ----
// Slimmer bar radius relative to loop opening so interlocking silhouettes read with open space!
float sdForgedLink(vec3 p, float le, float r1, float r2, out vec3 linkMeta) {
    vec3 q = vec3(p.x, max(abs(p.y) - le, 0.0), p.z);
    float ringR = length(q.xy) - r1;
    // Heavy forged bar with subtle chamfered shoulders
    vec2 tp = abs(vec2(ringR, q.z));
    float d = mix(length(tp) - r2, max(tp.x, tp.y) - r2 * 0.90, 0.22);

    // Inner-bend contact wear zone: strongest at the top/bottom inner crown where adjacent links rub!
    float atEnd = smoothstep(le * 0.65, le + r1 * 0.85, abs(p.y));
    float innerSide = smoothstep(0.06, -r2 * 0.85, ringR);
    float contactWear = atEnd * innerSide;

    // Outer crest exposure (catches broad sun polish)
    float outerCrest = smoothstep(-0.02, r2 * 0.8, ringR);
    linkMeta = vec3(contactWear, outerCrest, ringR / max(r2, 1e-4));
    return d;
}

float sdForgedChain(vec3 p, float le, float r1, float r2, out vec3 outMeta, out float outId) {
    float pitch = 2.0 * le + 1.38 * r1;
    float id0 = floor(p.y / pitch + 0.5);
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

    if (d0 < d1) { outMeta = m0; outId = id0; return d0; }
    outMeta = m1; outId = id1;
    return d1;
}

vec3 warpToChain(vec3 p) {
    vec3 q = p;
    q.x -= 0.07 * p.y * p.y;
    q.xz *= rot2(0.32);
    return q;
}

vec2 map(vec3 p) {
    vec3 meta; float lid;
    float d = sdForgedChain(warpToChain(p), 0.36, 0.50, 0.155, meta, lid) * 0.85;
    return vec2(d, 1.0);
}

// Continuous forged metal height field (broad hammer-forged undulations + fine pitted grain, NO grid!)
float forgedMetalHeight(vec3 p) {
    float broadHammer = fbm(p * 3.8, 3, 2.0, 0.5) * 0.55;
    float fineGrain   = fbm(p * 16.0, 3, 2.1, 0.5) * 0.20;
    float seamWeld    = exp(-abs(p.x) * 28.0) * 0.12;
    return broadHammer + fineGrain + seamWeld;
}

vec3 renderSample(vec2 coord) {
    vec2 uv = (2.0 * coord - iResolution.xy) / iResolution.y;
    vec3 ro = vec3(1.55, -0.35, 2.45);
    vec3 ta = vec3(0.05, 0.35, 0.0);
    mat3 cam = cameraMatrix(ro, ta, -0.18);
    vec3 rd = cameraRay(cam, uv, fovToFocal(48.0));

    vec3 sky = mix(srgbToLinear(vec3(0.48, 0.60, 0.72)), srgbToLinear(vec3(0.18, 0.33, 0.52)), saturate(rd.y * 0.8 + 0.2));
    sky += vec3(3.5, 2.8, 2.0) * pow(max(dot(rd, SUN_DIR), 0.0), 24.0);

    vec3 hit = raymarch(ro, rd, 0.05, 25.0, 0.85);
    if (hit.x < 0.0) return sky;

    vec3 p = ro + rd * hit.x;
    vec3 nGeom = calcNormal(p, 0.0012);

    vec3 meta; float lid;
    sdForgedChain(warpToChain(p), 0.36, 0.50, 0.155, meta, lid);

    // Subtle continuous forged surface normal perturbation (preserves broad curvature highlights!)
    float e = 0.008;
    float h0 = forgedMetalHeight(p);
    float hx = forgedMetalHeight(p + vec3(e, 0.0, 0.0));
    float hy = forgedMetalHeight(p + vec3(0.0, e, 0.0));
    float hz = forgedMetalHeight(p + vec3(0.0, 0.0, e));
    vec3 g = vec3(hx - h0, hy - h0, hz - h0) / e;
    g -= nGeom * dot(g, nGeom);
    vec3 n = normalize(nGeom - g * 0.014);

    float ao = calcAO(p, nGeom, 0.26);
    float sh = softShadow(p + nGeom * 0.015, SUN_DIR, 0.02, 8.0, 12.0);

    // Continuous forged-metal material:
    //   - Dark oxidized iron in recesses (low ao)
    //   - Rich weathered gunmetal-bronze across the link body
    //   - Bright polished bare copper-steel where links rub (meta.x) and along worn outer crests
    float patNoise = saturate(0.5 + 0.5 * fbm(p * 2.2 + lid * 1.7, 3, 2.0, 0.52));
    float oxideMask = smoothstep(0.68, 0.18, ao) * (0.55 + 0.45 * patNoise);
    float wearMask  = saturate(meta.x * 1.25 + meta.y * patNoise * 0.45);

    vec3 darkOxide   = srgbToLinear(vec3(0.045, 0.032, 0.025));
    vec3 forgedIron  = srgbToLinear(vec3(0.16, 0.11, 0.085));
    vec3 warmBronze  = srgbToLinear(vec3(0.54, 0.31, 0.17));
    vec3 brightSteel = srgbToLinear(vec3(0.84, 0.68, 0.50));

    vec3 albedo = mix(forgedIron, warmBronze, patNoise * 0.72);
    albedo = mix(albedo, darkOxide, oxideMask * 0.85);
    albedo = mix(albedo, brightSteel, wearMask * 0.75);

    float metal = mix(0.92, 0.25, oxideMask);
    metal = mix(metal, 0.98, wearMask);
    float rough = mix(0.28 + 0.14 * (1.0 - patNoise), 0.80, oxideMask);
    rough = mix(rough, 0.13, wearMask);

    vec3 direct = shadePBR(n, -rd, SUN_DIR, albedo, rough, metal) * SUN_COL * sh;
    vec3 skyFill = srgbToLinear(vec3(0.42, 0.58, 0.78)) * 1.15;
    vec3 warmBounce = srgbToLinear(vec3(0.62, 0.30, 0.12)) * 0.65;
    vec3 ambient = albedo * (1.0 - metal) * hemisphereLight(n, skyFill, warmBounce) * mix(0.25, 1.0, ao);

    // Broad curvature-describing metallic reflections!
    vec3 f0 = mix(vec3(0.04), albedo, metal);
    vec3 refl = reflect(rd, n);
    vec3 envCol = mix(warmBounce, skyFill * 2.4, smoothstep(-0.2, 0.5, refl.y));
    envCol += SUN_COL * pow(max(dot(refl, SUN_DIR), 0.0), mix(56.0, 10.0, rough)) * 1.5 * (0.2 + 0.8 * sh);
    vec3 envSpec = envBRDFApprox(f0, max(dot(n, -rd), 0.0), rough) * envCol * mix(0.30, 1.0, ao);

    return direct + ambient + envSpec;
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec3 col = vec3(0.0);
    for (int i = ZERO; i < 4; i++) {
        vec3 s = renderSample(fragCoord + aaOffset(i));
        col += tonemapAgX(s * 1.15) * 0.25;
    }
    col = linearToSrgb(col) + ditherTPDF(fragCoord, iFrame);
    fragColor = vec4(col, 1.0);
}
