// NoFear — © 2026 Three Rocks Studios. All rights reserved.
// Native Metal Shading Language port of all 8 Ghostty NoFear eye shaders
// (`nofearPreviewFragment`) plus the live Brushed Titanium Tahoe Dock icon
// renderer (`nofearDockFragment`).

#include <metal_stdlib>
using namespace metal;

// MARK: - Uniform Structs (16-byte aligned, matching Swift SIMD layout verbatim)

struct NoFearPreviewUniforms {
    float2 resolution;          // offset 0
    float  time;                // offset 8
    float  timeCursorChange;    // offset 12
    float4 currentCursor;       // offset 16  (.xy = -X/+Y corner, .zw = w, h)
    float4 previousCursor;      // offset 32
    float4 backgroundColor;     // offset 48  (.rgb = sRGB bg)
    float4 foregroundColor;     // offset 64  (.rgb = sRGB fg)
    float4 irisColor;           // offset 80  (.rgb = custom iris sRGB, .a > 0.5 = enabled)
    float4 browColor;           // offset 96  (.rgb = custom brow sRGB, .a > 0.5 = enabled)
    float4 terminalCaretRect;   // offset 112 (.xy = top-left px, .zw = w, h of simulated caret)
    int    styleIndex;          // offset 128 (0..7)
    float  browIntensity;       // offset 132 (0.4..1.6, default 1.0)
    float  eyeScale;            // offset 136 (0.65..1.45, default 1.0)
    float  eyeOpacity;          // offset 140 (0.25..1.50, default 1.0)
    int    blinkEnabled;        // offset 144 (0 = off, 1 = normal, 2 = rare)
    float  caretBlinkPhase;     // offset 148 (0..1 visibility of simulated block caret)
    float  directGazeWeight;    // offset 152 (unused / reserved)
    int    asciiPupilStyle;     // offset 156 (0=none, 1=star, 2=dot, 3=block) -> total 160 bytes
};

struct NoFearDockUniforms {
    float2 resolution;          // offset 0
    float2 gaze;                // offset 8
    float2 headGaze;            // offset 16
    float  blinkL;              // offset 24
    float  blinkR;              // offset 28
    float  breath;              // offset 32
    float  directContact;       // offset 36
    float2 _pad0;               // offset 40 -> total 48 bytes
};

struct NoFearVertexOut {
    float4 position [[position]];
    float2 uv;
};

vertex NoFearVertexOut nofear_vertex(uint vertexID [[vertex_id]]) {
    constexpr float2 positions[3] = {
        float2(-1.0f, -1.0f),
        float2( 3.0f, -1.0f),
        float2(-1.0f,  3.0f)
    };
    NoFearVertexOut out;
    float2 pos = positions[vertexID];
    out.position = float4(pos, 0.0f, 1.0f);
    out.uv = float2(pos.x * 0.5f + 0.5f, 0.5f - pos.y * 0.5f);
    return out;
}

// MARK: - Shared Math & Safe GLSL Equivalents

inline float sstep(float edge0, float edge1, float x) {
    float t = clamp((x - edge0) / (edge1 - edge0), 0.0f, 1.0f);
    return t * t * (3.0f - 2.0f * t);
}

inline float glsl_mod(float x, float y) {
    return x - y * floor(x / y);
}

inline float2 caretCenter(float4 rect) {
    return rect.xy + 0.5f * float2(rect.z, -rect.w);
}

inline bool hasCaret(float4 rect) {
    return (rect.z > 0.0f) && (rect.w > 0.0f);
}

inline float3 toLinear(float3 srgb) {
    float3 lo = srgb / 12.92f;
    float3 hi = pow(max((srgb + 0.055f) / 1.055f, float3(0.0f)), float3(2.4f));
    return mix(lo, hi, step(float3(0.04045f), srgb));
}

inline float nearbyInk(
    texture2d<float> channel0,
    sampler s,
    float2 resolution,
    float2 pixel,
    float3 background
) {
    float2 uv = clamp(pixel, float2(0.5f), resolution - 0.5f) / resolution;
    float4 source = channel0.sample(s, uv, level(0.0f));
    return smoothstep(0.025f, 0.16f, distance(source.rgb, background * source.a));
}

inline float3 blendBackground(
    texture2d<float> channel0,
    sampler s,
    constant NoFearPreviewUniforms &u,
    float4 terminal,
    float2 pixel,
    float3 tint,
    float opacity,
    float lightTheme
) {
    // Protect simulated terminal block caret from being overwritten by eyes.
    if (u.terminalCaretRect.z > 0.0f && u.terminalCaretRect.w > 0.0f) {
        float2 cMin = u.terminalCaretRect.xy;
        float2 cMax = cMin + u.terminalCaretRect.zw;
        if (pixel.x >= cMin.x && pixel.x <= cMax.x && pixel.y >= cMin.y && pixel.y <= cMax.y) {
            return terminal.rgb;
        }
    }

    float3 bgSRGB = u.backgroundColor.rgb;
    float3 sampleRGB = terminal.rgb / max(terminal.a, 0.001f);
    float nativeError = distance(sampleRGB, bgSRGB);
    float linearError = distance(sampleRGB, toLinear(bgSRGB));
    bool linear = (linearError + 0.002f) < nativeError;
    float error = linear ? linearError : nativeError;
    float mask = 1.0f - smoothstep(0.001f, 0.025f, error);

    // 8-neighbor glyph protection halo (4-cardinal on dark, 8-neighbor on light).
    float3 background = linear ? toLinear(bgSRGB) : bgSRGB;
    float r = mix(1.6f, 1.9f, lightTheme);
    float2 gap = float2(r, 0.0f);
    float cardInk = max(
        max(nearbyInk(channel0, s, u.resolution, pixel + gap, background),
            nearbyInk(channel0, s, u.resolution, pixel - gap, background)),
        max(nearbyInk(channel0, s, u.resolution, pixel + gap.yx, background),
            nearbyInk(channel0, s, u.resolution, pixel - gap.yx, background))
    );
    float d = 0.70710678f * r;
    float2 diagA = float2(d, d);
    float2 diagB = float2(d, -d);
    float diagInk = max(
        max(nearbyInk(channel0, s, u.resolution, pixel + diagA, background),
            nearbyInk(channel0, s, u.resolution, pixel - diagA, background)),
        max(nearbyInk(channel0, s, u.resolution, pixel + diagB, background),
            nearbyInk(channel0, s, u.resolution, pixel - diagB, background))
    );
    float ink = max(cardInk, diagInk * lightTheme);
    mask *= 1.0f - mix(0.84f, 0.90f, lightTheme) * ink;

    float3 paint = linear ? toLinear(tint) : tint;
    return mix(terminal.rgb, paint * terminal.a, clamp(opacity, 0.0f, 1.0f) * mask);
}

inline float hash11(float p) {
    p = fract(p * 0.1031f);
    p *= p + 33.33f;
    p *= p + p;
    return fract(p);
}

inline float quintic(float u) {
    u = clamp(u, 0.0f, 1.0f);
    return u * u * u * (u * (u * 6.0f - 15.0f) + 10.0f);
}

inline float saccade(float age, float jumpNorm) {
    float dur = mix(0.095f, 0.215f, smoothstep(0.02f, 0.65f, jumpNorm));
    float u = clamp(age / dur, 0.0f, 1.0f);
    float warped = pow(max(u, 1e-5f), 0.82f);
    float base = quintic(warped);
    float tau = max(0.0f, (age - dur * 0.58f) / max(dur, 0.08f));
    float overAmp = 0.022f * smoothstep(0.14f, 0.52f, jumpNorm);
    float over = overAmp * tau * tau * exp(2.0f - 2.6f * tau) * sin(2.5f * tau);
    return clamp(base + over, 0.0f, 1.035f);
}

inline float headFollow(float age, float jumpNorm) {
    float dur = mix(0.25f, 0.52f, smoothstep(0.02f, 0.65f, jumpNorm));
    float u = clamp(age / dur, 0.0f, 1.0f);
    return quintic(pow(max(u, 1e-5f), 0.88f));
}

inline float2 microDrift(float t) {
    float dx = 0.011f * sin(0.73f * t + 0.4f)
             + 0.006f * sin(1.91f * t + 2.1f)
             + 0.0025f * cos(4.13f * t);
    float dy = 0.008f * cos(0.61f * t + 1.2f)
             + 0.0045f * sin(1.57f * t + 3.7f)
             + 0.0020f * sin(3.67f * t);
    return float2(dx, dy);
}

inline float singleBlink(float dt, float durScale) {
    float dur = 0.265f * durScale;
    if (dt <= 0.0f || dt >= dur) return 0.0f;
    float u = dt / dur;
    float down = quintic(u / 0.30f);
    float up = 1.0f - quintic((u - 0.43f) / 0.57f);
    return clamp(min(down, up), 0.0f, 1.0f);
}

inline float computeBlink(float t, float eyeLag) {
    float tt = t - eyeLag;
    float period = 4.35f;
    float cyc = floor(tt / period);
    float b = 0.0f;
    for (int i = -1; i <= 0; i++) {
        float c = cyc + float(i);
        float start = c * period + 0.85f + 2.45f * hash11(c * 31.7f + 2.9f);
        float slowRoll = hash11(c * 23.9f + 5.1f);
        float durScale = slowRoll > 0.78f ? 1.32f : mix(0.92f, 1.08f, slowRoll);
        float depth = slowRoll > 0.86f ? 0.94f : 1.0f;
        b = max(b, depth * singleBlink(tt - start, durScale));
        if (hash11(c * 13.1f + 7.4f) > 0.74f) {
            b = max(b, 0.92f * singleBlink(tt - (start + 0.29f * durScale), 0.88f));
        }
    }
    return b;
}

inline float computeRareBlink(float t, float eyeLag) {
    float tt = t - eyeLag;
    float period = 13.5f;
    float cyc = floor(tt / period);
    float b = 0.0f;
    for (int i = -1; i <= 0; i++) {
        float c = cyc + float(i);
        float start = c * period + 3.2f + 7.2f * hash11(c * 31.7f + 2.9f);
        float slowRoll = hash11(c * 23.9f + 5.1f);
        float durScale = slowRoll > 0.78f ? 1.24f : mix(0.94f, 1.08f, slowRoll);
        b = max(b, singleBlink(tt - start, durScale));
    }
    return b;
}

inline float idleEdge(float k, float seed) {
    if (k <= 0.5f) return 0.0f;
    float j = hash11(k * 19.37f + seed * 7.13f) - 0.5f;
    return k * 2.65f + j * 1.60f;
}

inline float2 idlePose(float slot, float seed, thread float &directLook) {
    if (slot < 0.5f) {
        directLook = 1.0f;
        return float2(0.0f, 0.0f);
    }
    float roll = hash11(slot * 17.3f + seed * 11.7f + 4.1f);
    float mod3 = glsl_mod(slot, 3.0f);
    if (mod3 < 0.5f || roll < 0.24f) {
        directLook = 1.0f;
        float2 tiny = float2(hash11(slot * 9.7f + seed) - 0.5f,
                             hash11(slot * 13.3f + seed) - 0.5f) * 0.05f;
        return tiny;
    }
    directLook = 0.0f;
    float baseAng = hash11(seed * 7.1f + 1.3f) * 6.2831853f + slot * 2.3999632f;
    float jitter = (hash11(slot * 29.7f + seed * 5.3f) - 0.5f) * 0.95f;
    float ang = baseAng + jitter;
    float radRoll = hash11(slot * 41.1f + seed * 3.7f);
    float rad = radRoll < 0.62f ? mix(0.24f, 0.48f, radRoll / 0.62f)
                                : mix(0.50f, 0.72f, (radRoll - 0.62f) / 0.38f);
    return float2(cos(ang), sin(ang) * 0.58f) * rad;
}

inline void computeIdleGaze(
    float idleAge,
    float seed,
    thread float2 &eyeGaze,
    thread float2 &headGaze,
    thread float &directLook
) {
    float k = floor(idleAge / 2.65f);
    if (idleAge < idleEdge(k, seed)) k -= 1.0f;
    else if (idleAge >= idleEdge(k + 1.0f, seed)) k += 1.0f;
    k = max(k, 0.0f);

    float t0 = idleEdge(k, seed);
    float localT = max(0.0f, idleAge - t0);

    float dPrev = 1.0f;
    float dCurr = 1.0f;
    float2 pPrev = k < 0.5f ? float2(0.0f) : idlePose(k - 1.0f, seed, dPrev);
    if (k < 0.5f) dPrev = 1.0f;
    float2 pCurr = idlePose(k, seed, dCurr);

    float dist = length(pCurr - pPrev);
    float ke = saccade(localT, max(dist * 0.75f, 0.12f));
    float kh = headFollow(localT, max(dist * 0.75f, 0.12f));

    directLook = mix(dPrev, dCurr, quintic(localT / 0.28f));
    eyeGaze  = mix(pPrev, pCurr, ke);
    headGaze = mix(pPrev, pCurr, kh);
}

inline float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0f) / k;
    return min(a, b) - h * h * k * 0.25f;
}

inline float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

inline float2 rotCCW(float2 v, float a) {
    float c = cos(a), s = sin(a);
    return float2(c * v.x - s * v.y, s * v.x + c * v.y);
}

inline float2 udBezierT(float2 pos, float2 A, float2 B, float2 C) {
    float2 a = B - A;
    float2 b = A - 2.0f * B + C;
    float2 c = a * 2.0f;
    float2 d = A - pos;

    float bb = dot(b, b);
    if (bb < 1e-6f) {
        float2 ac = C - A;
        float t = clamp(dot(pos - A, ac) / max(dot(ac, ac), 1e-6f), 0.0f, 1.0f);
        return float2(length(pos - mix(A, C, t)), t);
    }

    float kk = 1.0f / bb;
    float kx = kk * dot(a, b);
    float ky = kk * (2.0f * dot(a, a) + dot(d, b)) / 3.0f;
    float kz = kk * dot(d, a);

    float p = ky - kx * kx;
    float p3 = p * p * p;
    float q = kx * (2.0f * kx * kx - 3.0f * ky) + kz;
    float h = q * q + 4.0f * p3;

    float resD = 1e6f;
    float resT = 0.0f;

    if (h >= 0.0f) {
        h = sqrt(h);
        float2 x = (float2(h, -h) - q) * 0.5f;
        float2 uv = sign(x) * pow(max(abs(x), float2(1e-20f)), float2(1.0f / 3.0f));
        float t = clamp(uv.x + uv.y - kx, 0.0f, 1.0f);
        float2 qv = d + (c + b * t) * t;
        resD = dot(qv, qv);
        resT = t;
    } else {
        float z = sqrt(max(-p, 1e-12f));
        float v = acos(clamp(q / min(p * z * 2.0f, -1e-12f), -1.0f, 1.0f)) / 3.0f;
        float m = cos(v);
        float n = sin(v) * 1.732050808f;
        float3 tv = clamp(float3(m + m, -n - m, n - m) * z - kx, 0.0f, 1.0f);

        float2 q0 = d + (c + b * tv.x) * tv.x;
        float d0 = dot(q0, q0);
        resD = d0; resT = tv.x;

        float2 q1 = d + (c + b * tv.y) * tv.y;
        float d1 = dot(q1, q1);
        if (d1 < resD) { resD = d1; resT = tv.y; }

        float2 q2 = d + (c + b * tv.z) * tv.z;
        float d2 = dot(q2, q2);
        if (d2 < resD) { resD = d2; resT = tv.z; }
    }
    return float2(sqrt(max(resD, 0.0f)), resT);
}

inline float bezierYAtX(float x, float2 A, float2 B, float2 C) {
    float xc = clamp(x, A.x, C.x);
    float a = A.x - 2.0f * B.x + C.x;
    float b = 2.0f * (B.x - A.x);
    float c = A.x - xc;
    float t;
    if (abs(a) < 1e-5f) {
        t = clamp(-c / max(b, 1e-5f), 0.0f, 1.0f);
    } else {
        float disc = max(0.0f, b * b - 4.0f * a * c);
        t = clamp((-b + sqrt(disc)) / (2.0f * a), 0.0f, 1.0f);
    }
    float om = 1.0f - t;
    return om * om * A.y + 2.0f * om * t * B.y + t * t * C.y;
}

inline float evalMonoBezierY(float x, float2 A, float2 B, float2 C) {
    float xc = clamp(x, A.x, C.x);
    float a = A.x - 2.0f * B.x + C.x;
    float b = B.x - A.x;
    float c = A.x - xc;
    float disc = max(0.0f, b * b - a * c);
    float t = clamp((xc - A.x) / max(b + sqrt(disc), 1e-6f), 0.0f, 1.0f);
    float u = 1.0f - t;
    return u * u * A.y + 2.0f * u * t * B.y + t * t * C.y;
}

inline float sdMonoRibbon(
    float2 p,
    float2 T0, float2 TU1, float2 TM, float2 TU2, float2 T2,
    float2 BL1, float2 BM, float2 BL2
) {
    float dTop = min(udBezierT(p, T0, TU1, TM).x, udBezierT(p, TM, TU2, T2).x);
    float dBot = min(udBezierT(p, T0, BL1, BM).x, udBezierT(p, BM, BL2, T2).x);
    float d = min(dTop, dBot);

    if (p.x > T0.x && p.x < T2.x) {
        float yTop = (p.x < TM.x) ? evalMonoBezierY(p.x, T0, TU1, TM)
                                  : evalMonoBezierY(p.x, TM, TU2, T2);
        float yBot = (p.x < BM.x) ? evalMonoBezierY(p.x, T0, BL1, BM)
                                  : evalMonoBezierY(p.x, BM, BL2, T2);
        if (p.y < yTop && p.y > yBot) d = -d;
    }
    return d;
}

// MARK: - Live Customization Color Derivation (Identical to ShaderGenerator.swift)

struct CustomIrisPalette {
    float3 dark;
    float3 mid;
    float3 glow;
    float3 limbal;
};

inline CustomIrisPalette deriveCustomIrisPalette(float3 baseIn, float3 bg, float lightTheme) {
    float3 base = clamp(baseIn, float3(0.0f), float3(1.0f));
    float3 safeBase = max(base, float3(1e-4f));

    // Rich 3-stop perceptual iris: deep upper arch, saturated mid, luminous lower crescent.
    float3 dDark   = clamp(mix(base * base * 0.34f, base * 0.42f, 0.45f) + float3(0.015f), 0.0f, 0.85f);
    float3 dMid    = clamp(base * 0.80f + float3(0.025f), 0.0f, 0.96f);
    float3 dGlow   = clamp(pow(safeBase, float3(0.75f)) * 1.12f + float3(0.055f), 0.0f, 1.0f);
    float3 dLimbal = clamp(base * 0.18f + float3(0.015f), 0.0f, 0.32f);

    float3 lDark   = mix(clamp(dDark * 1.45f + float3(0.06f), 0.0f, 0.92f), bg, 0.20f);
    float3 lMid    = mix(clamp(dMid  * 1.16f + float3(0.04f), 0.0f, 0.96f), bg, 0.16f);
    float3 lGlow   = mix(clamp(dGlow * 1.06f + float3(0.03f), 0.0f, 1.00f), bg, 0.12f);
    float3 lLimbal = mix(clamp(dLimbal * 1.70f + float3(0.05f), 0.0f, 0.65f), bg, 0.26f);

    CustomIrisPalette pal;
    pal.dark   = mix(dDark,   lDark,   lightTheme);
    pal.mid    = mix(dMid,    lMid,    lightTheme);
    pal.glow   = mix(dGlow,   lGlow,   lightTheme);
    pal.limbal = mix(dLimbal, lLimbal, lightTheme);
    return pal;
}

inline void applyShadedBrowCustomization(
    constant NoFearPreviewUniforms &u,
    float lightTheme,
    thread float3 &browDark,
    thread float3 &browHi,
    thread float3 &inkCol
) {
    float3 bg = u.backgroundColor.rgb;
    if (u.browColor.a > 0.5f) {
        float3 bc = clamp(u.browColor.rgb, float3(0.0f), float3(1.0f));
        float3 cDarkD = mix(bg, bc * 0.72f, 0.82f);
        float3 cHiD   = mix(bg, clamp(bc * 1.25f + float3(0.08f), 0.0f, 1.0f), 0.86f);
        float3 cDarkL = mix(bg, bc * 0.82f, 0.56f);
        float3 cHiL   = mix(bg, clamp(bc * 1.15f + float3(0.06f), 0.0f, 1.0f), 0.44f);
        browDark = mix(cDarkD, cDarkL, lightTheme);
        browHi   = mix(cHiD,   cHiL,   lightTheme);
        float3 harmDark  = mix(inkCol, bc * 0.26f, 0.35f);
        float3 harmLight = mix(inkCol, mix(bg, bc * 0.60f, 0.55f), 0.45f);
        inkCol = mix(harmDark, harmLight, lightTheme);
    }

    float t = clamp(u.browIntensity, 0.4f, 1.6f);
    if (abs(t - 1.0f) > 0.001f) {
        float factor = (t < 1.0f)
            ? mix(0.35f, 1.0f, (t - 0.4f) / 0.6f)
            : (1.0f + 0.65f * (t - 1.0f) / 0.6f);
        browDark = clamp(mix(bg, browDark, factor), 0.0f, 1.0f);
        browHi   = clamp(mix(bg, browHi,   (t < 1.0f) ? factor : (1.0f + 0.55f * (t - 1.0f) / 0.6f)), 0.0f, 1.0f);
    }
}

