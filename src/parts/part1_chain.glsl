// PART 1 LOOKDEV: Hero Forged Anchor Chain (Reference Image 3)
// Exact interlocking 3D links with true link-local UV coordinates (s around stadium loop, phi around tube)
// so hammered forged-iron rectangular armor plates wrap naturally along every curve of every link!
//
// @render time=0.0

#define DEBUG_MODE 0

const vec3 SUN_DIR = normalize(vec3(-0.55, 0.72, 0.42));
const vec3 SUN_COL = vec3(7.5, 6.2, 4.6);

// ---- Single Forged Link SDF + Local Tube UV (u = along loop, v = around tube) ----
// Matches Image 3: heavy slightly-squared forged cross-section with beveled edges!
float sdForgedLink(vec3 p, float le, float r1, float r2, out vec2 linkUV) {
    vec3 q = vec3(p.x, max(abs(p.y) - le, 0.0), p.z);
    float ringR = length(q.xy) - r1;
    // Slightly squared/beveled cross-section (forged bar stock, not soft balloon torus!)
    vec2 tubeP = abs(vec2(ringR, q.z));
    float roundD = length(tubeP) - r2;
    float sqD = max(tubeP.x, tubeP.y) - r2 * 0.92;
    float d = mix(roundD, sqD, 0.35);

    // True link-local UV coordinates that follow the loop and wrap around the bar!
    float loopAngle = atan(q.y, q.x);
    float straight = clamp(p.y, -le, le);
    float u = loopAngle * r1 + straight * sign(p.x + 1e-5);
    float v = atan(q.z, ringR) * r2;
    linkUV = vec2(u, v);
    return d;
}

// ---- Exact Interlocking Forged Chain along Local Y ----
float sdForgedChain(vec3 p, float le, float r1, float r2, out vec2 outUV, out float outId) {
    float pitch = 2.0 * le + 1.32 * r1;
    float id0 = floor(p.y / pitch + 0.5);
    float localY = p.y - id0 * pitch;
    float id1 = id0 + (localY >= 0.0 ? 1.0 : -1.0);

    vec3 q0 = vec3(p.x, p.y - id0 * pitch, p.z);
    if (mod(abs(id0), 2.0) > 0.5) q0.xz = q0.zx;
    vec2 uv0;
    float d0 = sdForgedLink(q0, le, r1, r2, uv0);

    vec3 q1 = vec3(p.x, p.y - id1 * pitch, p.z);
    if (mod(abs(id1), 2.0) > 0.5) q1.xz = q1.zx;
    vec2 uv1;
    float d1 = sdForgedLink(q1, le, r1, r2, uv1);

    if (d0 < d1) {
        outUV = uv0;
        outId = id0;
        return d0;
    } else {
        outUV = uv1;
        outId = id1;
        return d1;
    }
}

// ---- Forged Hammered Armor-Plate Pattern in Link-Local UV (Matches Image 3!) ----
// Returns vec3(height, grooveMask, plateRandomId)
vec3 chainPlatePattern(vec2 uv, float linkId) {
    // Brick-staggered forged rectangular iron plates wrapping the chain bar!
    vec2 sc = uv * vec2(8.5, 11.5);
    float row = floor(sc.y);
    sc.x += mod(row, 2.0) * 0.5;

    // Slight organic hammer-forged warp so plates look hand-forged, not sterile tiles
    vec2 warp = vec2(fbm(sc * 0.45 + linkId * 3.1, 2), fbm(sc * 0.45 + 17.3 + linkId * 2.7, 2)) * 0.16;
    vec2 g = sc + warp;
    vec2 cell = floor(g);
    vec2 f = fract(g) - 0.5;

    // Chamfered plate edge distance
    vec2 edge = abs(f);
    float border = max(edge.x, edge.y);
    float groove = smoothstep(0.39, 0.48, border);
    // Slight pillow dome + hammered micro-pitting on each forged plate
    float dome = (1.0 - dot(f, f) * 1.35) * (1.0 - groove);
    float microPit = fbm(g * 5.5 + linkId * 4.1, 3) * 0.16;
    float h = dome * 0.85 + microPit;
    float idRand = hash12(cell + vec2(linkId * 13.0, 7.0));
    return vec3(h, groove, idRand);
}

// Curve the chain diagonally across frame like Image 3
vec3 warpToChain(vec3 p) {
    // Gentle catenary sweep in XY
    float s = p.y;
    vec3 q = p;
    q.x -= 0.08 * s * s;
    q.xz *= rot2(0.35);
    return q;
}

vec2 map(vec3 p) {
    vec2 uv;
    float lid;
    vec3 q = warpToChain(p);
    float d = sdForgedChain(q, 0.34, 0.50, 0.19, uv, lid) * 0.85;
    return vec2(d, 1.0);
}

