// Cocked-Eyebrow NO FEAR Eyes — wildly asymmetric 90s NO FEAR brush-ink eyes
// with a low, flattened horizontal left scowl and a dramatically cocked, steeply
// arched right brow, clean separated nose bridge, upper sclera shadow bands, and
// deep NO FEAR ruby-crimson irises.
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

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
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

// Transform world point into an eye's canonical chord frame:
// -u = outer temple brow overhang, +u = inner upturned nose-bridge hook,
// +v = upper brow/eyelid arch, -v = lower cheek rim bowl.
vec2 toEyeCanon(vec2 p, vec2 mid, float ang, float flipX) {
    vec2 r = rotCCW(p - mid, -ang);
    return vec2(r.x * flipX, r.y);
}

// Canonical NO FEAR brush-ink outer frame SDF:
// thick sculpted upper brow, flared rounded outer overhang with crisp underside
// notch, lush bold curved lower rim, and sharp upturned inner brush-flick hook.
float sdCanonicalOuter(vec2 q, float browFlex) {
    // Subtle living brow flex shifts only the upper brow contour (y > 0).
    vec2 qb = q;
    qb.y -= browFlex * smoothstep(-0.10, 0.36, q.y);

    float uc = clamp(qb.x, -1.50, 1.50);
    // Bold lower cheek rim cubic contour.
    float vbOut  = ((-0.052 * uc + 0.542) * uc + 0.102) * uc - 0.930;
    float dvbOut = (-0.156 * uc + 1.084) * uc + 0.102;
    float dBotOut = (vbOut - qb.y) * inversesqrt(1.0 + dvbOut * dvbOut);

    // Sweeping upper brow ridge contour.
    float vtOut  = (-0.062 * uc - 0.068) * uc + 0.422;
    float dvtOut = -0.124 * uc - 0.068;
    float dTopOut = (qb.y - vtOut) * inversesqrt(1.0 + dvtOut * dvtOut);

    float dLeftCap  = -1.185 - qb.x;
    float dRightCap =  qb.x - 1.180;
    float dTopLeft  = smax(dTopOut, dLeftCap, 0.220);
    float dMain = smax(smax(dBotOut, dTopLeft, 0.040), dRightCap, 0.040);

    // Flared rounded outer-temple brow overhang with crisp underside notch.
    vec2 dO = udBezierT(qb, vec2(-1.362, -0.022), vec2(-1.305, 0.232), vec2(-0.76, 0.220));
    float rO = 0.158 + 0.038 * smoothstep(0.0, 0.72, dO.y);
    float dOverhang = dO.x - rO;

    // Sharp upturned inner nose-bridge brush-flick hook.
    vec2 dH = udBezierT(qb, vec2(0.86, -0.06), vec2(1.358, 0.200), vec2(1.280, 0.532));
    float tH = dH.y;
    float rH = mix(0.175, 0.056, smoothstep(0.20, 1.0, tH)) + 0.038 * sin(3.14159265 * tH);
    float dHook = dH.x - rH;

    float dOut = smin(dMain, dHook, 0.175);
    // Smooth shoulder transition along the upper brow while keeping the crisp underside notch.
    float kOver = mix(0.024, 0.088, smoothstep(-0.04, 0.22, qb.y));
    dOut = smin(dOut, dOverhang, kOver);
    return dOut;
}

