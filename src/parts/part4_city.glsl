// PART 4 LOOKDEV: Hero Industrial City Block + Corrugated Roofs + Cranes + Skybridge (Images 1, 2, 3)
//
// @render time=0.0

#define DEBUG_MODE 0

const vec3 SUN_DIR = normalize(vec3(-0.55, 0.72, 0.42));
const vec3 SUN_COL = vec3(8.0, 6.8, 5.2);

const float MAT_STEEL    = 1.0; // dark cast iron, girders, stacks, cranes, bridge trusses
const float MAT_BUILDING = 2.0; // riveted factory walls with multi-pane furnace windows
const float MAT_ROOF     = 3.0; // gleaming sunlit galvanized corrugated metal roofs
const float MAT_HAZARD   = 4.0; // weathered orange/black hazard warning plates
const float MAT_LAMP     = 5.0; // incandescent streetlamps

float sdCable(vec3 p, vec3 a, vec3 b, float sag, float rad) {
    vec3 ab = b - a;
    float t = clamp(dot(p - a, ab) / max(dot(ab, ab), 1e-4), 0.0, 1.0);
    vec3 cPos = mix(a, b, t) - vec3(0.0, sag * 4.0 * t * (1.0 - t), 0.0);
    return (length(p - cPos) - rad) * 0.85;
}

vec2 sdIndustrialBlock(vec3 p, vec2 cid) {
    float hSeed = hash12(cid + vec2(17.0, 31.0));
    float rSeed = hash12(cid * 5.7 + vec2(3.0, 11.0));
    vec4 bp = buildingProfile(cid, vec2(4.2, 9.8), vec2(1.45, 2.05));
    float bH = bp.x * (0.75 + 0.42 * hSeed);
    vec3 q = p;

    // Main factory block + setback machinery penthouse
    float body  = sdRoundBox(q - vec3(0.0, bH * 0.5, 0.0), vec3(bp.y, bH * 0.5, bp.z) - 0.04, 0.04);
    float upper = sdBox(q - vec3(0.2 * (rSeed - 0.5), bH + 0.85, 0.0), vec3(bp.y * 0.62, 0.85, bp.z * 0.64));
    vec2 res = vec2(min(body, upper), MAT_BUILDING);

    // 3D Exo-Skeleton Steel Framing: floor girder belts + vertical H-columns + pipes + flanged smokestack
    vec3 qBelt = q;
    qBelt.y = domRepeat(qBelt.y, 2.1);
    float belt = max(sdBox(qBelt, vec3(bp.y + 0.14, 0.085, bp.z + 0.14)), abs(q.y - bH * 0.5) - bH * 0.48);

    vec3 qCol = vec3(abs(q.x) - bp.y - 0.04, q.y - bH * 0.5, domRepeat(q.z, 1.35));
    float vRibs = max(sdBox(qCol, vec3(0.08, bH * 0.5, 0.075)), abs(q.z) - bp.z - 0.08);
    float dSteel = min(belt, vRibs);

    // Flanged industrial smokestack
    if (hSeed > 0.35) {
        vec3 qs = q - vec3(bp.y * 0.45, bH + 2.8, bp.z * 0.35);
        float stackH = 2.8 + 2.4 * hash12(cid * 3.7);
        float stack = sdCylinder(qs, stackH, 0.30);
        float c1 = sdCylinder(qs - vec3(0.0, stackH - 0.20, 0.0), 0.14, 0.44);
        float c2 = sdCylinder(qs - vec3(0.0, stackH * 0.35, 0.0), 0.10, 0.38);
        dSteel = min(dSteel, min(stack, min(c1, c2)));
    }
    // Silhouetted rooftop lattice jib crane (Image 1!)
    if (rSeed > 0.68) {
        vec3 qc = q - vec3(-0.3, bH + 2.2, 0.0);
        float mast = sdBox(qc, vec3(0.13, 2.0, 0.13));
        float boom = sdCapsule(qc, vec3(0.0, 1.8, 0.0), vec3(3.8, 3.0, 0.4), 0.085);
        float stay = sdCapsule(qc, vec3(0.0, 2.35, 0.0), vec3(3.1, 2.8, 0.3), 0.032);
        dSteel = min(dSteel, min(mast, min(boom, stay)));
    }
    if (dSteel < res.x) res = vec2(dSteel, MAT_STEEL);

    // Pitched galvanized corrugated metal roof + ridge beam + rooftop vent box (Images 2 & 3!)
    vec3 qr = q - vec3(0.0, bH + 0.30, 0.0);
    float roofSlope = max(abs(qr.x) * 0.46 + qr.y - 0.58, -qr.y - 0.18);
    float dRoof = max(roofSlope, max(abs(qr.x) - bp.y * 1.10, abs(qr.z) - bp.z * 1.10));
    float ridge = sdBox(qr - vec3(0.0, 0.62, 0.0), vec3(0.15, 0.12, bp.z * 1.09));
    dRoof = min(dRoof, ridge);
    if (dRoof < res.x) res = vec2(dRoof, MAT_ROOF);

    return res;
}