vec3 renderSample(vec2 coord) {
    vec2 uv = (2.0 * coord - iResolution.xy) / iResolution.y;
    vec3 ro = vec3(1.55, -0.35, 2.35);
    vec3 ta = vec3(0.05, 0.35, 0.0);
    mat3 cam = cameraMatrix(ro, ta, -0.18);
    vec3 rd = cameraRay(cam, uv, fovToFocal(48.0));

    // Daylight studio canyon backdrop
    vec3 sky = mix(srgbToLinear(vec3(0.45, 0.56, 0.66)), srgbToLinear(vec3(0.18, 0.32, 0.50)), saturate(rd.y * 0.8 + 0.2));
    sky += vec3(3.5, 2.8, 2.0) * pow(max(dot(rd, SUN_DIR), 0.0), 24.0);

    vec3 hit = raymarch(ro, rd, 0.05, 25.0, 0.85);
    if (hit.x < 0.0) return sky;

    vec3 p = ro + rd * hit.x;
    vec3 nGeom = calcNormal(p, 0.0012);

    // Evaluate link-local UV & forged armor plate pattern
    vec2 luv;
    float lid;
    vec3 q = warpToChain(p);
    sdForgedChain(q, 0.34, 0.50, 0.19, luv, lid);
    vec3 pat = chainPlatePattern(luv, lid);

    // Finite-difference micro-normal in world space using link-local UV!
    float e = 0.004;
    vec2 uvX, uvY, uvZ; float idTmp;
    sdForgedChain(warpToChain(p + vec3(e, 0.0, 0.0)), 0.34, 0.50, 0.19, uvX, idTmp);
    sdForgedChain(warpToChain(p + vec3(0.0, e, 0.0)), 0.34, 0.50, 0.19, uvY, idTmp);
    sdForgedChain(warpToChain(p + vec3(0.0, 0.0, e)), 0.34, 0.50, 0.19, uvZ, idTmp);
    float hx = chainPlatePattern(uvX, lid).x;
    float hy = chainPlatePattern(uvY, lid).x;
    float hz = chainPlatePattern(uvZ, lid).x;
    vec3 grad = vec3(hx - pat.x, hy - pat.x, hz - pat.x) / e;
    // Project gradient onto tangent plane so normals never invert
    grad -= nGeom * dot(grad, nGeom);
    vec3 n = normalize(nGeom - grad * 0.022);

    // Material: Unified burnished dark forged bronze-iron with subtle copper patina (Image 3!)
    float groove = pat.y;
    float plateTone = pat.z;
    float macroWear = saturate(0.5 + 0.5 * fbm(luv * 1.8 + lid * 3.0, 3));
    vec3 darkOxide   = srgbToLinear(vec3(0.025, 0.015, 0.010));
    vec3 forgedIron  = srgbToLinear(vec3(0.24, 0.12, 0.055));
    vec3 burnBronze  = srgbToLinear(vec3(0.68, 0.36, 0.16));
    vec3 albedo = mix(forgedIron, burnBronze, saturate(0.32 + 0.38 * plateTone + 0.35 * macroWear));
    albedo = mix(albedo, darkOxide, groove * 0.96);

    float metal = mix(0.95, 0.06, groove);
    float rough = mix(0.14 + 0.14 * (1.0 - macroWear) + 0.06 * plateTone, 0.88, groove);

    float ao = calcAO(p, nGeom, 0.22);
    float sh = softShadow(p + nGeom * 0.015, SUN_DIR, 0.02, 8.0, 14.0);

    vec3 direct = shadePBR(n, -rd, SUN_DIR, albedo, rough, metal) * SUN_COL * sh;
    vec3 skyFill = srgbToLinear(vec3(0.42, 0.58, 0.78)) * 1.1;
    vec3 warmBounce = srgbToLinear(vec3(0.65, 0.28, 0.08)) * 0.55;
    vec3 ambient = albedo * (1.0 - metal) * hemisphereLight(n, skyFill, warmBounce) * ao;

    // Blazing metallic environment reflections on every domed forged plate (Image 3!)
    vec3 f0 = mix(vec3(0.04), albedo, metal);
    vec3 refl = reflect(rd, n);
    vec3 envCol = mix(warmBounce, skyFill * 2.4, smoothstep(-0.2, 0.5, refl.y));
    envCol += SUN_COL * pow(max(dot(refl, SUN_DIR), 0.0), 48.0) * 1.8 * (0.2 + 0.8 * sh);
    vec3 envSpec = envBRDFApprox(f0, max(dot(n, -rd), 0.0), rough) * envCol * ao * (1.0 - groove * 0.85);

    return direct + ambient + envSpec;
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec3 col = vec3(0.0);
    for (int i = ZERO; i < 4; i++) {
        vec3 s = renderSample(fragCoord + aaOffset(i));
        col += tonemapAgXPunchy(s * 1.15) * 0.25;
    }
    col = linearToSrgb(col) + ditherTPDF(fragCoord, iFrame);
    fragColor = vec4(col, 1.0);
}