// Canonical NO FEAR eye sclera aperture curves & SDF.
// Both upper and lower curves meet cleanly at sharp corners u = +/-0.946, v = 0.0.
float sdCanonicalAperture(vec2 q, float lidOpen, out float vTop, out float vBot,
                          out float dvTop, out float dvBot) {
    const float L = 0.946;
    float xN = q.x / L;
    float xN2 = xN * xN;
    float env = 1.0 - xN2;

    float topBase = 0.116 + lidOpen;
    float topPoly = topBase + 0.026 * xN + 0.040 * xN2;
    vTop  = env * topPoly;
    dvTop = (-2.0 * xN * topPoly + env * (0.026 + 0.080 * xN)) / L;

    float botPoly = -0.646 * (1.0 + 0.030 * xN2);
    vBot  = env * botPoly;
    dvBot = (-2.0 * xN * botPoly + env * (-0.646 * 0.060 * xN)) / L;

    float dTop = (q.y - vTop) * inversesqrt(1.0 + dvTop * dvTop);
    float dBot = (vBot - q.y) * inversesqrt(1.0 + dvBot * dvBot);
    return max(dTop, dBot);
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec4 terminal = texture(iChannel0, fragCoord / iResolution.xy);
    vec2 middle = 0.5 * iResolution.xy;
    // Frame the full asymmetric cocked-eyebrow pair cleanly with generous margin.
    float scale = min(0.120 * iResolution.x, 0.215 * iResolution.y);
    float aa = 1.15 / scale;

    // Local Y-up coordinates centered cleanly on the asymmetric pair (Ghostty Metal: y=0 at top).
    vec2 pRaw = vec2(fragCoord.x - middle.x, middle.y - fragCoord.y) / scale;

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

    // Unified bridge anchor at the midpoint between left & right eye centers ->
    // strictly parallel binocular gaze with ZERO cross-eyed convergence.
    vec2 bridgeLocal = vec2(0.24, -0.23);
    vec2 bridgePx = middle + vec2(bridgeLocal.x * scale, -bridgeLocal.y * scale);

    vec2 dBinoc = vec2(animEyePx.x - bridgePx.x, bridgePx.y - animEyePx.y) / (scale * vec2(1.50, 1.12));
    vec2 binocGaze = currValid ? (dBinoc * inversesqrt(1.0 + dot(dBinoc, dBinoc) * 0.85)) : vec2(0.0);

    vec2 dHead = vec2(animHeadPx.x - bridgePx.x, bridgePx.y - animHeadPx.y) / (scale * vec2(1.60, 1.22));
    vec2 headTarget = currValid ? (dHead * inversesqrt(1.0 + dot(dHead, dHead) * 0.85)) : vec2(0.0);

    // 2. Organic idle gaze after ~3.1s pause: eyes dart first, face/brows follow a beat later.
    float idleStart = 3.1;
    float idleAge = max(0.0, age - idleStart);
    float idleSeed = floor(iTimeCursorChange * 5.0 + 1.0);
    float idleDirect = 0.0;
    vec2 idleEye, idleHead;
    computeIdleGaze(currValid ? idleAge : iTime, idleSeed, idleEye, idleHead, idleDirect);
    float idleBlendEye  = currValid ? quintic((age - idleStart) / 0.62) : 1.0;
    float idleBlendHead = currValid ? quintic((age - (idleStart + 0.12)) / 0.82) : 1.0;

    // Continuous fixational micro-drift (gentle while actively typing, richer at rest).
    vec2 drift = microDrift(iTime) * mix(0.45, 1.0, smoothstep(0.15, 1.2, age));

    vec2 gaze     = mix(binocGaze, idleEye, idleBlendEye) + drift;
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

    // Living face follow-through & subtle brow expression.
    vec2 faceShift = headGaze * vec2(0.055, 0.036) + vec2(0.0, 0.009 * breath);
    vec2 p = pRaw - faceShift;

    // Wildly asymmetric NO FEAR cocked-eyebrow geometry:
    // Left eye:  low, flattened horizontal scowl (~-18.7 deg)
    // Right eye: dramatically cocked steep arch (~+65.4 deg), clean separated bridge
    float exprLift   = 0.038 * max(0.0, headGaze.y) + 0.042 * startle + 0.006 * breath;
    float exprFurrow = 0.025 * max(0.0, -headGaze.y) + 0.016 * directContact;
    float browFlexL  = exprLift * 0.75 - exprFurrow - 0.042 * blinkL;
    float browFlexR  = exprLift * 1.15 - exprFurrow * 0.75 - 0.042 * blinkR;

    vec2 midL  = vec2(-1.050, -0.778 + 0.018 * exprLift);
    float angL = -0.3258 - 0.018 * exprFurrow + 0.014 * headGaze.x;

    vec2 midR  = vec2( 1.520,  0.321 + 0.036 * exprLift);
    float angR =  1.1411 + 0.024 * exprLift - 0.016 * exprFurrow + 0.012 * headGaze.x;

    vec2 qL = toEyeCanon(p, midL, angL,  1.0);
    vec2 qR = toEyeCanon(p, midR, angR, -1.0);

    float dOutL = sdCanonicalOuter(qL, browFlexL);
    float dOutR = sdCanonicalOuter(qR, browFlexR);

    // Exact Voronoi eye selection (never creates a split-line seam across staggered hooks).
    bool isRight = (dOutR < dOutL);
    float dOut = isRight ? dOutR : dOutL;
    vec2 q = isRight ? qR : qL;
    vec2 eyeMid = isRight ? midR : midL;
    float eyeAng = isRight ? angR : angL;
    float eyeFlip = isRight ? -1.0 : 1.0;
    float eyeBlink = isRight ? blinkR : blinkL;

    // Theme-harmonized 90s NO FEAR brush-ink + subtle 3D palette (crisp on dark & light).
    float lightTheme = smoothstep(0.32, 0.76, dot(iBackgroundColor, vec3(0.21, 0.72, 0.07)));

    // Soft offset drop shadow behind both bold brush-ink eye silhouettes.
    vec2 pSh = p - mix(vec2(0.068, -0.088), vec2(0.048, -0.064), lightTheme);
    float dShL = sdCanonicalOuter(toEyeCanon(pSh, midL, angL,  1.0), browFlexL);
    float dShR = sdCanonicalOuter(toEyeCanon(pSh, midR, angR, -1.0), browFlexR);
    float dAllSh = min(dShL, dShR);
    float rawShadow = 1.0 - smoothstep(-0.04, 0.16, dAllSh);

    vec3 lightInkTarget = mix(vec3(0.06, 0.07, 0.09), iForegroundColor * 0.45, 0.38);
    vec3 lightInkCore   = mix(iBackgroundColor, lightInkTarget, 0.44);
    vec3 lightInkSheen  = mix(iBackgroundColor, lightInkTarget, 0.24);
    vec3 lightScleraHi  = mix(iBackgroundColor, vec3(1.0), 0.55);
    vec3 lightScleraSh  = mix(iBackgroundColor * 0.72, mix(iBackgroundColor, iForegroundColor, 0.28), 0.35);
    vec3 lightLidBase   = mix(iBackgroundColor * 0.74, mix(iBackgroundColor, iForegroundColor, 0.28), 0.40);
    vec3 lightLidHi     = mix(iBackgroundColor * 0.90, mix(iBackgroundColor, iForegroundColor, 0.12), 0.40);

    vec3 inkCore = mix(mix(iBackgroundColor * 0.18, vec3(0.012, 0.015, 0.021), 0.88),
                       lightInkCore, lightTheme);
    vec3 inkSheen = mix(mix(iBackgroundColor, iForegroundColor, 0.17),
                        lightInkSheen, lightTheme);
    vec3 inkRim = mix(mix(iBackgroundColor, iForegroundColor, 0.28),
                      lightInkSheen, lightTheme);

    vec3 scleraBright = mix(mix(iBackgroundColor, mix(iForegroundColor, vec3(0.88, 0.93, 0.94), 0.48), 0.68),
                            lightScleraHi, lightTheme);
    vec3 scleraShade  = mix(mix(iBackgroundColor, vec3(0.28, 0.36, 0.42), 0.48),
                            lightScleraSh, lightTheme);
    vec3 lidBase = mix(mix(iBackgroundColor, iForegroundColor, 0.16),
                       lightLidBase, lightTheme);
    vec3 lidHi   = mix(mix(iBackgroundColor, iForegroundColor, 0.29),
                       lightLidHi, lightTheme);
    vec3 shCol   = mix(vec3(0.015, 0.020, 0.028), iBackgroundColor * 0.66, lightTheme);

    // 4. Bold variable-width black brush-ink outer frame with subtle sumi-ink sheen.
    float outerMask = 1.0 - smoothstep(-aa, aa, dOut);
    vec3 eyeArt = inkCore;

    if (outerMask > 0.001) {
        // Subtle glossy sumi-ink bevel along the upper brow ridge + delicate dark-theme rim separation
        // so the overhanging brow flicks & upturned inner hooks read crisply on dark terminals
        // while staying unmistakably bold black brush-ink.
        float inkDepth = clamp(-dOut / 0.24, 0.0, 1.0);
        float browRidge = smoothstep(0.05, 0.44, q.y) * smoothstep(0.06, 0.55, inkDepth)
                        * (1.0 - smoothstep(0.55, 1.0, inkDepth));
        float outerRim = (1.0 - smoothstep(0.0, 0.052 + aa, -dOut)) * (1.0 - lightTheme);
        // Emphasize outer rim subtly along upper-left key-lit edge so silhouette stays ink-black.
        vec2 keyDir = normalize(vec2(-0.55, 0.83));
        float rimLight = 0.55 + 0.45 * clamp(dot(normalize(p - eyeMid + vec2(1e-4)), keyDir), -0.4, 1.0);

        vec3 brushInk = mix(inkCore, inkSheen, browRidge * mix(0.46, 0.52, lightTheme));
        brushInk = mix(brushInk, inkRim, outerRim * 0.44 * rimLight);

        // 5. Evaluate sclera aperture inside the bold black brush-ink frame.
        float lidOpenBoost = 0.036 * max(0.0, gaze.y) + 0.034 * startle;
        float vTop, vBot, dvTop, dvBot;
        float dAp = sdCanonicalAperture(q, lidOpenBoost, vTop, vBot, dvTop, dvBot);
        float innerMask = 1.0 - smoothstep(-aa, aa, dAp);

        eyeArt = brushInk;
        if (innerMask > 0.001) {
            // Subtle 3D spherical sclera dome shading with unified upper-left world key light.
            vec2 qNorm = vec2(q.x / 0.96, (q.y + 0.25) / 0.52);
            qNorm = clamp(qNorm, vec2(-1.05), vec2(1.05));
            vec2 nXYWorld = rotCCW(vec2(qNorm.x * eyeFlip, qNorm.y), eyeAng);
            float r2 = min(dot(qNorm, qNorm), 0.96);
            float dome = sqrt(max(0.0, 1.0 - r2));
            vec3 nSclera = normalize(vec3(nXYWorld * 0.78, dome + 0.46));
            float lightSclera = clamp(0.56 + 0.44 * dot(nSclera, normalize(vec3(-0.35, 0.48, 0.80))), 0.0, 1.0);
            float rimAO = smoothstep(0.0, 0.22, -dAp);
            vec3 sclera = mix(scleraShade, scleraBright, 0.42 + 0.58 * lightSclera * (0.56 + 0.44 * rimAO));

            // 3D spherical eyeball projection so motion eases organically toward socket rims.
            vec2 gSph = gaze * inversesqrt(1.0 + 0.35 * dot(gaze, gaze)) * 1.16;

            // Project strictly parallel world gaze into this eye's canonical (u, v) frame
            // so BOTH eyes track strictly in parallel while fitting each asymmetric aperture naturally:
            // - Left eye glides smoothly horizontally along its -18.7 deg scowl;
            // - Right eye sweeps smoothly up & down its steep +65.4 deg V-arch without awkward clipping.
            vec2 gCanon = vec2(rotCCW(gSph, -eyeAng).x * eyeFlip, rotCCW(gSph, -eyeAng).y);

            float travelU = 0.45;
            float uOff = gCanon.x * travelU;
            // Smooth aperture-aware vertical travel: generous downward belly, controlled upper clearance
            // so the pupil never gets awkwardly swallowed by the heavy upper brow lid.
            float uRatio = clamp(abs(uOff) / 0.54, 0.0, 1.0);
            float cornerTuck = 1.0 - 0.34 * uRatio * uRatio;
            float travelV = (gCanon.y >= 0.0 ? 0.120 : 0.230) * cornerTuck;
            vec2 irisCanon = vec2(0.028 + uOff, -0.070 + gCanon.y * travelV);

            // Smooth clamp inside aperture safe envelope along u to preserve crisp pupil visibility at extremes.
            float xI = clamp(irisCanon.x / 0.946, -0.74, 0.74);
            float envI = 1.0 - xI * xI;
            float vTopI = envI * ((0.116 + lidOpenBoost) + 0.026 * xI + 0.040 * xI * xI);
            float vBotI = envI * (-0.646 * (1.0 + 0.030 * xI * xI));
            irisCanon.y = clamp(irisCanon.y, vBotI + 0.265, vTopI - 0.152);

            // Convert canonical iris center back to world coordinates for unified 3D foreshortening & catchlights.
            vec2 irisWorld = eyeMid + rotCCW(vec2(irisCanon.x * eyeFlip, irisCanon.y), eyeAng);
            vec2 relWorld = p - irisWorld;

            float gMag = min(length(gSph), 1.0);
            vec2 gDir = gMag > 1e-4 ? gSph / gMag : vec2(1.0, 0.0);
            float squash = 1.0 / (1.0 - 0.14 * gMag * gMag);
            vec2 relForeshort = relWorld + gDir * (dot(relWorld, gDir) * (squash - 1.0));

            // Bidirectional eyelid-gaze coupling + organic blink along each eye's tilted scowl curve.
            const float L = 0.946;
            float xN = clamp(q.x / L, -1.0, 1.0);
            float env = 1.0 - xN * xN;
            float lidDown = (0.115 * max(0.0, -gSph.y) + 0.022 * directContact) * env;
            float lidSquint = (0.042 * max(0.0, gSph.y) + 0.018 * directContact) * env;
            float restTop = vTop - lidDown;
            float restBot = vBot + lidSquint;

            // Sleek curved closed-eye seam tucking smoothly along each eye's tilted scowl.
            float meetV = mix(vBot, vTop, 0.24) - 0.032 * env;
            float curTop = mix(restTop, meetV, eyeBlink);
            float curBot = mix(restBot, meetV, eyeBlink);

            // Signature 90s NO FEAR upper sclera shadow band beneath the fierce upper lid.
            float bandDepth = (0.252 + 0.045 * eyeBlink) * (0.50 + 0.50 * sqrt(max(env, 0.0)));
            float distBelowTop = curTop - q.y;
            float crispBand = 1.0 - smoothstep(bandDepth - 0.028, bandDepth + 0.032, distBelowTop);
            float softGrad  = 1.0 - smoothstep(0.0, bandDepth * 1.45, distBelowTop);
            float upperShadowMask = clamp(0.82 * crispBand + 0.18 * softGrad, 0.0, 1.0);

            // Apply subtle cool cel-shadow band to sclera before layering iris.
            float scleraBandDark = mix(0.25, 0.22, lightTheme);
            sclera *= 1.0 - (scleraBandDark + 0.08 * eyeBlink) * upperShadowMask;

            // Deep NO FEAR ruby-crimson iris + crisp dark pupil + glossy catchlights.
            float irisR = 0.386;
            float rIris = length(relForeshort);
            float irisMask = 1.0 - smoothstep(irisR - aa, irisR + aa, rIris);

            if (irisMask > 0.001) {
                float rN = clamp(rIris / irisR, 0.0, 1.0);
                float ang = atan(relForeshort.y, relForeshort.x + 1e-5);

                // Deep NO FEAR ruby-crimson cartoon iris: oxblood upper arch, glowing ruby lower crescent.
                vec3 irisDark = mix(vec3(0.24, 0.034, 0.044), mix(vec3(0.46, 0.10, 0.12), iBackgroundColor, 0.22), lightTheme);
                vec3 irisMid  = mix(vec3(0.60, 0.080, 0.088), mix(vec3(0.78, 0.12, 0.14), iBackgroundColor, 0.20), lightTheme);
                vec3 irisGlow = mix(vec3(0.90, 0.21,  0.16),  mix(vec3(0.96, 0.26, 0.19), iBackgroundColor, 0.14), lightTheme);
                vec3 limbal   = mix(vec3(0.11, 0.018, 0.024), mix(vec3(0.28, 0.08, 0.10), iBackgroundColor, 0.26), lightTheme);

                float upperShade = smoothstep(0.55, -0.65, relForeshort.y / irisR);
                float streaks = 0.5 + 0.5 * cos(ang * 18.0 + 1.4 * sin(ang * 6.0));
                vec3 irisCol = mix(irisDark, irisMid, 0.32 + 0.68 * upperShade);
                irisCol = mix(irisCol, irisGlow,
                              0.58 * pow(upperShade, 2.0) * (0.65 + 0.35 * streaks) * smoothstep(0.30, 0.85, rN));
                irisCol *= 0.90 + 0.14 * streaks;

                // Graphic upper-lid cast shadow band deepens the upper ruby iris into rich oxblood.
                irisCol *= 1.0 - (mix(0.38, 0.24, lightTheme) + 0.10 * eyeBlink) * upperShadowMask;

                float limbalRing = smoothstep(0.76, 0.93, rN);
                irisCol = mix(irisCol, limbal, 0.88 * limbalRing);

                // Crisp jet-black pupil on dark themes, deep clean graphite-charcoal pupil on light themes.
                float pupilR = 0.180 + 0.018 * directContact - 0.015 * max(startle, 0.0);
                float pupilMask = 1.0 - smoothstep(pupilR - aa, pupilR + aa, rIris);
                vec3 pupilCol = mix(vec3(0.032, 0.022, 0.026), mix(iBackgroundColor, vec3(0.06, 0.055, 0.07), 0.66), lightTheme);
                irisCol = mix(irisCol, pupilCol, pupilMask);

                // Bold glossy cartoon catchlights in unified world light direction with corneal parallax.
                vec2 relCornea = relWorld + gSph * 0.032;
                vec2 g1 = relCornea - vec2(-0.105, 0.115);
                vec2 g1Rot = vec2(0.84 * g1.x - 0.54 * g1.y, 0.54 * g1.x + 0.84 * g1.y);
                float glint1 = 1.0 - smoothstep(0.080 - aa, 0.080 + aa, length(g1Rot / vec2(0.80, 1.18)));
                float glint2 = 1.0 - smoothstep(0.034 - aa, 0.034 + aa, length(relCornea - vec2(0.102, -0.098)));

                // Subtle lower-right glossy rim crescent reflection inspired by classic NO FEAR art.
                float cR = length(relCornea);
                float cAng = atan(relCornea.y, relCornea.x + 1e-5);
                float crescentRing = 1.0 - smoothstep(0.010, 0.022 + aa, abs(cR - 0.255));
                float crescentArc  = smoothstep(-1.45, -1.05, cAng) * (1.0 - smoothstep(-0.32, 0.05, cAng));
                float glint3 = crescentRing * crescentArc * mix(0.52, 0.58, lightTheme);

                vec3 glintCol = mix(vec3(0.95, 0.92, 0.92), vec3(0.995, 0.99, 0.99), lightTheme);
                // Keep catchlights crisp & luminous even across the upper-lid shadow band.
                irisCol = mix(irisCol, glintCol, mix(0.90, 0.94, lightTheme) * glint1);
                irisCol = mix(irisCol, glintCol, mix(0.68, 0.74, lightTheme) * glint2);
                irisCol = mix(irisCol, glintCol, glint3);

                sclera = mix(sclera, irisCol, irisMask);
            }

            // Smooth eyelids closing along each eye's distinct tilted scowl curve.
            float dSlopeTop = inversesqrt(1.0 + dvTop * dvTop);
            float dSlopeBot = inversesqrt(1.0 + dvBot * dvBot);
            float distTop = (q.y - curTop) * dSlopeTop;
            float distBot = (curBot - q.y) * dSlopeBot;

            vec3 upperLidCol = mix(lidBase, lidHi, clamp(0.50 + 0.50 * lightSclera, 0.0, 1.0));
            // Soft sculpted eyelid fold shadow just above the lash seam during blinks.
            float lidFold = exp(-pow(max(distTop, 0.0) / 0.16, 2.0)) * 0.16 * eyeBlink;
            upperLidCol *= 1.0 - lidFold;
            vec3 lowerLidCol = mix(lidBase * 0.88, lidHi * 0.92, clamp(0.35 + 0.50 * lightSclera, 0.0, 1.0));
            float upperCover = smoothstep(-aa, aa, distTop);
            float lowerCover = smoothstep(-aa, aa, distBot);

            // Crisp inked lash line along active eyelid edges (single sleek seam when closed).
            float gapOpen = max(0.0, curTop - curBot);
            float cornerW = 0.72 + 0.28 * sqrt(max(env, 0.0));
            float upperLashW = mix(0.042, 0.058, eyeBlink) * cornerW;
            float upperLash = (1.0 - smoothstep(0.0, upperLashW + aa, abs(distTop)))
                            * smoothstep(0.0, 0.06, eyeBlink + max(0.0, -gSph.y) + 0.04);
            float lowerLash = (1.0 - smoothstep(0.0, 0.026 * cornerW + aa, abs(distBot)))
                            * smoothstep(0.12, 0.30, eyeBlink) * smoothstep(0.05, 0.22, gapOpen);

            vec3 eyeInterior = mix(sclera, lowerLidCol, lowerCover);
            eyeInterior = mix(eyeInterior, upperLidCol, upperCover);
            eyeInterior = mix(eyeInterior, inkCore, clamp(max(upperLash, lowerLash * 0.72), 0.0, 1.0) * mix(1.0, 0.84, lightTheme));
            eyeArt = mix(brushInk, eyeInterior, innerMask);
        }
    }

    // Final scene composition over terminal background.
    float shadowAmt = rawShadow * mix(0.46, 0.34, lightTheme);
    vec3 scene = iBackgroundColor;
    scene = mix(scene, shCol, shadowAmt);
    scene = mix(scene, eyeArt, outerMask);

    float totalOpacity = max(outerMask, shadowAmt);
    fragColor = vec4(blendBackground(terminal, fragCoord, scene, totalOpacity), terminal.a);
}
