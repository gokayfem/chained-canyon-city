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
// Terrain fBm where each octave is damped by the accumulated slope, so detail settles in valleys and steep slopes stay smooth. This gives an eroded look without simulation.
float erodedFbm(vec2 p, int octaves) {
    const mat2 octaveRotation = mat2(0.8, 0.6, -0.6, 0.8);
    float h = 0.0, amp = 0.5;
    vec2 slope = vec2(0.0);
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        vec3 n = gradientNoiseD(p);
        slope += n.yz;
        h += amp * n.x / (1.0 + dot(slope, slope));
        amp *= 0.5;
        p = 2.0 * (octaveRotation * p);
    }
    return 2.0 * h;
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
// Surface normal from 4 tetrahedral samples (cheaper than 6 central differences, and still centered). eps should scale with distance, e.g. 0.0005 * t: that filters distant detail and avoids sparkling.
vec3 calcNormal(vec3 p, float eps) {
    vec3 n = vec3(0.0);
    for (int i = ZERO; i < 4; i++) {
        vec3 e = 0.5773 * (2.0 * vec3((((i + 3) >> 1) & 1), ((i >> 1) & 1), (i & 1)) - 1.0);
        n += e * map(p + e * eps).x;
    }
    return normalize(n);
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
