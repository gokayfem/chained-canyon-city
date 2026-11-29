// PART 3 LOOKDEV: Hero Floating Rock Monolith + Jungle Crown + Waterfalls (Reference Images 1, 2, 3)
// Features:
//   - Asymmetrical craggy inverted mountain massif built from multi-lobe fractured rock volumes
//   - True 3D stepped sedimentary rock strata + vertical tectonic fissures + 5-octave limestone micro-bump
//   - Lush backlit tropical jungle canopy crowning the top & spilling over cliff ledges + hanging vines
//   - Multi-stream sunlit waterfalls pouring directly down the cliff face with billowing mist spray
//
// @render time=0.0

#define DEBUG_MODE 0

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float PI  = 3.14159265358979;
const float TAU = 6.28318530717959;
// Clamp to [0,1].
float saturate(float x) { return clamp(x, 0.0, 1.0); }
vec3 saturate(vec3 x) { return clamp(x, 0.0, 1.0); }
// Squared length.
float dot2(vec2 v) { return dot(v, v); }
float dot2(vec3 v) { return dot(v, v); }

// ---- shader-skills library: hash ----
// PCG-style 1D integer hash.
uint pcgHash(uint v) {
    uint state = v * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return (word >> 22u) ^ word;
}
// 3D integer hash, three decorrelated outputs.
uvec3 pcg3d(uvec3 v) {
    v = v * 1664525u + 1013904223u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    v ^= v >> 16u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    return v;
}
// Map a uint to [0,1) using the top 24 bits, so the result can never round up to 1.0.
float uintToUnit(uint h) { return float(h >> 8u) * (1.0 / 16777216.0); }
vec2 uintToUnit(uvec2 h) { return vec2(h >> 8u) * (1.0 / 16777216.0); }
vec3 uintToUnit(uvec3 h) { return vec3(h >> 8u) * (1.0 / 16777216.0); }
vec4 uintToUnit(uvec4 h) { return vec4(h >> 8u) * (1.0 / 16777216.0); }
// Random float in [0,1) for an integer-valued 2D input.
float hash12(vec2 p) {
    uvec2 q = uvec2(ivec2(floor(p)));
    return uintToUnit(pcgHash(q.x + pcgHash(q.y)));
}
// Random vec2 in [0,1)^2 for an integer-valued 2D input.
vec2 hash22(vec2 p) {
    ivec2 q = ivec2(floor(p));
    return uintToUnit(pcg3d(uvec3(q.x, q.y, 0x2545u))).xy;
}
// Random vec3 in [0,1)^3 for an integer-valued 3D input.
vec3 hash33(vec3 p) { return uintToUnit(pcg3d(uvec3(ivec3(floor(p))))); }

