// NO FEAR Twin Eyes — symmetric bold V-angled 90s brush-ink eyes with deep
// NO FEAR ruby-crimson irises, subtle 3D spherical sclera shading, and an
// angled upper-lid cast shadow band.
// Built for Ghostty with natural main-sequence saccades, delayed brow/face
// follow-through, strictly parallel binocular tracking, bidirectional eyelid-gaze
// coupling, organic variable-interval blinking, micro-drift, and lively idle glances.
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

// Variable-interval organic blinking (1.8s–6.4s between blinks, occasional
// double-blinks, occasional slower brooding blinks, and tiny L/R phase lag).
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

// Evaluate y(x) on a quadratic Bezier (A, B, C) with monotonic increasing x (A.x <= B.x <= C.x).
float bezierYAtX(float x, vec2 A, vec2 B, vec2 C) {
    float xc = clamp(x, A.x, C.x);
    float a = A.x - 2.0 * B.x + C.x;
    float b = 2.0 * (B.x - A.x);
    float c = A.x - xc;
    float t;
    if (abs(a) < 1e-5) {
        t = clamp(-c / max(b, 1e-5), 0.0, 1.0);
    } else {
        float disc = max(0.0, b * b - 4.0 * a * c);
        t = clamp((-b + sqrt(disc)) / (2.0 * a), 0.0, 1.0);
    }
    float om = 1.0 - t;
    return om * om * A.y + 2.0 * om * t * B.y + t * t * C.y;
}

// Transform mirrored half-eye coordinate q = (abs(x), y) into tilted V-eye frame e = (ex, ey).
// Chord connects inner sclera tip (0.61, -0.52) to outer-upper corner (2.06, +0.62) at +38.2 deg.
const vec2 EYE_MID = vec2(1.335, 0.050);
const float EYE_TILT = 0.667; // 38.2 degrees

vec2 toEyeLocal(vec2 q) {
    return rotCCW(q - EYE_MID, -EYE_TILT);
}

// Exact signed distance to the symmetric V-angled sclera aperture in mirrored q = (abs(x), y).
// Outputs local eye coordinate e, exact upper/lower sclera bounds eyUpper/eyLower, and uEye in [0,1].
float sdTwinSclera(vec2 q, float lidOpenBoost, out vec2 e, out float eyUpper, out float eyLower, out float uEye) {
    e = toEyeLocal(q);

    // Three C1-smooth/sharp-cornered quadratic Beziers bounding the iconic V-angled aperture:
    // Upper fiercely arched diagonal scowl + deeply rounded outer cheek + crisp inner point.
    vec2 P_in  = vec2(-0.920,  0.000);
    vec2 P_out = vec2( 0.920,  0.000);
    vec2 C_top = vec2( 0.020,  0.235 + lidOpenBoost * 1.50);
    vec2 P_mid = vec2( 0.045, -0.665);
    vec2 C_lo1 = vec2(-0.440, -0.665);
    vec2 C_lo2 = vec2( 0.700, -0.665);

    float dTop = udBezierT(e, P_in,  C_top, P_out).x;
    float dLo1 = udBezierT(e, P_in,  C_lo1, P_mid).x;
    float dLo2 = udBezierT(e, P_mid, C_lo2, P_out).x;
    float dAbs = min(dTop, min(dLo1, dLo2));

    uEye    = clamp((e.x - P_in.x) / (P_out.x - P_in.x), 0.0, 1.0);
    eyUpper = bezierYAtX(e.x, P_in, C_top, P_out);
    eyLower = (e.x < P_mid.x) ? bezierYAtX(e.x, P_in,  C_lo1, P_mid)
                              : bezierYAtX(e.x, P_mid, C_lo2, P_out);

    bool inside = (e.x > P_in.x) && (e.x < P_out.x) && (e.y < eyUpper) && (e.y > eyLower);
    return inside ? -dAbs : dAbs;
}

