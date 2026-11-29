// PART 2 LOOKDEV: Hero Industrial Winch Tower & Geared Machinery (Reference Images 1, 2, 3)
// Features:
//   - Heavy beveled steel housing with 3D recessed 3x3 X-braced industrial windows (Image 2)
//   - Sloped riveted armor cheeks with chipped diagonal orange/black hazard stripes (Images 1 & 2)
//   - Grooved cable-winding winch drum wrapped by heavy flanged elbow manifold pipes (Image 2)
//   - Twin colossal spoked + 28-tooth cogged cast-iron winch gear wheels with bolted rims (Images 1 & 3)
//   - Stacked upper cylindrical pressure tanks, flanged exhaust stacks & steel exo-rib framing
//
// @render time=0.0

#define DEBUG_MODE 0

const vec3 SUN_DIR = normalize(vec3(-0.55, 0.72, 0.42));
const vec3 SUN_COL = vec3(7.5, 6.2, 4.6);

const float MAT_IRON    = 1.0; // dark cast iron, gears, pipes, trusses
const float MAT_RUST    = 2.0; // weathered burnt-orange riveted steel plates
const float MAT_HAZARD  = 3.0; // chipped diagonal orange/black warning armor
const float MAT_WINDOW  = 4.0; // warm dusty/glowing industrial window backing behind 3D mullions