inline void applyObsidianInkCustomization(
    constant NoFearPreviewUniforms &u,
    float lightTheme,
    thread float3 &inkCore,
    thread float3 &inkSheen,
    thread float3 &inkRim
) {
    float3 bg = u.backgroundColor.rgb;
    if (u.browColor.a > 0.5f) {
        float3 bc = clamp(u.browColor.rgb, float3(0.0f), float3(1.0f));
        float3 cCoreD  = bc;
        float3 cSheenD = clamp(mix(bc, float3(1.0f), 0.22f) + float3(0.04f), 0.0f, 1.0f);
        float3 cRimD   = clamp(mix(bc, float3(1.0f), 0.30f) + float3(0.05f), 0.0f, 1.0f);

        float3 cCoreL  = mix(bg, bc, 0.62f);
        float3 cSheenL = mix(bg, mix(bc, float3(1.0f), 0.28f), 0.42f);
        float3 cRimL   = mix(bg, bc, 0.48f);

        inkCore  = mix(cCoreD,  cCoreL,  lightTheme);
        inkSheen = mix(cSheenD, cSheenL, lightTheme);
        inkRim   = mix(cRimD,   cRimL,   lightTheme);
    }

    float t = clamp(u.browIntensity, 0.4f, 1.6f);
    if (abs(t - 1.0f) > 0.001f) {
        if (t < 1.0f) {
            float k = mix(0.34f, 1.0f, (t - 0.4f) / 0.6f);
            inkCore  = mix(bg, inkCore,  k);
            inkSheen = mix(bg, inkSheen, k);
            inkRim   = mix(bg, inkRim,   k);
        } else {
            float b = (t - 1.0f) / 0.6f;
            float contrast = 1.0f + 0.78f * b;
            inkCore  = clamp(mix(bg, inkCore,  contrast), 0.0f, 1.0f);
            inkSheen = clamp(mix(bg, inkSheen, 1.0f + 0.55f * b), 0.0f, 1.0f);
            inkRim   = clamp(mix(bg, inkRim,   1.0f + 0.65f * b), 0.0f, 1.0f);
        }
    }
}

// MARK: - Style 0, 1, 2 Geometry: Classic Cowsay 3/4 Scowl (also reused by Dock icon)

inline float sdCowsayLeftSocket(float2 p, float lidOpenBoost, thread float &upperY, thread float &lowerY) {
    float2 c = float2(-1.33f, -0.15f);
    float2 q = rotCCW(p - c, 0.21f);
    float2 r = float2(0.62f, 0.55f);
    float oval = (length(q / r) - 1.0f) * 0.53f;

    float u = clamp((p.x - (-1.96f)) / 1.28f, 0.0f, 1.0f);
    upperY = mix(0.36f, -0.14f, u) + 0.06f * sin(3.14159265f * u) + lidOpenBoost;
    lowerY = mix(-0.42f, -0.50f, u) - 0.25f * sin(3.14159265f * u);

    float topClip = (p.y - upperY) * 0.90f;
    return smax(oval, topClip, 0.09f);
}

inline float sdCowsayRightSocket(float2 p, float lidOpenBoost, thread float &upperY, thread float &lowerY) {
    float2 c = float2(1.10f, -0.02f);
    float2 q = rotCCW(p - c, -0.30f);
    float uq = clamp(q.x / 1.36f, -1.0f, 1.0f);
    q.y -= 0.06f * uq;
    float2 r = float2(1.36f, 0.66f * (1.0f - 0.05f * uq));
    float oval = (length(q / r) - 1.0f) * 0.59f;

    float u = clamp((p.x - (-0.24f)) / 2.68f, 0.0f, 1.0f);
    upperY = mix(-0.14f, 0.59f, u) + 0.04f * sin(3.14159265f * u) + lidOpenBoost;
    lowerY = mix(-0.44f, 0.25f, u) - 0.51f * sin(3.14159265f * pow(max(u, 1e-4f), 0.85f));

    float topClip = (p.y - upperY) * 0.92f;
    return smax(oval, topClip, 0.08f);
}

inline float sdCowsayLeftBrow(float2 p, float lift, float furrow, float tilt) {
    float2 A = float2(-2.40f,  0.54f + lift * 0.65f - tilt * 0.03f);
    float2 B = float2(-1.66f,  0.74f + lift - furrow * 0.35f);
    float2 C = float2(-0.70f, -0.06f + lift * 0.30f - furrow + tilt * 0.02f);
    float2 dt = udBezierT(p, A, B, C);
    float t = dt.y;
    float rad = 0.048f + 0.146f * sin(3.14159265f * pow(max(t, 1e-4f), 0.74f));
    float d34 = (t - 0.34f) / 0.21f;
    rad += 0.048f * exp(-(d34 * d34));
    return dt.x - rad;
}

inline float sdCowsayRightBrow(float2 p, float lift, float furrow, float tilt) {
    float2 A = float2(-0.30f, -0.14f + lift * 0.25f - furrow - tilt * 0.02f);
    float2 B = float2( 0.96f,  0.54f + lift * 0.75f - furrow * 0.30f);
    float2 C = float2( 2.34f,  0.79f + lift + tilt * 0.04f);
    float2 dt = udBezierT(p, A, B, C);
    float t = dt.y;
    float rad = mix(0.050f, 0.232f, smoothstep(0.0f, 0.76f, t));
    float d76 = (t - 0.76f) / 0.20f;
    rad += 0.072f * exp(-(d76 * d76));
    rad *= 1.0f - 0.28f * smoothstep(0.86f, 1.0f, t);
    return dt.x - rad;
}

inline float sdUnderCrease(float2 p, float2 A, float2 B, float2 C, float maxRad) {
    float2 dt = udBezierT(p, A, B, C);
    float rad = maxRad * sin(3.14159265f * dt.y);
    return dt.x - rad;
}

// Shared gaze + blink computation used by all 7 preview styles.
struct OculomotorState {
    float2 gaze;
    float2 headGaze;
    float  startle;
    float  directContact;
    float  breath;
    float  blinkL;
    float  blinkR;
    float  blinkAvg;
};

inline OculomotorState computeOculomotor(
    constant NoFearPreviewUniforms &u,
    float2 middle,
    float scale,
    float2 bridgePx,
    float2 binocScale,
    float2 headScale
) {
    OculomotorState s;
    bool currValid = hasCaret(u.currentCursor);
    bool prevValid = hasCaret(u.previousCursor);
    float2 currPx = currValid ? caretCenter(u.currentCursor) : middle;
    float2 prevPx = prevValid ? caretCenter(u.previousCursor) : currPx;

    float age = max(0.0f, u.time - u.timeCursorChange);
    float jumpNorm = length(currPx - prevPx) / max(min(u.resolution.x, u.resolution.y), 1.0f);
    float moveEye  = saccade(age, jumpNorm);
    float moveHead = headFollow(age, jumpNorm);
    float2 animEyePx  = mix(prevPx, currPx, moveEye);
    float2 animHeadPx = mix(prevPx, currPx, moveHead);

    float2 dBinoc = float2(animEyePx.x - bridgePx.x, bridgePx.y - animEyePx.y) / (scale * binocScale);
    float2 binocGaze = currValid ? (dBinoc * rsqrt(1.0f + dot(dBinoc, dBinoc) * 0.85f)) : float2(0.0f);

    float2 dHead = float2(animHeadPx.x - bridgePx.x, bridgePx.y - animHeadPx.y) / (scale * headScale);
    float2 headTarget = currValid ? (dHead * rsqrt(1.0f + dot(dHead, dHead) * 0.85f)) : float2(0.0f);

    float idleStart = 3.1f;
    float idleAge = max(0.0f, age - idleStart);
    float idleSeed = floor(u.timeCursorChange * 5.0f + 1.0f);
    float idleDirect = 0.0f;
    float2 idleEye = float2(0.0f);
    float2 idleHead = float2(0.0f);
    computeIdleGaze(currValid ? idleAge : u.time, idleSeed, idleEye, idleHead, idleDirect);
    float idleBlendEye  = currValid ? quintic((age - idleStart) / 0.62f) : 1.0f;
    float idleBlendHead = currValid ? quintic((age - (idleStart + 0.12f)) / 0.82f) : 1.0f;

    float2 drift = microDrift(u.time) * mix(0.45f, 1.0f, smoothstep(0.15f, 1.2f, age));

    s.gaze     = mix(binocGaze, idleEye, idleBlendEye) + drift;
    s.headGaze = mix(headTarget, idleHead, idleBlendHead) + drift * 0.35f;

    s.startle = smoothstep(0.24f, 0.62f, jumpNorm) * sin(9.5f * min(age, 0.33f)) * exp(-4.8f * age);
    s.directContact = idleBlendEye * idleDirect;
    s.breath = sin(1.38f * u.time);

    if (u.blinkEnabled == 2) {
        s.blinkL = computeRareBlink(u.time, 0.0f);
        s.blinkR = computeRareBlink(u.time, 0.011f);
    } else if (u.blinkEnabled != 0) {
        float bL = computeBlink(u.time, 0.0f);
        float bR = computeBlink(u.time, 0.011f);
        float jumpBlinkChance = step(0.62f, hash11(floor(u.timeCursorChange * 11.3f) * 17.1f + 3.7f));
        float jumpBlink = jumpBlinkChance * smoothstep(0.62f, 0.95f, jumpNorm) * 0.72f * singleBlink(age, 0.85f);
        s.blinkL = max(bL, jumpBlink);
        s.blinkR = max(bR, jumpBlink);
    } else {
        s.blinkL = 0.0f;
        s.blinkR = 0.0f;
    }
    s.blinkAvg = 0.5f * (s.blinkL + s.blinkR);
    return s;
}

// MARK: - Style 0, 1, 2 Renderer: Cowsay Red (0), Cowsay Teal (1), Cowsay Obsidian Ink (2)

inline void evalCowsayFamily(
    constant NoFearPreviewUniforms &u,
    float2 fragCoord,
    int variant, // 0 = red, 1 = teal, 2 = obsidian ink
    thread float3 &sceneOut,
    thread float &opacityOut,
    thread float &lightThemeOut
) {
    float2 middle = 0.5f * u.resolution;
    float scale = min(0.125f * u.resolution.x, 0.34f * u.resolution.y) * clamp(u.eyeScale, 0.65f, 1.45f);
    float aa = 1.15f / scale;

    float2 pRaw = float2(fragCoord.x - middle.x, middle.y - fragCoord.y) / scale;
    pRaw.x += 0.06f;

    float2 leftCenterLocal  = float2(-1.32f, -0.22f);
    float2 rightCenterLocal = float2( 1.08f, -0.09f);
    float2 bridgeLocal      = float2(-0.32f, -0.15f);
    float2 bridgePx = middle + float2((bridgeLocal.x - 0.06f) * scale, -bridgeLocal.y * scale);

    OculomotorState om = computeOculomotor(u, middle, scale, bridgePx, float2(1.45f, 1.05f), float2(1.55f, 1.15f));

    float2 faceShift = om.headGaze * float2(0.052f, 0.032f) + float2(0.0f, 0.008f * om.breath);
    float2 p = pRaw - faceShift;
    float2 pBrow = pRaw - faceShift * 1.38f;

    float lidOpenBoost = 0.070f * max(0.0f, om.gaze.y) + 0.050f * om.startle;
    float browLift   = 0.105f * max(0.0f, om.headGaze.y) + 0.085f * om.startle - 0.075f * om.blinkAvg + 0.010f * om.breath;
    float browFurrow = 0.045f * max(0.0f, -om.headGaze.y) + 0.025f * om.directContact;
    float browTilt   = om.headGaze.x;

    float3 bg = u.backgroundColor.rgb;
    float3 fg = u.foregroundColor.rgb;
    float lightTheme = smoothstep(0.32f, 0.76f, dot(bg, float3(0.21f, 0.72f, 0.07f)));
    lightThemeOut = lightTheme;

    bool isObsidian = (variant == 2);
    float3 scleraBright = mix(mix(bg, mix(fg, float3(0.84f, 0.91f, 0.91f), 0.38f), 0.56f),
                              mix(bg, float3(1.0f), 0.55f), lightTheme);
    float3 scleraShade  = mix(mix(bg, float3(0.24f, 0.33f, 0.38f), 0.42f),
                              mix(bg * 0.82f, mix(bg, fg, 0.24f), 0.52f), lightTheme);
    float3 lidBase = mix(mix(bg, fg, 0.17f),
                         mix(bg * 0.78f, mix(bg, fg, 0.30f), 0.52f), lightTheme);
    float3 lidHi   = mix(mix(bg, fg, 0.30f),
                         mix(bg * 0.90f, mix(bg, fg, 0.16f), 0.45f), lightTheme);

    float3 inkCol = float3(0.0f);
    float3 browDark = float3(0.0f);
    float3 browHi = float3(0.0f);
    float3 inkCore = float3(0.0f);
    float3 inkSheen = float3(0.0f);
    float3 inkRim = float3(0.0f);
    float3 shCol = float3(0.0f);

    if (!isObsidian) {
        float3 lightInkAnchor  = mix(fg, float3(0.12f, 0.15f, 0.18f), 0.30f);
        float3 lightBrowAnchor = mix(fg, float3(0.18f, 0.22f, 0.26f), 0.32f);
        float3 lightHiAnchor   = mix(fg, float3(0.32f, 0.36f, 0.41f), 0.32f);
        inkCol   = mix(mix(bg * 0.32f, float3(0.028f, 0.042f, 0.056f), 0.82f),
                       mix(bg, lightInkAnchor, 0.48f), lightTheme);
        browDark = mix(mix(bg, fg, 0.15f), mix(bg, lightBrowAnchor, 0.45f), lightTheme);
        browHi   = mix(mix(bg, fg, 0.32f), mix(bg, lightHiAnchor, 0.31f), lightTheme);
        shCol    = mix(float3(0.02f, 0.03f, 0.04f), bg * 0.66f, lightTheme);
        applyShadedBrowCustomization(u, lightTheme, browDark, browHi, inkCol);
    } else {
        float3 lightObsAnchor   = mix(fg, float3(0.05f, 0.055f, 0.07f), 0.38f);
        float3 lightSheenAnchor = mix(fg, float3(0.18f, 0.20f, 0.24f), 0.30f);
        inkCore  = mix(mix(bg * 0.16f, float3(0.014f, 0.017f, 0.024f), 0.86f),
                       mix(bg, lightObsAnchor, 0.50f), lightTheme);
        inkSheen = mix(mix(bg, fg, 0.18f), mix(bg, lightSheenAnchor, 0.22f), lightTheme);
        inkRim   = mix(mix(bg, fg, 0.28f), mix(bg, lightObsAnchor, 0.34f), lightTheme);
        shCol    = mix(float3(0.010f, 0.014f, 0.022f), bg * 0.66f, lightTheme);
        applyObsidianInkCustomization(u, lightTheme, inkCore, inkSheen, inkRim);
    }

    float browWeightDelta = (clamp(u.browIntensity, 0.4f, 1.6f) - 1.0f) * 0.022f;

    bool isRight = (p.x > -0.48f);
    float upperY = 0.0f, lowerY = 0.0f;
    float dEye = isRight ? sdCowsayRightSocket(p, lidOpenBoost, upperY, lowerY)
                         : sdCowsayLeftSocket (p, lidOpenBoost, upperY, lowerY);

    float uSh = 0.0f, lSh = 0.0f;
    float2 pSh = p - float2(0.045f, -0.065f);
    float2 pBrowSh = pBrow - float2(0.045f, -0.065f);
    float dEyeSh = (pSh.x > -0.48f) ? sdCowsayRightSocket(pSh, lidOpenBoost, uSh, lSh)
                                    : sdCowsayLeftSocket (pSh, lidOpenBoost, uSh, lSh);
    float dBrowShL = sdCowsayLeftBrow (pBrowSh, browLift, browFurrow, browTilt) - browWeightDelta;
    float dBrowShR = sdCowsayRightBrow(pBrowSh, browLift, browFurrow, browTilt) - browWeightDelta;
    float dAllSh = min(dEyeSh, min(dBrowShL, dBrowShR));
    float rawShadow = 1.0f - smoothstep(-0.04f, 0.15f, dAllSh);
    float dropShadow = 0.36f * rawShadow;

    float inkThick = mix(0.042f, 0.060f, smoothstep(-0.25f, 0.40f, p.y - lowerY));
    float dEyeOut = dEye - inkThick - (isObsidian ? browWeightDelta * 0.5f : 0.0f);
    float eyeMask   = isObsidian ? (1.0f - smoothstep(-aa, aa, dEyeOut))
                                 : (1.0f - smoothstep(inkThick - aa, inkThick + aa, dEye));
    float innerMask = 1.0f - smoothstep(-aa, aa, dEye);

    float3 eyeArt = isObsidian ? inkCore : inkCol;
    if (eyeMask > 0.001f) {
        float2 eCenter = isRight ? rightCenterLocal : leftCenterLocal;
        float2 eRadii  = isRight ? float2(1.36f, 0.66f) : float2(0.62f, 0.55f);
        float2 q = isRight ? rotCCW(p - float2(1.10f, -0.02f), -0.30f) / eRadii
                           : rotCCW(p - float2(-1.33f, -0.15f), 0.21f) / eRadii;
        q = clamp(q, float2(-1.1f), float2(1.1f));

        float3 socketOutline = inkCol;
        if (isObsidian) {
            float eyeOuterRim = (1.0f - smoothstep(0.0f, 0.032f + aa, -dEyeOut)) * (1.0f - lightTheme);
            float eyeRimKey = 0.45f + 0.55f * clamp(dot(normalize(p - eCenter + float2(1e-4f)), normalize(float2(-0.48f, 0.88f))), -0.35f, 1.0f);
            socketOutline = mix(inkCore, inkRim, eyeOuterRim * 0.24f * eyeRimKey);
        }

        float r2 = min(dot(q, q), 0.98f);
        float dome = sqrt(max(0.0f, 1.0f - r2));
        float3 nSclera = normalize(float3(q.x * 0.85f, q.y * 0.85f, dome + 0.38f));
        float lightSclera = clamp(0.55f + 0.45f * dot(nSclera, normalize(float3(-0.35f, 0.48f, 0.80f))), 0.0f, 1.0f);
        float rimAO = smoothstep(0.0f, 0.24f, -dEye);
        float3 sclera = mix(scleraShade, scleraBright, 0.34f + 0.66f * lightSclera * (0.48f + 0.52f * rimAO));

        float2 gSph = om.gaze * rsqrt(1.0f + 0.35f * dot(om.gaze, om.gaze)) * 1.16f;
        float2 travel = isRight ? float2(0.58f, 0.22f) : float2(0.39f, 0.19f);
        float tiltFollow = isRight ? (0.15f * gSph.x) : (-0.09f * gSph.x);
        float2 pupilCenter = eCenter + float2(gSph.x * travel.x, gSph.y * travel.y + tiltFollow);

        float2 rel = p - pupilCenter;
        float2 perspScale = isRight ? float2(1.0f, 1.0f) : float2(1.14f, 1.0f);
        float2 relP = rel * perspScale;

        float gMag = min(length(gSph), 1.0f);
        float2 gDir = gMag > 1e-4f ? gSph / gMag : float2(1.0f, 0.0f);
        float squash = 1.0f / (1.0f - 0.15f * gMag * gMag);
        float2 relForeshort = relP + gDir * (dot(relP, gDir) * (squash - 1.0f));

        float irisR = isRight ? 0.355f : 0.300f;
        float rIris = length(relForeshort);
        float irisMask = 1.0f - smoothstep(irisR - aa, irisR + aa, rIris);

        if (irisMask > 0.001f) {
            float rN = clamp(rIris / irisR, 0.0f, 1.0f);
            float ang = atan2(relForeshort.y, relForeshort.x + 1e-5f);

            float3 irisDark, irisMid, irisGlow, limbal;
            if (u.irisColor.a > 0.5f) {
                CustomIrisPalette pal = deriveCustomIrisPalette(u.irisColor.rgb, bg, lightTheme);
                irisDark = pal.dark;
                irisMid  = pal.mid;
                irisGlow = pal.glow;
                limbal   = pal.limbal;
            } else if (variant == 1) {
                // Teal cowsay-eyes.glsl
                irisDark = mix(float3(0.075f, 0.19f, 0.24f), mix(float3(0.14f, 0.36f, 0.44f), bg, 0.20f), lightTheme);
                irisMid  = mix(float3(0.16f,  0.42f, 0.46f), mix(float3(0.18f, 0.56f, 0.60f), bg, 0.15f), lightTheme);
                irisGlow = mix(float3(0.38f,  0.72f, 0.68f), mix(float3(0.36f, 0.78f, 0.74f), bg, 0.10f), lightTheme);
                limbal   = mix(float3(0.04f,  0.09f, 0.12f), mix(float3(0.12f, 0.25f, 0.31f), bg, 0.28f), lightTheme);
            } else {
                // Ruby-crimson cowsay-eyes-red / cowsay-eyes-nofear
                irisDark = mix(float3(0.24f, 0.038f, 0.048f), mix(float3(0.52f, 0.13f, 0.16f), bg, 0.18f), lightTheme);
                irisMid  = mix(float3(0.56f, 0.085f, 0.095f), mix(float3(0.78f, 0.17f, 0.19f), bg, 0.14f), lightTheme);
                irisGlow = mix(float3(0.86f, 0.22f,  0.17f),  mix(float3(0.95f, 0.32f, 0.25f), bg, 0.10f), lightTheme);
                limbal   = mix(float3(0.11f, 0.020f, 0.026f), mix(float3(0.36f, 0.11f, 0.14f), bg, 0.28f), lightTheme);
            }

            float upperShade = sstep(0.55f, -0.65f, relForeshort.y / irisR);
            float streaks = 0.5f + 0.5f * cos(ang * 18.0f + 1.4f * sin(ang * 6.0f));
            float3 irisCol = mix(irisDark, irisMid, 0.30f + 0.70f * upperShade);
            float glowPow = (variant == 1 && u.irisColor.a <= 0.5f) ? 2.2f : 2.1f;
            float glowGain = (variant == 1 && u.irisColor.a <= 0.5f) ? 0.58f : 0.56f;
            float glowStart = (variant == 1 && u.irisColor.a <= 0.5f) ? 0.35f : 0.32f;
            irisCol = mix(irisCol, irisGlow, glowGain * pow(max(upperShade, 1e-5f), glowPow) * (0.65f + 0.35f * streaks) * smoothstep(glowStart, 0.85f, rN));
            irisCol *= 0.90f + 0.14f * streaks;

            float limbalStart = (variant == 1 && u.irisColor.a <= 0.5f) ? 0.76f : 0.75f;
            float limbalRing = smoothstep(limbalStart, 0.92f, rN);
            irisCol = mix(irisCol, limbal, 0.88f * limbalRing);

            float pupilBase = isRight ? 0.190f : 0.162f;
            float pupilR = pupilBase + 0.020f * om.directContact - 0.015f * max(om.startle, 0.0f);
            float pupilMask = 1.0f - smoothstep(pupilR - aa, pupilR + aa, rIris);
            float3 pupilCol = (variant == 1 && u.irisColor.a <= 0.5f)
                ? mix(float3(0.028f, 0.040f, 0.052f), mix(float3(0.14f, 0.18f, 0.22f), bg, 0.24f), lightTheme)
                : mix(float3(0.035f, 0.024f, 0.028f), mix(float3(0.18f, 0.15f, 0.17f), bg, 0.22f), lightTheme);
            irisCol = mix(irisCol, pupilCol, pupilMask);

            float gScale = isRight ? 1.0f : 0.86f;
            float2 relCornea = rel + gSph * 0.032f * gScale;
            float2 g1 = relCornea - float2(-0.105f, 0.118f) * gScale;
            float2 g1Rot = float2(0.84f * g1.x - 0.54f * g1.y, 0.54f * g1.x + 0.84f * g1.y);
            float glint1 = 1.0f - smoothstep(0.082f * gScale - aa, 0.082f * gScale + aa, length(g1Rot / float2(0.82f, 1.16f)));
            float glint2 = 1.0f - smoothstep(0.033f * gScale - aa, 0.033f * gScale + aa, length(relCornea - float2(0.098f, -0.098f) * gScale));

            float3 glintCol = (variant == 1 && u.irisColor.a <= 0.5f)
                ? mix(float3(0.86f, 0.94f, 0.93f), float3(0.99f, 0.99f, 0.99f), lightTheme)
                : mix(float3(0.95f, 0.92f, 0.92f), float3(0.99f, 0.99f, 0.99f), lightTheme);
            irisCol = mix(irisCol, glintCol, mix(0.86f, 0.92f, lightTheme) * glint1);
            irisCol = mix(irisCol, glintCol, mix(0.65f, 0.74f, lightTheme) * glint2);

            sclera = mix(sclera, irisCol, irisMask);
        }

        float eyeBlink = isRight ? om.blinkR : om.blinkL;
        float lidDown = 0.125f * max(0.0f, -gSph.y) + 0.025f * om.directContact;
        float lidSquint = 0.045f * max(0.0f, gSph.y) + 0.020f * om.directContact;
        float restUpper = upperY - lidDown;
        float restLower = lowerY - 0.05f + lidSquint;
        float uEye = isRight ? clamp((p.x - (-0.24f)) / 2.68f, 0.0f, 1.0f)
                             : clamp((p.x - (-1.96f)) / 1.28f, 0.0f, 1.0f);
        float meetY = mix(lowerY, upperY, 0.25f) - 0.04f * sin(3.14159265f * uEye);

        float curUpper = mix(restUpper, meetY, eyeBlink);
        float curLower = mix(restLower, meetY, eyeBlink);

        float lidShadowBand = smoothstep(curUpper - 0.28f, curUpper + 0.03f, p.y);
        sclera *= 1.0f - (mix(0.30f, 0.20f, lightTheme) + mix(0.10f, 0.08f, lightTheme) * eyeBlink) * lidShadowBand;

        float3 upperLidCol = mix(lidBase, lidHi, clamp(0.50f + 0.50f * lightSclera, 0.0f, 1.0f));
        float3 lowerLidCol = mix(lidBase * 0.88f, lidHi * 0.92f, clamp(0.35f + 0.50f * lightSclera, 0.0f, 1.0f));
        float upperCover = smoothstep(curUpper - aa, curUpper + aa, p.y);
        float lowerCover = 1.0f - smoothstep(curLower - aa, curLower + aa, p.y);

        float gapOpen = max(0.0f, curUpper - curLower);
        float upperLash = (1.0f - smoothstep(0.0f, 0.048f + aa, abs(p.y - curUpper)))
                        * smoothstep(0.0f, 0.06f, eyeBlink + lidDown + 0.06f);
        float lowerLash = (1.0f - smoothstep(0.0f, 0.028f + aa, abs(p.y - curLower)))
                        * smoothstep(0.10f, 0.28f, eyeBlink) * smoothstep(0.04f, 0.20f, gapOpen);

        float3 eyeInterior = mix(sclera, lowerLidCol, lowerCover);
        eyeInterior = mix(eyeInterior, upperLidCol, upperCover);
        eyeInterior = mix(eyeInterior, isObsidian ? inkCore : inkCol, clamp(max(upperLash, lowerLash * 0.75f), 0.0f, 1.0f));
        eyeArt = mix(socketOutline, eyeInterior, innerMask);
    }

    float dBrowL = sdCowsayLeftBrow (pBrow, browLift, browFurrow, browTilt) - browWeightDelta;
    float dBrowR = sdCowsayRightBrow(pBrow, browLift, browFurrow, browTilt) - browWeightDelta;
    float dBrow = min(dBrowL, dBrowR);

    float browInk = 0.038f;
    float browMask = 0.0f;
    float3 browArt = float3(0.0f);

    if (!isObsidian) {
        browMask = 1.0f - smoothstep(browInk - aa, browInk + aa, dBrow);
        float browInner = 1.0f - smoothstep(-aa, aa, dBrow);
        float browHeight = clamp(-dBrow / 0.26f, 0.0f, 1.0f);
        float browGrad = clamp(0.30f + 0.42f * smoothstep(-0.15f, 0.85f, pBrow.y) + 0.30f * sqrt(browHeight), 0.0f, 1.0f);
        float3 browFill = mix(browDark, browHi, browGrad);
        browArt = mix(inkCol, browFill, browInner);
    } else {
        float dBrowOut = dBrow - browInk;
        browMask = 1.0f - smoothstep(-aa, aa, dBrowOut);
        browArt = inkCore;
        if (browMask > 0.001f) {
            bool rightBrow = (dBrowR < dBrowL);
            float eps = 0.015f;
            float dBx = (rightBrow ? sdCowsayRightBrow(pBrow + float2(eps, 0.0f), browLift, browFurrow, browTilt)
                                   : sdCowsayLeftBrow (pBrow + float2(eps, 0.0f), browLift, browFurrow, browTilt)) - browWeightDelta;
            float dBy = (rightBrow ? sdCowsayRightBrow(pBrow + float2(0.0f, eps), browLift, browFurrow, browTilt)
                                   : sdCowsayLeftBrow (pBrow + float2(0.0f, eps), browLift, browFurrow, browTilt)) - browWeightDelta;
            float2 nBrow = normalize(float2(dBx - dBrow, dBy - dBrow) + float2(1e-5f));

            float browDepth = max(0.0f, -dBrowOut);
            float sheenBand = smoothstep(0.014f, 0.082f, browDepth) * (1.0f - smoothstep(0.105f, 0.215f, browDepth));
            float upperFacing = smoothstep(0.08f, 0.86f, dot(nBrow, normalize(float2(-0.28f, 0.96f))));
            float crestHeight = smoothstep(-0.06f, 0.52f, pBrow.y);
            float browSheen = sheenBand * upperFacing * crestHeight;

            float outerRim = (1.0f - smoothstep(0.0f, 0.032f + aa, browDepth)) * (1.0f - lightTheme);
            float rimKey = 0.42f + 0.58f * clamp(dot(nBrow, normalize(float2(-0.42f, 0.91f))), -0.35f, 1.0f);

            browArt = mix(inkCore, inkSheen, browSheen * mix(0.36f, 0.62f, lightTheme));
            browArt = mix(browArt, inkRim, outerRim * 0.22f * rimKey);
        }
    }

    float dCreaseL = sdUnderCrease(p, float2(-1.32f, -0.77f), float2(-1.04f, -0.81f), float2(-0.74f, -0.74f), 0.030f);
    float dCreaseR = sdUnderCrease(p, float2( 0.14f, -0.77f), float2( 0.58f, -0.82f), float2( 1.06f, -0.75f), 0.032f);
    float dCrease = min(dCreaseL, dCreaseR);
    float creaseCov = 1.0f - smoothstep(-aa, aa, dCrease);

    float creaseMask, creaseOpacity;
    float3 creaseCol;
    if (!isObsidian) {
        creaseMask = creaseCov * mix(0.78f, 0.65f, lightTheme);
        creaseOpacity = mix(creaseMask, creaseCov, lightTheme);
        creaseCol = mix(mix(bg, fg, 0.24f),
                        mix(bg, mix(fg, float3(0.20f, 0.23f, 0.27f), 0.25f), 0.36f), lightTheme);
    } else {
        creaseMask = creaseCov * mix(0.90f, 0.68f, lightTheme);
        creaseOpacity = mix(creaseMask, creaseCov, lightTheme);
        float creaseRim = (1.0f - smoothstep(0.0f, 0.016f + aa, max(0.0f, -dCrease))) * (1.0f - lightTheme);
        creaseCol = mix(mix(inkCore, inkRim, creaseRim * 0.26f),
                        mix(bg, inkCore, 0.82f), lightTheme);
    }

    float shadowAmt = mix(dropShadow * 0.68f, rawShadow * 0.22f, lightTheme);
    float shadowOpacity = mix(dropShadow * 0.68f, smoothstep(0.0f, 0.06f, rawShadow), lightTheme);
    float browSoftFade = (u.browIntensity < 1.0f) ? mix(0.55f, 1.0f, (clamp(u.browIntensity, 0.4f, 1.0f) - 0.4f) / 0.6f) : 1.0f;
    float effBrowMask = browMask * browSoftFade;
    float browOpacity = isObsidian ? effBrowMask : mix(effBrowMask * 0.96f, effBrowMask, lightTheme);

    float3 scene = bg;
    scene = mix(scene, shCol, shadowAmt);
    scene = mix(scene, creaseCol, creaseMask);
    scene = mix(scene, eyeArt, eyeMask);
    scene = mix(scene, browArt, isObsidian ? effBrowMask : effBrowMask * 0.96f);

    sceneOut = scene;
    opacityOut = max(max(eyeMask, browOpacity), max(shadowOpacity, creaseOpacity));
}