// ---- shader-skills library: noise ----
// Quintic fade 6t^5 - 15t^4 + 10t^3: C2-continuous interpolation weights for lattice noise.
vec2 quinticFade(vec2 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }
vec3 quinticFade(vec3 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }
// Derivative of quinticFade: 30 t^2 (t - 1)^2.
vec2 quinticFadeDeriv(vec2 f) { return 30.0 * f * f * (f * (f - 2.0) + 1.0); }
vec3 quinticFadeDeriv(vec3 f) { return 30.0 * f * f * (f * (f - 2.0) + 1.0); }
// Unit gradient for a 2D lattice point.
vec2 latticeGradient(vec2 cell) {
    float a = TAU * hash12(cell);
    return vec2(cos(a), sin(a));
}
// 2D gradient (Perlin-style) noise with analytic derivatives. Returns vec3(value, d/dx, d/dy). Gradient noise has less grid-aligned blockiness than value noise. Prefer it for fBm.
vec3 gradientNoiseD(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    vec2 u = quinticFade(f), du = quinticFadeDeriv(f);
    vec2 ga = latticeGradient(i);
    vec2 gb = latticeGradient(i + vec2(1.0, 0.0));
    vec2 gc = latticeGradient(i + vec2(0.0, 1.0));
    vec2 gd = latticeGradient(i + vec2(1.0, 1.0));
    float va = dot(ga, f);
    float vb = dot(gb, f - vec2(1.0, 0.0));
    float vc = dot(gc, f - vec2(0.0, 1.0));
    float vd = dot(gd, f - vec2(1.0, 1.0));
    float k = va - vb - vc + vd;
    float value = va + u.x * (vb - va) + u.y * (vc - va) + u.x * u.y * k;
    vec2 deriv = ga + u.x * (gb - ga) + u.y * (gc - ga) + u.x * u.y * (ga - gb - gc + gd)
               + du * (vec2(vb - va, vc - va) + u.yx * k);
    return vec3(value, deriv);
}
// 2D gradient noise.
float gradientNoise(vec2 p) { return gradientNoiseD(p).x; }
// Dot product of a hashed 3D gradient with the offset to its lattice corner.
float latticeGradDot(vec3 cell, vec3 corner, vec3 f) {
    vec3 g = hash33(cell + corner) * 2.0 - 1.0;
    return dot(g, f - corner);
}
// 3D gradient noise.
float gradientNoise(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = quinticFade(f);
    return mix(mix(mix(latticeGradDot(i, vec3(0, 0, 0), f), latticeGradDot(i, vec3(1, 0, 0), f), u.x),
                   mix(latticeGradDot(i, vec3(0, 1, 0), f), latticeGradDot(i, vec3(1, 1, 0), f), u.x), u.y),
               mix(mix(latticeGradDot(i, vec3(0, 0, 1), f), latticeGradDot(i, vec3(1, 0, 1), f), u.x),
                   mix(latticeGradDot(i, vec3(0, 1, 1), f), latticeGradDot(i, vec3(1, 1, 1), f), u.x), u.y), u.z);
}
// 3D gradient noise with analytic derivatives. Returns vec4(value, d/dx, d/dy, d/dz); value equals gradientNoise(p). The trilinear blend is expanded as a polynomial in the fade weights, so the gradient is the same blend of the corner gradients plus the chain-rule term of the fade.
vec4 gradientNoiseD(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = quinticFade(f), du = quinticFadeDeriv(f);
    vec3 g000 = hash33(i) * 2.0 - 1.0;
    vec3 g100 = hash33(i + vec3(1, 0, 0)) * 2.0 - 1.0;
    vec3 g010 = hash33(i + vec3(0, 1, 0)) * 2.0 - 1.0;
    vec3 g110 = hash33(i + vec3(1, 1, 0)) * 2.0 - 1.0;
    vec3 g001 = hash33(i + vec3(0, 0, 1)) * 2.0 - 1.0;
    vec3 g101 = hash33(i + vec3(1, 0, 1)) * 2.0 - 1.0;
    vec3 g011 = hash33(i + vec3(0, 1, 1)) * 2.0 - 1.0;
    vec3 g111 = hash33(i + vec3(1, 1, 1)) * 2.0 - 1.0;
    float v000 = dot(g000, f);
    float v100 = dot(g100, f - vec3(1, 0, 0));
    float v010 = dot(g010, f - vec3(0, 1, 0));
    float v110 = dot(g110, f - vec3(1, 1, 0));
    float v001 = dot(g001, f - vec3(0, 0, 1));
    float v101 = dot(g101, f - vec3(1, 0, 1));
    float v011 = dot(g011, f - vec3(0, 1, 1));
    float v111 = dot(g111, f - vec3(1, 1, 1));
    // value = v000 + kx u.x + ky u.y + kz u.z + kxy u.x u.y + kyz u.y u.z + kzx u.z u.x + kxyz u.x u.y u.z
    float kx = v100 - v000, ky = v010 - v000, kz = v001 - v000;
    float kxy = v000 - v100 - v010 + v110;
    float kyz = v000 - v010 - v001 + v011;
    float kzx = v000 - v100 - v001 + v101;
    float kxyz = -v000 + v100 + v010 - v110 + v001 - v101 - v011 + v111;
    float value = v000 + kx * u.x + ky * u.y + kz * u.z
                + kxy * u.x * u.y + kyz * u.y * u.z + kzx * u.z * u.x + kxyz * u.x * u.y * u.z;
    vec3 grad = g000 + (g100 - g000) * u.x + (g010 - g000) * u.y + (g001 - g000) * u.z
              + (g000 - g100 - g010 + g110) * u.x * u.y
              + (g000 - g010 - g001 + g011) * u.y * u.z
              + (g000 - g100 - g001 + g101) * u.z * u.x
              + (-g000 + g100 + g010 - g110 + g001 - g101 - g011 + g111) * u.x * u.y * u.z
              + du * vec3(kx + kxy * u.y + kzx * u.z + kxyz * u.y * u.z,
                          ky + kxy * u.x + kyz * u.z + kxyz * u.x * u.z,
                          kz + kyz * u.y + kzx * u.x + kxyz * u.x * u.y);
    return vec4(value, grad);
}
const int FBM_MAX_OCTAVES = 12;
// Fractional Brownian motion over 2D gradient noise. Each octave is rotated to hide lattice alignment. persistence 0.5 is the classic look (H = 1). Lower is smoother, higher is rougher.
float fbm(vec2 p, int octaves, float lacunarity, float persistence) {
    const mat2 octaveRotation = mat2(0.8, 0.6, -0.6, 0.8);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * gradientNoise(p);
        norm += amp;
        amp *= persistence;
        p = lacunarity * (octaveRotation * p) + vec2(17.13, -3.71);
    }
    return 1.4 * sum / norm;
}
// 2D fBm with the usual defaults (lacunarity 2.01 so octave peaks never re-align, persistence 0.5).
float fbm(vec2 p, int octaves) { return fbm(p, octaves, 2.01, 0.5); }
// fBm over 3D gradient noise.
float fbm(vec3 p, int octaves, float lacunarity, float persistence) {
    const mat3 octaveRotation = mat3(0.00, 0.80, 0.60,
                                     -0.80, 0.36, -0.48,
                                     -0.60, -0.48, 0.64);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * gradientNoise(p);
        norm += amp;
        amp *= persistence;
        p = lacunarity * (octaveRotation * p) + vec3(17.13, -3.71, 5.29);
    }
    return sum / norm;
}
// Ridged multifractal: inverted |noise| creates sharp crests; each octave is weighted by the previous one, so detail gathers along ridges.
float ridgedFbm(vec2 p, int octaves) {
    const mat2 octaveRotation = mat2(0.8, 0.6, -0.6, 0.8);
    float sum = 0.0, amp = 0.5, weight = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        float n = 1.0 - abs(gradientNoise(p) * 1.4);
        n *= n;
        sum += amp * n * weight;
        norm += amp;
        weight = clamp(n * 2.0, 0.0, 1.0);
        amp *= 0.5;
        p = 2.01 * (octaveRotation * p) + vec2(17.13, -3.71);
    }
    return sum / norm;
}
// Billowy multifractal: |noise| per octave makes puffy rounded lobes split by sharp creases (the inverse of ridgedFbm). Each octave is weighted by the previous one, so detail gathers on the lobes while the creases stay clean.
float billowFbm(vec2 p, int octaves) {
    const mat2 octaveRotation = mat2(0.8, 0.6, -0.6, 0.8);
    float sum = 0.0, amp = 0.5, weight = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        float n = abs(gradientNoise(p) * 1.4);
        n = n * (2.0 - n);   // round the lobe tops, keep the creases sharp
        sum += amp * n * weight;
        norm += amp;
        weight = clamp(n * 1.5, 0.0, 1.0);
        amp *= 0.5;
        p = 2.01 * (octaveRotation * p) + vec2(17.13, -3.71);
    }
    return sum / norm;
}
float billowFbm(vec3 p, int octaves) {
    const mat3 octaveRotation = mat3(0.00, 0.80, 0.60,
                                     -0.80, 0.36, -0.48,
                                     -0.60, -0.48, 0.64);
    float sum = 0.0, amp = 0.5, weight = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        float n = min(abs(gradientNoise(p)) * 1.4, 1.0);
        n = n * (2.0 - n);
        sum += amp * n * weight;
        norm += amp;
        weight = clamp(n * 1.5, 0.0, 1.0);
        amp *= 0.5;
        p = 2.01 * (octaveRotation * p) + vec3(17.13, -3.71, 5.29);
    }
    return sum / norm;
}
// Cellular (Worley/Voronoi) noise. Returns vec4(F1, F2, nearestCell.xy). F1 = distance to nearest feature point, F2 = second nearest. nearestCell is integer-valued, so hash it for per-cell randomness. jitter in [0,1] (0 = regular grid). Searches 3x3 cells. F2 can be slightly off at jitter 1.
vec4 voronoi(vec2 p, float jitter) {
    vec2 ip = floor(p), fp = fract(p);
    float f1 = 8.0, f2 = 8.0;
    vec2 nearest = vec2(0.0);
    for (int j = -1; j <= 1; j++)
    for (int i = -1; i <= 1; i++) {
        vec2 g = vec2(float(i), float(j));
        vec2 r = g + jitter * hash22(ip + g) - fp;
        float d = dot(r, r);
        if (d < f1) { f2 = f1; f1 = d; nearest = ip + g; }
        else if (d < f2) { f2 = d; }
    }
    return vec4(sqrt(f1), sqrt(f2), nearest);
}