// ---- Detailed Hero Winch Tower SDF ----
vec2 sdHeroWinchTower(vec3 p) {
    vec3 q = p;

    // 1. MAIN ARMORED MACHINERY HOUSE (with 3D recessed X-braced industrial window bay, Image 2!)
    float mainBody = sdRoundBox(q - vec3(0.0, 2.3, 0.0), vec3(2.2, 2.3, 2.1), 0.06);
    // Carve 3D window recess into +X, -X, +Z, -Z walls at y = 2.6..4.1
    float winRecessX = sdBox(q - vec3(0.0, 3.25, 0.0), vec3(2.35, 0.85, 1.35));
    float winRecessZ = sdBox(q - vec3(0.0, 3.25, 0.0), vec3(1.35, 0.85, 2.35));
    float bodyCarved = max(mainBody, -min(winRecessX, winRecessZ));
    // Recessed window glass/backing plane
    float winBack = sdBox(q - vec3(0.0, 3.25, 0.0), vec3(2.04, 0.88, 1.94));

    vec2 res = vec2(bodyCarved, MAT_RUST);
    if (winBack < res.x) res = vec2(winBack, MAT_WINDOW);

    // 3D X-BRACED & GRID INDUSTRIAL WINDOW MULLIONS (Iconic Image 2 detail!)
    vec3 qm = q - vec3(0.0, 3.25, 0.0);
    // Front/back (+-Z) mullions
    if (abs(qm.y) < 0.92 && abs(qm.x) < 1.42 && abs(abs(qm.z) - 2.06) < 0.18) {
        vec2 g = domRepeat(qm.xy, vec2(0.68, 0.56));
        float hBar = sdBox(vec3(g.x, g.y, abs(qm.z) - 2.07), vec3(0.36, 0.032, 0.04));
        float vBar = sdBox(vec3(g.x, g.y, abs(qm.z) - 2.07), vec3(0.032, 0.30, 0.04));
        // Complete symmetric X-brace inside every pane!
        vec2 gAbs = vec2(abs(g.x), g.y);
        vec2 gRot = rot2(0.69) * gAbs;
        float xBar = sdBox(vec3(gRot.x, gRot.y, abs(qm.z) - 2.05), vec3(0.020, 0.44, 0.025));
        float dMull = min(min(hBar, vBar), xBar);
        if (dMull < res.x) res = vec2(dMull, MAT_IRON);
    }
    // Side (+-X) mullions
    if (abs(qm.y) < 0.92 && abs(qm.z) < 1.42 && abs(abs(qm.x) - 2.16) < 0.18) {
        vec2 g = domRepeat(qm.zy, vec2(0.68, 0.56));
        float hBar = sdBox(vec3(abs(qm.x) - 2.17, g.y, g.x), vec3(0.04, 0.032, 0.36));
        float vBar = sdBox(vec3(abs(qm.x) - 2.17, g.y, g.x), vec3(0.04, 0.30, 0.032));
        vec2 gAbs = vec2(abs(g.x), g.y);
        vec2 gRot = rot2(0.69) * gAbs;
        float xBar = sdBox(vec3(abs(qm.x) - 2.15, gRot.y, gRot.x), vec3(0.025, 0.44, 0.020));
        float dMull = min(min(hBar, vBar), xBar);
        if (dMull < res.x) res = vec2(dMull, MAT_IRON);
    }

    // 2. HEAVY ARMORED CORNER BUTTRESSES, STEP RIBS & EXO-STEEL CAGE (Image 2!)
    vec3 qc = vec3(abs(q.x) - 2.18, q.y - 2.4, abs(q.z) - 2.08);
    float cornerCol = sdBox(qc, vec3(0.26, 2.55, 0.26));
    // Bolted horizontal rib cleats up the corner columns
    vec3 qRib = qc;
    qRib.y = domRepeat(qRib.y, 0.36);
    float cleats = max(sdBox(qRib, vec3(0.32, 0.06, 0.32)), abs(q.y - 2.4) - 2.35);

    float upperDeck = sdBox(q - vec3(0.0, 4.78, 0.0), vec3(2.62, 0.24, 2.52));
    float midCornice = sdBox(q - vec3(0.0, 2.22, 0.0), vec3(2.48, 0.14, 2.38));

    // 3. HAZARD-STRIPED ARMOR CHEEKS & FRONT BUMPER (Images 1 & 2!)
    float lowerHazard = sdBox(q - vec3(0.0, 1.35, 0.0), vec3(2.44, 0.72, 2.34));
    lowerHazard = max(lowerHazard, -sdBox(q - vec3(0.0, 1.35, 0.0), vec3(2.12, 0.85, 2.02)));
    // Sloped top winch-mount armored brackets
    vec3 qBrk = vec3(abs(q.x) - 1.55, q.y - 5.25, abs(q.z) - 1.55);
    float upperHazard = sdBox(qBrk, vec3(0.68, 0.42, 0.58));
    float dHazard = min(lowerHazard, upperHazard);
    if (dHazard < res.x) res = vec2(dHazard, MAT_HAZARD);

    // 4. GROOVED STEEL WINCH DRUM & TWIN COLOSSAL SPOKED + 28-TOOTH COGGED GEAR WHEELS (Images 1 & 3!)
    vec3 qw = q - vec3(0.0, 6.75, 0.0);
    // Grooved cable winding drum along Z
    float drumBase = sdCylinder(vec3(qw.x, qw.z, qw.y), 1.12, 0.82 + 0.025 * sin(qw.z * 38.0));
    float axle = sdCylinder(vec3(qw.x, qw.z, qw.y), 1.65, 0.34);

    // Twin giant spoked + toothed cog gear wheels at z = +-1.15
    vec3 qWheel = qw;
    qWheel.z = abs(qWheel.z) - 1.15;
    vec3 wp = vec3(qWheel.x, qWheel.z, qWheel.y);
    float outerRim = sdTorus(wp, vec2(1.92, 0.24));
    float innerRim = sdTorus(wp, vec2(1.20, 0.12));
    float hub      = sdCylinder(wp, 0.36, 0.56);
    vec2 spk = domPolar(wp.xz, 8.0);
    float spokes = sdBox(vec3(spk.x - 0.96, wp.y, spk.y), vec3(0.96, 0.11, 0.13));
    // 28 precision machined gear cog teeth around outer rim (Image 3!)
    vec2 cog = domPolar(wp.xz, 28.0);
    float cogs = sdBox(vec3(cog.x - 2.18, wp.y, cog.y), vec3(0.14, 0.17, 0.075));
    // Outer bolted rim flange studs
    vec2 bolt = domPolar(wp.xz, 16.0);
    float studs = sdCylinder(vec3(bolt.x - 1.92, wp.y, bolt.y), 0.28, 0.055);
    float dWheels = min(min(outerRim, innerRim), min(min(hub, spokes), min(cogs, studs)));

    // 5. HEAVY CURVED FLANGED MANIFOLD PIPES & UPPER PRESSURE TANKS (Image 2!)
    // Twin vertical pressure pipes + elbow manifold on -X side
    float pipe1 = sdCylinder(q - vec3(-2.65, 3.8, 1.05), 3.8, 0.34);
    float pipe2 = sdCylinder(q - vec3(-2.65, 3.2, -0.35), 3.2, 0.24);
    float elbow1 = sdCapsule(q, vec3(-2.65, 5.4, 1.05), vec3(-1.35, 5.4, 1.05), 0.32);
    float elbow2 = sdCapsule(q, vec3(-2.65, 1.6, 1.05), vec3(-1.55, 1.6, 1.85), 0.28);
    // Bolted pipe flange rings every 1.4 units
    vec3 qFlange = q - vec3(-2.65, 0.0, 1.05);
    qFlange.y = domRepeat(qFlange.y, 1.4);
    float flanges = max(sdCylinder(qFlange, 0.08, 0.44), abs(q.y - 3.8) - 3.6);
    // Upper boiler tank on +X corner
    float tank = sdCylinder(q - vec3(2.35, 5.8, -1.2), 1.4, 0.55);
    float tankCap = sdSphere(q - vec3(2.35, 7.2, -1.2), 0.55);

    float dIron = min(min(cornerCol, cleats), min(min(upperDeck, midCornice), min(drumBase, min(axle, dWheels))));
    dIron = min(dIron, min(min(pipe1, pipe2), min(min(elbow1, elbow2), min(flanges, min(tank, tankCap)))));

    if (dIron < res.x) res = vec2(dIron, MAT_IRON);
    return res;
}