// MARK: - Style 3: NO FEAR Twin Eyes (`nofear-twin.glsl`)

constant float2 TWIN_EYE_MID = float2(1.335f, 0.050f);
constant float  TWIN_EYE_TILT = 0.667f;

inline float2 toTwinEyeLocal(float2 q) {
    return rotCCW(q - TWIN_EYE_MID, -TWIN_EYE_TILT);
}

inline float sdTwinSclera(
    float2 q,
    float lidOpenBoost,
    thread float2 &e,
    thread float &eyUpper,
    thread float &eyLower,
    thread float &uEye
) {
    e = toTwinEyeLocal(q);

    float2 P_in  = float2(-0.920f,  0.000f);
    float2 P_out = float2( 0.920f,  0.000f);
    float2 C_top = float2( 0.020f,  0.235f + lidOpenBoost * 1.50f);
    float2 P_mid = float2( 0.045f, -0.665f);
    float2 C_lo1 = float2(-0.440f, -0.665f);
    float2 C_lo2 = float2( 0.700f, -0.665f);

    float dTop = udBezierT(e, P_in,  C_top, P_out).x;
    float dLo1 = udBezierT(e, P_in,  C_lo1, P_mid).x;
    float dLo2 = udBezierT(e, P_mid, C_lo2, P_out).x;
    float dAbs = min(dTop, min(dLo1, dLo2));

    uEye    = clamp((e.x - P_in.x) / (P_out.x - P_in.x), 0.0f, 1.0f);
    eyUpper = bezierYAtX(e.x, P_in, C_top, P_out);
    eyLower = (e.x < P_mid.x) ? bezierYAtX(e.x, P_in,  C_lo1, P_mid)
                              : bezierYAtX(e.x, P_mid, C_lo2, P_out);

    bool inside = (e.x > P_in.x) && (e.x < P_out.x) && (e.y < eyUpper) && (e.y > eyLower);
    return inside ? -dAbs : dAbs;
}

inline float sdTwinInkSilhouette(
    float2 q,
    float2 qBrow,
    float dSclera,
    float2 e,
    float lift,
    float furrow,
    float tilt
) {
    float cheekWeight = smoothstep(0.05f, 0.85f, e.x) * (1.0f - smoothstep(-0.08f, 0.14f, e.y));
    float innerWeight = sstep(-0.22f, -0.92f, e.x) * (1.0f - smoothstep(-0.18f, 0.12f, e.y));
    float rimThick = 0.142f + 0.116f * cheekWeight + 0.036f * innerWeight;
    float dRim = dSclera - rimThick;

    float2 A1 = float2(0.55f, -0.44f - furrow * 0.45f);
    float2 B1 = float2(1.38f,  0.46f + lift * 0.55f - furrow * 0.22f);
    float2 C1 = float2(2.08f,  0.86f + lift + tilt * 0.025f);
    float2 dt1 = udBezierT(qBrow, A1, B1, C1);
    float r1 = mix(0.138f, 0.212f, smoothstep(0.0f, 0.88f, dt1.y));
    float dBrowMain = dt1.x - r1;

    float2 D2 = float2(2.29f,  0.98f + lift + tilt * 0.032f);
    float2 E2 = float2(2.50f,  0.86f + lift * 0.90f + tilt * 0.035f);
    float2 dt2 = udBezierT(qBrow, C1, D2, E2);
    float r2 = mix(0.212f, 0.078f, pow(max(dt2.y, 1e-5f), 0.78f));
    float dBrowCap = dt2.x - r2;
    float dBrow = min(dBrowMain, dBrowCap);

    float2 A3 = float2(0.70f, -0.51f - furrow * 0.25f);
    float2 B3 = float2(0.36f, -0.63f - furrow * 0.20f);
    float2 C3 = float2(0.085f, -0.41f - furrow * 0.12f);
    float2 dt3 = udBezierT(q, A3, B3, C3);
    float r3 = 0.198f * pow(max(1e-5f, 1.0f - dt3.y), 0.92f) + 0.004f;
    float dClaw = dt3.x - r3;

    float dOut = smin(dRim, dBrow, 0.042f);
    dOut = smin(dOut, dClaw, 0.085f);
    return dOut;
}

inline void evalNoFearTwin(
    constant NoFearPreviewUniforms &u,
    float2 fragCoord,
    thread float3 &sceneOut,
    thread float &opacityOut,
    thread float &lightThemeOut
) {
    float2 middle = 0.5f * u.resolution;
    float scale = min(0.125f * u.resolution.x, 0.34f * u.resolution.y) * clamp(u.eyeScale, 0.65f, 1.45f);
    float aa = 1.15f / scale;

    float2 pRaw = float2(fragCoord.x - middle.x, middle.y - fragCoord.y) / scale;
    pRaw.y += 0.10f;

    float2 bridgeLocal = float2(0.0f, -0.04f);
    float2 bridgePx = middle + float2(bridgeLocal.x * scale, -(bridgeLocal.y - 0.10f) * scale);

    OculomotorState om = computeOculomotor(u, middle, scale, bridgePx, float2(1.45f, 1.05f), float2(1.55f, 1.15f));

    float2 faceShift = om.headGaze * float2(0.048f, 0.030f) + float2(0.0f, 0.007f * om.breath);
    float2 p = pRaw - faceShift;
    float2 pBrow = pRaw - faceShift * 1.28f;

    float lidOpenBoost = 0.118f * max(0.0f, om.gaze.y) + 0.050f * om.startle;
    float browLift   = 0.068f * max(0.0f, om.headGaze.y) + 0.055f * om.startle - 0.052f * om.blinkAvg + 0.008f * om.breath;
    float browFurrow = 0.040f * max(0.0f, -om.headGaze.y) + 0.022f * om.directContact;
    float browTilt   = om.headGaze.x;

    float3 bg = u.backgroundColor.rgb;
    float3 fg = u.foregroundColor.rgb;
    float lightTheme = smoothstep(0.32f, 0.76f, dot(bg, float3(0.21f, 0.72f, 0.07f)));
    lightThemeOut = lightTheme;

    float3 lightInkTarget = mix(float3(0.06f, 0.07f, 0.09f), fg * 0.45f, 0.38f);
    float3 lightInkCore   = mix(bg, lightInkTarget, 0.44f);
    float3 lightInkSheen  = mix(bg, lightInkTarget, 0.24f);
    float3 lightScleraHi  = mix(bg, float3(1.0f), 0.55f);
    float3 lightScleraSh  = mix(bg * 0.72f, mix(bg, fg, 0.28f), 0.35f);
    float3 lightLidBase   = mix(bg * 0.74f, mix(bg, fg, 0.28f), 0.40f);
    float3 lightLidHi     = mix(bg * 0.90f, mix(bg, fg, 0.12f), 0.40f);

    float3 inkCol   = mix(float3(0.012f, 0.015f, 0.022f), lightInkCore, lightTheme);
    float3 inkSheen = mix(mix(bg, fg, 0.22f), lightInkSheen, lightTheme);
    float3 inkRimDummy = inkSheen;
    applyObsidianInkCustomization(u, lightTheme, inkCol, inkSheen, inkRimDummy);

    float3 scleraBright = mix(mix(bg, mix(fg, float3(0.89f, 0.93f, 0.94f), 0.50f), 0.74f), lightScleraHi, lightTheme);
    float3 scleraShade  = mix(mix(bg, float3(0.33f, 0.40f, 0.46f), 0.56f), lightScleraSh, lightTheme);
    float3 lidBase = mix(mix(bg, fg, 0.17f), lightLidBase, lightTheme);
    float3 lidHi   = mix(mix(bg, fg, 0.30f), lightLidHi, lightTheme);
    float3 shCol   = mix(float3(0.012f, 0.016f, 0.024f), bg * 0.66f, lightTheme);

    float inkWeightDelta = (clamp(u.browIntensity, 0.4f, 1.6f) - 1.0f) * 0.024f;

    bool isRight = (p.x >= 0.0f);
    float side = isRight ? 1.0f : -1.0f;
    float2 q = float2(abs(p.x), p.y);
    float2 qBrow = float2(abs(pBrow.x), pBrow.y);
    float sideTilt = side * browTilt;

    float2 e = float2(0.0f);
    float eyUpper = 0.0f, eyLower = 0.0f, uEye = 0.0f;
    float dSclera = sdTwinSclera(q, lidOpenBoost, e, eyUpper, eyLower, uEye);
    float dInk = sdTwinInkSilhouette(q, qBrow, dSclera, e, browLift, browFurrow, sideTilt) - inkWeightDelta;

    float2 pSh = p - float2(0.042f, -0.060f);
    float2 pBrowSh = pBrow - float2(0.042f, -0.060f);
    float2 qSh = float2(abs(pSh.x), pSh.y);
    float2 qBrowSh = float2(abs(pBrowSh.x), pBrowSh.y);
    float2 eSh = float2(0.0f);
    float uSh = 0.0f, lSh = 0.0f, ueSh = 0.0f;
    float dScleraSh = sdTwinSclera(qSh, lidOpenBoost, eSh, uSh, lSh, ueSh);
    float dInkSh = sdTwinInkSilhouette(qSh, qBrowSh, dScleraSh, eSh, browLift, browFurrow, (pSh.x >= 0.0f ? 1.0f : -1.0f) * browTilt) - inkWeightDelta;
    float rawShadow = 1.0f - smoothstep(-0.04f, 0.16f, dInkSh);

    float inkMask   = 1.0f - smoothstep(-aa, aa, dInk);
    float innerMask = 1.0f - smoothstep(-aa, aa, dSclera);

    float browTopEdge = smoothstep(0.0f, 0.09f, -dInk) * (1.0f - smoothstep(0.09f, 0.20f, -dInk));
    float browSheenMask = smoothstep(0.18f, 0.92f, qBrow.y) * smoothstep(0.06f, 0.22f, e.y) * browTopEdge * (1.0f - innerMask);
    float3 brushInkCol = mix(inkCol, inkSheen, mix(0.28f, 0.52f, lightTheme) * browSheenMask);

    float3 eyeArt = brushInkCol;
    if (innerMask > 0.001f) {
        float midEy = 0.5f * (eyUpper + eyLower);
        float halfH = max(0.5f * (eyUpper - eyLower), 0.12f);
        float2 domeCoord = clamp(float2(e.x / 0.92f, (e.y - midEy) / halfH), float2(-1.05f), float2(1.05f));
        float r2 = min(dot(domeCoord, domeCoord), 0.98f);
        float dome = sqrt(max(0.0f, 1.0f - r2));
        float2 nXY = rotCCW(domeCoord * 0.82f, TWIN_EYE_TILT);
        nXY.x *= side;
        float3 nSclera = normalize(float3(nXY.x, nXY.y, dome + 0.42f));
        float lightSclera = clamp(0.56f + 0.44f * dot(nSclera, normalize(float3(-0.35f, 0.48f, 0.80f))), 0.0f, 1.0f);
        float rimAO = smoothstep(0.0f, 0.20f, -dSclera);
        float3 sclera = mix(scleraShade, scleraBright, 0.44f + 0.56f * lightSclera * (0.58f + 0.42f * rimAO));

        float2 gSph = om.gaze * rsqrt(1.0f + 0.35f * dot(om.gaze, om.gaze)) * 1.12f;
        float yTravel = gSph.y > 0.0f ? 0.130f : 0.195f;
        float tiltFollow = side * 0.065f * gSph.x;
        float2 eCenter = float2(side * 1.34f, -0.065f);
        float2 pupilCenter = eCenter + float2(gSph.x * 0.31f, gSph.y * yTravel + tiltFollow);

        float2 rel = p - pupilCenter;
        float gMag = min(length(gSph), 1.0f);
        float2 gDir = gMag > 1e-4f ? gSph / gMag : float2(1.0f, 0.0f);
        float squash = 1.0f / (1.0f - 0.14f * gMag * gMag);
        float2 relForeshort = rel + gDir * (dot(rel, gDir) * (squash - 1.0f));

        float irisR = 0.385f;
        float rIris = length(relForeshort);
        float irisMask = 1.0f - smoothstep(irisR - aa, irisR + aa, rIris);
        float lightKeep = 0.0f;

        if (irisMask > 0.001f) {
            float rN = clamp(rIris / irisR, 0.0f, 1.0f);
            float ang = atan2(relForeshort.y, relForeshort.x + 1e-5f);

            float3 irisDark, irisMid, irisGlow, limbal;
            if (u.irisColor.a > 0.5f) {
                CustomIrisPalette pal = deriveCustomIrisPalette(u.irisColor.rgb, bg, lightTheme);
                irisDark = pal.dark; irisMid = pal.mid; irisGlow = pal.glow; limbal = pal.limbal;
            } else {
                irisDark = mix(float3(0.24f, 0.038f, 0.048f), mix(float3(0.46f, 0.10f, 0.12f), bg, 0.22f), lightTheme);
                irisMid  = mix(float3(0.58f, 0.085f, 0.095f), mix(float3(0.78f, 0.12f, 0.14f), bg, 0.20f), lightTheme);
                irisGlow = mix(float3(0.88f, 0.22f,  0.17f),  mix(float3(0.96f, 0.26f, 0.19f), bg, 0.14f), lightTheme);
                limbal   = mix(float3(0.11f, 0.020f, 0.026f), mix(float3(0.28f, 0.08f, 0.10f), bg, 0.26f), lightTheme);
            }

            float upperShade = sstep(0.55f, -0.65f, relForeshort.y / irisR);
            float streaks = 0.5f + 0.5f * cos(ang * 18.0f + 1.4f * sin(ang * 6.0f));
            float3 irisCol = mix(irisDark, irisMid, 0.32f + 0.68f * upperShade);
            irisCol = mix(irisCol, irisGlow, 0.60f * (upperShade * upperShade) * (0.65f + 0.35f * streaks) * smoothstep(0.28f, 0.85f, rN));
            irisCol *= 0.90f + 0.14f * streaks;

            float limbalRing = smoothstep(0.76f, 0.93f, rN);
            irisCol = mix(irisCol, limbal, 0.88f * limbalRing);

            float pupilR = 0.168f + 0.016f * om.directContact - 0.014f * max(om.startle, 0.0f);
            float pupilMask = 1.0f - smoothstep(pupilR - aa, pupilR + aa, rIris);
            float3 pupilCol = mix(float3(0.030f, 0.020f, 0.024f), mix(bg, float3(0.06f, 0.055f, 0.07f), 0.66f), lightTheme);
            irisCol = mix(irisCol, pupilCol, pupilMask);

            float2 relCornea = rel + gSph * 0.032f;
            float2 g1 = relCornea - float2(-0.115f, 0.122f);
            float2 g1Rot = float2(0.84f * g1.x - 0.54f * g1.y, 0.54f * g1.x + 0.84f * g1.y);
            float glint1 = 1.0f - smoothstep(0.084f - aa, 0.084f + aa, length(g1Rot / float2(0.82f, 1.15f)));
            float glint2 = 1.0f - smoothstep(0.034f - aa, 0.034f + aa, length(relCornea - float2(0.118f, -0.108f)));

            float rCornea = length(relCornea) / irisR;
            float aCornea = atan2(relCornea.y, relCornea.x + 1e-5f);
            float arcBand = (1.0f - smoothstep(0.028f, 0.068f, abs(rCornea - 0.72f)))
                          * smoothstep(-1.35f, -0.95f, aCornea) * (1.0f - smoothstep(-0.35f, -0.05f, aCornea));

            float3 glintCol = mix(float3(0.95f, 0.92f, 0.92f), float3(0.995f, 0.99f, 0.99f), lightTheme);
            irisCol = mix(irisCol, glintCol, mix(0.88f, 0.94f, lightTheme) * glint1);
            irisCol = mix(irisCol, glintCol, mix(0.68f, 0.74f, lightTheme) * glint2);
            irisCol = mix(irisCol, glintCol, mix(0.34f, 0.40f, lightTheme) * arcBand);
            lightKeep = max(max(glint1, glint2 * 0.85f) * 0.92f, pupilMask * 0.55f) * irisMask * lightTheme;

            sclera = mix(sclera, irisCol, irisMask);
        }

        float eyeBlink = isRight ? om.blinkR : om.blinkL;
        float lidDown   = 0.082f * max(0.0f, -gSph.y) + 0.020f * om.directContact;
        float lidSquint = 0.038f * max(0.0f,  gSph.y) + 0.018f * om.directContact;
        float restUpper = eyUpper - lidDown * sin(3.14159265f * uEye);
        float restLower = eyLower - 0.035f + lidSquint * sin(3.14159265f * uEye);

        float meetEy = mix(eyLower, eyUpper, 0.34f) - 0.038f * sin(3.14159265f * uEye);
        float curUpper = mix(restUpper, meetEy, eyeBlink);
        float curLower = mix(restLower, meetEy, eyeBlink);

        float dBelowLid = curUpper - e.y;
        float graphicBand = 1.0f - smoothstep(0.20f, 0.255f, dBelowLid);
        float softFalloff = 1.0f - smoothstep(0.0f, 0.35f, dBelowLid);
        float lidShadeAmt = (0.20f * graphicBand + 0.12f * softFalloff) * (1.0f + 0.22f * eyeBlink);
        sclera *= 1.0f - lidShadeAmt * mix(1.0f, mix(1.0f, 0.78f, irisMask), lightTheme) * (1.0f - lightKeep);
        sclera = mix(sclera, scleraShade * 0.95f, 0.30f * graphicBand * (1.0f - irisMask));

        float upperLidCrease = 0.82f + 0.18f * smoothstep(0.0f, 0.22f, e.y - curUpper);
        float3 upperLidCol = mix(lidBase, lidHi, clamp(0.46f + 0.54f * lightSclera, 0.0f, 1.0f)) * upperLidCrease;
        float3 lowerLidCol = mix(lidBase * 0.88f, lidHi * 0.92f, clamp(0.35f + 0.50f * lightSclera, 0.0f, 1.0f));
        float upperCover = smoothstep(curUpper - aa, curUpper + aa, e.y);
        float lowerCover = 1.0f - smoothstep(curLower - aa, curLower + aa, e.y);

        float gapOpen = max(0.0f, curUpper - curLower);
        float upperHalfW = mix(0.022f, 0.040f, sin(3.14159265f * uEye));
        float upperLash = (1.0f - smoothstep(upperHalfW - aa, upperHalfW + aa, abs(e.y - curUpper)))
                        * smoothstep(0.01f, 0.08f, eyeBlink + lidDown);
        float lowerHalfW = mix(0.012f, 0.020f, sin(3.14159265f * uEye));
        float lowerLash = (1.0f - smoothstep(lowerHalfW - aa, lowerHalfW + aa, abs(e.y - curLower)))
                        * smoothstep(0.10f, 0.28f, eyeBlink) * smoothstep(0.05f, 0.22f, gapOpen);

        float3 eyeInterior = mix(sclera, lowerLidCol, lowerCover);
        eyeInterior = mix(eyeInterior, upperLidCol, upperCover);
        eyeInterior = mix(eyeInterior, inkCol, clamp(max(upperLash, lowerLash * 0.72f), 0.0f, 1.0f) * mix(1.0f, 0.84f, lightTheme));
        eyeArt = mix(brushInkCol, eyeInterior, innerMask);
    }

    float shadowAmt = rawShadow * mix(0.34f * 0.65f, 0.34f, lightTheme);
    float3 scene = bg;
    scene = mix(scene, shCol, shadowAmt);
    scene = mix(scene, eyeArt, inkMask);

    sceneOut = scene;
    opacityOut = max(inkMask, shadowAmt);
}