// Aggressive variable-width 90s brush-ink silhouette for one half-eye (q = (abs(x), y)):
// combines the thick sweeping lower/outer cheek rim, the flared heavy upper brow ridge
// with bold rounded outer overhang, and the subtle sharp upturned inner corner tip.
float sdTwinInkSilhouette(vec2 q, vec2 qBrow, float dSclera, vec2 e, float lift, float furrow, float tilt) {
    // 1. Variable-width cheek & lower sclera rim: sturdy ~0.142 along bottom belly,
    //    swelling aggressively to ~0.258 along the steep outer cheek sweep, tucking under brow notch.
    float cheekWeight = smoothstep(0.05, 0.85, e.x) * (1.0 - smoothstep(-0.08, 0.14, e.y));
    float innerWeight = smoothstep(-0.22, -0.92, e.x) * (1.0 - smoothstep(-0.18, 0.12, e.y));
    float rimThick = 0.142 + 0.116 * cheekWeight + 0.036 * innerWeight;
    float dRim = dSclera - rimThick;

    // 2. Massive diagonal upper brow sweep plunging steeply toward the nose bridge.
    vec2 A1 = vec2(0.55, -0.44 - furrow * 0.45);
    vec2 B1 = vec2(1.38,  0.46 + lift * 0.55 - furrow * 0.22);
    vec2 C1 = vec2(2.08,  0.86 + lift + tilt * 0.025);
    vec2 dt1 = udBezierT(qBrow, A1, B1, C1);
    float r1 = mix(0.138, 0.212, smoothstep(0.0, 0.88, dt1.y));
    float dBrowMain = dt1.x - r1;

    // 3. Bold chisel-brush outer brow crest & flare projecting cleanly past the outer cheek.
    //    C1 -> D2 continues the tangent smoothly from B1 -> C1, tapering cleanly into a fierce 90s brush flare.
    vec2 D2 = vec2(2.29,  0.98 + lift + tilt * 0.032);
    vec2 E2 = vec2(2.50,  0.86 + lift * 0.90 + tilt * 0.035);
    vec2 dt2 = udBezierT(qBrow, C1, D2, E2);
    float r2 = mix(0.212, 0.078, pow(dt2.y, 0.78));
    float dBrowCap = dt2.x - r2;
    float dBrow = min(dBrowMain, dBrowCap);

    // 4. Subtle sharp upturned inner corner wingtip with a clean nose-bridge gap (NO X-bridge).
    //    Flows in one unbroken sweeping lower curve into a crisp upturned tip.
    vec2 A3 = vec2(0.70, -0.51 - furrow * 0.25);
    vec2 B3 = vec2(0.36, -0.63 - furrow * 0.20);
    vec2 C3 = vec2(0.085, -0.41 - furrow * 0.12);
    vec2 dt3 = udBezierT(q, A3, B3, C3);
    float r3 = 0.198 * pow(max(0.0, 1.0 - dt3.y), 0.92) + 0.004;
    float dClaw = dt3.x - r3;

    float dOut = smin(dRim, dBrow, 0.042);
    dOut = smin(dOut, dClaw, 0.085);
    return dOut;
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec4 terminal = texture(iChannel0, fragCoord / iResolution.xy);
    vec2 middle = 0.5 * iResolution.xy;
    float scale = min(0.125 * iResolution.x, 0.34 * iResolution.y);
    float aa = 1.15 / scale;

    // Local Y-up coordinates centered cleanly on the symmetric pair (Ghostty Metal: y=0 at top).
    vec2 pRaw = vec2(fragCoord.x - middle.x, middle.y - fragCoord.y) / scale;
    pRaw.y += 0.10;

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

    vec2 bridgeLocal = vec2(0.0, -0.04);
    vec2 bridgePx = middle + vec2(bridgeLocal.x * scale, -(bridgeLocal.y - 0.10) * scale);

    // Unified strictly parallel binocular target vector from nose bridge -> ZERO cross-eyed convergence.
    vec2 dBinoc = vec2(animEyePx.x - bridgePx.x, bridgePx.y - animEyePx.y) / (scale * vec2(1.45, 1.05));
    vec2 binocGaze = currValid ? (dBinoc * inversesqrt(1.0 + dot(dBinoc, dBinoc) * 0.85)) : vec2(0.0);

    vec2 dHead = vec2(animHeadPx.x - bridgePx.x, bridgePx.y - animHeadPx.y) / (scale * vec2(1.55, 1.15));
    vec2 headTarget = currValid ? (dHead * inversesqrt(1.0 + dot(dHead, dHead) * 0.85)) : vec2(0.0);

    // 2. Organic idle gaze after ~3.1s pause, with lagged brow/face follow-through.
    float idleStart = 3.1;
    float idleAge = max(0.0, age - idleStart);
    float idleSeed = floor(iTimeCursorChange * 5.0 + 1.0);
    float idleDirect = 0.0;
    vec2 idleEye, idleHead;
    computeIdleGaze(currValid ? idleAge : iTime, idleSeed, idleEye, idleHead, idleDirect);
    float idleBlendEye  = currValid ? quintic((age - idleStart) / 0.62) : 1.0;
    float idleBlendHead = currValid ? quintic((age - (idleStart + 0.12)) / 0.82) : 1.0;

    // Subtle continuous fixational micro-drift.
    vec2 drift = microDrift(iTime) * mix(0.45, 1.0, smoothstep(0.15, 1.2, age));

    vec2 gaze = mix(binocGaze, idleEye, idleBlendEye) + drift;
    vec2 headGaze = mix(headTarget, idleHead, idleBlendHead) + drift * 0.35;

    // Smooth startle widen on sudden jumps + soft living breath rhythm.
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

    // Living face follow-through: sockets and brows glide softly toward headGaze.
    vec2 faceShift = headGaze * vec2(0.048, 0.030) + vec2(0.0, 0.007 * breath);
    vec2 p = pRaw - faceShift;
    vec2 pBrow = pRaw - faceShift * 1.28;

    // Dynamic brow & eyelid expression (smooth lid tracking, scowl furrow, blink compression).
    float lidOpenBoost = 0.118 * max(0.0, gaze.y) + 0.050 * startle;
    float browLift   = 0.068 * max(0.0, headGaze.y) + 0.055 * startle - 0.052 * blinkAvg + 0.008 * breath;
    float browFurrow = 0.040 * max(0.0, -headGaze.y) + 0.022 * directContact;
    float browTilt   = headGaze.x;

    // Theme-harmonized hybrid 90s brush-ink + 3D shading palette (dark & light themes).
    float lightTheme = smoothstep(0.32, 0.76, dot(iBackgroundColor, vec3(0.21, 0.72, 0.07)));
    vec3 lightInkTarget = mix(vec3(0.06, 0.07, 0.09), iForegroundColor * 0.45, 0.38);
    vec3 lightInkCore   = mix(iBackgroundColor, lightInkTarget, 0.44);
    vec3 lightInkSheen  = mix(iBackgroundColor, lightInkTarget, 0.24);
    vec3 lightScleraHi  = mix(iBackgroundColor, vec3(1.0), 0.55);
    vec3 lightScleraSh  = mix(iBackgroundColor * 0.72, mix(iBackgroundColor, iForegroundColor, 0.28), 0.35);
    vec3 lightLidBase   = mix(iBackgroundColor * 0.74, mix(iBackgroundColor, iForegroundColor, 0.28), 0.40);
    vec3 lightLidHi     = mix(iBackgroundColor * 0.90, mix(iBackgroundColor, iForegroundColor, 0.12), 0.40);

    vec3 inkCol = mix(vec3(0.012, 0.015, 0.022), lightInkCore, lightTheme);
    vec3 inkSheen = mix(mix(iBackgroundColor, iForegroundColor, 0.22), lightInkSheen, lightTheme);
    vec3 scleraBright = mix(mix(iBackgroundColor, mix(iForegroundColor, vec3(0.89, 0.93, 0.94), 0.50), 0.74),
                            lightScleraHi, lightTheme);
    vec3 scleraShade  = mix(mix(iBackgroundColor, vec3(0.33, 0.40, 0.46), 0.56),
                            lightScleraSh, lightTheme);
    vec3 lidBase = mix(mix(iBackgroundColor, iForegroundColor, 0.17),
                       lightLidBase, lightTheme);
    vec3 lidHi   = mix(mix(iBackgroundColor, iForegroundColor, 0.30),
                       lightLidHi, lightTheme);
    vec3 shCol   = mix(vec3(0.012, 0.016, 0.024), iBackgroundColor * 0.66, lightTheme);

    // 4. Evaluate symmetric half-eye SDFs (mirrored cleanly across x = 0).
    bool isRight = (p.x >= 0.0);
    float side = isRight ? 1.0 : -1.0;
    vec2 q = vec2(abs(p.x), p.y);
    vec2 qBrow = vec2(abs(pBrow.x), pBrow.y);
    float sideTilt = side * browTilt;

    vec2 e;
    float eyUpper, eyLower, uEye;
    float dSclera = sdTwinSclera(q, lidOpenBoost, e, eyUpper, eyLower, uEye);
    float dInk = sdTwinInkSilhouette(q, qBrow, dSclera, e, browLift, browFurrow, sideTilt);

    // Soft grounding drop shadow behind the bold brush-ink silhouette.
    vec2 pSh = p - vec2(0.042, -0.060);
    vec2 pBrowSh = pBrow - vec2(0.042, -0.060);
    vec2 qSh = vec2(abs(pSh.x), pSh.y);
    vec2 qBrowSh = vec2(abs(pBrowSh.x), pBrowSh.y);
    vec2 eSh;
    float uSh, lSh, ueSh;
    float dScleraSh = sdTwinSclera(qSh, lidOpenBoost, eSh, uSh, lSh, ueSh);
    float dInkSh = sdTwinInkSilhouette(qSh, qBrowSh, dScleraSh, eSh, browLift, browFurrow, (pSh.x >= 0.0 ? 1.0 : -1.0) * browTilt);
    float rawShadow = 1.0 - smoothstep(-0.04, 0.16, dInkSh);

    float inkMask   = 1.0 - smoothstep(-aa, aa, dInk);
    float innerMask = 1.0 - smoothstep(-aa, aa, dSclera);

    // Subtle crisp obsidian edge sheen along the upper brow crest (keeps sculpted 3D bevel on dark & light themes).
    float browTopEdge = smoothstep(0.0, 0.09, -dInk) * (1.0 - smoothstep(0.09, 0.20, -dInk));
    float browSheenMask = smoothstep(0.18, 0.92, qBrow.y) * smoothstep(0.06, 0.22, e.y) * browTopEdge * (1.0 - innerMask);
    vec3 brushInkCol = mix(inkCol, inkSheen, mix(0.28, 0.52, lightTheme) * browSheenMask);

    // 5. Eye interior shading (3D sclera + angled upper shadow band + ruby iris/pupil + V-angled eyelids).
    vec3 eyeArt = brushInkCol;
    if (innerMask > 0.001) {
        // Normalized 3D dome coordinates inside the tilted socket.
        float midEy = 0.5 * (eyUpper + eyLower);
        float halfH = max(0.5 * (eyUpper - eyLower), 0.12);
        vec2 domeCoord = clamp(vec2(e.x / 0.92, (e.y - midEy) / halfH), vec2(-1.05), vec2(1.05));
        float r2 = min(dot(domeCoord, domeCoord), 0.98);
        float dome = sqrt(max(0.0, 1.0 - r2));
        // Convert local eye normal back into screen space so both eyes share the same upper-left key light.
        vec2 nXY = rotCCW(domeCoord * 0.82, EYE_TILT);
        nXY.x *= side;
        vec3 nSclera = normalize(vec3(nXY.x, nXY.y, dome + 0.42));
        float lightSclera = clamp(0.56 + 0.44 * dot(nSclera, normalize(vec3(-0.35, 0.48, 0.80))), 0.0, 1.0);
        float rimAO = smoothstep(0.0, 0.20, -dSclera);
        vec3 sclera = mix(scleraShade, scleraBright, 0.44 + 0.56 * lightSclera * (0.58 + 0.42 * rimAO));

        // 3D spherical eyeball projection for organic gaze motion.
        vec2 gSph = gaze * inversesqrt(1.0 + 0.35 * dot(gaze, gaze)) * 1.12;

        // Strictly parallel horizontal & vertical travel, with subtle V-axis tracking
        // so both irises remain bold and clearly framed inside their steep 38-deg sockets.
        float yTravel = gSph.y > 0.0 ? 0.130 : 0.195;
        float tiltFollow = side * 0.065 * gSph.x;
        vec2 eCenter = vec2(side * 1.34, -0.065);
        vec2 pupilCenter = eCenter + vec2(gSph.x * 0.31, gSph.y * yTravel + tiltFollow);

        // 3D eyeball foreshortening as iris turns toward the socket rim.
        vec2 rel = p - pupilCenter;
        float gMag = min(length(gSph), 1.0);
        vec2 gDir = gMag > 1e-4 ? gSph / gMag : vec2(1.0, 0.0);
        float squash = 1.0 / (1.0 - 0.14 * gMag * gMag);
        vec2 relForeshort = rel + gDir * (dot(rel, gDir) * (squash - 1.0));

        float irisR = 0.385;
        float rIris = length(relForeshort);
        float irisMask = 1.0 - smoothstep(irisR - aa, irisR + aa, rIris);
        float lightKeep = 0.0;

        if (irisMask > 0.001) {
            float rN = clamp(rIris / irisR, 0.0, 1.0);
            float ang = atan(relForeshort.y, relForeshort.x + 1e-5);

            // Deep NO FEAR ruby-crimson iris: oxblood upper arch, glowing ruby lower crescent.
            vec3 irisDark = mix(vec3(0.24, 0.038, 0.048), mix(vec3(0.46, 0.10, 0.12), iBackgroundColor, 0.22), lightTheme);
            vec3 irisMid  = mix(vec3(0.58, 0.085, 0.095), mix(vec3(0.78, 0.12, 0.14), iBackgroundColor, 0.20), lightTheme);
            vec3 irisGlow = mix(vec3(0.88, 0.22,  0.17),  mix(vec3(0.96, 0.26, 0.19), iBackgroundColor, 0.14), lightTheme);
            vec3 limbal   = mix(vec3(0.11, 0.020, 0.026), mix(vec3(0.28, 0.08, 0.10), iBackgroundColor, 0.26), lightTheme);

            float upperShade = smoothstep(0.55, -0.65, relForeshort.y / irisR);
            float streaks = 0.5 + 0.5 * cos(ang * 18.0 + 1.4 * sin(ang * 6.0));
            vec3 irisCol = mix(irisDark, irisMid, 0.32 + 0.68 * upperShade);
            irisCol = mix(irisCol, irisGlow, 0.60 * pow(upperShade, 2.0) * (0.65 + 0.35 * streaks) * smoothstep(0.28, 0.85, rN));
            irisCol *= 0.90 + 0.14 * streaks;

            float limbalRing = smoothstep(0.76, 0.93, rN);
            irisCol = mix(irisCol, limbal, 0.88 * limbalRing);

            // Crisp jet-black pupil on dark themes, deep clean graphite-charcoal pupil on light themes.
            float pupilR = 0.168 + 0.016 * directContact - 0.014 * max(startle, 0.0);
            float pupilMask = 1.0 - smoothstep(pupilR - aa, pupilR + aa, rIris);
            vec3 pupilCol = mix(vec3(0.030, 0.020, 0.024), mix(iBackgroundColor, vec3(0.06, 0.055, 0.07), 0.66), lightTheme);
            irisCol = mix(irisCol, pupilCol, pupilMask);

            // Double glossy catchlights + subtle curved lower-right rim reflection with corneal depth parallax.
            vec2 relCornea = rel + gSph * 0.032;
            vec2 g1 = relCornea - vec2(-0.115, 0.122);
            vec2 g1Rot = vec2(0.84 * g1.x - 0.54 * g1.y, 0.54 * g1.x + 0.84 * g1.y);
            float glint1 = 1.0 - smoothstep(0.084 - aa, 0.084 + aa, length(g1Rot / vec2(0.82, 1.15)));
            float glint2 = 1.0 - smoothstep(0.034 - aa, 0.034 + aa, length(relCornea - vec2(0.118, -0.108)));

            // Sleek subtle curved lower-right sheen echoing the glossy 90s ruby iris finish.
            float rCornea = length(relCornea) / irisR;
            float aCornea = atan(relCornea.y, relCornea.x + 1e-5);
            float arcBand = (1.0 - smoothstep(0.028, 0.068, abs(rCornea - 0.72)))
                          * smoothstep(-1.35, -0.95, aCornea) * (1.0 - smoothstep(-0.35, -0.05, aCornea));

            vec3 glintCol = mix(vec3(0.95, 0.92, 0.92), vec3(0.995, 0.99, 0.99), lightTheme);
            irisCol = mix(irisCol, glintCol, mix(0.88, 0.94, lightTheme) * glint1);
            irisCol = mix(irisCol, glintCol, mix(0.68, 0.74, lightTheme) * glint2);
            irisCol = mix(irisCol, glintCol, mix(0.34, 0.40, lightTheme) * arcBand);
            lightKeep = max(max(glint1, glint2 * 0.85) * 0.92, pupilMask * 0.55) * irisMask * lightTheme;

            sclera = mix(sclera, irisCol, irisMask);
        }

        // Bidirectional eyelid-gaze coupling + organic blink along each eye's tilted V angle.
        float eyeBlink = isRight ? blinkR : blinkL;
        float lidDown   = 0.082 * max(0.0, -gSph.y) + 0.020 * directContact;
        float lidSquint = 0.038 * max(0.0,  gSph.y) + 0.018 * directContact;
        float restUpper = eyUpper - lidDown * sin(3.14159265 * uEye);
        float restLower = eyLower - 0.035 + lidSquint * sin(3.14159265 * uEye);

        // Relaxed curved closed-eye seam tucking gently along the tilted V angle and meeting corners cleanly.
        float meetEy = mix(eyLower, eyUpper, 0.34) - 0.038 * sin(3.14159265 * uEye);

        float curUpper = mix(restUpper, meetEy, eyeBlink);
        float curLower = mix(restLower, meetEy, eyeBlink);

        // Signature angled 90s graphic cast shadow band beneath the heavy upper brow/eyelid.
        float dBelowLid = curUpper - e.y;
        float graphicBand = 1.0 - smoothstep(0.20, 0.255, dBelowLid);
        float softFalloff = 1.0 - smoothstep(0.0, 0.35, dBelowLid);
        float lidShadeAmt = (0.20 * graphicBand + 0.12 * softFalloff) * (1.0 + 0.22 * eyeBlink);
        sclera *= 1.0 - lidShadeAmt * mix(1.0, mix(1.0, 0.78, irisMask), lightTheme) * (1.0 - lightKeep);
        // Cool graphic shadow tint on the white sclera band (matching ref_twin_grid.png).
        sclera = mix(sclera, scleraShade * 0.95, 0.30 * graphicBand * (1.0 - irisMask));

        // Sculpted eyelid shading with subtle shadow crease just above the lash seam.
        float upperLidCrease = 0.82 + 0.18 * smoothstep(0.0, 0.22, e.y - curUpper);
        vec3 upperLidCol = mix(lidBase, lidHi, clamp(0.46 + 0.54 * lightSclera, 0.0, 1.0)) * upperLidCrease;
        vec3 lowerLidCol = mix(lidBase * 0.88, lidHi * 0.92, clamp(0.35 + 0.50 * lightSclera, 0.0, 1.0));
        float upperCover = smoothstep(curUpper - aa, curUpper + aa, e.y);
        float lowerCover = 1.0 - smoothstep(curLower - aa, curLower + aa, e.y);

        // Razor-sharp inked lash seam along active eyelid edges (single crisp curved seam when closed).
        float gapOpen = max(0.0, curUpper - curLower);
        float upperHalfW = mix(0.022, 0.040, sin(3.14159265 * uEye));
        float upperLash = (1.0 - smoothstep(upperHalfW - aa, upperHalfW + aa, abs(e.y - curUpper)))
                        * smoothstep(0.01, 0.08, eyeBlink + lidDown);
        float lowerHalfW = mix(0.012, 0.020, sin(3.14159265 * uEye));
        float lowerLash = (1.0 - smoothstep(lowerHalfW - aa, lowerHalfW + aa, abs(e.y - curLower)))
                        * smoothstep(0.10, 0.28, eyeBlink) * smoothstep(0.05, 0.22, gapOpen);

        vec3 eyeInterior = mix(sclera, lowerLidCol, lowerCover);
        eyeInterior = mix(eyeInterior, upperLidCol, upperCover);
        eyeInterior = mix(eyeInterior, inkCol, clamp(max(upperLash, lowerLash * 0.72), 0.0, 1.0) * mix(1.0, 0.84, lightTheme));
        eyeArt = mix(brushInkCol, eyeInterior, innerMask);
    }

    // Final scene composition over terminal background.
    float shadowAmt = rawShadow * mix(0.34 * 0.65, 0.34, lightTheme);
    vec3 scene = iBackgroundColor;
    scene = mix(scene, shCol, shadowAmt);
    scene = mix(scene, eyeArt, inkMask);

    float totalOpacity = max(inkMask, shadowAmt);
    fragColor = vec4(blendBackground(terminal, fragCoord, scene, totalOpacity), terminal.a);
}