// ---- shader-skills library: sdf3d ----
// Capsule: segment a-b swept by radius r.
float sdCapsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h) - r;
}
// Capped cone (frustum) from y = -h (radius r1) to y = +h (radius r2). Set r2 = 0 for a pointed cone. Exact everywhere, including the base cap. Points below the base are outside.
float sdCappedCone(vec3 p, float h, float r1, float r2) {
    vec2 q = vec2(length(p.xz), p.y);
    vec2 top = vec2(r2, h);
    vec2 side = vec2(r2 - r1, 2.0 * h);
    vec2 toCap = vec2(q.x - min(q.x, (q.y < 0.0) ? r1 : r2), abs(q.y) - h);
    vec2 toSide = q - top + side * clamp(dot(top - q, side) / dot2(side), 0.0, 1.0);
    float s = (toSide.x < 0.0 && toCap.y < 0.0) ? -1.0 : 1.0;
    return s * sqrt(min(dot2(toCap), dot2(toSide)));
}
// Ellipsoid with semi-axes r. A fast approximation: the zero set is exact and the field is a bound outside for aspect ratios up to about 2:1. Inside, and for more stretched ellipsoids, the gradient exceeds 1 (measured: 2.5 at 4:1). March with stepScale 0.7-0.8 there, or build long shapes from sdCapsule / sdRoundCone instead.
float sdEllipsoid(vec3 p, vec3 r) {
    float k0 = length(p / r);
    float k1 = length(p / (r * r));
    if (k1 < 1e-8) return -min(r.x, min(r.y, r.z));
    return k0 * (k0 - 1.0) / k1;
}