// MARK: - Style 4 & 5: Extreme 3/4 Perspective Left (`4`) & Right (`5`)

inline float sdPerspBigLeftSclera(
    float2 p, float lift, float furrow, float openBoost,
    thread float2 &qOut, thread float &upperQy, thread float &lowerQy, thread float &uEye
) {
    constexpr float2 cL = float2(-0.65f, -0.18f);
    constexpr float aL = 0.72f;

    float2 A  = float2(-1.54f,  0.67f + lift * 0.48f + openBoost * 0.28f);
    float2 P1 = float2(-0.54f, -0.01f + lift * 0.24f - furrow * 0.42f + openBoost * 0.62f);
    float2 C  = float2( 0.44f, -0.79f - furrow * 0.28f);

    float2 Q1 = float2(-2.01f,  0.00f);
    float2 Q2 = float2(-0.82f, -0.97f);
    float2 M  = mix(Q1, Q2, 0.54f);

    float2 q  = rotCCW(p - cL, aL);
    float2 qA = rotCCW(A  - cL, aL);
    float2 qP = rotCCW(P1 - cL, aL);
    float2 qC = rotCCW(C  - cL, aL);
    float2 q1 = rotCCW(Q1 - cL, aL);
    float2 qM = rotCCW(M  - cL, aL);
    float2 q2 = rotCCW(Q2 - cL, aL);

    float dTop  = udBezierT(q, qA, qP, qC).x;
    float dBot1 = udBezierT(q, qA, q1, qM).x;
    float dBot2 = udBezierT(q, qM, q2, qC).x;
    float d = min(dTop, min(dBot1, dBot2));

    upperQy = evalMonoBezierY(q.x, qA, qP, qC);
    lowerQy = (q.x < qM.x) ? evalMonoBezierY(q.x, qA, q1, qM)
                           : evalMonoBezierY(q.x, qM, q2, qC);
    uEye = clamp((q.x - qA.x) / max(qC.x - qA.x, 1e-4f), 0.0f, 1.0f);
    qOut = q;

    if (q.x > qA.x && q.x < qC.x && q.y < upperQy && q.y > lowerQy) d = -d;
    return d;
}

inline float sdPerspSmallRightSclera(
    float2 p, float lift, float furrow, float openBoost,
    thread float2 &qOut, thread float &upperQy, thread float &lowerQy, thread float &uEye
) {
    constexpr float2 cR = float2(1.35f, -0.43f);
    constexpr float aR = -0.70f;

    float2 A  = float2(0.83f, -0.76f - furrow * 0.16f);
    float2 P1 = float2(1.32f, -0.32f + lift * 0.18f - furrow * 0.22f + openBoost * 0.36f);
    float2 C  = float2(1.78f, -0.04f + lift * 0.30f + openBoost * 0.18f);

    float2 Q1 = float2(1.44f, -0.82f);
    float2 Q2 = float2(2.00f, -0.45f);
    float2 M  = mix(Q1, Q2, 0.55f);

    float2 q  = rotCCW(p - cR, aR);
    float2 qA = rotCCW(A  - cR, aR);
    float2 qP = rotCCW(P1 - cR, aR);
    float2 qC = rotCCW(C  - cR, aR);
    float2 q1 = rotCCW(Q1 - cR, aR);
    float2 qM = rotCCW(M  - cR, aR);
    float2 q2 = rotCCW(Q2 - cR, aR);

    float dTop  = udBezierT(q, qA, qP, qC).x;
    float dBot1 = udBezierT(q, qA, q1, qM).x;
    float dBot2 = udBezierT(q, qM, q2, qC).x;
    float d = min(dTop, min(dBot1, dBot2));

    upperQy = evalMonoBezierY(q.x, qA, qP, qC);
    lowerQy = (q.x < qM.x) ? evalMonoBezierY(q.x, qA, q1, qM)
                           : evalMonoBezierY(q.x, qM, q2, qC);
    uEye = clamp((q.x - qA.x) / max(qC.x - qA.x, 1e-4f), 0.0f, 1.0f);
    qOut = q;

    if (q.x > qA.x && q.x < qC.x && q.y < upperQy && q.y > lowerQy) d = -d;
    return d;
}

inline float sdPerspBigLeftInk(float2 p, float dScleraL, float lift, float furrow, float openBoost, float tilt) {
    float2 LA = float2(-1.54f,  0.67f + lift * 0.48f + openBoost * 0.28f);
    float2 P1 = float2(-0.54f, -0.01f + lift * 0.24f - furrow * 0.42f + openBoost * 0.62f);
    float2 C  = float2( 0.44f, -0.79f - furrow * 0.28f);

    float2 H0  = float2(-2.56f,  0.31f + lift * 0.42f - tilt * 0.03f);
    float2 BU1 = float2(-2.24f,  1.46f + lift * 0.80f - tilt * 0.02f);
    float2 BU2 = float2(-0.88f,  0.84f + lift * 0.42f - furrow * 0.36f);
    float2 BM  = mix(BU1, BU2, 0.54f);
    float2 BI  = float2( 0.51f, -0.83f - furrow * 0.28f + tilt * 0.010f);
    float2 BC1 = float2(-2.08f,  1.02f + lift * 0.60f);

    float2 P1b = P1 + float2(-0.02f, -0.03f);
    float dBrowHorn = sdMonoRibbon(p, H0, BU1, BM, BU2, BI, BC1, LA, P1b);

    float2 O0 = float2(-1.66f,  0.76f + lift * 0.48f);
    float2 O1 = float2(-2.14f, -0.02f);
    float2 O2 = float2(-0.84f, -1.00f);
    float2 OM = mix(O1, O2, 0.54f);
    float2 O3 = BI;

    float2 dt1 = udBezierT(p, O0, O1, OM);
    float r1 = mix(0.125f, 0.165f, sin(3.14159265f * dt1.y));
    float dRim1 = dt1.x - r1;

    float2 dt2 = udBezierT(p, OM, O2, O3);
    float r2 = mix(0.125f, 0.012f, pow(max(dt2.y, 1e-5f), 1.45f));
    float dRim2 = dt2.x - r2;

    float2 dtTip = udBezierT(p, C + float2(-0.12f, -0.01f), mix(C, BI, 0.45f), BI);
    float dTip = dtTip.x - mix(0.056f, 0.008f, dtTip.y);

    float dLower = min(min(dRim1, dRim2), dTip);
    float cornerFade = sstep(0.46f, 0.30f, p.x);
    float dMinBorder = dScleraL - 0.036f * cornerFade;
    return min(smin(dBrowHorn, dLower, 0.064f), dMinBorder);
}

inline float sdPerspSmallRightInk(float2 p, float dScleraR, float lift, float furrow, float openBoost, float tilt) {
    float2 AR  = float2(0.83f, -0.76f - furrow * 0.16f);
    float2 RP1 = float2(1.32f, -0.32f + lift * 0.18f - furrow * 0.22f + openBoost * 0.36f);
    float2 RA  = float2(1.78f, -0.04f + lift * 0.30f + openBoost * 0.18f);

    float2 RI  = float2(0.76f, -0.80f - furrow * 0.16f - tilt * 0.008f);
    float2 RU1 = float2(1.36f,  0.03f + lift * 0.24f - furrow * 0.20f);
    float2 RU2 = float2(2.04f,  0.28f + lift * 0.44f + tilt * 0.025f);
    float2 RM  = mix(RU1, RU2, 0.58f);
    float2 RH  = float2(2.26f, -0.22f + lift * 0.22f + tilt * 0.03f);
    float2 RC1 = float2(2.00f,  0.06f + lift * 0.28f);

    float2 RP1b = RP1 + float2(0.01f, -0.025f);
    float dBrowHook = sdMonoRibbon(p, RI, RU1, RM, RU2, RH, RP1b, RA, RC1);

    float2 R0  = RI;
    float2 R1  = float2(1.45f, -0.84f);
    float2 R2  = float2(2.07f, -0.45f);
    float2 RM2 = mix(R1, R2, 0.55f);
    float2 R3  = float2(1.85f,  0.00f + lift * 0.28f);

    float2 dt1 = udBezierT(p, R0, R1, RM2);
    float r1 = mix(0.010f, 0.084f, pow(max(dt1.y, 1e-5f), 0.52f));
    float dRim1 = dt1.x - r1;

    float2 dt2 = udBezierT(p, RM2, R2, R3);
    float r2 = mix(0.084f, 0.098f, sin(3.14159265f * dt2.y));
    float dRim2 = dt2.x - r2;

    float2 dtTip = udBezierT(p, AR + float2(0.09f, -0.01f), mix(AR, RI, 0.45f), RI);
    float dTip = dtTip.x - mix(0.046f, 0.007f, dtTip.y);

    float dLower = min(min(dRim1, dRim2), dTip);
    float cornerFade = smoothstep(0.80f, 0.94f, p.x);
    float dMinBorder = dScleraR - 0.026f * cornerFade;
    return min(smin(dBrowHook, dLower, 0.036f), dMinBorder);
}

