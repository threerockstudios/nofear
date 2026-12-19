// NO FEAR Extreme 3/4 Perspective Eyes (Right-Dominant) — standalone Ghostty custom fragment shader.
// Dramatic asymmetric 90s brush-ink silhouette: compact recessed left eye angled back-left
// with flared outer-left hook + massive looming right eye with sweeping outer-right horn hook
// and plunging diagonal scowl, clean sharp inner corners (no X-bridge), 3D spherical sclera
// shading, deep ruby-crimson irises, and natural oculomotor motion (main-sequence saccades,
// delayed brow/face follow-through, strictly parallel binocular tracking, bidirectional
// eyelid-gaze coupling, organic blinking, micro-drift, idle gaze).
//
// Ghostty reports the -X, +Y corner and positive dimensions in pane pixels.
vec2 caretCenter(vec4 rect) {
    return rect.xy + 0.5 * vec2(rect.z, -rect.w);
}

bool hasCaret(vec4 rect) {
    return all(greaterThan(rect.zw, vec2(0.0)));
}

// Ghostty themes use sRGB. The sampled texture can be linear or native,
// depending on the renderer and blending mode.
vec3 toLinear(vec3 srgb) {
    return mix(srgb / 12.92, pow(max((srgb + 0.055) / 1.055, vec3(0.0)), vec3(2.4)),
               step(vec3(0.04045), srgb));
}

float nearbyInk(vec2 pixel, vec3 background) {
    vec2 uv = clamp(pixel, vec2(0.5), iResolution.xy - 0.5) / iResolution.xy;
    vec4 source = textureLod(iChannel0, uv, 0.0);
    return smoothstep(0.025, 0.16, distance(source.rgb, background * source.a));
}

vec3 blendBackground(vec4 terminal, vec2 pixel, vec3 tint, float opacity) {
    if (hasCaret(iCurrentCursor) &&
        all(lessThan(abs(pixel - caretCenter(iCurrentCursor)), 0.5 * iCurrentCursor.zw)))
        return terminal.rgb;
    vec3 sampleRGB = terminal.rgb / max(terminal.a, 0.001);
    float nativeError = distance(sampleRGB, iBackgroundColor);
    float linearError = distance(sampleRGB, toLinear(iBackgroundColor));
    bool linear = linearError + 0.002 < nativeError;
    float error = linear ? linearError : nativeError;
    float mask = 1.0 - smoothstep(0.001, 0.025, error);
    // Preserve a soft margin of the original background around antialiased glyphs.
    float lightTheme = smoothstep(0.32, 0.76, dot(iBackgroundColor, vec3(0.21, 0.72, 0.07)));
    vec3 background = linear ? toLinear(iBackgroundColor) : iBackgroundColor;
    float gapLen = mix(1.6, 1.9, lightTheme);
    vec2 gap = vec2(gapLen, 0.0);
    vec2 diag = vec2(0.70710678 * gapLen);
    float inkCard = max(max(nearbyInk(pixel + gap, background), nearbyInk(pixel - gap, background)),
                        max(nearbyInk(pixel + gap.yx, background), nearbyInk(pixel - gap.yx, background)));
    float inkDiag = max(max(nearbyInk(pixel + diag, background), nearbyInk(pixel - diag, background)),
                        max(nearbyInk(pixel + vec2(diag.x, -diag.y), background), nearbyInk(pixel + vec2(-diag.x, diag.y), background)));
    float ink = max(inkCard, inkDiag * lightTheme);
    mask *= 1.0 - mix(0.84, 0.90, lightTheme) * ink;
    vec3 paint = linear ? toLinear(tint) : tint;
    return mix(terminal.rgb, paint * terminal.a, opacity * mask);
}

float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float quintic(float u) {
    u = clamp(u, 0.0, 1.0);
    return u * u * u * (u * (u * 6.0 - 15.0) + 10.0);
}

// Natural main-sequence saccade: zero initial velocity pop, distance-scaled
// ballistic duration, smooth deceleration, and a whisper of organic settle.
float saccade(float age, float jumpNorm) {
    float dur = mix(0.095, 0.215, smoothstep(0.02, 0.65, jumpNorm));
    float u = clamp(age / dur, 0.0, 1.0);
    float warped = pow(max(u, 1e-5), 0.82);
    float base = quintic(warped);
    float tau = max(0.0, (age - dur * 0.58) / max(dur, 0.08));
    float overAmp = 0.022 * smoothstep(0.14, 0.52, jumpNorm);
    float over = overAmp * tau * tau * exp(2.0 - 2.6 * tau) * sin(2.5 * tau);
    return clamp(base + over, 0.0, 1.035);
}

// Slower, overdamped secondary follow-through for brows & subtle face shift.
float headFollow(float age, float jumpNorm) {
    float dur = mix(0.25, 0.52, smoothstep(0.02, 0.65, jumpNorm));
    float u = clamp(age / dur, 0.0, 1.0);
    return quintic(pow(max(u, 1e-5), 0.88));
}

// Non-repeating organic fixational micro-drift so eyes always feel alive.
vec2 microDrift(float t) {
    float dx = 0.011 * sin(0.73 * t + 0.4)
             + 0.006 * sin(1.91 * t + 2.1)
             + 0.0025 * cos(4.13 * t);
    float dy = 0.008 * cos(0.61 * t + 1.2)
             + 0.0045 * sin(1.57 * t + 3.7)
             + 0.0020 * sin(3.67 * t);
    return vec2(dx, dy);
}

// Asymmetric organic blink envelope with smooth ease-in close, soft hold, and cushioned open.
float singleBlink(float dt, float durScale) {
    float dur = 0.265 * durScale;
    if (dt <= 0.0 || dt >= dur) return 0.0;
    float u = dt / dur;
    float down = quintic(u / 0.30);
    float up = 1.0 - quintic((u - 0.43) / 0.57);
    return clamp(min(down, up), 0.0, 1.0);
}