// ---- shader-skills library: operators ----
// Smooth union (polynomial, C1). Blends where |a - b| < k, with a max bulge of k/4.
float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

// ---- shader-skills library: domain ----
// Cell index for repetition with period s (integer-valued; use with hash functions).
float domRepeatId(float p, float s) { return floor(p / s + 0.5); }
vec2 domRepeatId(vec2 p, vec2 s) { return floor(p / s + 0.5); }
vec3 domRepeatId(vec3 p, vec3 s) { return floor(p / s + 0.5); }

// ---- shader-skills library: raymarch ----
#define ZERO (min(iFrame, 0))
vec2 map(vec3 p);
const int RAYMARCH_MAX_STEPS = 256;
// Sphere-trace from ro along unit rd between tmin and tmax. Returns vec3(t, materialId, stepCount). t is -1 on a miss. The hit threshold grows with t (about one pixel's footprint), so distant surfaces don't burn steps. stepScale is 1 for exact or bound fields. Use < 1 (e.g. 0.6) when map() has Lipschitz > 1 (displacement, warps, twist).
vec3 raymarch(vec3 ro, vec3 rd, float tmin, float tmax, float stepScale) {
    float t = tmin;
    for (int i = ZERO; i < RAYMARCH_MAX_STEPS; i++) {
        vec2 h = map(ro + rd * t);
        if (abs(h.x) < max(0.0002 * t, 1e-5)) return vec3(t, h.y, float(i));
        t += h.x * stepScale;
        if (t > tmax) break;
    }
    return vec3(-1.0, -1.0, float(RAYMARCH_MAX_STEPS));
}
// Surface normal from 4 tetrahedral samples (cheaper than 6 central differences, and still centered). eps should scale with distance, e.g. 0.0005 * t: that filters distant detail and avoids sparkling.
vec3 calcNormal(vec3 p, float eps) {
    vec3 n = vec3(0.0);
    for (int i = ZERO; i < 4; i++) {
        vec3 e = 0.5773 * (2.0 * vec3((((i + 3) >> 1) & 1), ((i >> 1) & 1), (i & 1)) - 1.0);
        n += e * map(p + e * eps).x;
    }
    return normalize(n);
}
// Soft shadow toward a light along unit rd. k controls sharpness (k is about 1 / light angular size: 8 soft, 32 hard). Uses the "closest approach between samples" estimate, which removes banding from sharp-cornered occluders. Returns 0 (full shadow) .. 1 (lit).
float softShadow(vec3 ro, vec3 rd, float tmin, float tmax, float k) {
    float res = 1.0;
    float t = tmin;
    float ph = 1e10;
    for (int i = ZERO; i < 64; i++) {
        float h = map(ro + rd * t).x;
        if (h < 0.0001) return 0.0;
        float y = h * h / (2.0 * ph);
        float d = sqrt(max(h * h - y * y, 0.0));
        res = min(res, k * d / max(t - y, 1e-4));
        ph = h;
        t += clamp(h, 0.005, 0.5);
        if (res < 0.001 || t > tmax) break;
    }
    res = clamp(res, 0.0, 1.0);
    return res * res * (3.0 - 2.0 * res);
}
// Ambient occlusion from 5 distance samples along the normal. Compares the expected distance with the actual one. scale is the sampling reach in scene units (about 0.12 for a unit-sized object). Returns 0 (occluded) .. 1 (open).
float calcAO(vec3 p, vec3 n, float scale) {
    float occ = 0.0;
    float weight = 1.0;
    for (int i = ZERO; i < 5; i++) {
        float h = 0.01 + scale * float(i) / 4.0;
        float d = map(p + h * n).x;
        occ += (h - d) * weight;
        weight *= 0.95;
    }
    return clamp(1.0 - 3.0 * occ / max(scale / 0.12, 1e-3), 0.0, 1.0);
}