inline void evalNoFearPerspective(
    constant NoFearPreviewUniforms &u,
    float2 fragCoord,
    bool rightDominant,
    thread float3 &sceneOut,
    thread float &opacityOut,
    thread float &lightThemeOut
) {
    float2 middle = 0.5f * u.resolution;
    float scale = min(0.132f * u.resolution.x, 0.31f * u.resolution.y) * clamp(u.eyeScale, 0.65f, 1.45f);
    float aa = 1.15f / scale;

    float2 centerOffset = rightDominant ? float2(0.15f, 0.15f) : float2(-0.15f, 0.15f);
    float2 pRaw = float2(fragCoord.x - middle.x, middle.y - fragCoord.y) / scale + centerOffset;

    float2 bridgeLocal = rightDominant ? float2(-0.05f, -0.22f) : float2(0.05f, -0.22f);
    float2 bridgePx = middle + float2((bridgeLocal.x - centerOffset.x) * scale,
                                      -(bridgeLocal.y - centerOffset.y) * scale);

    OculomotorState om = computeOculomotor(u, middle, scale, bridgePx, float2(1.45f, 1.05f), float2(1.55f, 1.15f));

    float2 faceShift = om.headGaze * float2(0.052f, 0.032f) + float2(0.0f, 0.008f * om.breath);
    float2 p = pRaw - faceShift;

    float lidOpenBoost = 0.095f * max(0.0f, om.gaze.y) + 0.048f * om.startle;
    float browLift   = 0.100f * max(0.0f, om.headGaze.y) + 0.075f * om.startle - 0.068f * om.blinkAvg + 0.010f * om.breath;
    float browFurrow = 0.048f * max(0.0f, -om.headGaze.y) + 0.028f * om.directContact;
    float browTilt   = om.headGaze.x;

    float3 bg = u.backgroundColor.rgb;
    float3 fg = u.foregroundColor.rgb;
    float lightTheme = smoothstep(0.32f, 0.76f, dot(bg, float3(0.21f, 0.72f, 0.07f)));
    lightThemeOut = lightTheme;

    float3 lightInkTarget = mix(float3(0.06f, 0.07f, 0.09f), fg * 0.45f, 0.38f);
    float3 lightInkCore   = mix(bg, lightInkTarget, 0.44f);
    float3 lightInkSheen  = mix(bg, lightInkTarget, 0.24f);
    float3 lightScleraHi  = mix(bg, float3(1.0f), 0.55f);
    float3 lightScleraSh  = mix(bg * 0.72f, mix(bg, fg, 0.28f), 0.35f);
    float3 lightLidBase   = mix(bg * 0.74f, mix(bg, fg, 0.28f), 0.40f);
    float3 lightLidHi     = mix(bg * 0.90f, mix(bg, fg, 0.12f), 0.40f);

    float3 inkCore  = mix(mix(bg * 0.16f, float3(0.012f, 0.015f, 0.022f), 0.88f), lightInkCore, lightTheme);
    float3 inkSheen = mix(mix(bg, fg, 0.18f), lightInkSheen, lightTheme);
    float3 inkRim   = mix(mix(bg, fg, 0.28f), lightInkSheen, lightTheme);
    applyObsidianInkCustomization(u, lightTheme, inkCore, inkSheen, inkRim);

    float3 scleraBright = mix(mix(bg, mix(fg, float3(0.89f, 0.93f, 0.94f), 0.48f), 0.72f), lightScleraHi, lightTheme);
    float3 scleraShade  = mix(mix(bg, float3(0.28f, 0.36f, 0.42f), 0.50f), lightScleraSh, lightTheme);
    float3 lidBase = mix(mix(bg, fg, 0.17f), lightLidBase, lightTheme);
    float3 lidHi   = mix(mix(bg, fg, 0.30f), lightLidHi, lightTheme);
    float3 shCol   = mix(float3(0.010f, 0.014f, 0.022f), bg * 0.66f, lightTheme);

    float inkWeightDelta = (clamp(u.browIntensity, 0.4f, 1.6f) - 1.0f) * 0.014f;

    // For right-dominant perspective, mirror p.x cleanly into the canonical left-dominant SDFs
    // (preserving world-space lighting, world-space shadow offset, and world-space catchlights!).
    float mirrorX = rightDominant ? -1.0f : 1.0f;
    float2 pM = float2(p.x * mirrorX, p.y);
    float tiltM = browTilt * mirrorX;

    bool isSmallEye = (pM.x > 0.635f);
    bool isRight = rightDominant ? (!isSmallEye) : isSmallEye;

    float2 qEyeM = float2(0.0f);
    float upperQy = 0.0f, lowerQy = 0.0f, uEyeM = 0.0f;
    float dSclera = isSmallEye
        ? sdPerspSmallRightSclera(pM, browLift, browFurrow, lidOpenBoost, qEyeM, upperQy, lowerQy, uEyeM)
        : sdPerspBigLeftSclera   (pM, browLift, browFurrow, lidOpenBoost, qEyeM, upperQy, lowerQy, uEyeM);
    float dInk = (isSmallEye
        ? sdPerspSmallRightInk(pM, dSclera, browLift, browFurrow, lidOpenBoost, tiltM)
        : sdPerspBigLeftInk   (pM, dSclera, browLift, browFurrow, lidOpenBoost, tiltM)) - inkWeightDelta;

    float2 pSh = p - float2(0.045f, -0.065f);
    float2 pShM = float2(pSh.x * mirrorX, pSh.y);
    float2 qSh = float2(0.0f);
    float uSh = 0.0f, lSh = 0.0f, ueSh = 0.0f;
    bool shSmall = (pShM.x > 0.635f);
    float dSclSh = shSmall
        ? sdPerspSmallRightSclera(pShM, browLift, browFurrow, lidOpenBoost, qSh, uSh, lSh, ueSh)
        : sdPerspBigLeftSclera   (pShM, browLift, browFurrow, lidOpenBoost, qSh, uSh, lSh, ueSh);
    float dInkSh = (shSmall
        ? sdPerspSmallRightInk(pShM, dSclSh, browLift, browFurrow, lidOpenBoost, tiltM)
        : sdPerspBigLeftInk   (pShM, dSclSh, browLift, browFurrow, lidOpenBoost, tiltM)) - inkWeightDelta;
    float rawShadow = 1.0f - smoothstep(-0.04f, 0.16f, dInkSh);

    float inkMask    = 1.0f - smoothstep(-aa, aa, dInk);
    float scleraMask = 1.0f - smoothstep(-aa, aa, dSclera);

    float eyeScale = isSmallEye ? 0.50f : 1.0f;
    float inkDepth = clamp(-dInk / (0.22f * mix(0.60f, 1.0f, eyeScale)), 0.0f, 1.0f);
    float browBand = smoothstep(0.04f, 0.52f, inkDepth) * (1.0f - smoothstep(0.52f, 1.0f, inkDepth));
    float upperArch = isSmallEye ? smoothstep(-0.45f, 0.18f, p.y) : smoothstep(-0.20f, 1.15f, p.y);
    float browSheen = browBand * upperArch * (1.0f - scleraMask);

    float outerRimBand = (1.0f - smoothstep(0.0f, (0.046f * mix(0.70f, 1.0f, eyeScale)) + aa, -dInk)) * (1.0f - lightTheme);
    float2 eyeMid = isSmallEye ? float2(1.42f * mirrorX, -0.42f) : float2(-0.85f * mirrorX, -0.05f);
    float rimKey = 0.52f + 0.48f * clamp(dot(normalize(p - eyeMid + float2(1e-4f)), normalize(float2(-0.55f, 0.83f))), -0.35f, 1.0f);

    float3 inkArt = mix(inkCore, inkSheen, browSheen * mix(0.48f, 0.52f, lightTheme));
    inkArt = mix(inkArt, inkRim, outerRimBand * 0.44f * rimKey);

    float3 eyeInterior = inkCore;
    if (scleraMask > 0.001f) {
        // Restore world-handed qEye.x for unified upper-left key light shading.
        float2 qEye = float2(qEyeM.x * mirrorX, qEyeM.y);
        float uEye = rightDominant ? (1.0f - uEyeM) : uEyeM;

        float2 qCenter = isSmallEye ? float2(-0.01f * mirrorX, -0.12f) : float2(-0.06f * mirrorX, -0.24f);
        float2 qRadii  = isSmallEye ? float2( 0.60f,  0.29f) : float2( 1.24f,  0.56f);
        float2 qNorm = clamp((qEye - qCenter) / qRadii, float2(-1.1f), float2(1.1f));

        float r2 = min(dot(qNorm, qNorm), 0.98f);
        float dome = sqrt(max(0.0f, 1.0f - r2));
        float3 nSclera = normalize(float3(qNorm.x * 0.82f, qNorm.y * 0.82f, dome + 0.40f));
        float lightSclera = clamp(0.55f + 0.45f * dot(nSclera, normalize(float3(-0.35f, 0.48f, 0.80f))), 0.0f, 1.0f);
        float rimAO = smoothstep(0.0f, 0.22f * mix(0.55f, 1.0f, eyeScale), -dSclera);
        float3 sclera = mix(scleraShade, scleraBright, 0.36f + 0.64f * lightSclera * (0.50f + 0.50f * rimAO));

        float2 gSph = om.gaze * rsqrt(1.0f + 0.35f * dot(om.gaze, om.gaze)) * 1.16f;

        float2 eCenter = isSmallEye ? float2(1.44f * mirrorX, -0.45f) : float2(-0.87f * mirrorX, -0.16f);
        float yTravel = isSmallEye ? (gSph.y > 0.0f ? 0.088f : 0.115f)
                                   : (gSph.y > 0.0f ? 0.115f : 0.235f);
        float xTravel = isSmallEye ? 0.24f : 0.44f;

        float tiltFollow = 0.0f;
        if (!rightDominant) {
            float rightPlunge = smoothstep(0.0f, 1.0f, gSph.x) * gSph.x;
            tiltFollow = isSmallEye ? (0.062f * gSph.x)
                                    : (-0.105f * gSph.x - 0.105f * rightPlunge);
        } else {
            float leftPlunge   = smoothstep(0.0f, 1.0f, -gSph.x) * (-gSph.x);
            float leftUpClear  = leftPlunge * smoothstep(0.0f, 0.80f, gSph.y);
            float rightUpClear = smoothstep(0.0f, 1.0f, gSph.x) * gSph.x * smoothstep(0.0f, 0.80f, gSph.y);
            tiltFollow = (!isSmallEye) ? (0.105f * gSph.x - 0.140f * leftPlunge - 0.080f * leftUpClear)
                                       : (-0.062f * gSph.x - 0.040f * rightUpClear);
        }
        float2 pupilCenter = eCenter + float2(gSph.x * xTravel, gSph.y * yTravel + tiltFollow);

        float2 rel = p - pupilCenter;
        float2 perspScale = isSmallEye ? float2(1.15f, 1.0f) : float2(1.0f, 1.0f);
        float2 relP = rel * perspScale;

        float gMag = min(length(gSph), 1.0f);
        float2 gDir = gMag > 1e-4f ? gSph / gMag : float2(1.0f, 0.0f);
        float squash = 1.0f / (1.0f - 0.15f * gMag * gMag);
        float2 relForeshort = relP + gDir * (dot(relP, gDir) * (squash - 1.0f));

        float irisR = isSmallEye ? 0.225f : 0.460f;
        float rIris = length(relForeshort);
        float irisMask = 1.0f - smoothstep(irisR - aa, irisR + aa, rIris);
        float lightKeep = 0.0f;

        if (irisMask > 0.001f) {
            float rN = clamp(rIris / irisR, 0.0f, 1.0f);
            float ang = atan2(relForeshort.y, relForeshort.x + 1e-5f);

            float3 irisDark, irisMid, irisGlow, limbal;
            if (u.irisColor.a > 0.5f) {
                CustomIrisPalette pal = deriveCustomIrisPalette(u.irisColor.rgb, bg, lightTheme);
                irisDark = pal.dark; irisMid = pal.mid; irisGlow = pal.glow; limbal = pal.limbal;
            } else {
                irisDark = mix(float3(0.24f, 0.038f, 0.048f), mix(float3(0.46f, 0.10f, 0.12f), bg, 0.22f), lightTheme);
                irisMid  = mix(float3(0.58f, 0.088f, 0.095f), mix(float3(0.78f, 0.12f, 0.14f), bg, 0.20f), lightTheme);
                irisGlow = mix(float3(0.90f, 0.23f,  0.17f),  mix(float3(0.96f, 0.26f, 0.19f), bg, 0.14f), lightTheme);
                limbal   = mix(float3(0.11f, 0.020f, 0.026f), mix(float3(0.28f, 0.08f, 0.10f), bg, 0.26f), lightTheme);
            }

            float upperShade = sstep(0.55f, -0.65f, relForeshort.y / irisR);
            float streaks = 0.5f + 0.5f * cos(ang * 18.0f + 1.4f * sin(ang * 6.0f));
            float3 irisCol = mix(irisDark, irisMid, 0.30f + 0.70f * upperShade);
            irisCol = mix(irisCol, irisGlow, 0.58f * (upperShade * upperShade) * (0.65f + 0.35f * streaks) * smoothstep(0.30f, 0.85f, rN));
            irisCol *= 0.90f + 0.14f * streaks;

            float limbalRing = smoothstep(0.75f, 0.92f, rN);
            irisCol = mix(irisCol, limbal, 0.88f * limbalRing);

            float pupilBase = isSmallEye ? 0.106f : 0.215f;
            float pupilScale = isSmallEye ? 0.49f : 1.0f;
            float pupilR = pupilBase + (0.022f * om.directContact - 0.016f * max(om.startle, 0.0f)) * pupilScale;
            float pupilMask = 1.0f - smoothstep(pupilR - aa, pupilR + aa, rIris);
            float3 pupilCol = mix(float3(0.032f, 0.022f, 0.026f), mix(bg, float3(0.06f, 0.055f, 0.07f), 0.66f), lightTheme);
            irisCol = mix(irisCol, pupilCol, pupilMask);

            float gScale = isSmallEye ? 0.63f : 1.26f;
            float2 relCornea = rel + gSph * 0.032f * gScale;
            float2 g1 = relCornea - float2(-0.105f, 0.118f) * gScale;
            float2 g1Rot = float2(0.84f * g1.x - 0.54f * g1.y, 0.54f * g1.x + 0.84f * g1.y);
            float glint1 = 1.0f - smoothstep(0.082f * gScale - aa, 0.082f * gScale + aa, length(g1Rot / float2(0.82f, 1.16f)));
            float glint2 = 1.0f - smoothstep(0.033f * gScale - aa, 0.033f * gScale + aa, length(relCornea - float2(0.098f, -0.098f) * gScale));

            float3 glintCol = mix(float3(0.96f, 0.93f, 0.93f), float3(0.995f, 0.99f, 0.99f), lightTheme);
            irisCol = mix(irisCol, glintCol, mix(0.88f, 0.94f, lightTheme) * glint1);
            irisCol = mix(irisCol, glintCol, mix(0.66f, 0.74f, lightTheme) * glint2);
            lightKeep = max(max(glint1, glint2 * 0.85f) * 0.92f, pupilMask * 0.55f) * irisMask * lightTheme;

            sclera = mix(sclera, irisCol, irisMask);
        }

        float eyeBlink = isRight ? om.blinkR : om.blinkL;
        float lidArch  = pow(max(sin(3.14159265f * uEye), 1e-5f), 0.58f);
        float lidDown   = (0.072f * max(0.0f, -gSph.y) + 0.018f * om.directContact) * eyeScale * lidArch;
        float lidSquint = (0.036f * max(0.0f,  gSph.y) + 0.015f * om.directContact) * eyeScale * lidArch;

        float restUpper = upperQy - lidDown;
        float restLower = lowerQy - 0.025f * eyeScale + lidSquint;
        float meetQ = mix(lowerQy, upperQy, 0.30f) - 0.025f * eyeScale * sin(3.14159265f * uEye);

        float curUpper = mix(restUpper, meetQ, eyeBlink);
        float curLower = mix(restLower, meetQ, eyeBlink);

        float shadowW = 0.24f * mix(0.55f, 1.0f, eyeScale);
        float lidShadowBand = smoothstep(curUpper - shadowW, curUpper + 0.025f * eyeScale, qEye.y);
        sclera *= 1.0f - (mix(0.32f, 0.26f, lightTheme) + 0.10f * eyeBlink) * lidShadowBand * (1.0f - lightKeep);

        float lidSpan = max(upperQy - lowerQy, 0.05f);
        float lidV = clamp((qEye.y - curUpper) / lidSpan, 0.0f, 1.0f);
        float lidShade = clamp(0.38f + 0.44f * lightSclera + 0.22f * sin(3.14159265f * lidV), 0.0f, 1.0f);
        float3 upperLidCol = mix(lidBase, lidHi, lidShade);
        float3 lowerLidCol = mix(lidBase * 0.86f, lidHi * 0.90f, clamp(0.32f + 0.48f * lightSclera, 0.0f, 1.0f));
        float upperCover = smoothstep(curUpper - aa, curUpper + aa, qEye.y);
        float lowerCover = 1.0f - smoothstep(curLower - aa, curLower + aa, qEye.y);

        float cornerTaper = smoothstep(0.0f, 0.13f, uEye) * sstep(1.0f, 0.87f, uEye);
        float gapOpen = max(0.0f, curUpper - curLower);
        float activeLid = smoothstep(0.02f, 0.12f, eyeBlink + max(0.0f, -gSph.y) * 0.20f);
        float upperLashW = (0.044f * mix(0.62f, 1.0f, eyeScale)) * (0.30f + 0.70f * cornerTaper);
        float lowerLashW = (0.024f * mix(0.62f, 1.0f, eyeScale)) * (0.30f + 0.70f * cornerTaper);
        float upperLash = (1.0f - smoothstep(0.0f, upperLashW + aa, abs(qEye.y - curUpper))) * activeLid;
        float lowerLash = (1.0f - smoothstep(0.0f, lowerLashW + aa, abs(qEye.y - curLower)))
                        * smoothstep(0.10f, 0.28f, eyeBlink) * smoothstep(0.03f * eyeScale, 0.16f * eyeScale, gapOpen);

        eyeInterior = mix(sclera, lowerLidCol, lowerCover);
        eyeInterior = mix(eyeInterior, upperLidCol, upperCover);
        eyeInterior = mix(eyeInterior, inkCore, clamp(max(upperLash, lowerLash * 0.75f), 0.0f, 1.0f) * mix(1.0f, 0.84f, lightTheme));
    }

    float shadowAmt = rawShadow * mix(0.38f * 0.50f, 0.34f, lightTheme);
    float3 eyeComp = mix(inkArt, eyeInterior, scleraMask);
    float3 scene = bg;
    scene = mix(scene, shCol, shadowAmt);
    scene = mix(scene, eyeComp, max(inkMask, scleraMask));

    sceneOut = scene;
    opacityOut = max(max(inkMask, scleraMask), shadowAmt);
}

// MARK: - Style 6: Cocked-Eyebrow NO FEAR Eyes (`nofear-cocked.glsl`)

inline float2 toEyeCanon(float2 p, float2 mid, float ang, float flipX) {
    float2 r = rotCCW(p - mid, -ang);
    return float2(r.x * flipX, r.y);
}

inline float sdCanonicalOuter(float2 q, float browFlex) {
    float2 qb = q;
    qb.y -= browFlex * smoothstep(-0.10f, 0.36f, q.y);

    float uc = clamp(qb.x, -1.50f, 1.50f);
    float vbOut  = ((-0.052f * uc + 0.542f) * uc + 0.102f) * uc - 0.930f;
    float dvbOut = (-0.156f * uc + 1.084f) * uc + 0.102f;
    float dBotOut = (vbOut - qb.y) * rsqrt(1.0f + dvbOut * dvbOut);

    float vtOut  = (-0.062f * uc - 0.068f) * uc + 0.422f;
    float dvtOut = -0.124f * uc - 0.068f;
    float dTopOut = (qb.y - vtOut) * rsqrt(1.0f + dvtOut * dvtOut);

    float dLeftCap  = -1.185f - qb.x;
    float dRightCap =  qb.x - 1.180f;
    float dTopLeft  = smax(dTopOut, dLeftCap, 0.220f);
    float dMain = smax(smax(dBotOut, dTopLeft, 0.040f), dRightCap, 0.040f);

    float2 dO = udBezierT(qb, float2(-1.362f, -0.022f), float2(-1.305f, 0.232f), float2(-0.76f, 0.220f));
    float rO = 0.158f + 0.038f * smoothstep(0.0f, 0.72f, dO.y);
    float dOverhang = dO.x - rO;

    float2 dH = udBezierT(qb, float2(0.86f, -0.06f), float2(1.358f, 0.200f), float2(1.280f, 0.532f));
    float tH = dH.y;
    float rH = mix(0.175f, 0.056f, smoothstep(0.20f, 1.0f, tH)) + 0.038f * sin(3.14159265f * tH);
    float dHook = dH.x - rH;

    float dOut = smin(dMain, dHook, 0.175f);
    float kOver = mix(0.024f, 0.088f, smoothstep(-0.04f, 0.22f, qb.y));
    dOut = smin(dOut, dOverhang, kOver);
    return dOut;
}

inline float sdCanonicalAperture(
    float2 q,
    float lidOpen,
    thread float &vTop,
    thread float &vBot,
    thread float &dvTop,
    thread float &dvBot
) {
    constexpr float L = 0.946f;
    float xN = q.x / L;
    float xN2 = xN * xN;
    float env = 1.0f - xN2;

    float topBase = 0.116f + lidOpen;
    float topPoly = topBase + 0.026f * xN + 0.040f * xN2;
    vTop  = env * topPoly;
    dvTop = (-2.0f * xN * topPoly + env * (0.026f + 0.080f * xN)) / L;

    float botPoly = -0.646f * (1.0f + 0.030f * xN2);
    vBot  = env * botPoly;
    dvBot = (-2.0f * xN * botPoly + env * (-0.646f * 0.060f * xN)) / L;

    float dTop = (q.y - vTop) * rsqrt(1.0f + dvTop * dvTop);
    float dBot = (vBot - q.y) * rsqrt(1.0f + dvBot * dvBot);
    return max(dTop, dBot);
}

