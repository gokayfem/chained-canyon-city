// Chained Canyon City — Endless Procedural Sci-Fi Industrial Megacity (Rev 2 Master)
// Pure GLSL ES 3.00 / WebGL2 SDF Raymarcher built with shader-skills.
//
// Key Engineering Pillars:
//   1. Solid fractured rock canyon cliffs (broad blocky massifs, selective strata, spike-free skyline)
//   2. Continuous forged-metal interlocking chains (smooth superellipse bar, open links, contact wear,
//      recess oxidation, broad curvature speculars — zero brickwork tiling)
//   3. Coherent waterfalls spilling from carved island lips into ribbons & billowing mist + curved
//      clustered root/vine silhouettes tapering smoothly from rock overhangs
//   4. Monumental varied megacity (refinery towers, turbine halls, corrugated foundries, storage silos,
//      banded tapered smokestacks, mixed cool/warm window lighting) + human-scale maintenance platform,
//      exterior steel stairway & lit service doorway right beside every winch/chain anchor
//   5. Filmic HDR tonal separation: readable detail in dark foreground machinery + layered depth in
//      distant floating islands, waterfalls, and turbulent banded gas-giant planet
//
// @render time=2.0
// @variant DEBUG_MODE=2
// @variant DEBUG_MODE=3
// @variant DEBUG_MODE=4