// ---- shader-skills library: camera ----
// Camera-to-world matrix looking from ro toward ta, with roll in radians. Columns are (right, up, forward).
mat3 cameraMatrix(vec3 ro, vec3 ta, float roll) {
    vec3 w = normalize(ta - ro);
    vec3 up = vec3(sin(roll), cos(roll), 0.0);
    vec3 u = normalize(cross(w, up));
    vec3 v = cross(u, w);
    return mat3(u, v, w);
}
// Focal length (the z of the view-space ray) for a vertical field of view in degrees.
float fovToFocal(float fovDegrees) { return 1.0 / tan(radians(fovDegrees) * 0.5); }
// Primary ray direction for screen point uv. focal is about 1.5-2.5 for natural framing (see fovToFocal).
vec3 cameraRay(mat3 cam, vec2 uv, float focal) {
    return normalize(cam * vec3(uv, focal));
}

// ---- shader-skills library: shading ----
// Schlick Fresnel. u is VoH for lights and NoV for environment reflections and rims. f0 = 0.04 for dielectrics (plastic, skin, stone, water ~0.02); for metals f0 = base color.
vec3 fresnelSchlick(float u, vec3 f0) {
    float m = clamp(1.0 - u, 0.0, 1.0);
    float m2 = m * m;
    return f0 + (1.0 - f0) * (m2 * m2 * m);
}
// GGX / Trowbridge-Reitz normal distribution. alpha = roughness^2.
float distributionGGX(float NoH, float alpha) {
    float a2 = alpha * alpha;
    float d = NoH * NoH * (a2 - 1.0) + 1.0;
    return a2 / (PI * d * d);
}
// Height-correlated Smith visibility. Already contains the 1 / (4 NoL NoV) term.
float visibilitySmithGGX(float NoV, float NoL, float alpha) {
    float a2 = alpha * alpha;
    float gv = NoL * sqrt(NoV * NoV * (1.0 - a2) + a2);
    float gl = NoV * sqrt(NoL * NoL * (1.0 - a2) + a2);
    return 0.5 / max(gv + gl, 1e-6);
}
// Microfacet specular for one light: pi * D * V * F * NoL (artist units). roughness is perceptual, in [0,1].
vec3 specularGGX(vec3 n, vec3 v, vec3 l, float roughness, vec3 f0) {
    vec3 h = normalize(v + l);
    float NoL = clamp(dot(n, l), 0.0, 1.0);
    float NoV = max(dot(n, v), 1e-4);
    float NoH = clamp(dot(n, h), 0.0, 1.0);
    float VoH = clamp(dot(v, h), 0.0, 1.0);
    float alpha = max(roughness, 0.045);
    alpha *= alpha;
    return PI * distributionGGX(NoH, alpha) * visibilitySmithGGX(NoV, NoL, alpha) * fresnelSchlick(VoH, f0) * NoL;
}
// Complete metallic-roughness shading for one light (diffuse + specular, NoL included, artist units). Multiply by light color and shadow. Keep albedo around 0.05-0.7 (linear); brighten lights, not albedo.
vec3 shadePBR(vec3 n, vec3 v, vec3 l, vec3 albedo, float roughness, float metallic) {
    vec3 f0 = mix(vec3(0.04), albedo, metallic);
    float NoL = clamp(dot(n, l), 0.0, 1.0);
    vec3 F = fresnelSchlick(max(dot(n, v), 0.0), f0);
    vec3 diffuse = albedo * (1.0 - metallic) * (1.0 - F) * NoL;
    return diffuse + specularGGX(n, v, l, roughness, f0);
}
// Energy-conserving wrap diffuse: light wraps past the terminator by w (0 = Lambert, 0.5 = soft).
float wrapDiffuse(vec3 n, vec3 l, float w) {
    return max((dot(n, l) + w) / ((1.0 + w) * (1.0 + w)), 0.0);
}
// Hemisphere light: sky color from above blended to ground color from below.
vec3 hemisphereLight(vec3 n, vec3 skyColor, vec3 groundColor) {
    return mix(groundColor, skyColor, 0.5 + 0.5 * n.y);
}