vec2 sdHeroSkybridge(vec3 p, float bridgeY, float halfSpan) {
    vec3 q = vec3(p.x, p.y - bridgeY, p.z);
    float dBound = sdBox(q, vec3(halfSpan + 1.0, 3.4, 2.5));
    if (dBound > 2.2) return vec2(dBound, MAT_STEEL);

    float deck = sdBox(q, vec3(halfSpan, 0.20, 1.24));
    vec3 qt = q - vec3(0.0, -0.72, 0.0);
    qt.x = domRepeat(qt.x, 2.0);
    float truss = sdBoxFrame(qt, vec3(1.0, 0.52, 1.14), 0.08);
    float diagStrut = sdCapsule(vec3(abs(qt.x), qt.y, abs(qt.z) - 1.14), vec3(0.0, -0.48, 0.0), vec3(0.95, 0.48, 0.0), 0.052);

    vec3 qr = q - vec3(0.0, 0.62, 0.0);
    qr.z = abs(qr.z) - 1.16;
    float topRail = sdBox(qr - vec3(0.0, 0.36, 0.0), vec3(halfSpan, 0.042, 0.042));
    float midRail = sdBox(qr - vec3(0.0, 0.06, 0.0), vec3(halfSpan, 0.030, 0.030));
    vec3 qp = qr;
    qp.x = domRepeat(qp.x, 1.45);
    float posts = sdBox(qp, vec3(0.040, 0.42, 0.040));

    vec3 ql = q - vec3(0.0, 1.42, 0.0);
    ql.x = domRepeat(ql.x, 4.6);
    ql.z = abs(ql.z) - 1.18;
    float lampPole = sdBox(ql, vec3(0.036, 0.80, 0.036));
    float lampArm  = sdBox(ql - vec3(0.0, 0.82, -0.18), vec3(0.032, 0.032, 0.22));
    float lampHead = sdSphere(ql - vec3(0.0, 0.80, -0.36), 0.12);

    float cable1 = sdCable(q, vec3(-halfSpan, -1.25, 1.05), vec3(halfSpan, -1.25, 1.05), 1.45, 0.038);
    float cable2 = sdCable(q, vec3(-halfSpan, -1.25, -1.05), vec3(halfSpan, -1.25, -1.05), 1.85, 0.032);

    float dSteel = min(min(deck, min(truss, diagStrut)), min(min(topRail, midRail), min(posts, min(lampPole, lampArm))));
    dSteel = max(dSteel, abs(q.x) - halfSpan);
    dSteel = min(dSteel, min(cable1, cable2));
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

vec2 map(vec3 p) {
    vec2 res = vec2(p.y, MAT_STEEL);
    const float P = 4.8;
    vec2 id = domRepeatId(p.xz, vec2(P));
    for (int z = -1; z <= 1; z++) {
        vec2 cid = id + vec2(0.0, float(z));
        if (abs(cid.x) < 0.5 || abs(cid.x) > 2.5) continue;
        vec3 q = p - vec3(cid.x * P, 0.0, cid.y * P);
        vec2 b = sdIndustrialBlock(q, cid);
        if (b.x < res.x) res = b;
    }
    vec2 br = sdHeroSkybridge(p - vec3(0.0, 0.0, 6.0), 4.8, 10.5);
    if (br.x < res.x) res = br;
    return res;
}

vec3 renderSample(vec2 coord) {
    vec2 uv = (2.0 * coord - iResolution.xy) / iResolution.y;
    vec3 ro = vec3(1.2, 6.6, -7.5);
    vec3 ta = vec3(0.0, 5.8, 10.0);
    mat3 cam = cameraMatrix(ro, ta, 0.0);
    vec3 rd = cameraRay(cam, uv, fovToFocal(52.0));

    vec3 sky = mix(srgbToLinear(vec3(0.55, 0.68, 0.80)), srgbToLinear(vec3(0.22, 0.40, 0.62)), saturate(rd.y * 0.8 + 0.2));
    sky += vec3(3.5, 2.8, 2.0) * pow(max(dot(rd, SUN_DIR), 0.0), 24.0);

    vec3 hit = raymarch(ro, rd, 0.08, 65.0, 0.88);
    if (hit.x < 0.0) return sky;

    vec3 p = ro + rd * hit.x;
    vec3 nGeom = calcNormal(p, max(0.0014, hit.x * 0.0004));
    float matId = hit.y;
    float fp = 2.0 * hit.x / (iResolution.y * fovToFocal(52.0));

    // Corrugated metal roof rib bump + steel grain
    vec3 n = nGeom;
    if (matId > 2.5 && matId < 3.5) {
        n = normalize(nGeom - vec3(0.0, 0.0, cos(p.z * 24.0) * 0.48 * (1.0 - smoothstep(10.0, 40.0, hit.x))));
    }

    // True 3D isotropic rust (no diagonal striping!)
    float rust3d = fbm(p * 0.9, 3, 2.0, 0.52);
    float drip3d = fbm(vec3(p.x * 2.4, p.y * 0.38, p.z * 2.4), 3, 2.0, 0.5);
    float rust = smoothstep(0.02, 0.60, rust3d * 0.62 + drip3d * 0.45);

    vec3 albedo = vec3(0.06);
    float rough = 0.4, metal = 0.7;
    vec3 emission = vec3(0.0);

    if (matId < 1.5) {
        albedo = mix(srgbToLinear(vec3(0.055, 0.058, 0.064)), srgbToLinear(vec3(0.42, 0.14, 0.045)), rust * 0.55);
        metal = mix(0.88, 0.24, rust);
        rough = mix(0.24, 0.72, rust);
    } else if (matId < 2.5) {
        vec2 uvp = abs(nGeom.x) > abs(nGeom.z) ? p.zy : p.xy;
        float panel = filteredGrid(uvp * 1.15, vec2(fp * 1.2), 16.0);
        albedo = mix(srgbToLinear(vec3(0.055, 0.052, 0.058)), srgbToLinear(vec3(0.44, 0.16, 0.052)), rust * 0.68);
        albedo *= (1.0 - panel * 0.5);
        metal = mix(0.74, 0.22, rust);
        rough = mix(0.32, 0.76, rust);

        if (abs(nGeom.y) < 0.42 && p.y > 0.6) {
            vec2 winGrid = uvp / vec2(0.82, 1.12);
            float winMask = facadeWindowMask(winGrid, vec2(0.46, 0.50), vec2(fp * 1.5, fp * 1.1));
            float mullion = filteredGrid(winGrid * 3.0, vec2(fp * 4.0), 7.5);
            float paneMask = winMask * (1.0 - mullion * 0.85);
            vec2 wId = floor(winGrid + 0.5);
            vec2 wLocal = fract(winGrid + 0.5) - 0.5;
            float isLit = step(0.65, hash13(vec3(wId, floor(p.z / 4.8))));
            float coreGrad = 1.0 - saturate(length(wLocal * vec2(1.4, 1.8) + vec2(0.0, 0.12)));
            vec3 furnaceCol = mix(blackbody(1900.0), blackbody(3200.0), coreGrad * 0.75);
            emission = furnaceCol * paneMask * isLit * (2.6 + 4.0 * coreGrad);
            float sillHalo = smoothstep(0.48, 0.22, length(wLocal)) * (1.0 - winMask) * isLit;
            emission += blackbody(2000.0) * sillHalo * 0.45;
            albedo = mix(albedo, vec3(0.01), paneMask * (1.0 - isLit));
        }
    } else if (matId < 3.5) {
        // Sunlit galvanized silver-rust corrugated metal roofs (Images 2 & 3!)
        float rib = 0.5 + 0.5 * sin(p.z * 24.0);
        albedo = mix(srgbToLinear(vec3(0.58, 0.56, 0.54)), srgbToLinear(vec3(0.46, 0.18, 0.07)), rust * 0.45) * (0.76 + 0.24 * rib);
        metal = mix(0.94, 0.30, rust);
        rough = mix(0.14, 0.50, rust);
    } else if (matId < 4.5) {
        vec2 uvh = abs(nGeom.x) > abs(nGeom.z) ? p.zy : p.xy;
        float stripe = filteredStripes((uvh.x + uvh.y) * 2.0, fp * 2.4);
        float chip = smoothstep(0.12, 0.72, fbm(p * 2.8, 3, 2.0, 0.55));
        albedo = mix(srgbToLinear(vec3(0.022, 0.022, 0.026)), srgbToLinear(vec3(0.58, 0.16, 0.03)), stripe);
        albedo = mix(albedo, srgbToLinear(vec3(0.05, 0.035, 0.025)), chip * 0.48);
        metal = mix(0.18, 0.75, chip);
        rough = mix(0.46, 0.78, chip);
    } else {
        albedo = vec3(1.0, 0.80, 0.45);
        emission = blackbody(2700.0) * 18.0;
        rough = 0.15;
    }

    float ao = calcAO(p, nGeom, 0.35);
    float sh = softShadow(p + nGeom * 0.03, SUN_DIR, 0.06, 28.0, 12.0);
    vec3 direct = shadePBR(n, -rd, SUN_DIR, albedo, rough, metal) * SUN_COL * sh;
    vec3 skyFill = srgbToLinear(vec3(0.36, 0.54, 0.76)) * 0.92;
    vec3 cityBounce = srgbToLinear(vec3(0.72, 0.28, 0.07)) * 0.55;
    vec3 ambient = albedo * (1.0 - metal) * hemisphereLight(n, skyFill, cityBounce) * ao * (0.45 + 0.55 * ao);

    vec3 f0 = mix(vec3(0.04), albedo, metal);
    vec3 refl = reflect(rd, n);
    float isRoof = (matId > 2.5 && matId < 3.5) ? 1.0 : 0.0;
    vec3 envCol = mix(cityBounce * mix(0.8, 0.3, isRoof), skyFill * mix(2.2, 3.6, isRoof), smoothstep(-0.15, 0.45, refl.y));
    envCol += SUN_COL * pow(max(dot(refl, SUN_DIR), 0.0), mix(80.0, 10.0, rough)) * 1.3 * (0.18 + 0.82 * sh);
    vec3 envSpec = envBRDFApprox(f0, max(dot(n, -rd), 0.0), rough) * envCol * ao;

    vec3 col = direct + ambient + envSpec + emission;
    return mix(col, sky, distanceFog(max(hit.x - 10.0, 0.0), 0.008) * 0.65);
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