// Variable-interval organic blinking with occasional double-blinks and tiny L/R lag.
float computeBlink(float t, float eyeLag) {
    float tt = t - eyeLag;
    float period = 4.35;
    float cyc = floor(tt / period);
    float b = 0.0;
    for (int i = -1; i <= 0; i++) {
        float c = cyc + float(i);
        float start = c * period + 0.85 + 2.45 * hash11(c * 31.7 + 2.9);
        float slowRoll = hash11(c * 23.9 + 5.1);
        float durScale = slowRoll > 0.78 ? 1.32 : mix(0.92, 1.08, slowRoll);
        float depth = slowRoll > 0.86 ? 0.94 : 1.0;
        b = max(b, depth * singleBlink(tt - start, durScale));
        if (hash11(c * 13.1 + 7.4) > 0.74) {
            b = max(b, 0.92 * singleBlink(tt - (start + 0.29 * durScale), 0.88));
        }
    }
    return b;
}

// Strictly-increasing jittered transition timestamps for organic idle dwell times.
float idleEdge(float k, float seed) {
    if (k <= 0.5) return 0.0;
    float j = hash11(k * 19.37 + seed * 7.13) - 0.5;
    return k * 2.65 + j * 1.60;
}

// Organic idle glance target: blends calm direct eye contact, subtle room scans,
// and occasional sharp suspicious side-glances.
vec2 idlePose(float slot, float seed, out float directLook) {
    if (slot < 0.5) {
        directLook = 1.0;
        return vec2(0.0, 0.0);
    }
    float roll = hash11(slot * 17.3 + seed * 11.7 + 4.1);
    float mod3 = mod(slot, 3.0);
    if (mod3 < 0.5 || roll < 0.24) {
        directLook = 1.0;
        vec2 tiny = vec2(hash11(slot * 9.7 + seed) - 0.5, hash11(slot * 13.3 + seed) - 0.5) * 0.05;
        return tiny;
    }
    directLook = 0.0;
    float baseAng = hash11(seed * 7.1 + 1.3) * 6.2831853 + slot * 2.3999632;
    float jitter = (hash11(slot * 29.7 + seed * 5.3) - 0.5) * 0.95;
    float ang = baseAng + jitter;
    float radRoll = hash11(slot * 41.1 + seed * 3.7);
    float rad = radRoll < 0.62 ? mix(0.24, 0.48, radRoll / 0.62)
                               : mix(0.50, 0.72, (radRoll - 0.62) / 0.38);
    return vec2(cos(ang), sin(ang) * 0.58) * rad;
}

// Compute smooth animated idle gaze + lagged head/brow follow-through.
void computeIdleGaze(float idleAge, float seed, out vec2 eyeGaze, out vec2 headGaze, out float directLook) {
    float k = floor(idleAge / 2.65);
    if (idleAge < idleEdge(k, seed)) k -= 1.0;
    else if (idleAge >= idleEdge(k + 1.0, seed)) k += 1.0;
    k = max(k, 0.0);

    float t0 = idleEdge(k, seed);
    float localT = max(0.0, idleAge - t0);

    float dPrev, dCurr;
    vec2 pPrev = k < 0.5 ? vec2(0.0) : idlePose(k - 1.0, seed, dPrev);
    if (k < 0.5) dPrev = 1.0;
    vec2 pCurr = idlePose(k, seed, dCurr);

    float dist = length(pCurr - pPrev);
    float ke = saccade(localT, max(dist * 0.75, 0.12));
    float kh = headFollow(localT, max(dist * 0.75, 0.12));

    directLook = mix(dPrev, dCurr, quintic(localT / 0.28));
    eyeGaze  = mix(pPrev, pCurr, ke);
    headGaze = mix(pPrev, pCurr, kh);
}

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

// Explicit counter-clockwise 2D rotation by angle a (radians).
vec2 rotCCW(vec2 v, float a) {
    float c = cos(a), s = sin(a);
    return vec2(c * v.x - s * v.y, s * v.x + c * v.y);
}

// Closest distance & parameter t in [0, 1] to a quadratic Bezier curve (A, B, C).
vec2 udBezierT(vec2 pos, vec2 A, vec2 B, vec2 C) {
    vec2 a = B - A;
    vec2 b = A - 2.0 * B + C;
    vec2 c = a * 2.0;
    vec2 d = A - pos;

    float bb = dot(b, b);
    if (bb < 1e-6) {
        vec2 ac = C - A;
        float t = clamp(dot(pos - A, ac) / max(dot(ac, ac), 1e-6), 0.0, 1.0);
        return vec2(length(pos - mix(A, C, t)), t);
    }

    float kk = 1.0 / bb;
    float kx = kk * dot(a, b);
    float ky = kk * (2.0 * dot(a, a) + dot(d, b)) / 3.0;
    float kz = kk * dot(d, a);

    float p = ky - kx * kx;
    float p3 = p * p * p;
    float q = kx * (2.0 * kx * kx - 3.0 * ky) + kz;
    float h = q * q + 4.0 * p3;

    float resD = 1e6;
    float resT = 0.0;

    if (h >= 0.0) {
        h = sqrt(h);
        vec2 x = (vec2(h, -h) - q) * 0.5;
        vec2 uv = sign(x) * pow(abs(x), vec2(1.0 / 3.0));
        float t = clamp(uv.x + uv.y - kx, 0.0, 1.0);
        vec2 qv = d + (c + b * t) * t;
        resD = dot(qv, qv);
        resT = t;
    } else {
        float z = sqrt(-p);
        float v = acos(clamp(q / (p * z * 2.0), -1.0, 1.0)) / 3.0;
        float m = cos(v);
        float n = sin(v) * 1.732050808;
        vec3 tv = clamp(vec3(m + m, -n - m, n - m) * z - kx, 0.0, 1.0);

        vec2 q0 = d + (c + b * tv.x) * tv.x;
        float d0 = dot(q0, q0);
        resD = d0; resT = tv.x;

        vec2 q1 = d + (c + b * tv.y) * tv.y;
        float d1 = dot(q1, q1);
        if (d1 < resD) { resD = d1; resT = tv.y; }

        vec2 q2 = d + (c + b * tv.z) * tv.z;
        float d2 = dot(q2, q2);
        if (d2 < resD) { resD = d2; resT = tv.z; }
    }
    return vec2(sqrt(resD), resT);
}