inline void evalNoFearCocked(
    constant NoFearPreviewUniforms &u,
    float2 fragCoord,
    thread float3 &sceneOut,
    thread float &opacityOut,
    thread float &lightThemeOut
) {
    float2 middle = 0.5f * u.resolution;
    float scale = min(0.120f * u.resolution.x, 0.215f * u.resolution.y) * clamp(u.eyeScale, 0.65f, 1.45f);
    float aa = 1.15f / scale;

    float2 pRaw = float2(fragCoord.x - middle.x, middle.y - fragCoord.y) / scale;

    float2 bridgeLocal = float2(0.24f, -0.23f);
    float2 bridgePx = middle + float2(bridgeLocal.x * scale, -bridgeLocal.y * scale);

    OculomotorState om = computeOculomotor(u, middle, scale, bridgePx, float2(1.50f, 1.12f), float2(1.60f, 1.22f));

    float2 faceShift = om.headGaze * float2(0.055f, 0.036f) + float2(0.0f, 0.009f * om.breath);
    float2 p = pRaw - faceShift;

    float exprLift   = 0.038f * max(0.0f, om.headGaze.y) + 0.042f * om.startle + 0.006f * om.breath;
    float exprFurrow = 0.025f * max(0.0f, -om.headGaze.y) + 0.016f * om.directContact;
    float browFlexL  = exprLift * 0.75f - exprFurrow - 0.042f * om.blinkL;
    float browFlexR  = exprLift * 1.15f - exprFurrow * 0.75f - 0.042f * om.blinkR;

    float2 midL  = float2(-1.050f, -0.778f + 0.018f * exprLift);
    float angL = -0.3258f - 0.018f * exprFurrow + 0.014f * om.headGaze.x;

    float2 midR  = float2( 1.520f,  0.321f + 0.036f * exprLift);
    float angR =  1.1411f + 0.024f * exprLift - 0.016f * exprFurrow + 0.012f * om.headGaze.x;

    float2 qL = toEyeCanon(p, midL, angL,  1.0f);
    float2 qR = toEyeCanon(p, midR, angR, -1.0f);

    float inkWeightDelta = (clamp(u.browIntensity, 0.4f, 1.6f) - 1.0f) * 0.020f;
    float dOutL = sdCanonicalOuter(qL, browFlexL) - inkWeightDelta;
    float dOutR = sdCanonicalOuter(qR, browFlexR) - inkWeightDelta;

    bool isRight = (dOutR < dOutL);
    float dOut = isRight ? dOutR : dOutL;
    float2 q = isRight ? qR : qL;
    float2 eyeMid = isRight ? midR : midL;
    float eyeAng = isRight ? angR : angL;
    float eyeFlip = isRight ? -1.0f : 1.0f;
    float eyeBlink = isRight ? om.blinkR : om.blinkL;

    float3 bg = u.backgroundColor.rgb;
    float3 fg = u.foregroundColor.rgb;
    float lightTheme = smoothstep(0.32f, 0.76f, dot(bg, float3(0.21f, 0.72f, 0.07f)));
    lightThemeOut = lightTheme;

    float2 pSh = p - mix(float2(0.068f, -0.088f), float2(0.048f, -0.064f), lightTheme);
    float dShL = sdCanonicalOuter(toEyeCanon(pSh, midL, angL,  1.0f), browFlexL) - inkWeightDelta;
    float dShR = sdCanonicalOuter(toEyeCanon(pSh, midR, angR, -1.0f), browFlexR) - inkWeightDelta;
    float dAllSh = min(dShL, dShR);
    float rawShadow = 1.0f - smoothstep(-0.04f, 0.16f, dAllSh);

    float3 lightInkTarget = mix(float3(0.06f, 0.07f, 0.09f), fg * 0.45f, 0.38f);
    float3 lightInkCore   = mix(bg, lightInkTarget, 0.44f);
    float3 lightInkSheen  = mix(bg, lightInkTarget, 0.24f);
    float3 lightScleraHi  = mix(bg, float3(1.0f), 0.55f);
    float3 lightScleraSh  = mix(bg * 0.72f, mix(bg, fg, 0.28f), 0.35f);
    float3 lightLidBase   = mix(bg * 0.74f, mix(bg, fg, 0.28f), 0.40f);
    float3 lightLidHi     = mix(bg * 0.90f, mix(bg, fg, 0.12f), 0.40f);

    float3 inkCore  = mix(mix(bg * 0.18f, float3(0.012f, 0.015f, 0.021f), 0.88f), lightInkCore, lightTheme);
    float3 inkSheen = mix(mix(bg, fg, 0.17f), lightInkSheen, lightTheme);
    float3 inkRim   = mix(mix(bg, fg, 0.28f), lightInkSheen, lightTheme);
    applyObsidianInkCustomization(u, lightTheme, inkCore, inkSheen, inkRim);

    float3 scleraBright = mix(mix(bg, mix(fg, float3(0.88f, 0.93f, 0.94f), 0.48f), 0.68f), lightScleraHi, lightTheme);
    float3 scleraShade  = mix(mix(bg, float3(0.28f, 0.36f, 0.42f), 0.48f), lightScleraSh, lightTheme);
    float3 lidBase = mix(mix(bg, fg, 0.16f), lightLidBase, lightTheme);
    float3 lidHi   = mix(mix(bg, fg, 0.29f), lightLidHi, lightTheme);
    float3 shCol   = mix(float3(0.015f, 0.020f, 0.028f), bg * 0.66f, lightTheme);

    float outerMask = 1.0f - smoothstep(-aa, aa, dOut);
    float3 eyeArt = inkCore;

    if (outerMask > 0.001f) {
        float inkDepth = clamp(-dOut / 0.24f, 0.0f, 1.0f);
        float browRidge = smoothstep(0.05f, 0.44f, q.y) * smoothstep(0.06f, 0.55f, inkDepth)
                        * (1.0f - smoothstep(0.55f, 1.0f, inkDepth));
        float outerRim = (1.0f - smoothstep(0.0f, 0.052f + aa, -dOut)) * (1.0f - lightTheme);
        float2 keyDir = normalize(float2(-0.55f, 0.83f));
        float rimLight = 0.55f + 0.45f * clamp(dot(normalize(p - eyeMid + float2(1e-4f)), keyDir), -0.4f, 1.0f);

        float3 brushInk = mix(inkCore, inkSheen, browRidge * mix(0.46f, 0.52f, lightTheme));
        brushInk = mix(brushInk, inkRim, outerRim * 0.44f * rimLight);

        float lidOpenBoost = 0.036f * max(0.0f, om.gaze.y) + 0.034f * om.startle;
        float vTop = 0.0f, vBot = 0.0f, dvTop = 0.0f, dvBot = 0.0f;
        float dAp = sdCanonicalAperture(q, lidOpenBoost, vTop, vBot, dvTop, dvBot);
        float innerMask = 1.0f - smoothstep(-aa, aa, dAp);

        eyeArt = brushInk;
        if (innerMask > 0.001f) {
            float2 qNorm = clamp(float2(q.x / 0.96f, (q.y + 0.25f) / 0.52f), float2(-1.05f), float2(1.05f));
            float2 nXYWorld = rotCCW(float2(qNorm.x * eyeFlip, qNorm.y), eyeAng);
            float r2 = min(dot(qNorm, qNorm), 0.96f);
            float dome = sqrt(max(0.0f, 1.0f - r2));
            float3 nSclera = normalize(float3(nXYWorld * 0.78f, dome + 0.46f));
            float lightSclera = clamp(0.56f + 0.44f * dot(nSclera, normalize(float3(-0.35f, 0.48f, 0.80f))), 0.0f, 1.0f);
            float rimAO = smoothstep(0.0f, 0.22f, -dAp);
            float3 sclera = mix(scleraShade, scleraBright, 0.42f + 0.58f * lightSclera * (0.56f + 0.44f * rimAO));

            float2 gSph = om.gaze * rsqrt(1.0f + 0.35f * dot(om.gaze, om.gaze)) * 1.16f;
            float2 gRot = rotCCW(gSph, -eyeAng);
            float2 gCanon = float2(gRot.x * eyeFlip, gRot.y);

            float travelU = 0.45f;
            float uOff = gCanon.x * travelU;
            float uRatio = clamp(abs(uOff) / 0.54f, 0.0f, 1.0f);
            float cornerTuck = 1.0f - 0.34f * uRatio * uRatio;
            float travelV = (gCanon.y >= 0.0f ? 0.120f : 0.230f) * cornerTuck;
            float2 irisCanon = float2(0.028f + uOff, -0.070f + gCanon.y * travelV);

            float xI = clamp(irisCanon.x / 0.946f, -0.74f, 0.74f);
            float envI = 1.0f - xI * xI;
            float vTopI = envI * ((0.116f + lidOpenBoost) + 0.026f * xI + 0.040f * xI * xI);
            float vBotI = envI * (-0.646f * (1.0f + 0.030f * xI * xI));
            irisCanon.y = clamp(irisCanon.y, vBotI + 0.265f, vTopI - 0.152f);

            float2 irisWorld = eyeMid + rotCCW(float2(irisCanon.x * eyeFlip, irisCanon.y), eyeAng);
            float2 relWorld = p - irisWorld;

            float gMag = min(length(gSph), 1.0f);
            float2 gDir = gMag > 1e-4f ? gSph / gMag : float2(1.0f, 0.0f);
            float squash = 1.0f / (1.0f - 0.14f * gMag * gMag);
            float2 relForeshort = relWorld + gDir * (dot(relWorld, gDir) * (squash - 1.0f));

            constexpr float L = 0.946f;
            float xN = clamp(q.x / L, -1.0f, 1.0f);
            float env = 1.0f - xN * xN;
            float lidDown = (0.115f * max(0.0f, -gSph.y) + 0.022f * om.directContact) * env;
            float lidSquint = (0.042f * max(0.0f, gSph.y) + 0.018f * om.directContact) * env;
            float restTop = vTop - lidDown;
            float restBot = vBot + lidSquint;

            float meetV = mix(vBot, vTop, 0.24f) - 0.032f * env;
            float curTop = mix(restTop, meetV, eyeBlink);
            float curBot = mix(restBot, meetV, eyeBlink);

            float bandDepth = (0.252f + 0.045f * eyeBlink) * (0.50f + 0.50f * sqrt(max(env, 0.0f)));
            float distBelowTop = curTop - q.y;
            float crispBand = 1.0f - smoothstep(bandDepth - 0.028f, bandDepth + 0.032f, distBelowTop);
            float softGrad  = 1.0f - smoothstep(0.0f, bandDepth * 1.45f, distBelowTop);
            float upperShadowMask = clamp(0.82f * crispBand + 0.18f * softGrad, 0.0f, 1.0f);

            float scleraBandDark = mix(0.25f, 0.22f, lightTheme);
            sclera *= 1.0f - (scleraBandDark + 0.08f * eyeBlink) * upperShadowMask;

            float irisR = 0.386f;
            float rIris = length(relForeshort);
            float irisMask = 1.0f - smoothstep(irisR - aa, irisR + aa, rIris);

            if (irisMask > 0.001f) {
                float rN = clamp(rIris / irisR, 0.0f, 1.0f);
                float ang = atan2(relForeshort.y, relForeshort.x + 1e-5f);

                float3 irisDark, irisMid, irisGlow, limbal;
                if (u.irisColor.a > 0.5f) {
                    CustomIrisPalette pal = deriveCustomIrisPalette(u.irisColor.rgb, bg, lightTheme);
                    irisDark = pal.dark; irisMid = pal.mid; irisGlow = pal.glow; limbal = pal.limbal;
                } else {
                    irisDark = mix(float3(0.24f, 0.034f, 0.044f), mix(float3(0.46f, 0.10f, 0.12f), bg, 0.22f), lightTheme);
                    irisMid  = mix(float3(0.60f, 0.080f, 0.088f), mix(float3(0.78f, 0.12f, 0.14f), bg, 0.20f), lightTheme);
                    irisGlow = mix(float3(0.90f, 0.21f,  0.16f),  mix(float3(0.96f, 0.26f, 0.19f), bg, 0.14f), lightTheme);
                    limbal   = mix(float3(0.11f, 0.018f, 0.024f), mix(float3(0.28f, 0.08f, 0.10f), bg, 0.26f), lightTheme);
                }

                float upperShade = sstep(0.55f, -0.65f, relForeshort.y / irisR);
                float streaks = 0.5f + 0.5f * cos(ang * 18.0f + 1.4f * sin(ang * 6.0f));
                float3 irisCol = mix(irisDark, irisMid, 0.32f + 0.68f * upperShade);
                irisCol = mix(irisCol, irisGlow, 0.58f * (upperShade * upperShade) * (0.65f + 0.35f * streaks) * smoothstep(0.30f, 0.85f, rN));
                irisCol *= 0.90f + 0.14f * streaks;

                irisCol *= 1.0f - (mix(0.38f, 0.24f, lightTheme) + 0.10f * eyeBlink) * upperShadowMask;

                float limbalRing = smoothstep(0.76f, 0.93f, rN);
                irisCol = mix(irisCol, limbal, 0.88f * limbalRing);

                float pupilR = 0.180f + 0.018f * om.directContact - 0.015f * max(om.startle, 0.0f);
                float pupilMask = 1.0f - smoothstep(pupilR - aa, pupilR + aa, rIris);
                float3 pupilCol = mix(float3(0.032f, 0.022f, 0.026f), mix(bg, float3(0.06f, 0.055f, 0.07f), 0.66f), lightTheme);
                irisCol = mix(irisCol, pupilCol, pupilMask);

                float2 relCornea = relWorld + gSph * 0.032f;
                float2 g1 = relCornea - float2(-0.105f, 0.115f);
                float2 g1Rot = float2(0.84f * g1.x - 0.54f * g1.y, 0.54f * g1.x + 0.84f * g1.y);
                float glint1 = 1.0f - smoothstep(0.080f - aa, 0.080f + aa, length(g1Rot / float2(0.80f, 1.18f)));
                float glint2 = 1.0f - smoothstep(0.034f - aa, 0.034f + aa, length(relCornea - float2(0.102f, -0.098f)));

                float cR = length(relCornea);
                float cAng = atan2(relCornea.y, relCornea.x + 1e-5f);
                float crescentRing = 1.0f - smoothstep(0.010f, 0.022f + aa, abs(cR - 0.255f));
                float crescentArc  = smoothstep(-1.45f, -1.05f, cAng) * (1.0f - smoothstep(-0.32f, 0.05f, cAng));
                float glint3 = crescentRing * crescentArc * mix(0.52f, 0.58f, lightTheme);

                float3 glintCol = mix(float3(0.95f, 0.92f, 0.92f), float3(0.995f, 0.99f, 0.99f), lightTheme);
                irisCol = mix(irisCol, glintCol, mix(0.90f, 0.94f, lightTheme) * glint1);
                irisCol = mix(irisCol, glintCol, mix(0.68f, 0.74f, lightTheme) * glint2);
                irisCol = mix(irisCol, glintCol, glint3);

                sclera = mix(sclera, irisCol, irisMask);
            }

            float dSlopeTop = rsqrt(1.0f + dvTop * dvTop);
            float dSlopeBot = rsqrt(1.0f + dvBot * dvBot);
            float distTop = (q.y - curTop) * dSlopeTop;
            float distBot = (curBot - q.y) * dSlopeBot;

            float3 upperLidCol = mix(lidBase, lidHi, clamp(0.50f + 0.50f * lightSclera, 0.0f, 1.0f));
            float foldX = max(distTop, 0.0f) / 0.16f;
            float lidFold = exp(-(foldX * foldX)) * 0.16f * eyeBlink;
            upperLidCol *= 1.0f - lidFold;
            float3 lowerLidCol = mix(lidBase * 0.88f, lidHi * 0.92f, clamp(0.35f + 0.50f * lightSclera, 0.0f, 1.0f));
            float upperCover = smoothstep(-aa, aa, distTop);
            float lowerCover = smoothstep(-aa, aa, distBot);

            float gapOpen = max(0.0f, curTop - curBot);
            float cornerW = 0.72f + 0.28f * sqrt(max(env, 0.0f));
            float upperLashW = mix(0.042f, 0.058f, eyeBlink) * cornerW;
            float upperLash = (1.0f - smoothstep(0.0f, upperLashW + aa, abs(distTop)))
                            * smoothstep(0.0f, 0.06f, eyeBlink + max(0.0f, -gSph.y) + 0.04f);
            float lowerLash = (1.0f - smoothstep(0.0f, 0.026f * cornerW + aa, abs(distBot)))
                            * smoothstep(0.12f, 0.30f, eyeBlink) * smoothstep(0.05f, 0.22f, gapOpen);

            float3 eyeInterior = mix(sclera, lowerLidCol, lowerCover);
            eyeInterior = mix(eyeInterior, upperLidCol, upperCover);
            eyeInterior = mix(eyeInterior, inkCore, clamp(max(upperLash, lowerLash * 0.72f), 0.0f, 1.0f) * mix(1.0f, 0.84f, lightTheme));
            eyeArt = mix(brushInk, eyeInterior, innerMask);
        }
    }

    float shadowAmt = rawShadow * mix(0.46f, 0.34f, lightTheme);
    float3 scene = bg;
    scene = mix(scene, shCol, shadowAmt);
    scene = mix(scene, eyeArt, outerMask);

    sceneOut = scene;
    opacityOut = max(outerMask, shadowAmt);
}

// MARK: - Style 7 Renderer: Cowsay ASCII (`cowsay -f eyes` 48x9 matrix + expressive ASCII pupils)

constant uint ASCII_GRID[72] = {
    0x00000000u, 0x00000000u, 0x00000000u, 0x00000000u, 0x00000000u, 0x02000000u, 0x06318c42u, 0x00110c63u,
    0x06318400u, 0x00008863u, 0x00000000u, 0x00000000u, 0x00000000u, 0x04100000u, 0x06318c63u, 0x06318c63u,
    0x08421000u, 0x06318c63u, 0x00000001u, 0x00000000u, 0x00000000u, 0x06318c41u, 0x14318c63u, 0x0a529ce7u,
    0x00000000u, 0x107314a2u, 0x00000863u, 0x00000000u, 0x06310400u, 0x14818c63u, 0x0a5294e7u, 0x165294a5u,
    0x00000000u, 0x125294a5u, 0x0021a0e9u, 0x02000000u, 0x14318c6cu, 0x1a5294a7u, 0x0a5294a5u, 0x009294a5u,
    0x00000000u, 0x0a5294a5u, 0x10a294a5u, 0x06310000u, 0x0a5294eau, 0x0a5294a5u, 0x0a52b8a5u, 0x00003ca5u,
    0x00000000u, 0x0b1294b0u, 0x245294a5u, 0x0a000000u, 0x0a5294a5u, 0x0a5294a5u, 0x2a52d0a5u, 0x0000000du,
    0x00000000u, 0x2657b400u, 0x005294b4u, 0x2c000000u, 0x0a5294afu, 0x0a5294a5u, 0x0006a717u, 0x00000000u,
    0x00000000u, 0x00000000u, 0x00d6b5a0u, 0x00000000u, 0x1ad68000u, 0x0006b5adu, 0x00000000u, 0x00000000u
};

inline int asciiBaseGlyph(int col, int row) {
    if (col < 0 || col >= 48 || row < 0 || row >= 9) return 0;
    uint word = ASCII_GRID[row * 8 + (col / 6)];
    return int((word >> uint((col % 6) * 5)) & 31u);
}

inline int asciiScleraGlyph(int col, int row) {
    int g = asciiBaseGlyph(col, row);
    // Normalize the 4 static neutral-hole corner glyphs in eyes.cow ('B', '"', '4', 'd')
    // to '$' so the interior sclera stays seamless wherever the dynamic iris glides.
    if ((row == 4 && col == 35) || (row == 5 && col == 38) || (row == 6 && col == 38) || (row == 6 && col == 10)) {
        return 5;
    }
    return g;
}

inline bool isAsciiBrowGlyph(int gid) {
    return (gid == 1 || gid == 2 || gid == 3 || gid == 4 || gid == 12);
}

inline float sdAsciiSeg(float2 p, float2 a, float2 b) {
    float2 pa = p - a;
    float2 ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6f), 0.0f, 1.0f);
    return length(pa - ba * h);
}

inline float sdAsciiArc(float2 p, float2 c, float r, float a0, float a1) {
    float2 q = p - c;
    float mid = 0.5f * (a0 + a1);
    float halfSpan = 0.5f * (a1 - a0);
    float2 dir = float2(cos(mid), sin(mid));
    float2 loc = float2(dot(q, dir), q.y * dir.x - q.x * dir.y);
    loc.y = abs(loc.y);
    float2 sc = float2(cos(halfSpan), sin(halfSpan));
    if (sc.y * loc.x > sc.x * loc.y) {
        return abs(length(loc) - r);
    }
    return length(loc - r * sc);
}

inline float sdAsciiEllipseOutline(float2 p, float2 c, float2 ab) {
    float2 q = (p - c) / ab;
    float len = max(length(q), 1e-5f);
    float k = length(q / ab);
    return abs(len - 1.0f) * len / max(k, 1e-5f);
}

inline float asciiLeftUpperLidRow(float gx) {
    float u = clamp((gx - 12.5f) / 3.5f, 0.0f, 1.0f);
    return mix(3.92f, 4.92f, u);
}

inline float asciiRightUpperLidRow(float gx) {
    float u = clamp((gx - 28.0f) / 5.5f, 0.0f, 1.0f);
    return mix(4.92f, 3.92f, u);
}

inline float sdAsciiGlyph(int id, float2 q) {
    constexpr float PI = 3.14159265f;
    float d = 1e4f;
    switch (id) {
        case 1: // '.'
            return max(0.0f, length(q - float2(0.0f, -0.47f)) - 0.042f);
        case 2: // ':'
            return min(max(0.0f, length(q - float2(0.0f, 0.22f)) - 0.038f),
                       max(0.0f, length(q - float2(0.0f, -0.43f)) - 0.038f));
        case 3: // '!'
            d = sdAsciiSeg(q, float2(0.0f, 0.62f), float2(0.0f, -0.14f));
            return min(d, max(0.0f, length(q - float2(0.0f, -0.47f)) - 0.040f));
        case 4: { // '~' (smooth continuous C1 dual-arc wave)
            float dL = sdAsciiArc(q, float2(-0.16f, 0.0f), 0.16f, 0.0f, PI * 0.88f);
            float dR = sdAsciiArc(q, float2( 0.16f, 0.0f), 0.16f, -PI, -PI * 0.12f);
            return min(dL, dR);
        }
        case 5: { // '$' (smooth G1-tangent S-arcs + vertical bar)
            float topArc = sdAsciiArc(q, float2(0.0f, 0.24f), 0.24f, 0.15f, PI * 1.50f);
            float botArc = sdAsciiArc(q, float2(0.0f, -0.24f), 0.24f, -PI * 0.85f, PI * 0.50f);
            float bar = sdAsciiSeg(q, float2(0.0f, 0.72f), float2(0.0f, -0.68f));
            return min(min(topArc, botArc), bar);
        }
        case 6: // 'N'
            d = sdAsciiSeg(q, float2(-0.27f, -0.56f), float2(-0.27f, 0.62f));
            d = min(d, sdAsciiSeg(q, float2(-0.27f, 0.62f), float2(0.27f, -0.56f)));
            return min(d, sdAsciiSeg(q, float2(0.27f, -0.56f), float2(0.27f, 0.62f)));
        case 7: // 'W'
            d = sdAsciiSeg(q, float2(-0.35f, 0.62f), float2(-0.20f, -0.56f));
            d = min(d, sdAsciiSeg(q, float2(-0.20f, -0.56f), float2(0.0f, 0.26f)));
            d = min(d, sdAsciiSeg(q, float2(0.0f, 0.26f), float2(0.20f, -0.56f)));
            return min(d, sdAsciiSeg(q, float2(0.20f, -0.56f), float2(0.35f, 0.62f)));
        case 8: // 'X'
            return min(sdAsciiSeg(q, float2(-0.28f, 0.62f), float2(0.28f, -0.56f)),
                       sdAsciiSeg(q, float2( 0.28f, 0.62f), float2(-0.28f, -0.56f)));
        case 9: // '#'
            d = sdAsciiSeg(q, float2(-0.16f, -0.54f), float2(-0.09f, 0.60f));
            d = min(d, sdAsciiSeg(q, float2(0.09f, -0.54f), float2(0.16f, 0.60f)));
            d = min(d, sdAsciiSeg(q, float2(-0.33f, 0.21f), float2(0.33f, 0.21f)));
            return min(d, sdAsciiSeg(q, float2(-0.33f, -0.17f), float2(0.33f, -0.17f)));
        case 10: // 'U'
            d = sdAsciiSeg(q, float2(-0.27f, 0.62f), float2(-0.27f, -0.28f));
            d = min(d, sdAsciiSeg(q, float2(0.27f, 0.62f), float2(0.27f, -0.28f)));
            return min(d, sdAsciiArc(q, float2(0.0f, -0.28f), 0.27f, -PI, 0.0f));
        case 11: // 'P'
            d = sdAsciiSeg(q, float2(-0.25f, -0.56f), float2(-0.25f, 0.62f));
            d = min(d, sdAsciiSeg(q, float2(-0.25f, 0.62f), float2(0.04f, 0.62f)));
            d = min(d, sdAsciiSeg(q, float2(-0.25f, 0.04f), float2(0.04f, 0.04f)));
            return min(d, sdAsciiArc(q, float2(0.04f, 0.33f), 0.29f, -0.5f * PI, 0.5f * PI));
        case 12: // '<'
            return min(sdAsciiSeg(q, float2(0.26f, 0.44f), float2(-0.27f, 0.03f)),
                       sdAsciiSeg(q, float2(-0.27f, 0.03f), float2(0.26f, -0.38f)));
        case 13: // double-quote
            return min(sdAsciiSeg(q, float2(-0.13f, 0.64f), float2(-0.13f, 0.24f)),
                       sdAsciiSeg(q, float2( 0.13f, 0.64f), float2( 0.13f, 0.24f)));
        case 14: // '4'
            d = sdAsciiSeg(q, float2(0.15f, 0.62f), float2(0.15f, -0.56f));
            d = min(d, sdAsciiSeg(q, float2(0.15f, 0.62f), float2(-0.30f, -0.15f)));
            return min(d, sdAsciiSeg(q, float2(-0.30f, -0.15f), float2(0.32f, -0.15f)));
        case 15: { // '*'
            float2 c = float2(0.0f, 0.25f);
            d = sdAsciiSeg(q, c + float2(0.0f, -0.27f), c + float2(0.0f, 0.27f));
            d = min(d, sdAsciiSeg(q, c + float2(-0.24f, -0.14f), c + float2(0.24f, 0.14f)));
            return min(d, sdAsciiSeg(q, c + float2(-0.24f, 0.14f), c + float2(0.24f, -0.14f)));
        }
        case 16: // '^'
            return min(sdAsciiSeg(q, float2(-0.26f, 0.14f), float2(0.0f, 0.62f)),
                       sdAsciiSeg(q, float2(0.0f, 0.62f), float2(0.26f, 0.14f)));
        case 17: // 'B'
            d = sdAsciiSeg(q, float2(-0.26f, -0.56f), float2(-0.26f, 0.62f));
            d = min(d, sdAsciiSeg(q, float2(-0.26f, 0.62f), float2(0.02f, 0.62f)));
            d = min(d, sdAsciiSeg(q, float2(-0.26f, 0.05f), float2(0.05f, 0.05f)));
            d = min(d, sdAsciiSeg(q, float2(-0.26f, -0.56f), float2(0.05f, -0.56f)));
            d = min(d, sdAsciiArc(q, float2(0.02f, 0.335f), 0.285f, -0.5f * PI, 0.5f * PI));
            return min(d, sdAsciiArc(q, float2(0.05f, -0.255f), 0.305f, -0.5f * PI, 0.5f * PI));
        case 18: // backslash
            return sdAsciiSeg(q, float2(-0.26f, 0.62f), float2(0.26f, -0.56f));
        case 19: // 'b'
            d = sdAsciiSeg(q, float2(-0.25f, -0.56f), float2(-0.25f, 0.64f));
            return min(d, sdAsciiEllipseOutline(q, float2(0.01f, -0.17f), float2(0.26f, 0.39f)));
        case 20: // 'd'
            d = sdAsciiSeg(q, float2(0.25f, -0.56f), float2(0.25f, 0.64f));
            return min(d, sdAsciiEllipseOutline(q, float2(-0.01f, -0.17f), float2(0.26f, 0.39f)));
        case 21: // 'R'
            d = sdAsciiSeg(q, float2(-0.25f, -0.56f), float2(-0.25f, 0.62f));
            d = min(d, sdAsciiSeg(q, float2(-0.25f, 0.62f), float2(0.04f, 0.62f)));
            d = min(d, sdAsciiSeg(q, float2(-0.25f, 0.04f), float2(0.04f, 0.04f)));
            d = min(d, sdAsciiArc(q, float2(0.04f, 0.33f), 0.29f, -0.5f * PI, 0.5f * PI));
            return min(d, sdAsciiSeg(q, float2(0.02f, 0.04f), float2(0.28f, -0.56f)));
        case 22: // single-quote
            return sdAsciiSeg(q, float2(0.0f, 0.64f), float2(0.0f, 0.24f));
        case 23: // 'o'
            return sdAsciiEllipseOutline(q, float2(0.0f, -0.17f), float2(0.27f, 0.39f));
        case 24: // '+'
            return min(sdAsciiSeg(q, float2(-0.28f, 0.03f), float2(0.28f, 0.03f)),
                       sdAsciiSeg(q, float2(0.0f, -0.28f), float2(0.0f, 0.34f)));
        case 25: // '-'
            return sdAsciiSeg(q, float2(-0.30f, 0.03f), float2(0.30f, 0.03f));
        case 26: // '_'
            return sdAsciiSeg(q, float2(-0.30f, -0.56f), float2(0.30f, -0.56f));
        default:
            return d;
    }
}