#define DEBUG_MODE 0      // 0 final | 1 dist | 2 normals | 3 material IDs | 4 steps | 5 god-rays
#define CAMERA_PRESET 0   // 0 endless flythrough | 1 bridge vista | 2 winch/catenary | 3 chain close | 4 hero winch-to-island
#define QUALITY 2         // 1 fast | 2 high | 3 ultra (4x AA for stills)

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
// Random float in [0,1) for an integer-valued input.
float hash11(float p) { return uintToUnit(pcgHash(uint(int(floor(p))))); }
// Random float in [0,1) for an integer-valued 2D input.
float hash12(vec2 p) {
    uvec2 q = uvec2(ivec2(floor(p)));
    return uintToUnit(pcgHash(q.x + pcgHash(q.y)));
}
// Random float in [0,1) for an integer-valued 3D input.
float hash13(vec3 p) {
    uvec3 q = uvec3(ivec3(floor(p)));
    return uintToUnit(pcgHash(q.x + pcgHash(q.y + pcgHash(q.z))));
}
// Random vec2 in [0,1)^2 for an integer-valued 2D input.
vec2 hash22(vec2 p) {
    ivec2 q = ivec2(floor(p));
    return uintToUnit(pcg3d(uvec3(q.x, q.y, 0x2545u))).xy;
}
// Random vec3 in [0,1)^3 for an integer-valued 3D input.
vec3 hash33(vec3 p) { return uintToUnit(pcg3d(uvec3(ivec3(floor(p))))); }
// Random vec3 in [0,1)^3 for an integer-valued 2D input.
vec3 hash32(vec2 p) {
    ivec2 q = ivec2(floor(p));
    return uintToUnit(pcg3d(uvec3(q.x, q.y, 0x9E37u)));
}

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
// Two-level domain warp f(p + s*r), r = fbm(p + s*q), q = fbm(p). Writes the intermediate warp vectors so they can drive color. Cost is 5 fBm calls.
float warpedFbm(vec2 p, float strength, int octaves, out vec2 q, out vec2 r) {
    q = vec2(fbm(p, octaves), fbm(p + vec2(3.1, 7.4), octaves));
    r = vec2(fbm(p + strength * q + vec2(9.7, 2.6), octaves),
             fbm(p + strength * q + vec2(6.3, 1.9), octaves));
    return fbm(p + strength * r, octaves);
}
// Interleaved gradient noise: cheap per-pixel noise whose 3x3 neighborhoods are nearly stratified. Not a hash. pixel must be integer pixel coordinates (floor(fragCoord)). The frame overload animates it for accumulation and TAA.
float interleavedGradientNoise(vec2 pixel) {
    return fract(52.9829189 * fract(dot(pixel, vec2(0.06711056, 0.00583715))));
}
float interleavedGradientNoise(vec2 pixel, int frame) {
    return interleavedGradientNoise(pixel + 5.588238 * float(frame % 64));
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
// Wireframe box: edges of a box with half-extents b and edge thickness e.
float sdBoxFrame(vec3 p, vec3 b, float e) {
    p = abs(p) - b;
    vec3 q = abs(p + e) - e;
    return min(min(
        length(max(vec3(p.x, q.y, q.z), 0.0)) + min(max(p.x, max(q.y, q.z)), 0.0),
        length(max(vec3(q.x, p.y, q.z), 0.0)) + min(max(q.x, max(p.y, q.z)), 0.0)),
        length(max(vec3(q.x, q.y, p.z), 0.0)) + min(max(q.x, max(q.y, p.z)), 0.0));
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

// ---- shader-skills library: sdf2d ----
// Axis-aligned rectangle with half-extents b.
float sdBox(vec2 p, vec2 b) {
    vec2 d = abs(p) - b;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}

// ---- shader-skills library: operators ----
// Smooth union (polynomial, C1). Blends where |a - b| < k, with a max bulge of k/4.
float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}
// Smooth intersection, the mirror of smin.
float smax(float a, float b, float k) { return -smin(-a, -b, k); }

// ---- shader-skills library: domain ----
// Cell index for repetition with period s (integer-valued; use with hash functions).
float domRepeatId(float p, float s) { return floor(p / s + 0.5); }
vec2 domRepeatId(vec2 p, vec2 s) { return floor(p / s + 0.5); }
vec3 domRepeatId(vec3 p, vec3 s) { return floor(p / s + 0.5); }
// Infinite repetition with period s. Returns the local coordinate centered in its cell. Exact only while each instance stays inside its own cell. For instances that vary per cell or overhang, evaluate the 2 or 3 neighboring cells too (see references/sdf-library-guide.md).
float domRepeat(float p, float s) { return p - s * floor(p / s + 0.5); }
vec2 domRepeat(vec2 p, vec2 s) { return p - s * floor(p / s + 0.5); }
vec3 domRepeat(vec3 p, vec3 s) { return p - s * floor(p / s + 0.5); }
// Repetition limited to cells -lim..+lim on each axis (2*lim + 1 copies).
vec2 domRepeatLimited(vec2 p, vec2 s, vec2 lim) { return p - s * clamp(floor(p / s + 0.5), -lim, lim); }
vec3 domRepeatLimited(vec3 p, vec3 s, vec3 lim) { return p - s * clamp(floor(p / s + 0.5), -lim, lim); }
// Polar repetition into n sectors around the origin. Returns the point rotated into the sector centered on +X. Single evaluation: exact for shapes symmetric about their sector's center line. For asymmetric or per-sector-varying shapes, evaluate this sector and its neighbor and take the min (see references/sdf-library-guide.md).
vec2 domPolar(vec2 p, float n) {
    if (dot(p, p) < 1e-20) return p;
    float sector = TAU / n;
    float id = floor(atan(p.y, p.x) / sector + 0.5);
    return rot2(-id * sector) * p;
}

// ---- shader-skills library: architecture ----
// Stable building profile: vec4(height, half-width, half-depth, roof style 0/1/2) from an integer parcel ID. Height and half-width ranges are ordered, positive world-space values. The same ID always gives the same profile.
vec4 buildingProfile(vec2 parcel, vec2 heightRange, vec2 halfWidthRange) {
    vec3 h = hash32(parcel);
    return vec4(mix(heightRange.x,heightRange.y,h.x*h.x),
                mix(halfWidthRange.x,halfWidthRange.y,h.y),
                mix(halfWidthRange.x,halfWidthRange.y,h.z),
                floor(3.0*hash12(parcel+vec2(83.0,19.0))));
}
// Box-filtered rectangular windows centered on integer facade coordinates. fill is the opening fraction per cell in [0,1]; footprint is the pixel's width/height in cell units. At large footprints it converges to fill.x*fill.y.
float facadeWindowMask(vec2 uv, vec2 fill, vec2 footprint) {
    fill = clamp(fill,0.0,1.0);
    vec2 w = max(footprint,vec2(0.0001));
    vec2 a = uv + 0.5*fill + 0.5*w;
    vec2 b = uv + 0.5*fill - 0.5*w;
    vec2 ia = floor(a)*fill + min(fract(a),fill);
    vec2 ib = floor(b)*fill + min(fract(b),fill);
    vec2 coverage = clamp((ia-ib)/w,0.0,1.0);
    return coverage.x*coverage.y;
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

// ---- shader-skills library: intersect ----
// Ray vs sphere centered at c with radius r. Returns vec2(tNear, tFar), or vec2(-1) on a miss. Uses the precision-friendly form that measures from the closest point on the ray.
vec2 iSphere(vec3 ro, vec3 rd, vec3 c, float r) {
    vec3 oc = ro - c;
    float b = dot(oc, rd);
    vec3 qc = oc - b * rd;
    float h = r * r - dot(qc, qc);
    if (h < 0.0) return vec2(-1.0);
    h = sqrt(h);
    return vec2(-b - h, -b + h);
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
// Energy-conserving wrap diffuse: light wraps past the terminator by w (0 = Lambert, 0.5 = soft).
float wrapDiffuse(vec3 n, vec3 l, float w) {
    return max((dot(n, l) + w) / ((1.0 + w) * (1.0 + w)), 0.0);
}
// Hemisphere light: sky color from above blended to ground color from below.
vec3 hemisphereLight(vec3 n, vec3 skyColor, vec3 groundColor) {
    return mix(groundColor, skyColor, 0.5 + 0.5 * n.y);
}
// Rim light from the viewing angle: strongest at silhouettes.
float rimLight(vec3 n, vec3 v, float power) {
    return pow(clamp(1.0 - dot(n, v), 0.0, 1.0), power);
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
// Henyey-Greenstein phase function. g in (-1, 1): > 0 forward (silver linings), < 0 backward.
float phaseHG(float mu, float g) {
    float g2 = g * g;
    return (1.0 - g2) / (4.0 * PI * pow(max(1.0 + g2 - 2.0 * g * mu, 1e-6), 1.5));
}
// Distance fog amount (0 = clear, 1 = fully fogged) for distance t.
float distanceFog(float t, float density) { return 1.0 - exp(-t * density); }
// Analytic height fog for density a * exp(-b * y) along the ray segment [0, t]. Thick near the ground, thin above. Returns the fog amount in [0,1].
float heightFog(vec3 ro, vec3 rd, float t, float a, float b) {
    float base = a * exp(-ro.y * b);
    float amount = (abs(rd.y) < 1e-4) ? base * t
                                       : base * (1.0 - exp(-t * rd.y * b)) / (rd.y * b);
    return 1.0 - exp(-max(amount, 0.0));
}

// ---- shader-skills library: atmosphere ----
// Sun disk with antialiased edge and limb darkening (Neckel 1996). angularRadius in radians (the real sun is 0.00476; art often uses 3-10x). pixelAngle is the angular size of a pixel (about 2 / (iResolution.y * focal)). Returns a 0..1 shape tinted by limb darkening; multiply by a bright sun color (10-50).
vec3 sunDisk(vec3 rd, vec3 sunDir, float angularRadius, float pixelAngle) {
    float ang = acos(clamp(dot(rd, sunDir), -1.0, 1.0));
    float edge = 1.0 - smoothstep(angularRadius - pixelAngle, angularRadius + pixelAngle, ang);
    float r = clamp(ang / angularRadius, 0.0, 1.0);
    float muLimb = sqrt(max(1.0 - r * r, 0.0));
    vec3 limb = pow(vec3(muLimb), vec3(0.397, 0.503, 0.652));
    return edge * limb;
}

// ---- shader-skills library: post ----
// Subpixel offset in [-0.5, 0.5)^2 for sample i of a supersampling loop (R2 low-discrepancy sequence). Better coverage than a regular grid for any sample count.
vec2 aaOffset(int i) {
    return fract(0.5 + float(i) * vec2(0.7548776662, 0.5698402910)) - 0.5;
}
// Natural (cos^4) vignette for a pinhole camera: uv is the screen point, focal the camera focal length. Wider lenses vignette more. Multiply HDR color before tonemapping.
float vignette(vec2 uv, float focal) {
    float f2 = focal * focal;
    float k = f2 / (f2 + dot(uv, uv));
    return k * k;
}
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader-skills library: debug ----
// Distance field as contour bands: warm outside, cool inside, white zero line. Bands are 0.1 units apart.
vec3 debugDistance(float d) {
    vec3 col = (d > 0.0) ? vec3(0.9, 0.6, 0.3) : vec3(0.4, 0.7, 0.85);
    col *= 1.0 - exp(-4.0 * abs(d));
    col *= 0.8 + 0.2 * cos(TAU * d / 0.1);
    return mix(col, vec3(1.0), 1.0 - smoothstep(0.0, 0.01, abs(d)));
}
// Normal as RGB.
vec3 debugNormal(vec3 n) { return 0.5 + 0.5 * n; }
// Distinct color per integer id.
vec3 debugIdColor(float id) {
    return 0.55 + 0.45 * cos(TAU * (0.618034 * id + vec3(0.0, 0.33, 0.67)));
}
// Heat ramp for a value in [0,1]: black, blue, magenta, orange, yellow, white.
vec3 debugHeat(float t) {
    t = clamp(t, 0.0, 1.0);
    return clamp(vec3(1.5 * t, 1.6 * t * t * t - 0.1, 0.9 * sin(PI * t) + 0.2 * t * t), 0.0, 1.0);
}

// ---- shader ----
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
const float MAT_DOOR       = 10.0; // human-scale steel service doorway on winch platform

// ---- Canyon Centerline ----
float canyonX(float z) {
    return 4.2 * sin(z * 0.029) + 1.8 * cos(z * 0.015 + 0.7);
}

// ---- [1] Continuous Forged-Metal Interlocking Chain (Zero Brickwork, Smooth Superellipse Bar) ----
float sdForgedLink(vec3 p, float le, float r1, float r2, out vec3 linkMeta) {
    vec3 q = vec3(p.x, max(abs(p.y) - le, 0.0), p.z);
    float ringR = length(q.xy) - r1;
    // Smooth superellipse forged bar cross-section (broad highlights, zero sharp 45-deg seam!)
    vec2 tp = abs(vec2(ringR, q.z)) + 1e-5;
    float d = pow(pow(tp.x, 2.35) + pow(tp.y, 2.35), 1.0 / 2.35) - r2;

    // Localized contact-wear mask where adjacent links rub inside the top/bottom crown
    float atEnd = smoothstep(le * 0.62, le + r1 * 0.85, abs(p.y));
    float innerSide = smoothstep(0.05, -r2 * 0.85, ringR);
    float contactWear = atEnd * innerSide;
    float outerCrest = smoothstep(-0.02, r2 * 0.78, ringR);
    linkMeta = vec3(contactWear, outerCrest, ringR / max(r2, 1e-4));
    return d;
}

float sdForgedChainVertical(vec3 p, float le, float r1, float r2, float halfLen, out vec3 outMeta, out float outId) {
    outMeta = vec3(0.0);
    outId = 0.0;
    float pitch = 2.0 * le + 1.38 * r1;
    float boundR = r1 + r2 + 0.10;
    float dBound = max(length(p.xz) - boundR, abs(p.y) - halfLen - pitch);
    if (dBound > 0.65) return dBound;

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

float sdForgedChainCatenary(vec3 p, vec3 a, vec3 b, float sag, float le, float r1, float r2, out vec3 outMeta, out float outId) {
    outMeta = vec3(0.0);
    outId = 0.0;
    vec3 ab = b - a;
    float abLen = length(ab);
    vec3 abDir = ab / max(abLen, 1e-4);

    float t0 = clamp(dot(p - a, abDir) / abLen, 0.0, 1.0);
    vec3 approxPt = mix(a, b, t0) - vec3(0.0, sag * 4.0 * t0 * (1.0 - t0), 0.0);
    float dApprox = length(p - approxPt);
    float boundR = r1 + r2 + 0.16;
    if (dApprox > boundR + sag + 1.8) return dApprox - boundR - sag * 0.5;

    float t = t0;
    for (int i = 0; i < 2; i++) {
        vec3 cPos = mix(a, b, t) - vec3(0.0, sag * 4.0 * t * (1.0 - t), 0.0);
        vec3 cTan = ab - vec3(0.0, sag * 4.0 * (1.0 - 2.0 * t), 0.0);
        t = clamp(t + dot(p - cPos, cTan) / max(dot(cTan, cTan), 1e-4), 0.0, 1.0);
    }

    vec3 cPos = mix(a, b, t) - vec3(0.0, sag * 4.0 * t * (1.0 - t), 0.0);
    vec3 cTan = normalize(ab - vec3(0.0, sag * 4.0 * (1.0 - 2.0 * t), 0.0));
    vec3 upRef = abs(cTan.y) < 0.95 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
    vec3 side = normalize(cross(upRef, cTan));
    vec3 norm = cross(cTan, side);

    vec3 rel = p - cPos;
    float arcScale = length(ab) + 1.35 * sag;
    vec3 localP = vec3(dot(rel, side), (t - 0.5) * arcScale, dot(rel, norm));
    return sdForgedChainVertical(localP, le, r1, r2, arcScale * 0.5, outMeta, outId) * 0.78;
}

// Fetch contact-wear metadata ONLY on MAT_CHAIN pixels
void getClosestChainMeta(vec3 p, out vec3 bestMeta, out float bestId) {
    bestMeta = vec3(0.0);
    bestId = 0.0;
    float bestD = 1e6;
    float iz0 = domRepeatId(p.z, ISLAND_PERIOD);
    for (int k = -1; k <= 1; k++) {
        float iz = iz0 + float(k);
        float zC = iz * ISLAND_PERIOD;
        if (abs(p.z - zC) > ISLAND_PERIOD * 0.95) continue;
        float xOff = (hash11(iz * 19.3 + 5.0) - 0.5) * 3.8 - 2.5;
        float yIsl = 25.5 + 2.4 * hash11(iz * 31.7 + 2.0);
        vec3 islCenter = vec3(canyonX(zC) + xOff, yIsl, zC);
        float towerSide = (mod(abs(iz), 2.0) < 0.5) ? -1.0 : 1.0;
        vec3 towerPos = vec3(canyonX(zC - 7.0) + towerSide * 4.5, -1.8, zC - 7.0);

        vec3 m1; float id1;
        float d1 = sdForgedChainCatenary(p, towerPos + vec3(0.0, 6.8, 0.0), islCenter + vec3(towerSide * 0.4, -2.2, -0.6), 1.30, 0.34, 0.48, 0.148, m1, id1);
        if (d1 < bestD) { bestD = d1; bestMeta = m1; bestId = id1; }

        vec3 m2; float id2;
        float d2 = sdForgedChainCatenary(p, vec3(canyonX(zC + 11.0) - towerSide * 11.2, 4.8, zC + 11.0), islCenter + vec3(-towerSide * 0.6, -2.0, 0.6), 2.4, 0.28, 0.40, 0.125, m2, id2);
        if (d2 < bestD) { bestD = d2; bestMeta = m2; bestId = id2; }

        vec3 m3; float id3;
        vec3 islet2Pos = vec3(canyonX(zC + 16.0) + 4.8, yIsl - 3.5, zC + 16.0);
        float d3 = sdForgedChainCatenary(p, vec3(canyonX(zC + 18.0) + 9.5, 9.5, zC + 18.0), islet2Pos + vec3(0.0, -0.8, 0.0), 1.9, 0.18, 0.26, 0.082, m3, id3);
        if (d3 < bestD) { bestD = d3; bestMeta = m3; bestId = id3; }
    }
}

// Continuous forged metal height field (subtle broad hammer undulations + fine cast grain, NO brickwork!)
float forgedMetalHeight(vec3 p) {
    return fbm(p * 3.6, 3, 2.0, 0.5) * 0.52 + fbm(p * 14.0, 2, 2.1, 0.5) * 0.18;
}

float sdCable(vec3 p, vec3 a, vec3 b, float sag, float rad) {
    vec3 ab = b - a;
    float t = clamp(dot(p - a, ab) / max(dot(ab, ab), 1e-4), 0.0, 1.0);
    vec3 cPos = mix(a, b, t) - vec3(0.0, sag * 4.0 * t * (1.0 - t), 0.0);
    return (length(p - cPos) - rad) * 0.85;
}

// ---- [2] Solid Blocky Fractured Cliff Massif Field (NO stacked paper, NO skyline spikes!) ----
float cliffMassifField(vec3 p, float seed) {
    // Broad solid geological blocks & terraced benches (smooth low-frequency 3D fBm, Lipschitz-safe!)
    float broadBlocks = fbm(vec3(p.x * 0.075, p.y * 0.095, p.z * 0.075) + seed, 3, 2.0, 0.48) * 2.6;
    // Irregular terraced rock shelves (smoothly terraced, NOT high-frequency sine paper!)
    float shelfPhase = p.y * 0.42 + fbm(p.xz * 0.055 + seed, 2) * 1.6;
    float shelves = sin(shelfPhase) * 0.65;
    // Broad diagonal rock fracture planes
    float fractures = fbm(vec3(p.x * 0.14 + p.y * 0.08, p.y * 0.16, p.z * 0.14) + seed * 2.1, 2, 2.0, 0.5) * 0.85;
    return broadBlocks + shelves + fractures;
}

// ---- [3] Multi-Lobe Floating Rock Monolith + Carved Waterfall Lip + Clustered Tapering Vines ----
vec2 sdFloatingIsland(vec3 p, vec3 center, float scale, float seed, bool hasRig) {
    vec3 q = (p - center) / scale;
    float dSphere = (length(q) - 14.5) * scale;
    if (dSphere > 2.5) return vec2(dSphere, MAT_ROCK);

    float core  = sdCappedCone(q, 5.8, 1.7, 6.6);
    float lobe1 = sdCappedCone(q - vec3(-2.5, 0.7, 1.2), 4.6, 1.1, 4.3);
    float lobe2 = sdCappedCone(q - vec3(2.6, 0.4, -1.3), 4.8, 0.9, 4.5);
    float keel  = sdCappedCone(q - vec3(0.4, -4.4, 0.4), 2.6, 0.45, 2.3);
    float base  = smin(smin(core, lobe1, 1.5), smin(lobe2, keel, 1.5), 1.5);

    // Craggy, angular fractured rock displacement on floating monoliths (Images 2 & 3!)
    float tilt = fbm(q.xz * 0.15 + seed, 2) * 1.1;
    float yS = q.y * 1.65 + tilt;
    float islStrata = (sin(yS) + 0.32 * sin(yS * 2.0)) * 0.34;
    float islCrag = ridgedFbm(q.xz * 0.17 + vec2(seed * 3.0, q.y * 0.09), 3) * 1.45
                  + fbm(q * 0.26 + seed, 3, 2.0, 0.5) * 1.15;
    float dRock = (base - (islStrata + islCrag) + 1.05) * 0.46 * scale;

    // Carve a subtle waterfall spillway notch on the front-right rim (+X, near y = 4.2) so water visibly spills over a lip!
    float wfNotch = sdCapsule(q, vec3(3.1, 5.4, -0.5), vec3(6.8, 2.6, -0.5), 1.05) * scale;
    dRock = smax(dRock, -wfNotch, 0.45 * scale);
    vec2 res = vec2(dRock, MAT_ROCK);

    // Lush rounded tropical jungle crown (smooth billowing clusters, ZERO spiky combs!)
    if (q.y > 1.8) {
        float canopy = billowFbm(q.xz * 0.32 + seed * 3.1, 3) * 1.65;
        float dCrown = (sdEllipsoid(q - vec3(0.0, 6.2, 0.0), vec3(7.2, 2.35, 7.0)) - canopy * 0.52) * 0.72 * scale;
        if (dCrown < res.x) res = vec2(dCrown, MAT_FOLIAGE);
    }

    // Multi-tiered suspended industrial under-rigging (Image 1!)
    if (hasRig) {
        vec3 qu = q - vec3(-1.3 * sin(seed * 4.0), -5.0, 0.7 * cos(seed * 4.0));
        float dRigBound = sdBox(qu, vec3(3.0, 3.2, 3.0)) * scale;
        if (dRigBound < res.x + 0.4) {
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

    // Organic Clustered Hanging Root Curtains & Gently Curving Tapering Vines (anchored inside rock!)
    // Replaces thin floating vertical streaks with thick gnarled roots that bend and taper to natural tips!
    if (hasRig && q.y < 0.8 && q.y > -10.0 && length(q.xz) < 5.6) {
        // 5 distinct organic root clusters anchored tightly around the rock belly
        for (int vi = 0; vi < 5; vi++) {
            float fvi = float(vi);
            float ang = fvi * 1.25 + seed * 1.7;
            float rad = 2.6 + 1.8 * hash11(seed * 9.0 + fvi * 7.3);
            vec2 rootXZ = vec2(cos(ang), sin(ang)) * rad;
            float vLen = 3.8 + 3.4 * hash11(seed * 13.0 + fvi * 11.1);
            float yTop = -1.6; // anchored deep inside the rock overhang!
            float tV = clamp((yTop - q.y) / vLen, 0.0, 1.0);
            // Gentle natural gravity/wind bend along the vine length
            vec2 bend = vec2(sin(tV * 3.2 + fvi * 2.1), cos(tV * 2.7 + fvi * 1.4)) * (0.42 * tV * tV);
            vec3 vq = q - vec3(rootXZ.x + bend.x, clamp(q.y, yTop - vLen, yTop), rootXZ.y + bend.y);
            // Thick gnarled root at top (0.14), tapering cleanly to a fine tip (0.025) with leafy nodes!
            float vRad = mix(0.14, 0.022, pow(tV, 0.78)) + 0.022 * sin(tV * 18.0 + fvi) * (1.0 - tV);
            float dVine = (length(vq) - vRad) * 0.80 * scale;
            if (dVine < res.x) res = vec2(dVine, MAT_FOLIAGE);
        }
    }

    return res;
}

// ---- [4] Hero Armored Winch Tower with Human-Scale Maintenance Platform, Exterior Stairs & Lit Doorway ----
vec2 sdHeroWinchTower(vec3 p, vec3 basePos) {
    vec3 q = p - basePos;
    float dBound = sdBox(q - vec3(0.0, 5.4, 0.0), vec3(5.8, 7.4, 5.8));
    if (dBound > 2.5) return vec2(dBound, MAT_STEEL);

    float mainBody = sdRoundBox(q - vec3(0.0, 2.3, 0.0), vec3(2.2, 2.3, 2.1), 0.06);
    float winRecX = sdBox(q - vec3(0.0, 3.25, 0.0), vec3(2.35, 0.85, 1.35));
    float winRecZ = sdBox(q - vec3(0.0, 3.25, 0.0), vec3(1.35, 0.85, 2.35));
    vec2 res = vec2(max(mainBody, -min(winRecX, winRecZ)), MAT_BUILDING);

    float winBack = sdBox(q - vec3(0.0, 3.25, 0.0), vec3(2.04, 0.88, 1.94));
    if (winBack < res.x) res = vec2(winBack, MAT_WINCH_WIN);

    // 3D Full Symmetric X-Braced Industrial Window Mullions
    vec3 qm = q - vec3(0.0, 3.25, 0.0);
    if (abs(qm.y) < 0.92 && abs(qm.x) < 1.42 && abs(abs(qm.z) - 2.06) < 0.18) {
        vec2 g = domRepeat(qm.xy, vec2(0.68, 0.56));
        float hBar = sdBox(vec3(g.x, g.y, abs(qm.z) - 2.07), vec3(0.36, 0.032, 0.04));
        float vBar = sdBox(vec3(g.x, g.y, abs(qm.z) - 2.07), vec3(0.032, 0.30, 0.04));
        vec2 gRot = rot2(0.69) * abs(g);
        float xBar = sdBox(vec3(gRot.x, gRot.y, abs(qm.z) - 2.05), vec3(0.020, 0.44, 0.025));
        float dMull = min(min(hBar, vBar), xBar);
        if (dMull < res.x) res = vec2(dMull, MAT_STEEL);
    }
    if (abs(qm.y) < 0.92 && abs(qm.z) < 1.42 && abs(abs(qm.x) - 2.16) < 0.18) {
        vec2 g = domRepeat(qm.zy, vec2(0.68, 0.56));
        float hBar = sdBox(vec3(abs(qm.x) - 2.17, g.y, g.x), vec3(0.04, 0.032, 0.36));
        float vBar = sdBox(vec3(abs(qm.x) - 2.17, g.y, g.x), vec3(0.04, 0.30, 0.032));
        vec2 gRot = rot2(0.69) * abs(g);
        float xBar = sdBox(vec3(abs(qm.x) - 2.15, gRot.y, gRot.x), vec3(0.025, 0.44, 0.020));
        float dMull = min(min(hBar, vBar), xBar);
        if (dMull < res.x) res = vec2(dMull, MAT_STEEL);
    }

    // Corner buttresses + bolted cleats + upper deck
    vec3 qc = vec3(abs(q.x) - 2.18, q.y - 2.4, abs(q.z) - 2.08);
    float cornerCol = sdBox(qc, vec3(0.26, 2.55, 0.26));
    vec3 qRib = qc;
    qRib.y = domRepeat(qRib.y, 0.36);
    float cleats = max(sdBox(qRib, vec3(0.32, 0.06, 0.32)), abs(q.y - 2.4) - 2.35);
    float upperDeck = sdBox(q - vec3(0.0, 4.78, 0.0), vec3(2.65, 0.24, 2.55));

    // ---- HUMAN-SCALE MAINTENANCE PLATFORM, SERVICE DOORWAY & EXTERIOR STAIRWAY (Instant Scale Cue!) ----
    // Cantilevered steel maintenance balcony wrapping the camera-facing (-Z) & side flanks at y = 4.78
    float catwalk = sdBox(q - vec3(0.0, 4.78, -2.95), vec3(2.95, 0.12, 0.72));
    // Human-scale safety handrail (0.62 units tall vs 4.2-unit gear wheel!)
    float cwRailTop = sdBox(q - vec3(0.0, 5.42, -3.58), vec3(2.95, 0.035, 0.035));
    float cwRailMid = sdBox(q - vec3(0.0, 5.12, -3.58), vec3(2.95, 0.025, 0.025));
    vec3 qPost = q - vec3(0.0, 5.10, -3.58);
    qPost.x = domRepeat(qPost.x, 0.95);
    float cwPosts = max(sdBox(qPost, vec3(0.03, 0.34, 0.03)), abs(q.x) - 2.95);

    // Exterior industrial steel stairway descending along the -Z wall from y = 4.78 down to y = 2.1
    vec3 qStair = q - vec3(1.45, 3.45, -2.75);
    float stairDiag = sdBox(vec3(qStair.x * 0.75 + qStair.y * 0.66, qStair.y * 0.75 - qStair.x * 0.66, qStair.z), vec3(1.95, 0.12, 0.42));
    // Stair handrail parallel to slope
    float stairRail = sdBox(vec3(qStair.x * 0.75 + (qStair.y - 0.58) * 0.66, (qStair.y - 0.58) * 0.75 - qStair.x * 0.66, qStair.z + 0.40), vec3(1.95, 0.03, 0.03));

    // Human-scale recessed steel service doorway on the upper maintenance deck (0.58 wide x 1.15 tall!)
    vec3 qDoor = q - vec3(-1.35, 5.42, -2.25);
    float doorFrame = sdBoxFrame(qDoor, vec3(0.36, 0.62, 0.14), 0.055);
    float doorLeaf  = sdBox(qDoor - vec3(0.0, 0.0, 0.06), vec3(0.30, 0.58, 0.05));
    // Warm overhead bulkhead cage lamp right above the service door!
    float doorLamp  = sdSphere(qDoor - vec3(0.0, 0.78, -0.14), 0.095);

    if (doorLeaf < res.x) res = vec2(doorLeaf, MAT_DOOR);
    if (doorLamp < res.x) res = vec2(doorLamp, MAT_LAMP);

    // Hazard-striped armor cheeks & bumpers
    float lowerHazard = max(sdBox(q - vec3(0.0, 1.35, 0.0), vec3(2.44, 0.72, 2.34)), -sdBox(q - vec3(0.0, 1.35, 0.0), vec3(2.12, 0.85, 2.02)));
    float upperHazard = sdBox(vec3(abs(q.x) - 1.55, q.y - 5.25, abs(q.z) - 1.55), vec3(0.68, 0.42, 0.58));
    float dHazard = min(lowerHazard, upperHazard);
    if (dHazard < res.x) res = vec2(dHazard, MAT_HAZARD);

    // Grooved cable drum + twin 28-tooth cogged spoked winch wheels + bolted rim studs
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
    vec2 bolt = domPolar(wp.xz, 16.0);
    float studs = sdCylinder(vec3(bolt.x - 1.92, wp.y, bolt.y), 0.28, 0.055);
    float dWheels = min(min(outerRim, innerRim), min(min(hub, spokes), min(cogs, studs)));

    // Flanged manifold pipes
    float pipe1 = sdCylinder(q - vec3(-2.65, 3.8, 1.05), 3.8, 0.34);
    float pipe2 = sdCylinder(q - vec3(-2.65, 3.2, -0.35), 3.2, 0.24);
    float elbow1 = sdCapsule(q, vec3(-2.65, 5.4, 1.05), vec3(-1.35, 5.4, 1.05), 0.32);
    vec3 qFlange = q - vec3(-2.65, 0.0, 1.05);
    qFlange.y = domRepeat(qFlange.y, 1.4);
    float flanges = max(sdCylinder(qFlange, 0.08, 0.44), abs(q.y - 3.8) - 3.6);

    float dIron = min(min(cornerCol, cleats), min(upperDeck, min(drumBase, min(axle, dWheels))));
    dIron = min(dIron, min(min(pipe1, pipe2), min(elbow1, flanges)));
    dIron = min(dIron, min(min(catwalk, min(cwRailTop, min(cwRailMid, cwPosts))), min(min(stairDiag, stairRail), doorFrame)));
    if (dIron < res.x) res = vec2(dIron, MAT_STEEL);

    return res;
}

// ---- X-Braced Industrial Skybridge with Streetlamps, Hazard Plates & Hanging Cables ----
vec2 sdHeroSkybridge(vec3 p, float bridgeZ, float bridgeY, float halfSpan) {
    float cx = p.x - canyonX(bridgeZ);
    vec3 q = vec3(cx, p.y - bridgeY, p.z - bridgeZ);

    float dBound = sdBox(q, vec3(halfSpan + 1.0, 3.6, 2.6));
    if (dBound > 2.4) return vec2(dBound, MAT_STEEL);

    float deck = sdBox(q, vec3(halfSpan, 0.20, 1.24));
    vec3 qt = q - vec3(0.0, -0.72, 0.0);
    qt.x = domRepeat(qt.x, 2.0);
    float truss = sdBoxFrame(qt, vec3(1.0, 0.52, 1.14), 0.08);
    float diagStrut = sdCapsule(vec3(abs(qt.x), qt.y, abs(qt.z) - 1.14), vec3(0.0, -0.48, 0.0), vec3(0.95, 0.48, 0.0), 0.055);

    vec3 qr = q - vec3(0.0, 0.62, 0.0);
    qr.z = abs(qr.z) - 1.16;
    float topRail = sdBox(qr - vec3(0.0, 0.36, 0.0), vec3(halfSpan, 0.042, 0.042));
    float midRail = sdBox(qr - vec3(0.0, 0.06, 0.0), vec3(halfSpan, 0.030, 0.030));
    vec3 qp = qr;
    qp.x = domRepeat(qp.x, 1.45);
    float posts = sdBox(qp, vec3(0.040, 0.42, 0.040));

    vec3 ql = q - vec3(0.0, 1.42, 0.0);
    ql.x = domRepeat(ql.x, 4.8);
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

// ---- Coarse Occluder Field for Volumetric God Rays ----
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

// ---- Master Scene SDF ----
vec2 map(vec3 p) {
    float cx = p.x - canyonX(p.z);

    // 1. SOLID BLOCKY FRACTURED CANYON CLIFFS (ZERO stacked paper, ZERO skyline comb spikes!)
    float floorNoise = fbm(p.xz * 0.07, 2) * 1.1;
    vec2 res = vec2(p.y + 3.4 - floorNoise, MAT_ROCK);

    float wallProfile = 10.6 + 1.8 * sin(p.z * 0.075 + 0.5) + 0.36 * max(p.y - 6.0, 0.0);
    float absCx = abs(cx);
    float dWallBase = wallProfile - absCx;

    if (dWallBase < 8.5) {
        // Smooth envelope to zero at dWallBase=8.5 so there is ZERO bounding discontinuity / comb fringe!
        float env = smoothstep(8.5, 4.0, dWallBase);
        float massif = cliffMassifField(vec3(p.x, p.y, p.z), sign(cx) * 3.0) * env;
        float dWall = (dWallBase + massif - 0.85 * env) * 0.58;
        if (dWall < res.x) res = vec2(dWall, MAT_ROCK);

        // Rounded billowing tropical jungle canopy on cliff benches (NO voronoi comb spikes!)
        if (p.y > 5.2) {
            float ledgeMask = smoothstep(5.2, 11.0, p.y) * env;
            float canopy = billowFbm(vec2(p.z * 0.22 + sign(cx) * 3.0, p.y * 0.24), 3) * 2.25;
            float dFol = (dWallBase - 1.35 * ledgeMask + massif * 0.35 - canopy * ledgeMask) * 0.62;
            if (dFol < res.x) res = vec2(dFol, MAT_FOLIAGE);
        }
    }

    // 2. MONUMENTAL VARIED INDUSTRIAL MEGACITY (4 distinct archetypes — NOT miniature houses!)
    if (p.y < 20.0 && absCx < 16.0) {
        vec2 cellId = domRepeatId(vec2(cx, p.z), vec2(CITY_PARCEL));
        vec2 localXZ = vec2(cx, p.z) - cellId * CITY_PARCEL;

        for (int dz = -1; dz <= 1; dz++) {
            vec2 cid = cellId + vec2(0.0, float(dz));
            float laneDist = abs(cid.x * CITY_PARCEL);
            if (laneDist < 3.6 || laneDist > 14.5) continue;

            float hSeed = hash12(cid + vec2(17.0, 31.0));
            float rSeed = hash12(cid * 5.7 + vec2(3.0, 11.0));
            int archType = int(floor(hash12(cid * 11.3 + vec2(5.0, 9.0)) * 4.0));
            vec4 bp = buildingProfile(cid, vec2(4.8, 12.6), vec2(1.45, 2.25));
            float terraceY = -3.2 + smoothstep(5.0, 11.8, laneDist) * 5.6;
            float bH = bp.x * (0.68 + 0.56 * hSeed);
            vec3 q = vec3(cx - cid.x * CITY_PARCEL, p.y - terraceY, p.z - cid.y * CITY_PARCEL);

            float dBld = 1e5;
            float dSteel = 1e5;
            float dRoof = 1e5;

            if (archType == 0) {
                // Archetype 0: Tall Brutalist Refinery Tower (stepped monolith + flat machinery crown)
                float towerH = bH * 1.25;
                dBld = sdRoundBox(q - vec3(0.0, towerH * 0.5, 0.0), vec3(bp.y * 0.92, towerH * 0.5, bp.z * 0.92) - 0.04, 0.04);
                float setback = sdBox(q - vec3(0.2, towerH + 1.2, -0.15), vec3(bp.y * 0.58, 1.2, bp.z * 0.62));
                dBld = min(dBld, setback);
                // Rooftop machinery box & steel parapet
                dSteel = sdBox(q - vec3(-0.3, towerH + 2.6, 0.2), vec3(bp.y * 0.35, 0.45, bp.z * 0.38));
                // External structural catwalk belts
                vec3 qBelt = q; qBelt.y = domRepeat(qBelt.y, 2.4);
                dSteel = min(dSteel, max(sdBox(qBelt, vec3(bp.y * 0.92 + 0.16, 0.09, bp.z * 0.92 + 0.16)), abs(q.y - towerH * 0.5) - towerH * 0.48));
            } else if (archType == 1) {
                // Archetype 1: Wide Flat-Roofed Turbine Hall with Rooftop Ducts & Skylight Monitor
                float hallH = bH * 0.78;
                dBld = sdRoundBox(q - vec3(0.0, hallH * 0.5, 0.0), vec3(bp.y * 1.06, hallH * 0.5, bp.z * 1.04) - 0.04, 0.04);
                float monitor = sdBox(q - vec3(0.0, hallH + 0.55, 0.0), vec3(bp.y * 0.48, 0.55, bp.z * 0.86));
                dRoof = min(sdBox(q - vec3(0.0, hallH + 0.08, 0.0), vec3(bp.y * 1.10, 0.10, bp.z * 1.08)), monitor);
                // Rooftop exhaust ducts
                dSteel = sdCylinder(vec3(q.y - hallH - 0.6, q.x, q.z - 0.5), bp.y * 0.85, 0.24);
            } else if (archType == 2) {
                // Archetype 2: Pitched Galvanized Corrugated Foundry
                dBld = sdRoundBox(q - vec3(0.0, bH * 0.5, 0.0), vec3(bp.y, bH * 0.5, bp.z) - 0.04, 0.04);
                vec3 qr = q - vec3(0.0, bH + 0.30, 0.0);
                float roofSlope = max(abs(qr.x) * 0.44 + qr.y - 0.58, -qr.y - 0.18);
                dRoof = max(roofSlope, max(abs(qr.x) - bp.y * 1.08, abs(qr.z) - bp.z * 1.08));
                dRoof = min(dRoof, sdBox(qr - vec3(0.0, 0.62, 0.0), vec3(0.15, 0.12, bp.z * 1.07)));
            } else {
                // Archetype 3: Cylindrical Industrial Storage Silo Complex + Pipe Bridge
                float siloH = bH * 0.92;
                float s1 = sdCylinder(q - vec3(-0.65, siloH * 0.5, -0.55), siloH * 0.5, 0.95);
                float s2 = sdCylinder(q - vec3(0.75, siloH * 0.45, 0.65), siloH * 0.45, 0.88);
                float podium = sdBox(q - vec3(0.0, 1.4, 0.0), vec3(bp.y, 1.4, bp.z));
                dBld = podium;
                dSteel = min(s1, s2);
                // Silo structural bands
                vec3 qBand = q - vec3(-0.65, 0.0, -0.55); qBand.y = domRepeat(qBand.y, 1.8);
                dSteel = min(dSteel, max(sdCylinder(qBand, 0.08, 1.02), abs(q.y - siloH * 0.5) - siloH * 0.48));
            }

            // Common vertical corner H-columns on box buildings
            if (archType < 3) {
                vec3 qCol = vec3(abs(q.x) - bp.y - 0.04, q.y - bH * 0.5, domRepeat(q.z, 1.45));
                float vRibs = max(sdBox(qCol, vec3(0.08, bH * 0.5, 0.075)), abs(q.z) - bp.z - 0.08);
                dSteel = min(dSteel, vRibs);
            }

            // Detailed Tapered Banded Industrial Smokestack on ~38% of parcels (always anchored deep into building mass!)
            if (hSeed > 0.60) {
                float stackH = 3.2 + 3.2 * hash12(cid * 3.7);
                vec3 qs = q - vec3(bp.y * 0.44, bH * 0.72 + stackH * 0.62, bp.z * 0.34);
                // Tapered frustum chimney
                float stack = sdCappedCone(qs, stackH, 0.42, 0.26);
                // Multiple structural steel reinforcement rings + flanged crown!
                vec3 qRing = qs; qRing.y = domRepeat(qRing.y, 1.35);
                float rings = max(sdCylinder(qRing, 0.08, 0.40), abs(qs.y) - stackH + 0.3);
                float crown = sdCylinder(qs - vec3(0.0, stackH - 0.18, 0.0), 0.16, 0.42);
                dSteel = min(dSteel, min(stack, min(rings, crown)));
            }

            // Silhouetted rooftop lattice crane jib on ~18% of tall parcels
            if (rSeed > 0.80 && hSeed > 0.48) {
                vec3 qc = q - vec3(0.0, bH + 2.2, 0.0);
                float mast = sdBox(qc, vec3(0.13, 2.0, 0.13));
                float jibDir = (cid.x > 0.0) ? -1.0 : 1.0;
                float boom = sdCapsule(qc, vec3(0.0, 1.8, 0.0), vec3(jibDir * 2.3, 2.8, 0.3), 0.085);
                float stay = sdCapsule(qc, vec3(0.0, 2.35, 0.0), vec3(jibDir * 1.9, 2.65, 0.25), 0.032);
                dSteel = min(dSteel, min(mast, min(boom, stay)));
            }

            if (dBld < res.x) res = vec2(dBld, MAT_BUILDING);
            if (dSteel < res.x) res = vec2(dSteel, MAT_STEEL);
            if (dRoof < res.x) res = vec2(dRoof, MAT_ROOF);
        }
        res.x = min(res.x, max(1.45 * CITY_PARCEL - abs(localXZ.y), 0.05));
    }

    // 3. FLOATING MONOLITHS, HERO WINCH TOWERS (WITH STAIRS/DOOR) & CONTINUOUS FORGED ANCHOR CHAINS
    float iz0 = domRepeatId(p.z, ISLAND_PERIOD);
    for (int k = -1; k <= 1; k++) {
        float iz = iz0 + float(k);
        float zC = iz * ISLAND_PERIOD;
        if (abs(p.z - zC) > ISLAND_PERIOD * 0.95) continue;

        float xOff = (hash11(iz * 19.3 + 5.0) - 0.5) * 3.8 - 2.5;
        float yIsl = 25.5 + 2.4 * hash11(iz * 31.7 + 2.0);
        vec3 islCenter = vec3(canyonX(zC) + xOff, yIsl, zC);

        vec2 isl = sdFloatingIsland(p, islCenter, 1.0, iz + 11.0, true);
        if (isl.x < res.x) res = isl;

        vec3 islet2Pos = vec3(canyonX(zC + 16.0) + 4.8, yIsl - 3.5, zC + 16.0);
        vec2 isl2 = sdFloatingIsland(p, islet2Pos, 0.42, iz * 3.7 + 5.0, false);
        if (isl2.x < res.x) res = isl2;

        float towerSide = (mod(abs(iz), 2.0) < 0.5) ? -1.0 : 1.0;
        vec3 towerPos = vec3(canyonX(zC - 7.0) + towerSide * 4.5, -1.8, zC - 7.0);
        vec2 tower = sdHeroWinchTower(p, towerPos);
        if (tower.x < res.x) res = tower;

        vec3 tmpM; float tmpId;
        float dChain1 = sdForgedChainCatenary(p, towerPos + vec3(0.0, 6.8, 0.0), islCenter + vec3(towerSide * 0.4, -2.2, -0.6), 1.30, 0.34, 0.48, 0.148, tmpM, tmpId);
        if (dChain1 < res.x) res = vec2(dChain1, MAT_CHAIN);

        float dChain2 = sdForgedChainCatenary(p, vec3(canyonX(zC + 11.0) - towerSide * 11.2, 4.8, zC + 11.0), islCenter + vec3(-towerSide * 0.6, -2.0, 0.6), 2.4, 0.28, 0.40, 0.125, tmpM, tmpId);
        if (dChain2 < res.x) res = vec2(dChain2, MAT_CHAIN);

        float dChain3 = sdForgedChainCatenary(p, vec3(canyonX(zC + 18.0) + 9.5, 9.5, zC + 18.0), islet2Pos + vec3(0.0, -0.8, 0.0), 1.9, 0.18, 0.26, 0.082, tmpM, tmpId);
        if (dChain3 < res.x) res = vec2(dChain3, MAT_CHAIN);
    }

    // 4. MULTI-LEVEL X-BRACED CANYON SKYBRIDGES
    float bz0 = domRepeatId(p.z, BRIDGE_PERIOD);
    float bZ = bz0 * BRIDGE_PERIOD + 12.0;
    if (abs(p.z - bZ) < 5.0) {
        float bY1 = 3.2 + 1.2 * hash11(bz0 * 7.1);
        vec2 br1 = sdHeroSkybridge(p, bZ, bY1, 11.8);
        if (br1.x < res.x) res = br1;

        vec2 br2 = sdHeroSkybridge(p, bZ + 5.6, bY1 + 5.5, 12.8);
        if (br2.x < res.x) res = br2;
    }

    return res;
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
    float planetRadius = 22.0;
    vec2 ph = iSphere(vec3(0.0), rd, planetCenter, planetRadius);
    if (ph.x > 0.0) {
        vec3 pHit = rd * ph.x;
        vec3 pn = normalize(pHit - planetCenter);
        vec3 pAxis = pn;
        pAxis.xy *= rot2(-0.56);
        pAxis.yz *= rot2(0.22);

        float lon = atan(pAxis.z, pAxis.x);
        vec2 qWarp, rWarp;
        float swirl = warpedFbm(vec2(pAxis.y * 10.0, lon * 2.0), 0.18, 4, qWarp, rWarp);
        float fineTurb = fbm(vec2(pAxis.y * 36.0 + swirl * 2.2, lon * 7.0), 4);

        float lat = pAxis.y * 32.0 + swirl * 1.45;
        float b1 = 0.5 + 0.5 * sin(lat);
        float b2 = 0.5 + 0.5 * sin(lat * 2.1 + 1.4 + fineTurb * 0.7);
        float b3 = 0.5 + 0.5 * cos(lat * 4.7 - 0.6 + swirl * 0.8);
        float b4 = 0.5 + 0.5 * sin(lat * 9.5 + fineTurb * 1.2);

        vec3 slateBelt  = srgbToLinear(vec3(0.36, 0.50, 0.66));
        vec3 silverBand = srgbToLinear(vec3(0.72, 0.82, 0.91));
        vec3 iceCream   = srgbToLinear(vec3(0.94, 0.97, 1.00));

        vec3 pCol = mix(slateBelt, iceCream, smoothstep(0.18, 0.82, b1));
        pCol = mix(pCol, silverBand, b2 * 0.45);
        pCol = mix(pCol, iceCream, smoothstep(0.55, 0.92, b3) * 0.30);
        pCol = mix(pCol, slateBelt, b4 * 0.15 + fineTurb * 0.06);

        float pNoL = smoothstep(-0.26, 0.84, dot(pn, SUN_DIR));
        float limb = pow(1.0 - max(dot(pn, -rd), 0.0), 2.3);
        vec3 skyHorizon = srgbToLinear(vec3(0.64, 0.77, 0.88));
        vec3 planetLit = pCol * (0.42 + 1.15 * pNoL) + skyHorizon * limb * 0.55;

        float edgeAA = smoothstep(0.0, 0.035, max(dot(pn, -rd), 0.0));
        // Clear, unmistakable contrast against the daylight sky (never washed into pale gray!)
        sky = mix(sky, mix(sky, planetLit, 0.80), edgeAA);
    }
    return sky;
}

// ---- [3] Coherent Waterfalls Spilling Over Carved Island Lip -> Ribbons -> Droplets & Billowing Mist ----
vec3 evalWaterfalls(vec3 ro, vec3 rd, float maxT) {
    vec3 accum = vec3(0.0);
    float iz0 = domRepeatId(ro.z + rd.z * min(maxT, 55.0), ISLAND_PERIOD);
    for (int k = -1; k <= 1; k++) {
        float iz = iz0 + float(k);
        float zC = iz * ISLAND_PERIOD;
        float xOff = (hash11(iz * 19.3 + 5.0) - 0.5) * 3.8 - 2.5;
        float yIsl = 25.5 + 2.4 * hash11(iz * 31.7 + 2.0);
        // Anchored right at the carved spillway notch lip (+4.2 X, +3.6 Y on island)
        vec3 lipPos = vec3(canyonX(zC) + xOff + 4.2, yIsl + 3.4, zC - 0.5);

        if (abs(rd.z) < 0.04) continue;
        float t = (lipPos.z - ro.z) / rd.z;
        if (t < 2.0 || t > maxT + 1.5) continue;

        vec3 hp = ro + rd * t;
        float drop = lipPos.y - hp.y; // 0 at lip, positive going downward!
        if (drop < -0.5 || drop > 23.0) continue;

        // Parabolic spill trajectory curving slightly outward from the lip as water falls!
        float outwardDrift = 0.65 * sqrt(max(drop, 0.0));
        float dx = (hp.x - lipPos.x) - outwardDrift;
        float spread = 0.72 + drop * 0.085;
        if (abs(dx) > spread * 2.4) continue;

        // Stage 1 (drop 0..3): Bright coherent white water sheet spilling over the lip!
        float lipSheet = exp(-pow(dx / 0.85, 2.0)) * smoothstep(-0.3, 0.6, drop) * smoothstep(5.5, 1.5, drop);
        float sheetTex = 0.65 + 0.35 * fbm(vec2(dx * 5.0, drop * 1.1 - iTime * 4.2 + iz * 3.0), 3);

        // Stage 2 (drop 1..16): Gathering into layered foaming ribbons & falling plumes!
        float ribbons = 0.0;
        for (int s = 0; s < 3; s++) {
            float sx = (float(s) - 1.0) * (0.48 + drop * 0.028);
            float rw = 0.22 + drop * 0.018;
            float w = exp(-pow((dx - sx) / rw, 2.0));
            float n1 = fbm(vec2((dx - sx) * 6.5, drop * 0.62 - iTime * 3.8 + float(s) * 4.0 + iz), 3);
            float n2 = fbm(vec2((dx - sx) * 14.0, drop * 1.5 - iTime * 5.6), 2);
            ribbons += w * smoothstep(-0.12, 0.52, n1 + n2 * 0.35);
        }
        float ribbonEnv = smoothstep(0.4, 2.5, drop) * smoothstep(20.0, 9.5, drop);

        // Stage 3 (drop 7..23): Breaking into droplets & billowing sunlit mist clouds!
        float mistNoise = 0.55 + 0.45 * billowFbm(vec2(dx * 0.75, drop * 0.35 - iTime * 0.9 + iz * 2.0), 3);
        float mistPlume = exp(-pow(dx / (spread * 1.15), 2.0)) * mistNoise * smoothstep(6.0, 13.0, drop) * smoothstep(23.0, 14.5, drop);

        float depthClip = smoothstep(maxT + 1.2, maxT - 0.5, t);
        float density = (lipSheet * sheetTex * 0.95 + ribbons * ribbonEnv * 0.65 + mistPlume * 0.52) * depthClip;
        vec3 wfCol = mix(srgbToLinear(vec3(0.72, 0.85, 0.95)), vec3(1.95, 1.98, 2.02), saturate(lipSheet + 0.55));
        accum += wfCol * density * 0.62 * exp(-t * 0.011);
    }
    return accum;
}

// ---- Volumetric Crepuscular God Rays (Balanced, Non-Muddy!) ----
vec3 evalGodRays(vec3 ro, vec3 rd, float maxT, vec2 fragCoord) {
    int steps = (QUALITY == 1) ? 16 : 26;
    float marchDist = min(maxT, 65.0);
    float dt = marchDist / float(steps);
    float jitter = interleavedGradientNoise(floor(fragCoord), iFrame);

    float mu = dot(rd, SUN_DIR);
    float phase = phaseHG(mu, 0.74) * 2.6 * PI;
    vec3 accum = vec3(0.0);

    for (int i = ZERO; i < steps; i++) {
        float t = (float(i) + jitter) * dt;
        vec3 p = ro + rd * t;

        float hDens = exp(-max(p.y + 3.0, 0.0) * 0.072) * 0.78 + 0.22;
        float smoke = 0.80 + 0.32 * fbm(vec2(p.x * 0.09, p.y * 0.11 - iTime * 0.25) + p.z * 0.05, 2);

        float lit = 1.0;
        for (int s = 1; s <= 4; s++) {
            float st = float(s) * 4.4;
            float dOcc = mapCoarse(p + SUN_DIR * st);
            lit *= smoothstep(-0.4, 1.6, dOcc);
        }
        float shaft = lit * lit;
        vec3 shaftCol = mix(vec3(0.54, 0.70, 0.88), vec3(2.05, 1.68, 1.18), saturate(0.45 + 0.55 * pow(max(mu, 0.0), 1.8)));
        accum += shaftCol * (shaft * hDens * smoke * phase) * dt * 0.0056;
    }
    return accum;
}

// ---- Camera Rig: Endless Flythrough + Hero Winch-to-Island View ----
void getCamera(float t, out vec3 ro, out vec3 ta, out float roll) {
    roll = 0.0;
#if CAMERA_PRESET == 1
    float z0 = 19.5;
    ro = vec3(canyonX(z0) + 1.4, 5.5, z0);
    ta = vec3(canyonX(z0 + 19.0) - 0.1, 14.5, z0 + 21.0);
    roll = -0.03;
#elif CAMERA_PRESET == 2
    float z0 = 26.5;
    ro = vec3(canyonX(z0) - 1.2, 7.8, z0);
    ta = vec3(canyonX(z0 + 16.0) + 0.8, 16.5, z0 + 19.0);
    roll = 0.04;
#elif CAMERA_PRESET == 3
    float z0 = 31.0;
    ro = vec3(canyonX(z0) - 3.6, 5.9, z0);
    ta = vec3(canyonX(z0 + 16.0) + 1.2, 15.6, z0 + 18.0);
    roll = -0.03;
#elif CAMERA_PRESET == 4
    // HERO ANCHOR VIEW: Eye follows the loaded forged chain continuously from the clearly visible geared winch,
    // maintenance platform, exterior stairs & lit service doorway all the way up to its floating island attachment!
    // Winch tower for iz=1 sits at zC-7 = 33.0, x = canyonX(33) + 4.5, y = -1.8..8.8; island at z=40, y=26
    float z0 = 20.5;
    ro = vec3(canyonX(z0) - 0.8, 5.2, z0);
    ta = vec3(canyonX(35.0) + 1.8, 12.2, 36.5);
    roll = -0.02;
#else
    // Endless procedural flythrough gliding infinitely along +Z through the canyon megacity!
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

    float maxDist = 140.0;
    vec3 hit = raymarch(ro, rd, 0.08, maxDist, 0.85);

#if DEBUG_MODE == 4
    return debugHeat(hit.z / float(RAYMARCH_MAX_STEPS));
#endif

    float hitT = (hit.x > 0.0) ? hit.x : maxDist;
    vec3 col = skyFull;

    if (hit.x > 0.0) {
        vec3 p = ro + rd * hit.x;
        vec3 nGeom = calcNormal(p, max(0.0014, hit.x * 0.00040));
        float matId = hit.y;
        float fp = 2.0 * hit.x / (iResolution.y * focal);
        fp /= max(abs(dot(nGeom, rd)), 0.18);

        float ao = calcAO(p, nGeom, 0.42);
        // Keep shadow-side detail readable in dark foreground machinery (never crushed to pure black!)
        float softAO = mix(0.24, 1.0, ao);

        vec3 n = nGeom;
        vec3 albedo = vec3(0.15);
        float rough = 0.7;
        float metal = 0.0;
        vec3 emission = vec3(0.0);

        float bumpFade = 1.0 - smoothstep(18.0, 75.0, hit.x);
        float rust3d = fbm(p * 0.95, 3, 2.0, 0.52);
        float drip3d = fbm(vec3(p.x * 2.5, p.y * 0.40, p.z * 2.5), 3, 2.0, 0.5);
        float rust = smoothstep(0.04, 0.62, rust3d * 0.65 + drip3d * 0.45);

        if (matId < 1.5) {
            // [1] SOLID FRACTURED CLIFF ROCK: broad angular rock grain, selective subtle strata ONLY on steep walls!
            float steepMask = smoothstep(0.35, 0.78, 1.0 - abs(nGeom.y));
            if (bumpFade > 0.01) {
                float e = 0.045;
                float h0 = fbm(p * 1.15, 3, 2.0, 0.50) * 0.55 + sin(p.y * 2.8 + fbm(p.xz * 0.22, 2) * 1.2) * 0.14 * steepMask;
                float hx = fbm((p + vec3(e, 0.0, 0.0)) * 1.15, 3, 2.0, 0.50) * 0.55 + sin(p.y * 2.8 + fbm((p.xz + vec2(e, 0.0)) * 0.22, 2) * 1.2) * 0.14 * steepMask;
                float hy = fbm((p + vec3(0.0, e, 0.0)) * 1.15, 3, 2.0, 0.50) * 0.55 + sin((p.y + e) * 2.8 + fbm(p.xz * 0.22, 2) * 1.2) * 0.14 * steepMask;
                float hz = fbm((p + vec3(0.0, 0.0, e)) * 1.15, 3, 2.0, 0.50) * 0.55 + sin(p.y * 2.8 + fbm((p.xz + vec2(0.0, e)) * 0.22, 2) * 1.2) * 0.14 * steepMask;
                vec3 g = vec3(hx - h0, hy - h0, hz - h0) / e;
                g -= nGeom * dot(g, nGeom);
                n = normalize(nGeom - g * 0.085 * bumpFade);
            }
            float broadTone = fbm(p * 0.22, 3, 2.0, 0.5);
            float fineStrata = (0.5 + 0.5 * sin(p.y * 2.8 + fbm(p.xz * 0.2, 2) * 1.4)) * steepMask;
            vec3 darkBasalt = srgbToLinear(vec3(0.085, 0.088, 0.092));
            vec3 warmLimestone = srgbToLinear(vec3(0.34, 0.31, 0.26));
            vec3 coolSlate = srgbToLinear(vec3(0.20, 0.22, 0.23));
            albedo = mix(darkBasalt, warmLimestone, smoothstep(-0.3, 0.55, broadTone * 0.7 + fineStrata * 0.35));
            albedo = mix(albedo, coolSlate, smoothstep(0.1, 0.7, fbm(p * 0.45, 2, 2.0, 0.5)) * 0.38);
            float moss = smoothstep(0.32, 0.72, n.y) * smoothstep(2.0, 10.0, p.y);
            albedo = mix(albedo, srgbToLinear(vec3(0.075, 0.21, 0.055)), moss * 0.90);
            rough = mix(0.88, 0.72, moss);
        } else if (matId < 2.5) {
            // LUSH TROPICAL JUNGLE CANOPY & ORGANIC VINES
            if (bumpFade > 0.01) {
                float e = 0.05;
                float h0 = billowFbm(p.xz * 2.2 + p.y * 1.8, 3) * 0.7 + fbm(p * 4.5, 2, 2.0, 0.5) * 0.3;
                float hx = billowFbm((p.xz + vec2(e, 0.0)) * 2.2 + p.y * 1.8, 3) * 0.7 + fbm((p + vec3(e, 0.0, 0.0)) * 4.5, 2, 2.0, 0.5) * 0.3;
                float hy = billowFbm(p.xz * 2.2 + (p.y + e) * 1.8, 3) * 0.7 + fbm((p + vec3(0.0, e, 0.0)) * 4.5, 2, 2.0, 0.5) * 0.3;
                float hz = billowFbm((p.xz + vec2(0.0, e)) * 2.2 + p.y * 1.8, 3) * 0.7 + fbm((p + vec3(0.0, 0.0, e)) * 4.5, 2, 2.0, 0.5) * 0.3;
                vec3 g = vec3(hx - h0, hy - h0, hz - h0) / e;
                g -= nGeom * dot(g, nGeom);
                n = normalize(nGeom - g * 0.24 * bumpFade);
            }
            float lv = fbm(p * 1.2, 3, 2.0, 0.5);
            albedo = mix(srgbToLinear(vec3(0.028, 0.082, 0.026)), srgbToLinear(vec3(0.16, 0.31, 0.075)), saturate(0.45 + lv * 0.70 + n.y * 0.25));
            rough = 0.76;
        } else if (matId < 3.5) {
            // [2] CONTINUOUS FORGED-METAL ANCHOR CHAIN (Broad curvature highlights, contact wear, recess oxidation!)
            vec3 meta; float lid;
            getClosestChainMeta(p, meta, lid);
            if (bumpFade > 0.01 && hit.x < 36.0) {
                float e = 0.010;
                float h0 = forgedMetalHeight(p);
                float hx = forgedMetalHeight(p + vec3(e, 0.0, 0.0));
                float hy = forgedMetalHeight(p + vec3(0.0, e, 0.0));
                float hz = forgedMetalHeight(p + vec3(0.0, 0.0, e));
                vec3 g = vec3(hx - h0, hy - h0, hz - h0) / e;
                g -= nGeom * dot(g, nGeom);
                n = normalize(nGeom - g * 0.013 * (1.0 - smoothstep(10.0, 36.0, hit.x)));
            }
            float patNoise = saturate(0.5 + 0.5 * fbm(p * 1.9 + lid * 1.7, 3, 2.0, 0.52));
            float oxideMask = smoothstep(0.68, 0.20, ao) * (0.55 + 0.45 * patNoise);
            float wearMask  = saturate(meta.x * 1.25 + meta.y * patNoise * 0.42);

            vec3 darkOxide   = srgbToLinear(vec3(0.045, 0.032, 0.025));
            vec3 forgedIron  = srgbToLinear(vec3(0.16, 0.115, 0.088));
            vec3 warmBronze  = srgbToLinear(vec3(0.52, 0.30, 0.16));
            vec3 brightSteel = srgbToLinear(vec3(0.84, 0.68, 0.52));

            albedo = mix(forgedIron, warmBronze, patNoise * 0.70);
            albedo = mix(albedo, darkOxide, oxideMask * 0.82);
            albedo = mix(albedo, brightSteel, wearMask * 0.72);
            metal = mix(0.92, 0.28, oxideMask);
            metal = mix(metal, 0.98, wearMask);
            rough = mix(0.28 + 0.14 * (1.0 - patNoise), 0.78, oxideMask);
            rough = mix(rough, 0.13, wearMask);
        } else if (matId < 4.5) {
            // CAST IRON & OILED STEEL (readable detail in shadow!)
            if (bumpFade > 0.01 && hit.x < 30.0) {
                float e = 0.016;
                float h0 = fbm(p * 5.5, 2, 2.0, 0.5);
                float hx = fbm((p + vec3(e, 0.0, 0.0)) * 5.5, 2, 2.0, 0.5);
                float hy = fbm((p + vec3(0.0, e, 0.0)) * 5.5, 2, 2.0, 0.5);
                float hz = fbm((p + vec3(0.0, 0.0, e)) * 5.5, 2, 2.0, 0.5);
                vec3 g = vec3(hx - h0, hy - h0, hz - h0) / e;
                g -= nGeom * dot(g, nGeom);
                n = normalize(nGeom - g * 0.011 * (1.0 - smoothstep(10.0, 30.0, hit.x)));
            }
            albedo = mix(srgbToLinear(vec3(0.085, 0.090, 0.102)), srgbToLinear(vec3(0.42, 0.15, 0.052)), rust * 0.48);
            metal = mix(0.84, 0.26, rust);
            rough = mix(0.28, 0.74, rust);
        } else if (matId < 5.5) {
            // [4] VARIED INDUSTRIAL MEGACITY WALLS + MULTI-TEMPERATURE WINDOW LIGHTING
            vec2 uvp = abs(nGeom.x) > abs(nGeom.z) ? p.zy : p.xy;
            float panel = filteredGrid(uvp * 1.15, vec2(fp * 1.2), 16.0);
            float bldTint = hash12(floor(vec2(p.x, p.z) / CITY_PARCEL));
            vec3 baseWall = mix(srgbToLinear(vec3(0.065, 0.068, 0.078)), srgbToLinear(vec3(0.11, 0.095, 0.085)), bldTint);
            albedo = mix(baseWall, srgbToLinear(vec3(0.44, 0.16, 0.054)), rust * 0.62);
            albedo *= (1.0 - panel * 0.48);
            metal = mix(0.68, 0.20, rust);
            rough = mix(0.36, 0.78, rust);

            if (abs(nGeom.y) < 0.42 && p.y < 14.5 && p.y > -2.8) {
                vec2 winGrid = uvp / vec2(0.84, 1.15);
                float winMask = facadeWindowMask(winGrid, vec2(0.44, 0.48), vec2(fp * 1.5, fp * 1.1));
                float mullion = filteredGrid(winGrid * 3.0, vec2(fp * 4.0), 7.5);
                float paneMask = winMask * (1.0 - mullion * 0.85);
                vec2 wId = floor(winGrid + 0.5);
                vec2 wLocal = fract(winGrid + 0.5) - 0.5;
                float floorRand = hash12(vec2(wId.y, floor(p.z / CITY_PARCEL)));
                float litSeed = hash13(vec3(wId, floor(p.z / CITY_PARCEL)));
                // Floor-clustered occupancy (some whole floors dark, some brightly active!)
                float threshold = mix(0.82, 0.52, step(0.45, floorRand));
                float isLit = step(threshold, litSeed);
                float keep = 1.0 - smoothstep(0.35, 1.3, fp);
                isLit = mix(0.20, isLit, keep);

                // Varied window lighting: cool pale-cyan workshops, warm sodium halls, blazing orange furnaces!
                float typeRand = hash12(wId * 7.3 + floorRand * 19.0);
                vec3 winCol;
                float intensity;
                if (typeRand < 0.26) {
                    // Cool pale-cyan / daylight fluorescent workshop
                    winCol = srgbToLinear(vec3(0.58, 0.82, 0.96));
                    intensity = 1.6 + 1.4 * hash12(wId * 13.1);
                } else if (typeRand < 0.78) {
                    // Warm sodium/tungsten industrial room
                    winCol = blackbody(2600.0 + 700.0 * typeRand);
                    intensity = 1.8 + 2.2 * hash12(wId * 13.1);
                } else {
                    // Blazing molten-orange foundry slit
                    winCol = blackbody(1950.0);
                    intensity = 3.8 + 3.2 * hash12(wId * 13.1);
                }
                float coreGrad = 1.0 - saturate(length(wLocal * vec2(1.4, 1.8) + vec2(0.0, 0.12)));
                emission = winCol * paneMask * isLit * intensity * (0.5 + 0.7 * coreGrad);
                float sillHalo = smoothstep(0.34, 0.20, max(abs(wLocal.x), abs(wLocal.y))) * (1.0 - winMask) * isLit;
                emission += winCol * sillHalo * 0.28;
                albedo = mix(albedo, vec3(0.012, 0.014, 0.018), paneMask * (1.0 - isLit));
            }
        } else if (matId < 6.5) {
            // WEATHERED HAZARD STRIPES
            vec2 uvh = abs(nGeom.x) > abs(nGeom.z) ? p.zy : p.xy;
            float stripe = filteredStripes((uvh.x + uvh.y) * 2.0, fp * 2.4);
            float chip = smoothstep(0.08, 0.68, fbm(p * 2.8, 3, 2.0, 0.55));
            float grime = smoothstep(-0.1, 0.55, drip3d);
            albedo = mix(srgbToLinear(vec3(0.028, 0.028, 0.034)), srgbToLinear(vec3(0.62, 0.18, 0.035)), stripe);
            albedo = mix(albedo, srgbToLinear(vec3(0.055, 0.040, 0.030)), saturate(chip * 0.48 + grime * 0.30));
            metal = mix(0.20, 0.76, chip);
            rough = mix(0.44, 0.78, chip);
        } else if (matId < 7.5) {
            // GALVANIZED CORRUGATED ROOFS
            float roofFade = 1.0 - smoothstep(12.0, 44.0, hit.x);
            n = normalize(nGeom - vec3(0.0, 0.0, cos(p.z * 24.0) * 0.42 * roofFade));
            float rib = 0.5 + 0.5 * sin(p.z * 24.0);
            albedo = mix(srgbToLinear(vec3(0.56, 0.55, 0.53)), srgbToLinear(vec3(0.46, 0.18, 0.07)), rust * 0.42) * (0.78 + 0.22 * rib);
            metal = mix(0.92, 0.30, rust);
            rough = mix(0.16, 0.50, rust);
        } else if (matId < 8.5) {
            // STREETLAMPS & DOORWAY BULKHEAD LAMPS
            albedo = vec3(1.0, 0.84, 0.52);
            emission = blackbody(2850.0) * 18.0;
            rough = 0.15;
        } else if (matId < 9.5) {
            // WINCH HOUSE X-BRACED WINDOWS
            albedo = srgbToLinear(vec3(0.14, 0.12, 0.10));
            float glow = 0.5 + 0.5 * fbm(p.xy * 2.5 + p.z, 2);
            emission = blackbody(2550.0) * (1.2 + 2.0 * glow);
            rough = 0.18;
            metal = 0.1;
        } else {
            // [4] MAT_DOOR: Human-scale industrial steel service doorway (muted slate-teal painted steel)
            albedo = srgbToLinear(vec3(0.14, 0.19, 0.21));
            metal = 0.55;
            rough = 0.48;
        }

#if DEBUG_MODE == 1
        return debugDistance(map(p).x);
#elif DEBUG_MODE == 2
        return debugNormal(n);
#elif DEBUG_MODE == 3
        return debugIdColor(matId);
#endif

        float sh = softShadow(p + nGeom * 0.045, SUN_DIR, 0.08, 46.0, 11.0);

        vec3 direct;
        if (matId > 1.5 && matId < 2.5) {
            float wd = wrapDiffuse(n, SUN_DIR, 0.45);
            float backLit = pow(saturate(dot(rd, SUN_DIR)), 3.0) * 0.82;
            direct = albedo * (wd + backLit * srgbToLinear(vec3(0.50, 0.82, 0.16))) * SUN_COL * sh;
        } else {
            direct = shadePBR(n, -rd, SUN_DIR, albedo, rough, metal) * SUN_COL * sh;
        }

        // [5] BALANCED SHADOW FILL: rich sky bounce + warm local city/work-light fill so foreground
        //     machinery (winch gears, stairs, doorway, pipes) keeps crisp detail even in shadow!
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

        // [5] TWO-TIER TRANSLUCENT ATMOSPHERIC PERSPECTIVE:
        // Keeps distant islands, chains & waterfalls richly separated in depth instead of flat pale gray!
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