// Exact y(x) for a quadratic Bezier strictly monotonic in x (A.x <= B.x <= C.x).
// Uses branch-free Citardauq form with zero singularity when A.x - 2*B.x + C.x == 0.
float evalMonoBezierY(float x, vec2 A, vec2 B, vec2 C) {
    float xc = clamp(x, A.x, C.x);
    float a = A.x - 2.0 * B.x + C.x;
    float b = B.x - A.x;
    float c = A.x - xc;
    float disc = max(0.0, b * b - a * c);
    float t = clamp((xc - A.x) / max(b + sqrt(disc), 1e-6), 0.0, 1.0);
    float u = 1.0 - t;
    return u * u * A.y + 2.0 * u * t * B.y + t * t * C.y;
}

// Signed distance to a closed 4-Bezier monotonic-X ribbon:
// Top boundary: (T0, TU1, TM) + (TM, TU2, T2)
// Bot boundary: (T0, BL1, BM) + (BM, BL2, T2)
float sdMonoRibbon(vec2 p,
                   vec2 T0, vec2 TU1, vec2 TM, vec2 TU2, vec2 T2,
                   vec2 BL1, vec2 BM, vec2 BL2) {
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

// Compact recessed LEFT eye sclera cavity SDF, evaluated in its +40 deg rotated frame.
// Returns exact signed distance plus local tilted coordinates (q), upperQy, lowerQy, and uEye.
float sdLeftSclera(vec2 p, float lift, float furrow, float openBoost,
                   out vec2 qOut, out float upperQy, out float lowerQy, out float uEye) {
    const vec2 cL = vec2(-1.35, -0.43);
    const float aL = 0.70; // +40.1 deg CCW aligns the angled-back upper scowl cleanly

    vec2 A  = vec2(-1.78, -0.04 + lift * 0.30 + openBoost * 0.18);
    vec2 P1 = vec2(-1.32, -0.32 + lift * 0.18 - furrow * 0.22 + openBoost * 0.36);
    vec2 C  = vec2(-0.83, -0.76 - furrow * 0.16);

    vec2 Q1 = vec2(-2.00, -0.45);
    vec2 Q2 = vec2(-1.44, -0.82);
    vec2 M  = mix(Q1, Q2, 0.45); // exact C1 tangent join

    vec2 q  = rotCCW(p - cL, aL);
    vec2 qA = rotCCW(A  - cL, aL);
    vec2 qP = rotCCW(P1 - cL, aL);
    vec2 qC = rotCCW(C  - cL, aL);
    vec2 q1 = rotCCW(Q1 - cL, aL);
    vec2 qM = rotCCW(M  - cL, aL);
    vec2 q2 = rotCCW(Q2 - cL, aL);

    float dTop  = udBezierT(q, qA, qP, qC).x;
    float dBot1 = udBezierT(q, qA, q1, qM).x;
    float dBot2 = udBezierT(q, qM, q2, qC).x;
    float d = min(dTop, min(dBot1, dBot2));

    upperQy = evalMonoBezierY(q.x, qA, qP, qC);
    lowerQy = (q.x < qM.x) ? evalMonoBezierY(q.x, qA, q1, qM)
                           : evalMonoBezierY(q.x, qM, q2, qC);
    uEye = clamp((q.x - qA.x) / max(qC.x - qA.x, 1e-4), 0.0, 1.0);
    qOut = q;

    if (q.x > qA.x && q.x < qC.x && q.y < upperQy && q.y > lowerQy) {
        d = -d;
    }
    return d;
}

// Massive looming RIGHT eye sclera cavity SDF, evaluated in its -41 deg rotated frame.
float sdRightSclera(vec2 p, float lift, float furrow, float openBoost,
                    out vec2 qOut, out float upperQy, out float lowerQy, out float uEye) {
    const vec2 cR = vec2(0.65, -0.18);
    const float aR = -0.72; // -41.2 deg CW aligns the plunging upper scowl cleanly

    // World control points (C1 continuous along sweeping lower belly & outer-right cheek).
    vec2 A  = vec2(-0.44, -0.79 - furrow * 0.28);
    vec2 P1 = vec2( 0.54, -0.01 + lift * 0.24 - furrow * 0.42 + openBoost * 0.62);
    vec2 C  = vec2( 1.54,  0.67 + lift * 0.48 + openBoost * 0.28);

    vec2 Q1 = vec2( 0.82, -0.97);
    vec2 Q2 = vec2( 2.01,  0.00);
    vec2 M  = mix(Q1, Q2, 0.46); // exact C1 tangent join

    vec2 q  = rotCCW(p - cR, aR);
    vec2 qA = rotCCW(A  - cR, aR);
    vec2 qP = rotCCW(P1 - cR, aR);
    vec2 qC = rotCCW(C  - cR, aR);
    vec2 q1 = rotCCW(Q1 - cR, aR);
    vec2 qM = rotCCW(M  - cR, aR);
    vec2 q2 = rotCCW(Q2 - cR, aR);

    float dTop  = udBezierT(q, qA, qP, qC).x;
    float dBot1 = udBezierT(q, qA, q1, qM).x;
    float dBot2 = udBezierT(q, qM, q2, qC).x;
    float d = min(dTop, min(dBot1, dBot2));

    upperQy = evalMonoBezierY(q.x, qA, qP, qC);
    lowerQy = (q.x < qM.x) ? evalMonoBezierY(q.x, qA, q1, qM)
                           : evalMonoBezierY(q.x, qM, q2, qC);
    uEye = clamp((q.x - qA.x) / max(qC.x - qA.x, 1e-4), 0.0, 1.0);
    qOut = q;

    if (q.x > qA.x && q.x < qC.x && q.y < upperQy && q.y > lowerQy) {
        d = -d;
    }
    return d;
}

// Left eye (compact recessed) 90s variable-width brush-ink silhouette:
// Flared outer-left predator hook + steep diagonal brow + cleanly separated sharp inner corner
// + bold compact outer-left rim tapering cleanly to a solid inner bridge point.
float sdLeftInk(vec2 p, float dScleraL, float lift, float furrow, float openBoost, float tilt) {
    vec2 LA  = vec2(-1.78, -0.04 + lift * 0.30 + openBoost * 0.18);
    vec2 LP1 = vec2(-1.32, -0.32 + lift * 0.18 - furrow * 0.22 + openBoost * 0.36);
    vec2 AL  = vec2(-0.83, -0.76 - furrow * 0.16);

    // 1. Flared outer-left predator hook + steep diagonal brow (monotonic in X).
    vec2 LH  = vec2(-2.26, -0.22 + lift * 0.22 - tilt * 0.03);
    vec2 LU1 = vec2(-2.04,  0.28 + lift * 0.44 - tilt * 0.025);
    vec2 LU2 = vec2(-1.36,  0.03 + lift * 0.24 - furrow * 0.20);
    vec2 LM  = mix(LU1, LU2, 0.42);
    vec2 LI  = vec2(-0.76, -0.80 - furrow * 0.16 + tilt * 0.008);
    vec2 LC1 = vec2(-2.00,  0.06 + lift * 0.28);

    vec2 LP1b = LP1 + vec2(-0.01, -0.025);
    float dBrowHook = sdMonoRibbon(p, LH, LU1, LM, LU2, LI, LC1, LA, LP1b);

    // 2. Bold outer-left & tapering lower eyelid rim (C1 continuous).
    vec2 L0  = LI;
    vec2 L1  = vec2(-1.45, -0.84);
    vec2 L2  = vec2(-2.07, -0.45);
    vec2 LM2 = mix(L1, L2, 0.55);
    vec2 L3  = vec2(-1.85,  0.00 + lift * 0.28);

    vec2 dt1 = udBezierT(p, L0, L1, LM2);
    float r1 = mix(0.010, 0.084, pow(dt1.y, 0.52));
    float dRim1 = dt1.x - r1;

    vec2 dt2 = udBezierT(p, LM2, L2, L3);
    float r2 = mix(0.084, 0.098, sin(3.14159265 * dt2.y));
    float dRim2 = dt2.x - r2;

    // 3. Solid tapered ink wedge sealing the sharp inner corner AL -> LI with zero air gap.
    vec2 dtTip = udBezierT(p, AL + vec2(-0.09, -0.01), mix(AL, LI, 0.45), LI);
    float dTip = dtTip.x - mix(0.046, 0.007, dtTip.y);

    float dLower = min(min(dRim1, dRim2), dTip);
    float cornerFade = smoothstep(0.80, 0.94, -p.x);
    float dMinBorder = dScleraL - 0.026 * cornerFade;
    return min(smin(dBrowHook, dLower, 0.036), dMinBorder);
}

// Right eye (massive looming) 90s variable-width brush-ink silhouette:
// Heavy plunging diagonal scowl + sweeping horn-like outer-right upper brow hook
// + calligraphic outer-right cheek arc tapering cleanly to a solid razor inner point.
float sdRightInk(vec2 p, float dScleraR, float lift, float furrow, float openBoost, float tilt) {
    vec2 A  = vec2(-0.44, -0.79 - furrow * 0.28);
    vec2 P1 = vec2( 0.54, -0.01 + lift * 0.24 - furrow * 0.42 + openBoost * 0.62);
    vec2 RA = vec2( 1.54,  0.67 + lift * 0.48 + openBoost * 0.28);

    // 1. Bold plunging brow ribbon + sweeping outer-right horn hook (monotonic in X).
    vec2 BI  = vec2(-0.51, -0.83 - furrow * 0.28 - tilt * 0.010);
    vec2 BU1 = vec2( 0.88,  0.84 + lift * 0.42 - furrow * 0.36);
    vec2 BU2 = vec2( 2.24,  1.46 + lift * 0.80 + tilt * 0.02);
    vec2 BM  = mix(BU1, BU2, 0.46);
    vec2 H0  = vec2( 2.56,  0.31 + lift * 0.42 + tilt * 0.03);
    vec2 BC1 = vec2( 2.08,  1.02 + lift * 0.60);

    // Lower contour of brow hugs slightly inside Top_R near inner tip so it fuses solidly.
    vec2 P1b = P1 + vec2(0.02, -0.03);
    float dBrowHorn = sdMonoRibbon(p, BI, BU1, BM, BU2, H0, P1b, RA, BC1);

    // 2. Bold outer-right cheek & tapering lower eyelid brush stroke (C1 continuous).
    vec2 O0 = vec2(1.66,  0.76 + lift * 0.48);
    vec2 O1 = vec2(2.14, -0.02);
    vec2 O2 = vec2(0.84, -1.00);
    vec2 OM = mix(O1, O2, 0.54);
    vec2 O3 = BI;

    vec2 dt1 = udBezierT(p, O0, O1, OM);
    float r1 = mix(0.125, 0.165, sin(3.14159265 * dt1.y));
    float dRim1 = dt1.x - r1;

    vec2 dt2 = udBezierT(p, OM, O2, O3);
    float r2 = mix(0.125, 0.012, pow(dt2.y, 1.45));
    float dRim2 = dt2.x - r2;

    // 3. Solid tapered ink wedge sealing the sharp inner corner A -> BI with zero air gap.
    vec2 dtTip = udBezierT(p, A + vec2(0.12, -0.01), mix(A, BI, 0.45), BI);
    float dTip = dtTip.x - mix(0.056, 0.008, dtTip.y);

    float dLower = min(min(dRim1, dRim2), dTip);
    float cornerFade = smoothstep(-0.46, -0.30, p.x);
    float dMinBorder = dScleraR - 0.036 * cornerFade;
    return min(smin(dBrowHorn, dLower, 0.064), dMinBorder);
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec4 terminal = texture(iChannel0, fragCoord / iResolution.xy);
    vec2 middle = 0.5 * iResolution.xy;
    float scale = min(0.132 * iResolution.x, 0.31 * iResolution.y);
    float aa = 1.15 / scale;

    // Local Y-up coordinates centered cleanly on the right-dominant extreme 3/4 pair.
    vec2 centerOffset = vec2(0.15, 0.15);
    vec2 pRaw = vec2(fragCoord.x - middle.x, middle.y - fragCoord.y) / scale + centerOffset;

    // 1. Main-sequence caret gaze + slower secondary head/brow follow-through.
    bool currValid = hasCaret(iCurrentCursor);
    bool prevValid = hasCaret(iPreviousCursor);
    vec2 currPx = currValid ? caretCenter(iCurrentCursor) : middle;
    vec2 prevPx = prevValid ? caretCenter(iPreviousCursor) : currPx;

    float age = max(0.0, iTime - iTimeCursorChange);
    float jumpNorm = length(currPx - prevPx) / max(min(iResolution.x, iResolution.y), 1.0);
    float moveEye  = saccade(age, jumpNorm);
    float moveHead = headFollow(age, jumpNorm);
    vec2 animEyePx  = mix(prevPx, currPx, moveEye);
    vec2 animHeadPx = mix(prevPx, currPx, moveHead);

    vec2 bridgeLocal = vec2(-0.05, -0.22);
    vec2 bridgePx = middle + vec2((bridgeLocal.x - centerOffset.x) * scale,
                                 -(bridgeLocal.y - centerOffset.y) * scale);

    // Unified parallel binocular target vector from the eye bridge -> both eyes
    // always track strictly in parallel with ZERO cross-eyed convergence.
    vec2 dBinoc = vec2(animEyePx.x - bridgePx.x, bridgePx.y - animEyePx.y) / (scale * vec2(1.45, 1.05));
    vec2 binocGaze = currValid ? (dBinoc * inversesqrt(1.0 + dot(dBinoc, dBinoc) * 0.85)) : vec2(0.0);

    vec2 dHead = vec2(animHeadPx.x - bridgePx.x, bridgePx.y - animHeadPx.y) / (scale * vec2(1.55, 1.15));
    vec2 headTarget = currValid ? (dHead * inversesqrt(1.0 + dot(dHead, dHead) * 0.85)) : vec2(0.0);

    // 2. Organic idle gaze after ~3.1s pause: eyes dart first, brows/face follow a beat later.
    float idleStart = 3.1;
    float idleAge = max(0.0, age - idleStart);
    float idleSeed = floor(iTimeCursorChange * 5.0 + 1.0);
    float idleDirect = 0.0;
    vec2 idleEye, idleHead;
    computeIdleGaze(currValid ? idleAge : iTime, idleSeed, idleEye, idleHead, idleDirect);
    float idleBlendEye  = currValid ? quintic((age - idleStart) / 0.62) : 1.0;
    float idleBlendHead = currValid ? quintic((age - (idleStart + 0.12)) / 0.82) : 1.0;

    vec2 drift = microDrift(iTime) * mix(0.45, 1.0, smoothstep(0.15, 1.2, age));

    vec2 gaze = mix(binocGaze, idleEye, idleBlendEye) + drift;
    vec2 headGaze = mix(headTarget, idleHead, idleBlendHead) + drift * 0.35;

    float startle = smoothstep(0.24, 0.62, jumpNorm) * sin(9.5 * min(age, 0.33)) * exp(-4.8 * age);
    float directContact = idleBlendEye * idleDirect;
    float breath = sin(1.38 * iTime);

    // 3. Organic blinking with tiny L/R micro-asymmetry + occasional saccade-blink synergy.
    float blinkL = computeBlink(iTime, 0.0);
    float blinkR = computeBlink(iTime, 0.011);
    float jumpBlinkChance = step(0.62, hash11(floor(iTimeCursorChange * 11.3) * 17.1 + 3.7));
    float jumpBlink = jumpBlinkChance * smoothstep(0.62, 0.95, jumpNorm) * 0.72 * singleBlink(age, 0.85);
    blinkL = max(blinkL, jumpBlink);
    blinkR = max(blinkR, jumpBlink);
    float blinkAvg = 0.5 * (blinkL + blinkR);

    // Living face follow-through: sockets and brows subtly shift toward headGaze + soft breath.
    vec2 faceShift = headGaze * vec2(0.052, 0.032) + vec2(0.0, 0.008 * breath);
    vec2 p = pRaw - faceShift;

    // Dynamic brow & eyelid expression (coherent across sclera cavity + brush-ink silhouette).
    float lidOpenBoost = 0.095 * max(0.0, gaze.y) + 0.048 * startle;
    float browLift   = 0.100 * max(0.0, headGaze.y) + 0.075 * startle - 0.068 * blinkAvg + 0.010 * breath;
    float browFurrow = 0.048 * max(0.0, -headGaze.y) + 0.028 * directContact;
    float browTilt   = headGaze.x;

    // Theme-harmonized hybrid 90s obsidian brush-ink + 3D shading palette (dark & light themes).
    float lightTheme = smoothstep(0.32, 0.76, dot(iBackgroundColor, vec3(0.21, 0.72, 0.07)));
    vec3 lightInkTarget = mix(vec3(0.06, 0.07, 0.09), iForegroundColor * 0.45, 0.38);
    vec3 lightInkCore   = mix(iBackgroundColor, lightInkTarget, 0.44);
    vec3 lightInkSheen  = mix(iBackgroundColor, lightInkTarget, 0.24);
    vec3 lightScleraHi  = mix(iBackgroundColor, vec3(1.0), 0.55);
    vec3 lightScleraSh  = mix(iBackgroundColor * 0.72, mix(iBackgroundColor, iForegroundColor, 0.28), 0.35);
    vec3 lightLidBase   = mix(iBackgroundColor * 0.74, mix(iBackgroundColor, iForegroundColor, 0.28), 0.40);
    vec3 lightLidHi     = mix(iBackgroundColor * 0.90, mix(iBackgroundColor, iForegroundColor, 0.12), 0.40);

    vec3 inkCore = mix(mix(iBackgroundColor * 0.16, vec3(0.012, 0.015, 0.022), 0.88),
                       lightInkCore, lightTheme);
    vec3 inkSheen = mix(mix(iBackgroundColor, iForegroundColor, 0.18),
                        lightInkSheen, lightTheme);
    vec3 inkRim   = mix(mix(iBackgroundColor, iForegroundColor, 0.28),
                        lightInkSheen, lightTheme);
    vec3 scleraBright = mix(mix(iBackgroundColor, mix(iForegroundColor, vec3(0.89, 0.93, 0.94), 0.48), 0.72),
                            lightScleraHi, lightTheme);
    vec3 scleraShade  = mix(mix(iBackgroundColor, vec3(0.28, 0.36, 0.42), 0.50),
                            lightScleraSh, lightTheme);
    vec3 lidBase = mix(mix(iBackgroundColor, iForegroundColor, 0.17),
                       lightLidBase, lightTheme);
    vec3 lidHi   = mix(mix(iBackgroundColor, iForegroundColor, 0.30),
                       lightLidHi, lightTheme);
    vec3 shCol   = mix(vec3(0.010, 0.014, 0.022), iBackgroundColor * 0.66, lightTheme);

    // 4. Evaluate compact left or massive right eye cleanly across the nose bridge split (x = -0.635).
    bool isRight = (p.x > -0.635);
    vec2 qEye;
    float upperQy, lowerQy, uEye;
    float dSclera = isRight
        ? sdRightSclera(p, browLift, browFurrow, lidOpenBoost, qEye, upperQy, lowerQy, uEye)
        : sdLeftSclera (p, browLift, browFurrow, lidOpenBoost, qEye, upperQy, lowerQy, uEye);
    float dInk = isRight
        ? sdRightInk(p, dSclera, browLift, browFurrow, lidOpenBoost, browTilt)
        : sdLeftInk (p, dSclera, browLift, browFurrow, lidOpenBoost, browTilt);

    // Soft cast drop shadow beneath the entire graphic eye pair (down-right, upper-left key light).
    vec2 pSh = p - vec2(0.045, -0.065);
    vec2 qSh;
    float uSh, lSh, ueSh;
    bool shRight = (pSh.x > -0.635);
    float dSclSh = shRight
        ? sdRightSclera(pSh, browLift, browFurrow, lidOpenBoost, qSh, uSh, lSh, ueSh)
        : sdLeftSclera (pSh, browLift, browFurrow, lidOpenBoost, qSh, uSh, lSh, ueSh);
    float dInkSh = shRight
        ? sdRightInk(pSh, dSclSh, browLift, browFurrow, lidOpenBoost, browTilt)
        : sdLeftInk (pSh, dSclSh, browLift, browFurrow, lidOpenBoost, browTilt);
    float rawShadow = 1.0 - smoothstep(-0.04, 0.16, dInkSh);

    float inkMask    = 1.0 - smoothstep(-aa, aa, dInk);
    float scleraMask = 1.0 - smoothstep(-aa, aa, dSclera);

    // Bold obsidian-black 90s brush-ink silhouette with subtle sumi-ink upper brow-ridge sheen
    // and delicate dark-theme outer-edge rim separation so the sweeping horn hooks pop cleanly
    // against dark terminal backgrounds while preserving strong black-ink vs lid contrast on blinks.
    float eyeScale = isRight ? 1.0 : 0.50;
    float inkDepth = clamp(-dInk / (0.22 * mix(0.60, 1.0, eyeScale)), 0.0, 1.0);
    float browBand = smoothstep(0.04, 0.52, inkDepth) * (1.0 - smoothstep(0.52, 1.0, inkDepth));
    float upperArch = isRight ? smoothstep(-0.20, 1.15, p.y) : smoothstep(-0.45, 0.18, p.y);
    float browSheen = browBand * upperArch * (1.0 - scleraMask);

    float outerRimBand = (1.0 - smoothstep(0.0, (0.046 * mix(0.70, 1.0, eyeScale)) + aa, -dInk)) * (1.0 - lightTheme);
    vec2 eyeMid = isRight ? vec2(0.85, -0.05) : vec2(-1.42, -0.42);
    float rimKey = 0.52 + 0.48 * clamp(dot(normalize(p - eyeMid + vec2(1e-4)), normalize(vec2(-0.55, 0.83))), -0.35, 1.0);

    vec3 inkArt = mix(inkCore, inkSheen, browSheen * mix(0.48, 0.52, lightTheme));
    inkArt = mix(inkArt, inkRim, outerRimBand * 0.44 * rimKey);

    // 5. Eye interior shading (3D spherical sclera + ruby-crimson iris + catchlights + lids).
    vec3 eyeInterior = inkCore;
    if (scleraMask > 0.001) {
        // Normalized 3D dome coordinates in each eye's tilted frame.
        vec2 qCenter = isRight ? vec2(0.06, -0.24) : vec2(0.01, -0.12);
        vec2 qRadii  = isRight ? vec2(1.24,  0.56) : vec2(0.60,  0.29);
        vec2 qNorm = clamp((qEye - qCenter) / qRadii, vec2(-1.1), vec2(1.1));

        // 3D spherical sclera shading (key light from upper-left).
        float r2 = min(dot(qNorm, qNorm), 0.98);
        float dome = sqrt(max(0.0, 1.0 - r2));
        vec3 nSclera = normalize(vec3(qNorm.x * 0.82, qNorm.y * 0.82, dome + 0.40));
        float lightSclera = clamp(0.55 + 0.45 * dot(nSclera, normalize(vec3(-0.35, 0.48, 0.80))), 0.0, 1.0);
        float rimAO = smoothstep(0.0, 0.22 * mix(0.55, 1.0, eyeScale), -dSclera);
        vec3 sclera = mix(scleraShade, scleraBright, 0.36 + 0.64 * lightSclera * (0.50 + 0.50 * rimAO));

        // 3D spherical eyeball projection so motion eases organically toward socket rims.
        vec2 gSph = gaze * inversesqrt(1.0 + 0.35 * dot(gaze, gaze)) * 1.16;

        // Perspective-scaled rest center & strictly parallel binocular travel (~1:2 L/R ratio).
        // Asymmetric vertical travel + smooth inner-plunge clearance on the giant right eye keep
        // both pupils and primary upper-left catchlights cleanly visible even at extreme Left-Up gaze.
        vec2 eCenter = isRight ? vec2(0.87, -0.16) : vec2(-1.44, -0.45);
        float yTravel = isRight ? (gSph.y > 0.0 ? 0.115 : 0.235)
                                : (gSph.y > 0.0 ? 0.088 : 0.115);
        float xTravel = isRight ? 0.44 : 0.24;
        float leftPlunge   = smoothstep(0.0, 1.0, -gSph.x) * (-gSph.x);
        float leftUpClear  = leftPlunge * smoothstep(0.0, 0.80, gSph.y);
        float rightUpClear = smoothstep(0.0, 1.0, gSph.x) * gSph.x * smoothstep(0.0, 0.80, gSph.y);
        float tiltFollow = isRight ? (0.105 * gSph.x - 0.140 * leftPlunge - 0.080 * leftUpClear)
                                   : (-0.062 * gSph.x - 0.040 * rightUpClear);
        vec2 pupilCenter = eCenter + vec2(gSph.x * xTravel, gSph.y * yTravel + tiltFollow);

        // Layered NO FEAR ruby-crimson iris & pupil with 3/4 + 3D eyeball foreshortening.
        vec2 rel = p - pupilCenter;
        vec2 perspScale = isRight ? vec2(1.0, 1.0) : vec2(1.15, 1.0);
        vec2 relP = rel * perspScale;

        float gMag = min(length(gSph), 1.0);
        vec2 gDir = gMag > 1e-4 ? gSph / gMag : vec2(1.0, 0.0);
        float squash = 1.0 / (1.0 - 0.15 * gMag * gMag);
        vec2 relForeshort = relP + gDir * (dot(relP, gDir) * (squash - 1.0));

        float irisR = isRight ? 0.460 : 0.225;
        float rIris = length(relForeshort);
        float irisMask = 1.0 - smoothstep(irisR - aa, irisR + aa, rIris);
        float lightKeep = 0.0;

        if (irisMask > 0.001) {
            float rN = clamp(rIris / irisR, 0.0, 1.0);
            float ang = atan(relForeshort.y, relForeshort.x + 1e-5);

            // Deep NO FEAR ruby-crimson iris palette: oxblood upper arch, glowing ruby lower crescent.
            vec3 irisDark = mix(vec3(0.24, 0.038, 0.048), mix(vec3(0.46, 0.10, 0.12), iBackgroundColor, 0.22), lightTheme);
            vec3 irisMid  = mix(vec3(0.58, 0.088, 0.095), mix(vec3(0.78, 0.12, 0.14), iBackgroundColor, 0.20), lightTheme);
            vec3 irisGlow = mix(vec3(0.90, 0.23,  0.17),  mix(vec3(0.96, 0.26, 0.19), iBackgroundColor, 0.14), lightTheme);
            vec3 limbal   = mix(vec3(0.11, 0.020, 0.026), mix(vec3(0.28, 0.08, 0.10), iBackgroundColor, 0.26), lightTheme);

            float upperShade = smoothstep(0.55, -0.65, relForeshort.y / irisR);
            float streaks = 0.5 + 0.5 * cos(ang * 18.0 + 1.4 * sin(ang * 6.0));
            vec3 irisCol = mix(irisDark, irisMid, 0.30 + 0.70 * upperShade);
            irisCol = mix(irisCol, irisGlow, 0.58 * pow(upperShade, 2.0) * (0.65 + 0.35 * streaks) * smoothstep(0.30, 0.85, rN));
            irisCol *= 0.90 + 0.14 * streaks;

            float limbalRing = smoothstep(0.75, 0.92, rN);
            irisCol = mix(irisCol, limbal, 0.88 * limbalRing);

            // Crisp jet-black pupil on dark themes, deep clean graphite-charcoal pupil on light themes.
            float pupilBase = isRight ? 0.215 : 0.106;
            float pupilScale = isRight ? 1.0 : 0.49;
            float pupilR = pupilBase + (0.022 * directContact - 0.016 * max(startle, 0.0)) * pupilScale;
            float pupilMask = 1.0 - smoothstep(pupilR - aa, pupilR + aa, rIris);
            vec3 pupilCol = mix(vec3(0.032, 0.022, 0.026), mix(iBackgroundColor, vec3(0.06, 0.055, 0.07), 0.66), lightTheme);
            irisCol = mix(irisCol, pupilCol, pupilMask);

            // Double glossy catchlights with subtle corneal depth parallax (upper-left key light).
            float gScale = isRight ? 1.26 : 0.63;
            vec2 relCornea = rel + gSph * 0.032 * gScale;
            vec2 g1 = relCornea - vec2(-0.105, 0.118) * gScale;
            vec2 g1Rot = vec2(0.84 * g1.x - 0.54 * g1.y, 0.54 * g1.x + 0.84 * g1.y);
            float glint1 = 1.0 - smoothstep(0.082 * gScale - aa, 0.082 * gScale + aa, length(g1Rot / vec2(0.82, 1.16)));
            float glint2 = 1.0 - smoothstep(0.033 * gScale - aa, 0.033 * gScale + aa, length(relCornea - vec2(0.098, -0.098) * gScale));

            vec3 glintCol = mix(vec3(0.96, 0.93, 0.93), vec3(0.995, 0.99, 0.99), lightTheme);
            irisCol = mix(irisCol, glintCol, mix(0.88, 0.94, lightTheme) * glint1);
            irisCol = mix(irisCol, glintCol, mix(0.66, 0.74, lightTheme) * glint2);
            lightKeep = max(max(glint1, glint2 * 0.85) * 0.92, pupilMask * 0.55) * irisMask * lightTheme;

            sclera = mix(sclera, irisCol, irisMask);
        }

        // Bidirectional eyelid-gaze coupling + smooth organic blink along each eye's tilted scowl.
        // Taper lid droop smoothly into both sharp corners so lids hinge cleanly with zero corner kinks.
        float eyeBlink = isRight ? blinkR : blinkL;
        float lidArch  = pow(max(sin(3.14159265 * uEye), 0.0), 0.58);
        float lidDown   = (0.072 * max(0.0, -gSph.y) + 0.018 * directContact) * eyeScale * lidArch;
        float lidSquint = (0.036 * max(0.0,  gSph.y) + 0.015 * directContact) * eyeScale * lidArch;

        float restUpper = upperQy - lidDown;
        float restLower = lowerQy - 0.025 * eyeScale + lidSquint;
        // Relaxed closed-eye seam sweeping gracefully from outer corner to sharp inner corner.
        float meetQ = mix(lowerQy, upperQy, 0.30) - 0.025 * eyeScale * sin(3.14159265 * uEye);

        float curUpper = mix(restUpper, meetQ, eyeBlink);
        float curLower = mix(restLower, meetQ, eyeBlink);

        // Hooded cast shadow falling from the heavy upper brow/lid onto the eyeball.
        float shadowW = 0.24 * mix(0.55, 1.0, eyeScale);
        float lidShadowBand = smoothstep(curUpper - shadowW, curUpper + 0.025 * eyeScale, qEye.y);
        sclera *= 1.0 - (mix(0.32, 0.26, lightTheme) + 0.10 * eyeBlink) * lidShadowBand * (1.0 - lightKeep);

        // 3D curved eyelid shading with subtle upper eyelid dome & crease depth.
        float lidSpan = max(upperQy - lowerQy, 0.05);
        float lidV = clamp((qEye.y - curUpper) / lidSpan, 0.0, 1.0);
        float lidShade = clamp(0.38 + 0.44 * lightSclera + 0.22 * sin(3.14159265 * lidV), 0.0, 1.0);
        vec3 upperLidCol = mix(lidBase, lidHi, lidShade);
        vec3 lowerLidCol = mix(lidBase * 0.86, lidHi * 0.90, clamp(0.32 + 0.48 * lightSclera, 0.0, 1.0));
        float upperCover = smoothstep(curUpper - aa, curUpper + aa, qEye.y);
        float lowerCover = 1.0 - smoothstep(curLower - aa, curLower + aa, qEye.y);

        // Crisp inked lash seam along active eyelid edges (tapers cleanly into both corners).
        float cornerTaper = smoothstep(0.0, 0.13, uEye) * smoothstep(1.0, 0.87, uEye);
        float gapOpen = max(0.0, curUpper - curLower);
        float activeLid = smoothstep(0.02, 0.12, eyeBlink + max(0.0, -gSph.y) * 0.20);
        float upperLashW = (0.044 * mix(0.62, 1.0, eyeScale)) * (0.30 + 0.70 * cornerTaper);
        float lowerLashW = (0.024 * mix(0.62, 1.0, eyeScale)) * (0.30 + 0.70 * cornerTaper);
        float upperLash = (1.0 - smoothstep(0.0, upperLashW + aa, abs(qEye.y - curUpper))) * activeLid;
        float lowerLash = (1.0 - smoothstep(0.0, lowerLashW + aa, abs(qEye.y - curLower)))
                        * smoothstep(0.10, 0.28, eyeBlink) * smoothstep(0.03 * eyeScale, 0.16 * eyeScale, gapOpen);

        eyeInterior = mix(sclera, lowerLidCol, lowerCover);
        eyeInterior = mix(eyeInterior, upperLidCol, upperCover);
        eyeInterior = mix(eyeInterior, inkCore, clamp(max(upperLash, lowerLash * 0.75), 0.0, 1.0) * mix(1.0, 0.84, lightTheme));
    }

    // Final scene composition over terminal background.
    float shadowAmt = rawShadow * mix(0.38 * 0.50, 0.34, lightTheme);
    vec3 eyeComp = mix(inkArt, eyeInterior, scleraMask);
    vec3 scene = iBackgroundColor;
    scene = mix(scene, shCol, shadowAmt);
    scene = mix(scene, eyeComp, max(inkMask, scleraMask));

    float totalOpacity = max(max(inkMask, scleraMask), shadowAmt);
    fragColor = vec4(blendBackground(terminal, fragCoord, scene, totalOpacity), terminal.a);
}