inline float3 deriveAsciiThemeColor(float3 baseCol, float3 bg, float lightTheme) {
    float3 c = clamp(baseCol, float3(0.0f), float3(1.0f));
    float luma = dot(c, float3(0.2126f, 0.7152f, 0.0722f));
    float darken = (luma > 0.38f) ? (0.38f / luma) : 0.84f;
    float3 lightCol = clamp(c * darken, float3(0.0f), float3(1.0f));
    return mix(c, mix(lightCol, bg, 0.04f), lightTheme);
}

inline float sdAsciiBox(float2 p, float2 b) {
    float2 d = abs(p) - b;
    return length(max(d, 0.0f)) + min(max(d.x, d.y), 0.0f);
}

inline void evalAsciiPupil(
    float2 q,
    int pupilMode,
    float rStroke,
    float aa,
    float inten,
    float lightTheme,
    float breathGlow,
    float3 mainCol,
    thread float3 &pupilRgb,
    thread float &pupilAlpha
) {
    pupilRgb = mainCol;
    pupilAlpha = 0.0f;
    if (pupilMode <= 0) return;

    float intenT = clamp((inten - 0.4f) / 1.2f, 0.0f, 1.0f);
    float glowBase = mix(0.14f, 0.30f, intenT) * (1.0f - lightTheme) * breathGlow;
    float3 lightInk = mainCol * 0.88f;

    if (pupilMode == 1) { // Minimalist '*' catchlight (centered 6-arm asterisk)
        float2 qs = q * 1.04f;
        float d = sdAsciiSeg(qs, float2(0.0f, -0.35f), float2(0.0f, 0.35f));
        d = min(d, sdAsciiSeg(qs, float2(-0.303f, -0.175f), float2(0.303f, 0.175f)));
        d = min(d, sdAsciiSeg(qs, float2(-0.303f, 0.175f), float2(0.303f, -0.175f)));
        float sr = rStroke * 0.96f;
        float g = 1.0f - smoothstep(sr - aa, sr + aa, d);
        float h = exp(-max(d - sr, 0.0f) * 7.0f) * (glowBase * 1.25f);
        pupilAlpha = clamp(max(g, h), 0.0f, 1.0f);
        float3 darkTint = mix(mainCol, float3(1.0f), 0.62f * g);
        pupilRgb = mix(darkTint, lightInk, lightTheme);
    } else if (pupilMode == 2) { // Subtle pinpoint '·' glint in upper-left of iris
        float dDot = length(q - float2(-0.30f, 0.32f)) - 0.165f;
        float g = 1.0f - smoothstep(-aa, aa, dDot);
        float h = exp(-max(dDot, 0.0f) * 7.5f) * (glowBase * 1.15f);
        pupilAlpha = clamp(max(g, h), 0.0f, 1.0f);
        float3 darkTint = mix(mainCol, float3(1.0f), 0.66f * g);
        pupilRgb = mix(darkTint, lightInk, lightTheme);
    } else { // Ghostty-style terminal block cursor '█' (default = 3)
        float dBox = sdAsciiBox(q, float2(0.30f, 0.50f)) - 0.03f;
        float g = 1.0f - smoothstep(-aa, aa, dBox);
        float h = exp(-max(dBox, 0.0f) * 7.0f) * glowBase;
        pupilAlpha = clamp(max(g, h), 0.0f, 1.0f);
        float3 darkTint = mix(mainCol, float3(1.0f), 0.30f * g);
        pupilRgb = mix(darkTint, lightInk, lightTheme);
    }
}

inline void evalCowsayAscii(
    constant NoFearPreviewUniforms &u,
    float2 fragCoord,
    thread float3 &sceneOut,
    thread float &opacityOut,
    thread float &lightThemeOut
) {
    float2 middle = 0.5f * u.resolution;
    float scale = min(0.125f * u.resolution.x, 0.34f * u.resolution.y) * clamp(u.eyeScale, 0.65f, 1.45f);
    float2 pRaw = float2(fragCoord.x - middle.x, middle.y - fragCoord.y) / scale;

    float2 bridgePx = middle + float2(-0.22f * scale, -0.08f * scale);
    OculomotorState om = computeOculomotor(u, middle, scale, bridgePx, float2(1.45f, 1.05f), float2(1.55f, 1.15f));

    float age = max(0.0f, u.time - u.timeCursorChange);
    float2 drift = microDrift(u.time) * mix(0.45f, 1.0f, smoothstep(0.15f, 1.2f, age));
    float2 steadyGaze = om.gaze - drift;
    float2 steadyHead = om.headGaze - drift * 0.35f;

    float2 faceShift = steadyHead * float2(0.032f, 0.068f);
    float2 p = pRaw - faceShift;

    float3 bg = u.backgroundColor.rgb;
    float lightTheme = smoothstep(0.32f, 0.76f, dot(bg, float3(0.2126f, 0.7152f, 0.0722f)));
    lightThemeOut = lightTheme;

    float3 asciiMain = mix(float3(0.00f, 0.84f, 0.24f), mix(float3(0.08f, 0.09f, 0.11f), bg, 0.04f), lightTheme);
    if (u.irisColor.a > 0.5f) {
        asciiMain = deriveAsciiThemeColor(u.irisColor.rgb, bg, lightTheme);
    }
    float3 asciiBrow = asciiMain;
    if (u.browColor.a > 0.5f) {
        asciiBrow = deriveAsciiThemeColor(u.browColor.rgb, bg, lightTheme);
    }
    float inten = clamp(u.browIntensity, 0.4f, 1.6f);
    float intenT = clamp((inten - 0.4f) / 1.2f, 0.0f, 1.0f);
    float breathGlow = 1.0f + 0.06f * om.breath * (1.0f - lightTheme);

    float cellW = 5.20f / 48.0f;
    float cellAspect = 1.92f;
    float cellH = cellW * cellAspect;

    float gxF = p.x / cellW + 24.4f;
    float gyF = 4.5f - p.y / cellH;

    int col = int(floor(gxF));
    int row = int(floor(gyF));

    float cellPx = max(cellW * scale, 1.0f);
    float aaCell = 1.15f / cellPx;
    float rStroke = 0.072f * mix(0.74f, 1.28f, intenT);
    float glowStr = mix(0.11f, 0.28f, intenT) * (1.0f - lightTheme) * breathGlow;

    float3 accumRgb = float3(0.0f);
    float accumAlpha = 0.0f;

    // Harmonized continuous 3/4-perspective eye centers in grid coordinates (col+0.5, row+0.5).
    float2 lSteadyG = float2(
        clamp(11.50f + steadyGaze.x * 1.65f, 9.75f, 12.85f),
        clamp(5.54f - steadyGaze.y * 0.64f + steadyGaze.x * 0.04f, 4.86f, 6.08f)
    );
    float2 rSteadyG = float2(
        clamp(36.00f + steadyGaze.x * 2.40f, 33.65f, 38.35f),
        clamp(5.53f - steadyGaze.y * 0.65f - steadyGaze.x * 0.05f, 4.88f, 6.06f)
    );
    float2 lCenterG = float2(
        clamp(lSteadyG.x + drift.x * 1.50f, 9.75f, 12.85f),
        clamp(lSteadyG.y - drift.y * 0.45f, 4.84f, 6.10f)
    );
    float2 rCenterG = float2(
        clamp(rSteadyG.x + drift.x * 2.20f, 33.65f, 38.35f),
        clamp(rSteadyG.y - drift.y * 0.50f, 4.86f, 6.08f)
    );

    // Deterministic column-locked symmetric opening anchors:
    // Left eye (3 cols: lCol-1..lCol+1, center lCol+0.5), Right eye (4 cols: rCol-1..rCol+2, center rCol+1.0).
    int lCol = clamp(int(floor(lSteadyG.x)), 9, 12);
    int rCol = clamp(int(floor(rSteadyG.x - 0.5f)), 33, 37);

    bool pixelIsLidSeam = false;

    if (col >= 0 && col < 48 && row >= 0 && row < 9) {
        int baseGid = asciiScleraGlyph(col, row);
        bool browCell = isAsciiBrowGlyph(baseGid);
        bool inLeftSclera = (col >= 6 && col <= 17 && row >= 3 && row <= 7 && baseGid != 0 && !browCell);
        bool inRightSclera = (col >= 22 && col <= 47 && row >= 2 && row <= 7 && baseGid != 0 && !browCell);

        float2 browOffset = browCell ? float2(0.0f, steadyHead.y * 0.24f) : float2(0.0f);
        float2 q = float2(fract(gxF) - 0.5f, (0.5f - fract(gyF)) * cellAspect) - browOffset;

        int gid = baseGid;
        bool isLidSeam = false;

        float eyeBlink = (col < 20) ? om.blinkL : om.blinkR;
        if (eyeBlink > 0.04f && (inLeftSclera || inRightSclera)) {
            float topLid = mix(2.0f, 6.0f, eyeBlink);
            float botLid = mix(7.4f, 6.0f, eyeBlink);
            float rf = float(row);
            if (rf < topLid - 0.50f || rf > botLid + 0.35f) {
                gid = 0;
            } else if (abs(rf - topLid) <= 0.50f && eyeBlink > 0.18f) {
                gid = (eyeBlink > 0.72f) ? 25 : 4;
                isLidSeam = true;
            }
        }
        pixelIsLidSeam = isLidSeam;

        if (gid != 0 && !isLidSeam && eyeBlink < 0.625f && row >= 4 && row <= 6) {
            bool canSculpt = (gid == 5 || gid == 9 || gid == 7 || gid == 10 || gid == 21);
            int dx = 99;
            bool isRightEye = false;
            if (inLeftSclera && col >= 7 && col <= 15) {
                dx = col - lCol;
                isRightEye = false;
            } else if (inRightSclera && col >= 32 && col <= 41) {
                dx = col - rCol;
                isRightEye = true;
            }
            bool inSpan = isRightEye ? (dx >= -1 && dx <= 2) : (dx >= -1 && dx <= 1);
            if (inSpan) {
                bool isOuterL = (dx == -1);
                bool isInner = isRightEye ? (dx == 0 || dx == 1) : (dx == 0);
                if (row == 5) {
                    gid = 0;
                } else if (row == 4) {
                    q.y -= steadyGaze.y * 0.14f;
                    if (isInner) {
                        if (canSculpt) gid = 22;
                    } else if (canSculpt) {
                        gid = 13;
                    }
                } else if (row == 6) {
                    if (isInner) {
                        q.y -= steadyGaze.y * 0.10f;
                        if (canSculpt) gid = 26;
                    } else if (canSculpt) {
                        gid = isOuterL ? 19 : 20;
                    }
                }
            }
        }

        if (gid != 0) {
            float dGlyph = sdAsciiGlyph(gid, q);
            float glyphCov = 1.0f - smoothstep(rStroke - aaCell, rStroke + aaCell, dGlyph);
            float halo = exp(-max(dGlyph - rStroke, 0.0f) * 8.2f) * glowStr;
            float cov = clamp(max(glyphCov, halo), 0.0f, 1.0f);

            float3 glyphCol = browCell ? asciiBrow : asciiMain;
            float3 coreLift = mix(glyphCol, min(glyphCol * 1.10f + float3(0.03f), float3(1.0f)), 0.26f * glyphCov * (1.0f - lightTheme));
            accumRgb = coreLift * cov;
            accumAlpha = cov;
        }
    }

    // Selectable minimalist ASCII pupils centered cleanly inside each sculpted sclera opening.
    int pupilMode = u.asciiPupilStyle;
    if (!pixelIsLidSeam && pupilMode > 0) {
        float2 lCenterP = float2((lCenterG.x - 24.4f) * cellW, (4.5f - lCenterG.y) * cellH);
        float2 rCenterP = float2((rCenterG.x - 24.4f) * cellW, (4.5f - rCenterG.y) * cellH);

        float lTopRow = mix(2.0f, 6.0f, om.blinkL);
        float lBotRow = mix(7.4f, 6.0f, om.blinkL);
        float lBlinkTop = mix(0.0f, lTopRow + 1.00f, smoothstep(0.46f, 0.58f, om.blinkL));
        float lTopLid = max(asciiLeftUpperLidRow(gxF), lBlinkTop);
        float lBotLid = min(7.00f, lBotRow - 0.08f);
        float lEyeVis = (1.0f - smoothstep(0.56f, 0.625f, om.blinkL))
                      * smoothstep(lTopLid - 0.05f, lTopLid + 0.08f, gyF)
                      * (1.0f - smoothstep(lBotLid - 0.10f, lBotLid + 0.05f, gyF));

        float rTopRow = mix(2.0f, 6.0f, om.blinkR);
        float rBotRow = mix(7.4f, 6.0f, om.blinkR);
        float rBlinkTop = mix(0.0f, rTopRow + 1.00f, smoothstep(0.46f, 0.58f, om.blinkR));
        float rTopLid = max(asciiRightUpperLidRow(gxF), rBlinkTop);
        float rBotLid = min(7.00f, rBotRow - 0.08f);
        float rEyeVis = (1.0f - smoothstep(0.56f, 0.625f, om.blinkR))
                      * smoothstep(rTopLid - 0.05f, rTopLid + 0.08f, gyF)
                      * (1.0f - smoothstep(rBotLid - 0.10f, rBotLid + 0.05f, gyF));

        float2 qL = ((p - lCenterP) / cellW) / 0.96f;
        if (lEyeVis > 0.01f && length(qL) < 2.2f) {
            float3 pRgb;
            float pAlp;
            evalAsciiPupil(qL, pupilMode, rStroke, aaCell / 0.96f, inten, lightTheme, breathGlow, asciiMain, pRgb, pAlp);
            pAlp *= lEyeVis;
            if (pAlp > 0.001f) {
                accumRgb = pRgb * pAlp + accumRgb * (1.0f - pAlp);
                accumAlpha = pAlp + accumAlpha * (1.0f - pAlp);
            }
        }

        float2 qR = ((p - rCenterP) / cellW) / 1.12f;
        if (rEyeVis > 0.01f && length(qR) < 2.2f) {
            float3 pRgb;
            float pAlp;
            evalAsciiPupil(qR, pupilMode, rStroke, aaCell / 1.12f, inten, lightTheme, breathGlow, asciiMain, pRgb, pAlp);
            pAlp *= rEyeVis;
            if (pAlp > 0.001f) {
                accumRgb = pRgb * pAlp + accumRgb * (1.0f - pAlp);
                accumAlpha = pAlp + accumAlpha * (1.0f - pAlp);
            }
        }
    }

    opacityOut = clamp(accumAlpha, 0.0f, 1.0f);
    sceneOut = (accumAlpha > 1e-4f) ? clamp(accumRgb / accumAlpha, 0.0f, 1.0f) : bg;
}

// MARK: - Fragment Entry Point 1: Live 8-Style Interactive Terminal Preview

