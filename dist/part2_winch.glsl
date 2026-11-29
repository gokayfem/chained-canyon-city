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

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float PI  = 3.14159265358979;
const float TAU = 6.28318530717959;
// Clamp to [0,1].
float saturate(float x) { return clamp(x, 0.0, 1.0); }
vec3 saturate(vec3 x) { return clamp(x, 0.0, 1.0); }
// 2D rotation matrix. `rot2(a) * v` rotates v counter-clockwise by a radians. (cos, sin) is renormalized because GLSL ES leaves trig precision undefined: on SwiftShader and some mobile GPUs a raw cos/sin pair is far enough from unit length that rotations stop preserving distances.
mat2 rot2(float a) {
    vec2 cs = normalize(vec2(cos(a), sin(a)));
    return mat2(cs.x, cs.y, -cs.y, cs.x);
}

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

// ---- shader-skills library: pattern ----
// Box-filtered grid lines (unit cells, line width = 1/n of a cell). Returns 1 on lines, 0 inside cells.
float filteredGrid(vec2 p, vec2 w, float n) {
    w = max(w, 1e-4);
    vec2 a = p + 0.5 * w;
    vec2 b = p - 0.5 * w;
    vec2 i = (floor(a) + min(fract(a) * n, 1.0) - floor(b) - min(fract(b) * n, 1.0)) / (n * w);
    return 1.0 - (1.0 - i.x) * (1.0 - i.y);
}
// Box-filtered stripes along x with period 1 and duty cycle 0.5. Returns 0..1.
float filteredStripes(float x, float w) {
    w = max(w, 1e-4);
    float a = x + 0.5 * w, b = x - 0.5 * w;
    float ia = floor(a) * 0.5 + max(fract(a) - 0.5, 0.0);
    float ib = floor(b) * 0.5 + max(fract(b) - 0.5, 0.0);
    return (ia - ib) / w;
}

// ---- shader-skills library: sdf3d ----
// Sphere of radius r.
float sdSphere(vec3 p, float r) { return length(p) - r; }
// Axis-aligned box with half-extents b.
float sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}
// Box with rounded edges. The outer size stays b; r is the edge radius (r <= min(b)).
float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}
// Torus in the XZ plane. t.x = major radius, t.y = tube radius.
float sdTorus(vec3 p, vec2 t) {
    vec2 q = vec2(length(p.xz) - t.x, p.y);
    return length(q) - t.y;
}
// Capsule: segment a-b swept by radius r.
float sdCapsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h) - r;
}
// Vertical capped cylinder from y = -h to y = +h, radius r.
float sdCylinder(vec3 p, float h, float r) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

// ---- shader-skills library: sdf2d ----
// Axis-aligned rectangle with half-extents b.
float sdBox(vec2 p, vec2 b) {
    vec2 d = abs(p) - b;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}

// ---- shader-skills library: domain ----
// Infinite repetition with period s. Returns the local coordinate centered in its cell. Exact only while each instance stays inside its own cell. For instances that vary per cell or overhang, evaluate the 2 or 3 neighboring cells too (see references/sdf-library-guide.md).
float domRepeat(float p, float s) { return p - s * floor(p / s + 0.5); }
vec2 domRepeat(vec2 p, vec2 s) { return p - s * floor(p / s + 0.5); }
vec3 domRepeat(vec3 p, vec3 s) { return p - s * floor(p / s + 0.5); }
// Polar repetition into n sectors around the origin. Returns the point rotated into the sector centered on +X. Single evaluation: exact for shapes symmetric about their sector's center line. For asymmetric or per-sector-varying shapes, evaluate this sector and its neighbor and take the min (see references/sdf-library-guide.md).
vec2 domPolar(vec2 p, float n) {
    if (dot(p, p) < 1e-20) return p;
    float sector = TAU / n;
    float id = floor(atan(p.y, p.x) / sector + 0.5);
    return rot2(-id * sector) * p;
}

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
// Split-sum environment specular without a lookup texture (Karis 2014, after Lazarov). Multiply by the sky or environment color in the reflection direction.
vec3 envBRDFApprox(vec3 f0, float NoV, float roughness) {
    vec4 r = roughness * vec4(-1.0, -0.0275, -0.572, 0.022) + vec4(1.0, 0.0425, 1.04, -0.04);
    float a = min(r.x * r.x, exp2(-9.28 * NoV)) * r.x + r.y;
    vec2 ab = vec2(-1.04, 1.04) * a + r.zw;
    return f0 * ab.x + ab.y;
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
// Approximate linear sRGB color of a blackbody at temperature kelvin (1000-15000 K), normalized to max channel 1. Uses the Krystek (1985) Planckian-locus fit -> XYZ -> sRGB.
vec3 blackbody(float kelvin) {
    float T = clamp(kelvin, 1000.0, 15000.0);
    float u = (0.860117757 + 1.54118254e-4 * T + 1.28641212e-7 * T * T) / (1.0 + 8.42420235e-4 * T + 7.08145163e-7 * T * T);
    float v = (0.317398726 + 4.22806245e-5 * T + 4.20481691e-8 * T * T) / (1.0 - 2.89741816e-5 * T + 1.61456053e-7 * T * T);
    float x = 3.0 * u / (2.0 * u - 8.0 * v + 4.0);
    float y = 2.0 * v / (2.0 * u - 8.0 * v + 4.0);
    vec3 xyz = vec3(x / y, 1.0, (1.0 - x - y) / y);
    vec3 rgb = xyz * mat3(3.2406, -1.5372, -0.4986,
                          -0.9689, 1.8758, 0.0415,
                          0.0557, -0.2040, 1.0570);
    rgb = max(rgb, 0.0);
    return rgb / max(max(rgb.r, rgb.g), max(rgb.b, 1e-6));
}

// ---- shader-skills library: tonemap ----
// AgX with the "punchy" look (more contrast and saturation) for stylized art.
vec3 tonemapAgXPunchy(vec3 c) {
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
    c = pow(max(c, 0.0), vec3(1.35));
    float luma = dot(c, vec3(0.2126, 0.7152, 0.0722));
    c = luma + 1.4 * (c - luma);
    c = outset * c;
    return pow(max(c, 0.0), vec3(2.2));
}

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
