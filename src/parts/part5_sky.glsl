// PART 5 LOOKDEV: Giant Banded Gas-Giant Planet + Daylight Atmospheric Sky (Images 1, 2, 3)
//
// @render time=0.0

#define DEBUG_MODE 0

const vec3 SUN_DIR    = normalize(vec3(-0.56, 0.72, 0.41));
const vec3 PLANET_DIR = normalize(vec3(0.10, 0.16, 0.98));

vec3 evalHeroSkyBase(vec3 rd) {
    float up = saturate(rd.y);
    vec3 skyBot = srgbToLinear(vec3(0.72, 0.83, 0.92));
    vec3 skyTop = srgbToLinear(vec3(0.24, 0.45, 0.70));
    vec3 sky = mix(skyBot, skyTop, pow(up, 0.65));

    float sunDot = max(dot(rd, SUN_DIR), 0.0);
    sky += vec3(1.6, 1.32, 0.98) * pow(sunDot, 4.5) * 0.82;
    sky += vec3(5.2, 4.3, 3.2) * pow(sunDot, 38.0) * 1.8;
    return sky;
}

vec3 evalHeroSkyAndPlanet(vec3 rd, float pixelAngle) {
    vec3 sky = evalHeroSkyBase(rd);
    sky += sunDisk(rd, SUN_DIR, 0.042, pixelAngle) * vec3(24.0, 20.0, 14.0);

    vec3 planetCenter = PLANET_DIR * 100.0;
    float planetRadius = 28.0;
    vec2 ph = iSphere(vec3(0.0), rd, planetCenter, planetRadius);
    if (ph.x > 0.0) {
        vec3 pHit = rd * ph.x;
        vec3 pn = normalize(pHit - planetCenter);
        vec3 pAxis = pn;
        pAxis.xy *= rot2(-0.56);
        pAxis.yz *= rot2(0.22);

        float lon = atan(pAxis.z, pAxis.x);
        vec2 qWarp, rWarp;
        // Delicate multi-frequency Jovian/Saturnian atmospheric jet streams (Images 1 & 3!)
        float swirl = warpedFbm(vec2(pAxis.y * 10.0, lon * 2.0), 0.18, 4, qWarp, rWarp);
        float fineTurb = fbm(vec2(pAxis.y * 36.0 + swirl * 2.2, lon * 7.0), 4);

        float lat = pAxis.y * 32.0 + swirl * 1.45;
        float b1 = 0.5 + 0.5 * sin(lat);
        float b2 = 0.5 + 0.5 * sin(lat * 2.1 + 1.4 + fineTurb * 0.7);
        float b3 = 0.5 + 0.5 * cos(lat * 4.7 - 0.6 + swirl * 0.8);
        float b4 = 0.5 + 0.5 * sin(lat * 9.5 + fineTurb * 1.2);

        // Pale ice-blue / silver-white / slate-blue daylight palette (matches Image 1 & 3!)
        vec3 slateBelt  = srgbToLinear(vec3(0.42, 0.55, 0.70));
        vec3 silverBand = srgbToLinear(vec3(0.74, 0.83, 0.91));
        vec3 iceCream   = srgbToLinear(vec3(0.93, 0.96, 0.99));

        vec3 pCol = mix(slateBelt, iceCream, smoothstep(0.20, 0.80, b1));
        pCol = mix(pCol, silverBand, b2 * 0.45);
        pCol = mix(pCol, iceCream, smoothstep(0.55, 0.92, b3) * 0.30);
        pCol = mix(pCol, slateBelt, b4 * 0.14 + fineTurb * 0.06);

        float pNoL = smoothstep(-0.28, 0.85, dot(pn, SUN_DIR));
        float limb = pow(1.0 - max(dot(pn, -rd), 0.0), 2.3);
        vec3 skyHorizon = srgbToLinear(vec3(0.72, 0.83, 0.92));
        vec3 planetLit = pCol * (0.45 + 1.05 * pNoL) + skyHorizon * limb * 0.60;

        float edgeAA = smoothstep(0.0, 0.035, max(dot(pn, -rd), 0.0));
        // Daylight atmospheric veil so it blends seamlessly behind the canyon mist!
        sky = mix(sky, mix(sky, planetLit, 0.68), edgeAA);
    }
    return sky;
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec2 uv = (2.0 * fragCoord - iResolution.xy) / iResolution.y;
    float focal = fovToFocal(52.0);
    mat3 cam = cameraMatrix(vec3(0.0), vec3(0.0, 0.18, 1.0), 0.0);
    vec3 rd = cameraRay(cam, uv, focal);
    vec3 col = evalHeroSkyAndPlanet(rd, 2.0 / (iResolution.y * focal));
    col = tonemapAgX(col * 1.10);
    col = linearToSrgb(col) + ditherTPDF(fragCoord, iFrame);
    fragColor = vec4(col, 1.0);
}