fragment float4 nofearPreviewFragment(
    NoFearVertexOut in [[stage_in]],
    constant NoFearPreviewUniforms &u [[buffer(0)]],
    texture2d<float> terminalTex [[texture(0)]]
) {
    constexpr sampler texSampler(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 fragCoord = in.position.xy;
    float2 uv = clamp(fragCoord / max(u.resolution, float2(1.0f)), float2(0.0f), float2(1.0f));
    float4 terminal = terminalTex.sample(texSampler, uv, level(0.0f));

    // Composite blinking Ghostty block caret onto simulated terminal before glyph-protected eye blend.
    if (u.terminalCaretRect.z > 0.0f && u.terminalCaretRect.w > 0.0f && u.caretBlinkPhase > 0.01f) {
        float2 cMin = u.terminalCaretRect.xy;
        float2 cMax = cMin + u.terminalCaretRect.zw;
        if (fragCoord.x >= cMin.x && fragCoord.x <= cMax.x && fragCoord.y >= cMin.y && fragCoord.y <= cMax.y) {
            float3 caretCol = mix(u.foregroundColor.rgb, float3(0.95f, 0.36f, 0.38f), 0.12f);
            terminal.rgb = mix(terminal.rgb, caretCol, 0.86f * u.caretBlinkPhase);
        }
    }

    float3 scene = u.backgroundColor.rgb;
    float totalOpacity = 0.0f;
    float lightTheme = 0.0f;

    switch (u.styleIndex) {
        case 0:
            evalCowsayFamily(u, fragCoord, 0, scene, totalOpacity, lightTheme);
            break;
        case 1:
            evalCowsayFamily(u, fragCoord, 1, scene, totalOpacity, lightTheme);
            break;
        case 2:
            evalCowsayFamily(u, fragCoord, 2, scene, totalOpacity, lightTheme);
            break;
        case 3:
            evalNoFearTwin(u, fragCoord, scene, totalOpacity, lightTheme);
            break;
        case 4:
            evalNoFearPerspective(u, fragCoord, false, scene, totalOpacity, lightTheme);
            break;
        case 5:
            evalNoFearPerspective(u, fragCoord, true, scene, totalOpacity, lightTheme);
            break;
        case 6:
            evalNoFearCocked(u, fragCoord, scene, totalOpacity, lightTheme);
            break;
        case 7:
        default:
            evalCowsayAscii(u, fragCoord, scene, totalOpacity, lightTheme);
            break;
    }

    // Apply live eyeOpacity customization cleanly (at 1.0 exact identity; <1.0 softens; >1.0 lifts presence).
    float op = clamp(u.eyeOpacity, 0.25f, 1.50f);
    if (op > 1.0f) {
        float pop = op - 1.0f;
        scene = clamp(mix(u.backgroundColor.rgb, scene, 1.0f + 0.45f * pop), 0.0f, 1.0f);
    }
    totalOpacity = clamp(totalOpacity * op, 0.0f, 1.0f);

    float3 blended = blendBackground(terminalTex, texSampler, u, terminal, fragCoord, scene, totalOpacity, lightTheme);
    return float4(blended, 1.0f);
}

// MARK: - Fragment Entry Point 2: Live Brushed Titanium macOS Tahoe Dock Icon

// Exact Euclidean-normalized macOS 26 Tahoe continuous squircle SDF in 1024-reference pixel space
// (824x824 tile centered at (512, 512), continuous r=214 fitted to <0.11px @256px).
inline float sdTahoeSquircle1024(float2 pCentered) {
    constexpr float h = 412.0f;
    constexpr float r = 265.0f;
    constexpr float n = 2.6f;
    float2 q = abs(pCentered) - float2(h - r);
    if (q.x > 0.0f && q.y > 0.0f) {
        float2 qPos = max(q, float2(1e-5f));
        float cornerLen = pow(pow(qPos.x, n) + pow(qPos.y, n), 1.0f / n);
        float2 g = pow(qPos, float2(n - 1.0f)) * pow(max(cornerLen, 1e-5f), 1.0f - n);
        return (cornerLen - r) / max(length(g), 1e-4f);
    }
    return max(q.x, q.y) - r;
}

inline float3 evalBrushedTitaniumSurface(float2 p1024) {
    constexpr float tileMin = 100.0f;
    constexpr float tileSize = 824.0f;
    float ty = clamp((p1024.y - tileMin) / tileSize, 0.0f, 1.0f);

    // 1. Base vertical metallic gradient (#cfd6e0 -> #adb6c4 -> #8c96a6)
    constexpr float3 cTop = float3(207.0f, 214.0f, 224.0f) / 255.0f;
    constexpr float3 cMid = float3(173.0f, 182.0f, 196.0f) / 255.0f;
    constexpr float3 cBot = float3(140.0f, 150.0f, 166.0f) / 255.0f;
    float3 col = (ty < 0.5f)
        ? mix(cTop, cMid, ty * 2.0f)
        : mix(cMid, cBot, (ty - 0.5f) * 2.0f);

    // 2. Diagonal metallic luster band
    float2 bandStart = float2(tileMin, tileMin + tileSize * 0.10f);
    float2 bandEnd   = float2(tileMin + tileSize, tileMin + tileSize * 0.90f);
    float2 bandVec   = bandEnd - bandStart;
    float bt = clamp(dot(p1024 - bandStart, bandVec) / dot(bandVec, bandVec), 0.0f, 1.0f);

    float4 bandCol;
    if (bt < 0.26f) {
        bandCol = mix(float4(1.0f, 1.0f, 1.0f, 0.0f), float4(1.0f, 1.0f, 1.0f, 0.16f), bt / 0.26f);
    } else if (bt < 0.48f) {
        bandCol = mix(float4(1.0f, 1.0f, 1.0f, 0.16f), float4(1.0f, 1.0f, 1.0f, 0.04f), (bt - 0.26f) / 0.22f);
    } else if (bt < 0.72f) {
        bandCol = mix(float4(1.0f, 1.0f, 1.0f, 0.04f), float4(20.0f / 255.0f, 28.0f / 255.0f, 42.0f / 255.0f, 0.06f), (bt - 0.48f) / 0.24f);
    } else {
        bandCol = mix(float4(20.0f / 255.0f, 28.0f / 255.0f, 42.0f / 255.0f, 0.06f), float4(1.0f, 1.0f, 1.0f, 0.0f), (bt - 0.72f) / 0.28f);
    }
    col = mix(col, bandCol.rgb, bandCol.a);

    // 3. Subtle horizontal brushed titanium micro-grain
    float rowIndex = floor(p1024.y * 0.5f);
    float grain = hash11(rowIndex * 17.31f + 3.7f);
    if (grain > 0.52f) {
        col = mix(col, float3(1.0f), (grain - 0.52f) * 0.045f);
    } else {
        col = mix(col, float3(30.0f, 38.0f, 52.0f) / 255.0f, (0.52f - grain) * 0.040f);
    }

    // 4. Top studio sheen radial gradient
    float2 sheenCenter = float2(512.0f, tileMin + tileSize * 0.11f);
    float sheenD = clamp(length(p1024 - sheenCenter) / (tileSize * 0.68f), 0.0f, 1.0f);
    float4 sheenCol = (sheenD < 0.46f)
        ? mix(float4(248.0f / 255.0f, 252.0f / 255.0f, 1.0f, 0.36f),
              float4(235.0f / 255.0f, 242.0f / 255.0f, 252.0f / 255.0f, 0.10f), sheenD / 0.46f)
        : mix(float4(235.0f / 255.0f, 242.0f / 255.0f, 252.0f / 255.0f, 0.10f),
              float4(235.0f / 255.0f, 242.0f / 255.0f, 252.0f / 255.0f, 0.0f), (sheenD - 0.46f) / 0.54f);
    col = mix(col, sheenCol.rgb, sheenCol.a);

    // 5. Edge depth vignette
    float2 vigCenter = float2(512.0f, 492.0f);
    float vigD = clamp(length(p1024 - vigCenter) / (tileSize * 0.72f), 0.0f, 1.0f);
    float vigT = clamp((vigD - 0.58f) / 0.42f, 0.0f, 1.0f);
    col = mix(col, float3(48.0f, 56.0f, 70.0f) / 255.0f, vigT * 0.18f);

    return col;
}

inline float3 applyTitaniumLiquidGlassRim(float3 baseCol, float2 p1024, float dSq1024, float px1024) {
    constexpr float tileMin = 100.0f;
    constexpr float tileSize = 824.0f;
    float ty = clamp((p1024.y - tileMin) / tileSize, 0.0f, 1.0f);
    float inDist = -dSq1024; // positive inside tile, in 1024px units

    float3 col = baseCol;

    // 1. Outer perimeter beveled glass rim (0..8px @1024 -> exact half of 16px stroke @2048 = 4px @1024)
    float outerBand = 1.0f - smoothstep(4.0f - px1024, 4.0f + px1024, inDist);
    float4 rimCol = (ty < 0.42f)
        ? mix(float4(244.0f / 255.0f, 248.0f / 255.0f, 1.0f, 0.88f),
              float4(178.0f / 255.0f, 187.0f / 255.0f, 202.0f / 255.0f, 0.74f), ty / 0.42f)
        : mix(float4(178.0f / 255.0f, 187.0f / 255.0f, 202.0f / 255.0f, 0.74f),
              float4(112.0f / 255.0f, 122.0f / 255.0f, 138.0f / 255.0f, 0.78f), (ty - 0.42f) / 0.58f);
    col = mix(col, rimCol.rgb, rimCol.a * outerBand);

    // 2. Crisp Liquid Glass inner specular catchlight (centered at 2.5px inward, half-width 1.5px @1024)
    float specBand = 1.0f - smoothstep(1.5f - px1024, 1.5f + px1024, abs(inDist - 2.5f));
    float4 specCol;
    if (ty < 0.20f) {
        specCol = mix(float4(1.0f, 1.0f, 1.0f, 0.78f),
                      float4(240.0f / 255.0f, 246.0f / 255.0f, 1.0f, 0.28f), ty / 0.20f);
    } else if (ty < 0.72f) {
        specCol = mix(float4(240.0f / 255.0f, 246.0f / 255.0f, 1.0f, 0.28f),
                      float4(220.0f / 255.0f, 230.0f / 255.0f, 244.0f / 255.0f, 0.12f), (ty - 0.20f) / 0.52f);
    } else {
        specCol = mix(float4(220.0f / 255.0f, 230.0f / 255.0f, 244.0f / 255.0f, 0.12f),
                      float4(236.0f / 255.0f, 244.0f / 255.0f, 1.0f, 0.24f), (ty - 0.72f) / 0.28f);
    }
    col = mix(col, specCol.rgb, specCol.a * specBand);

    // 3. Subtle bottom inner-lip shadow depth
    float botBand = 1.0f - smoothstep(5.5f - px1024, 5.5f + px1024, inDist);
    float botT = clamp((ty - 0.80f) / 0.20f, 0.0f, 1.0f);
    col = mix(col, float3(0.0f), 0.16f * botT * botBand);

    // 4. Delicate crisp 1px @1024 outer perimeter hairline
    float hairBand = 1.0f - smoothstep(1.0f - px1024 * 0.5f, 1.0f + px1024, inDist);
    col = mix(col, float3(74.0f, 84.0f, 98.0f) / 255.0f, 0.34f * hairBand);

    return col;
}

fragment float4 nofearDockFragment(
    NoFearVertexOut in [[stage_in]],
    constant NoFearDockUniforms &u [[buffer(0)]]
) {
    float2 fragCoord = in.position.xy;
    float2 res = max(u.resolution, float2(1.0f));
    float2 p1024 = (fragCoord / res) * 1024.0f;
    float2 pCentered = p1024 - float2(512.0f, 512.0f);
    float px1024 = 1024.0f / min(res.x, res.y);

    float dSq = sdTahoeSquircle1024(pCentered);
    float tileAlpha = 1.0f - smoothstep(-0.65f * px1024, 0.65f * px1024, dSq);

    // Two-layer outer macOS Tahoe studio drop shadow (matches AppIcon-1024.png: downward +13px & +20px @1024).
    float dSh1 = sdTahoeSquircle1024(pCentered - float2(0.0f, 13.0f));
    float dSh2 = sdTahoeSquircle1024(pCentered - float2(0.0f, 20.0f));
    float s1 = smoothstep(32.0f, -14.0f, dSh1);
    float s2 = smoothstep(22.0f, -8.0f, dSh2);
    float outShadowA = clamp(0.30f * s1 * s1 + 0.20f * s2 * s2, 0.0f, 0.48f);

    if (tileAlpha < 0.001f) {
        // Pure soft black premultiplied drop shadow outside squircle
        return float4(0.0f, 0.0f, 0.0f, outShadowA);
    }

    // 1. Brushed Titanium background surface
    float3 bgCol = evalBrushedTitaniumSurface(p1024);

    // 2. Exact Proposal C cowsay-eyes-red framing (93.5% inner width, scaleBoost 1.192, offset (8.5, -2.0) @2048)
    float2 offsetPx = float2(8.5f, -2.0f) * (res / 2048.0f);
    float2 middle = 0.5f * res + offsetPx;
    float scale = min(0.125f * res.x, 0.34f * res.y) * 1.192f;
    float aa = 1.15f / scale;

    float2 pRaw = float2(fragCoord.x - middle.x, middle.y - fragCoord.y) / scale;
    pRaw.x += 0.06f;

    float2 gaze = u.gaze;
    float2 headGaze = u.headGaze;
    float blinkL = clamp(u.blinkL, 0.0f, 1.0f);
    float blinkR = clamp(u.blinkR, 0.0f, 1.0f);
    float blinkAvg = 0.5f * (blinkL + blinkR);

    float2 faceShift = headGaze * float2(0.044f, 0.028f) + float2(0.0f, 0.005f * u.breath);
    float2 p = pRaw - faceShift;
    float2 pBrow = pRaw - faceShift * 1.32f;

    float lidOpenBoost = 0.065f * max(0.0f, gaze.y);
    float browLift   = 0.092f * max(0.0f, headGaze.y) - 0.070f * blinkAvg + 0.006f * u.breath;
    float browFurrow = 0.042f * max(0.0f, -headGaze.y) + 0.020f * u.directContact;
    float browTilt   = headGaze.x;

    // Exact 2-titanium graphic palette from bg_work/render_bg_icons.mjs
    constexpr float3 inkCol       = float3(0.024f, 0.028f, 0.035f);
    constexpr float3 scleraBright = float3(0.994f, 0.996f, 1.000f);
    constexpr float3 scleraShade  = float3(0.650f, 0.700f, 0.760f);
    constexpr float3 browDark     = float3(0.170f, 0.200f, 0.250f);
    constexpr float3 browHi       = float3(0.390f, 0.430f, 0.500f);
    constexpr float3 lidBase      = browDark;
    constexpr float3 lidHi        = browHi;
    constexpr float3 shCol        = float3(0.050f, 0.070f, 0.110f);
    constexpr float3 creaseCol    = float3(0.110f, 0.140f, 0.190f);

    bool isRight = (p.x > -0.48f);
    float upperY = 0.0f, lowerY = 0.0f;
    float dEye = isRight ? sdCowsayRightSocket(p, lidOpenBoost, upperY, lowerY)
                         : sdCowsayLeftSocket (p, lidOpenBoost, upperY, lowerY);

    // Exact two-layer grounded studio shadow behind eyes & brows
    float uSh1L = 0.0f, lSh1L = 0.0f, uSh1R = 0.0f, lSh1R = 0.0f;
    float2 pSh1 = p - float2(0.018f, -0.044f);
    float2 pBrowSh1 = pBrow - float2(0.018f, -0.044f);
    float dEyeSh1 = min(sdCowsayLeftSocket(pSh1, lidOpenBoost, uSh1L, lSh1L),
                        sdCowsayRightSocket(pSh1, lidOpenBoost, uSh1R, lSh1R)) - 0.046f;
    float dBrowSh1 = min(sdCowsayLeftBrow(pBrowSh1, browLift, browFurrow, browTilt),
                         sdCowsayRightBrow(pBrowSh1, browLift, browFurrow, browTilt)) - 0.038f;
    float contactSh = 1.0f - smoothstep(-0.015f, 0.088f, min(dEyeSh1, dBrowSh1));

    float uSh2L = 0.0f, lSh2L = 0.0f, uSh2R = 0.0f, lSh2R = 0.0f;
    float2 pSh2 = p - float2(0.032f, -0.105f);
    float2 pBrowSh2 = pBrow - float2(0.032f, -0.105f);
    float dEyeSh2 = min(sdCowsayLeftSocket(pSh2, lidOpenBoost, uSh2L, lSh2L),
                        sdCowsayRightSocket(pSh2, lidOpenBoost, uSh2R, lSh2R)) - 0.046f;
    float dBrowSh2 = min(sdCowsayLeftBrow(pBrowSh2, browLift, browFurrow, browTilt),
                         sdCowsayRightBrow(pBrowSh2, browLift, browFurrow, browTilt)) - 0.038f;
    float ambientSh = 1.0f - smoothstep(-0.03f, 0.24f, min(dEyeSh2, dBrowSh2));

    float inkThick = mix(0.042f, 0.060f, smoothstep(-0.25f, 0.40f, p.y - lowerY));
    float eyeMask   = 1.0f - smoothstep(inkThick - aa, inkThick + aa, dEye);
    float innerMask = 1.0f - smoothstep(-aa, aa, dEye);

    float3 eyeArt = inkCol;
    if (eyeMask > 0.001f) {
        float2 leftCenterLocal  = float2(-1.32f, -0.22f);
        float2 rightCenterLocal = float2( 1.08f, -0.09f);
        float2 eCenter = isRight ? rightCenterLocal : leftCenterLocal;
        float2 eRadii  = isRight ? float2(1.36f, 0.66f) : float2(0.62f, 0.55f);
        float2 q = isRight ? rotCCW(p - float2(1.10f, -0.02f), -0.30f) / eRadii
                           : rotCCW(p - float2(-1.33f, -0.15f), 0.21f) / eRadii;
        q = clamp(q, float2(-1.1f), float2(1.1f));

        float r2 = min(dot(q, q), 0.98f);
        float dome = sqrt(max(0.0f, 1.0f - r2));
        float3 nSclera = normalize(float3(q.x * 0.85f, q.y * 0.85f, dome + 0.38f));
        float lightSclera = clamp(0.55f + 0.45f * dot(nSclera, normalize(float3(-0.35f, 0.48f, 0.80f))), 0.0f, 1.0f);
        float rimAO = smoothstep(0.0f, 0.24f, -dEye);
        float3 sclera = mix(scleraShade, scleraBright, 0.34f + 0.66f * lightSclera * (0.48f + 0.52f * rimAO));

        float2 gSph = gaze * rsqrt(1.0f + 0.35f * dot(gaze, gaze)) * 1.16f;
        float2 travel = isRight ? float2(0.58f, 0.22f) : float2(0.39f, 0.19f);
        float tiltFollow = isRight ? (0.15f * gSph.x) : (-0.09f * gSph.x);
        float2 pupilCenter = eCenter + float2(gSph.x * travel.x, gSph.y * travel.y + tiltFollow);

        float2 rel = p - pupilCenter;
        float2 perspScale = isRight ? float2(1.0f, 1.0f) : float2(1.14f, 1.0f);
        float2 relP = rel * perspScale;

        float gMag = min(length(gSph), 1.0f);
        float2 gDir = gMag > 1e-4f ? gSph / gMag : float2(1.0f, 0.0f);
        float squash = 1.0f / (1.0f - 0.15f * gMag * gMag);
        float2 relForeshort = relP + gDir * (dot(relP, gDir) * (squash - 1.0f));

        float irisR = isRight ? 0.355f : 0.300f;
        float rIris = length(relForeshort);
        float irisMask = 1.0f - smoothstep(irisR - aa, irisR + aa, rIris);

        if (irisMask > 0.001f) {
            float rN = clamp(rIris / irisR, 0.0f, 1.0f);
            float ang = atan2(relForeshort.y, relForeshort.x + 1e-5f);

            // Exact full-strength jewel ruby-crimson iris from render_bg_icons.mjs
            constexpr float3 irisDark = float3(0.26f, 0.024f, 0.038f);
            constexpr float3 irisMid  = float3(0.68f, 0.068f, 0.084f);
            constexpr float3 irisGlow = float3(0.96f, 0.190f, 0.140f);
            constexpr float3 limbal   = float3(0.085f, 0.012f, 0.018f);

            float upperShade = sstep(0.55f, -0.65f, relForeshort.y / irisR);
            float streaks = 0.5f + 0.5f * cos(ang * 18.0f + 1.4f * sin(ang * 6.0f));
            float3 irisCol = mix(irisDark, irisMid, 0.30f + 0.70f * upperShade);
            irisCol = mix(irisCol, irisGlow, 0.56f * pow(max(upperShade, 1e-5f), 2.1f) * (0.65f + 0.35f * streaks) * smoothstep(0.32f, 0.85f, rN));
            irisCol *= 0.90f + 0.14f * streaks;

            float limbalRing = smoothstep(0.75f, 0.92f, rN);
            irisCol = mix(irisCol, limbal, 0.88f * limbalRing);

            float pupilBase = isRight ? 0.190f : 0.162f;
            float pupilR = pupilBase + 0.016f * u.directContact;
            float pupilMask = 1.0f - smoothstep(pupilR - aa, pupilR + aa, rIris);
            irisCol = mix(irisCol, float3(0.020f, 0.014f, 0.018f), pupilMask);

            float gScale = isRight ? 1.0f : 0.86f;
            float2 relCornea = rel + gSph * 0.032f * gScale;
            float2 g1 = relCornea - float2(-0.105f, 0.118f) * gScale;
            float2 g1Rot = float2(0.84f * g1.x - 0.54f * g1.y, 0.54f * g1.x + 0.84f * g1.y);
            float glint1 = 1.0f - smoothstep(0.082f * gScale - aa, 0.082f * gScale + aa, length(g1Rot / float2(0.82f, 1.16f)));
            float glint2 = 1.0f - smoothstep(0.033f * gScale - aa, 0.033f * gScale + aa, length(relCornea - float2(0.098f, -0.098f) * gScale));

            constexpr float3 glintCol = float3(1.0f, 0.995f, 0.995f);
            irisCol = mix(irisCol, glintCol, 0.96f * glint1);
            irisCol = mix(irisCol, glintCol, 0.78f * glint2);

            sclera = mix(sclera, irisCol, irisMask);
        }

        float eyeBlink = isRight ? blinkR : blinkL;
        float lidDown = 0.125f * max(0.0f, -gSph.y) + 0.025f * u.directContact;
        float lidSquint = 0.045f * max(0.0f, gSph.y) + 0.020f * u.directContact;
        float restUpper = upperY - lidDown;
        float restLower = lowerY - 0.05f + lidSquint;
        float uEye = isRight ? clamp((p.x - (-0.24f)) / 2.68f, 0.0f, 1.0f)
                             : clamp((p.x - (-1.96f)) / 1.28f, 0.0f, 1.0f);
        float meetY = mix(lowerY, upperY, 0.25f) - 0.04f * sin(3.14159265f * uEye);

        float curUpper = mix(restUpper, meetY, eyeBlink);
        float curLower = mix(restLower, meetY, eyeBlink);

        float lidShadowBand = smoothstep(curUpper - 0.28f, curUpper + 0.03f, p.y);
        sclera *= 1.0f - (0.25f + 0.10f * eyeBlink) * lidShadowBand;

        float3 upperLidCol = mix(lidBase, lidHi, clamp(0.50f + 0.50f * lightSclera, 0.0f, 1.0f));
        float3 lowerLidCol = mix(lidBase * 0.88f, lidHi * 0.92f, clamp(0.35f + 0.50f * lightSclera, 0.0f, 1.0f));
        float upperCover = smoothstep(curUpper - aa, curUpper + aa, p.y);
        float lowerCover = 1.0f - smoothstep(curLower - aa, curLower + aa, p.y);

        float gapOpen = max(0.0f, curUpper - curLower);
        float upperLash = (1.0f - smoothstep(0.0f, 0.048f + aa, abs(p.y - curUpper)))
                        * smoothstep(0.0f, 0.06f, eyeBlink + lidDown + 0.06f);
        float lowerLash = (1.0f - smoothstep(0.0f, 0.028f + aa, abs(p.y - curLower)))
                        * smoothstep(0.10f, 0.28f, eyeBlink) * smoothstep(0.04f, 0.20f, gapOpen);

        float3 eyeInterior = mix(sclera, lowerLidCol, lowerCover);
        eyeInterior = mix(eyeInterior, upperLidCol, upperCover);
        eyeInterior = mix(eyeInterior, inkCol, clamp(max(upperLash, lowerLash * 0.75f), 0.0f, 1.0f));
        eyeArt = mix(inkCol, eyeInterior, innerMask);
    }

    float dBrowL = sdCowsayLeftBrow (pBrow, browLift, browFurrow, browTilt);
    float dBrowR = sdCowsayRightBrow(pBrow, browLift, browFurrow, browTilt);
    float dBrow = min(dBrowL, dBrowR);
    float browInk = 0.038f;
    float browMask  = 1.0f - smoothstep(browInk - aa, browInk + aa, dBrow);
    float browInner = 1.0f - smoothstep(-aa, aa, dBrow);
    float browHeight = clamp(-dBrow / 0.26f, 0.0f, 1.0f);
    float browGrad = clamp(0.30f + 0.42f * smoothstep(-0.15f, 0.85f, pBrow.y) + 0.30f * sqrt(browHeight), 0.0f, 1.0f);
    float3 browFill = mix(browDark, browHi, browGrad);
    float3 browArt  = mix(inkCol, browFill, browInner);

    float dCreaseL = sdUnderCrease(p, float2(-1.32f, -0.77f), float2(-1.04f, -0.81f), float2(-0.74f, -0.74f), 0.030f);
    float dCreaseR = sdUnderCrease(p, float2( 0.14f, -0.77f), float2( 0.58f, -0.82f), float2( 1.06f, -0.75f), 0.032f);
    float dCrease = min(dCreaseL, dCreaseR);
    float creaseCov = 1.0f - smoothstep(-aa, aa, dCrease);

    float3 tileCol = bgCol;
    float shMix = clamp(contactSh * 0.28f + ambientSh * 0.16f, 0.0f, 0.75f);
    tileCol = mix(tileCol, shCol, shMix);
    tileCol = mix(tileCol, creaseCol, creaseCov * 0.42f);
    tileCol = mix(tileCol, eyeArt, eyeMask);
    tileCol = mix(tileCol, browArt, browMask);

    // 3. Apply Tahoe Liquid Glass Rim inside squircle
    tileCol = applyTitaniumLiquidGlassRim(tileCol, p1024, dSq, px1024);

    // 4. Premultiplied Porter-Duff source-over: tile over soft black outer drop shadow
    float outAlpha = tileAlpha + outShadowA * (1.0f - tileAlpha);
    float3 outRGBPremul = tileCol * tileAlpha; // shadow RGB is pure black (0,0,0)
    return float4(outRGBPremul, outAlpha);
}