vec2 map(vec3 p) {
    vec2 res = sdHeroWinchTower(p);
    // Simple industrial concrete/steel plinth floor for studio grounding
    float fl = p.y;
    if (fl < res.x) res = vec2(fl, MAT_IRON);
    return res;
}

vec3 renderSample(vec2 coord) {
    vec2 uv = (2.0 * coord - iResolution.xy) / iResolution.y;
    vec3 ro = vec3(-6.2, 4.4, 6.8);
    vec3 ta = vec3(-0.1, 4.2, 0.0);
    mat3 cam = cameraMatrix(ro, ta, 0.0);
    vec3 rd = cameraRay(cam, uv, fovToFocal(50.0));

    vec3 sky = mix(srgbToLinear(vec3(0.50, 0.62, 0.74)), srgbToLinear(vec3(0.20, 0.36, 0.56)), saturate(rd.y * 0.8 + 0.2));
    sky += vec3(3.8, 3.0, 2.1) * pow(max(dot(rd, SUN_DIR), 0.0), 28.0);

    vec3 hit = raymarch(ro, rd, 0.05, 45.0, 0.88);
    if (hit.x < 0.0) return sky;

    vec3 p = ro + rd * hit.x;
    vec3 nGeom = calcNormal(p, 0.0014);
    float matId = hit.y;
    float fp = 2.0 * hit.x / (iResolution.y * fovToFocal(50.0));

    // Micro-bump: true 3D cast-iron pitted metal grain (no diagonal stretching!)
    float e = 0.014;
    float h0 = fbm(p * 6.5, 3, 2.0, 0.5);
    float hx = fbm((p + vec3(e, 0.0, 0.0)) * 6.5, 3, 2.0, 0.5);
    float hy = fbm((p + vec3(0.0, e, 0.0)) * 6.5, 3, 2.0, 0.5);
    float hz = fbm((p + vec3(0.0, 0.0, e)) * 6.5, 3, 2.0, 0.5);
    vec3 g = vec3(hx - h0, hy - h0, hz - h0) / e;
    g -= nGeom * dot(g, nGeom);
    vec3 n = normalize(nGeom - g * 0.014);

    vec3 albedo = vec3(0.06);
    float rough = 0.4;
    float metal = 0.7;
    vec3 emission = vec3(0.0);

    // True 3D isotropic rust + vertical gravity rust streaks (zero diagonal banding!)
    float rust3d = fbm(p * 1.15, 3, 2.0, 0.52);
    float drip3d = fbm(vec3(p.x * 2.8, p.y * 0.42, p.z * 2.8), 3, 2.0, 0.5);
    float rust = smoothstep(0.04, 0.62, rust3d * 0.65 + drip3d * 0.45);
    if (matId < 1.5) {
        // MAT_IRON: Dark oiled cast-iron gunmetal with localized crevice rust
        albedo = mix(srgbToLinear(vec3(0.065, 0.068, 0.075)), srgbToLinear(vec3(0.38, 0.14, 0.05)), rust * 0.48);
        metal = mix(0.88, 0.28, rust);
        rough = mix(0.24, 0.74, rust);
    } else if (matId < 2.5) {
        // MAT_RUST: Riveted weathered dark-iron & burnt-orange steel plating
        vec2 uvp = abs(nGeom.x) > abs(nGeom.z) ? p.zy : p.xy;
        float panel = filteredGrid(uvp * 1.35, vec2(fp * 1.4), 16.0);
        albedo = mix(srgbToLinear(vec3(0.06, 0.052, 0.052)), srgbToLinear(vec3(0.46, 0.16, 0.055)), 0.25 + rust * 0.70);
        albedo *= (1.0 - panel * 0.52);
        metal = mix(0.78, 0.22, rust);
        rough = mix(0.30, 0.76, rust);
    } else if (matId < 3.5) {
        // MAT_HAZARD: Heavily weathered grimy burnt-orange & black industrial hazard stripes (Image 2!)
        vec2 uvh = abs(nGeom.x) > abs(nGeom.z) ? p.zy : p.xy;
        float stripe = filteredStripes((uvh.x + uvh.y) * 2.0, fp * 2.4);
        float chip = smoothstep(0.08, 0.68, fbm(p * 2.8, 3, 2.0, 0.55));
        float grime = smoothstep(-0.1, 0.55, drip3d);
        albedo = mix(srgbToLinear(vec3(0.022, 0.022, 0.026)), srgbToLinear(vec3(0.56, 0.15, 0.028)), stripe);
        albedo = mix(albedo, srgbToLinear(vec3(0.045, 0.032, 0.024)), saturate(chip * 0.52 + grime * 0.35));
        metal = mix(0.18, 0.76, chip);
        rough = mix(0.46, 0.80, chip);
    } else {
        // MAT_WINDOW: Dusty sunlit/warm glowing industrial furnace glass behind 3D X-mullions
        albedo = srgbToLinear(vec3(0.14, 0.11, 0.08));
        float glow = 0.5 + 0.5 * fbm(p.xy * 2.5 + p.z, 2);
        emission = blackbody(2450.0) * (0.9 + 1.8 * glow);
        rough = 0.18;
        metal = 0.1;
    }

    float ao = calcAO(p, nGeom, 0.32);
    float sh = softShadow(p + nGeom * 0.025, SUN_DIR, 0.04, 18.0, 14.0);

    vec3 direct = shadePBR(n, -rd, SUN_DIR, albedo, rough, metal) * SUN_COL * sh;
    vec3 skyFill = srgbToLinear(vec3(0.38, 0.54, 0.74)) * 0.95;
    vec3 warmBounce = srgbToLinear(vec3(0.70, 0.28, 0.08)) * 0.45;
    vec3 ambient = albedo * (1.0 - metal) * hemisphereLight(n, skyFill, warmBounce) * ao * (0.45 + 0.55 * ao);

    vec3 f0 = mix(vec3(0.04), albedo, metal);
    vec3 refl = reflect(rd, n);
    vec3 envCol = mix(warmBounce, skyFill * 2.2, smoothstep(-0.2, 0.5, refl.y));
    envCol += SUN_COL * pow(max(dot(refl, SUN_DIR), 0.0), mix(64.0, 8.0, rough)) * 1.1 * (0.2 + 0.8 * sh);
    vec3 envSpec = envBRDFApprox(f0, max(dot(n, -rd), 0.0), rough) * envCol * ao;

    return direct + ambient + envSpec + emission;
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