// ---- shader-skills library: color ----
// Exact sRGB decode (EOTF): encoded [0,1] -> linear.
vec3 srgbToLinear(vec3 c) {
    c = max(c, 0.0);
    return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader-skills library: tonemap ----
// AgX: log encoding plus a sigmoid inside an inset/outset gamut. Mid-grey 0.18 maps to about 0.5 display. Minimal implementation after Troy Sobotka's AgX and Benjamin Wrensch's polynomial fit (both MIT).
vec3 tonemapAgX(vec3 c) {
    const mat3 inset = mat3(0.842479062253094, 0.0423282422610123, 0.0423756549057051,
                            0.0784335999999992, 0.878468636469772, 0.0784336,
                            0.0792237451477643, 0.0791661274605434, 0.879142973793104);
    const mat3 outset = mat3(1.19687900512017, -0.0528968517574562, -0.0529716355144438,
                             -0.0980208811401368, 1.15190312990417, -0.0980434501171241,
                             -0.0990297440797205, -0.0989611768448433, 1.15107367264116);
    const float minEv = -12.47393, maxEv = 4.026069;
    c = inset * max(c, 0.0);
    c = clamp((log2(max(c, 1e-10)) - minEv) / (maxEv - minEv), 0.0, 1.0);
    vec3 x2 = c * c, x4 = x2 * x2;
    c = 15.5 * x4 * x2 - 40.14 * x4 * c + 31.96 * x4 - 6.868 * x2 * c + 0.4298 * x2 + 0.1191 * c - 0.00232;
    c = outset * c;
    return pow(max(c, 0.0), vec3(2.2));
}

// ---- shader-skills library: volume ----
// Distance fog amount (0 = clear, 1 = fully fogged) for distance t.
float distanceFog(float t, float density) { return 1.0 - exp(-t * density); }

// ---- shader-skills library: post ----
// Subpixel offset in [-0.5, 0.5)^2 for sample i of a supersampling loop (R2 low-discrepancy sequence). Better coverage than a regular grid for any sample count.
vec2 aaOffset(int i) {
    return fract(0.5 + float(i) * vec2(0.7548776662, 0.5698402910)) - 0.5;
}
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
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
