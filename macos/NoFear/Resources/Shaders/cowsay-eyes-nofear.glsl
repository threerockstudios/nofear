// Fierce Watchful Eyes (NO FEAR Obsidian Edition) — asymmetric 3/4 scowling
// cartoon eyes inspired by cowsay's classic eyes.cow with bold obsidian NO FEAR
// black brush-ink brows, socket outlines, under-eye creases, and deep ruby-crimson irises.
// Built for Ghostty with natural main-sequence saccades, delayed brow/socket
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

vec3 blendBackground(vec4 terminal, vec2 pixel, vec3 tint, float opacity, float lightTheme) {
    if (hasCaret(iCurrentCursor) &&
        all(lessThan(abs(pixel - caretCenter(iCurrentCursor)), 0.5 * iCurrentCursor.zw)))
        return terminal.rgb;
    vec3 sampleRGB = terminal.rgb / max(terminal.a, 0.001);
    float nativeError = distance(sampleRGB, iBackgroundColor);
    float linearError = distance(sampleRGB, toLinear(iBackgroundColor));
    bool linear = linearError + 0.002 < nativeError;
    float error = linear ? linearError : nativeError;
    float mask = 1.0 - smoothstep(0.001, 0.025, error);
    // Preserve a smooth margin of the original background around antialiased glyphs.
    vec3 background = linear ? toLinear(iBackgroundColor) : iBackgroundColor;
    float r = mix(1.6, 1.9, lightTheme);
    vec2 gap = vec2(r, 0.0);
    float cardInk = max(max(nearbyInk(pixel + gap, background), nearbyInk(pixel - gap, background)),
                        max(nearbyInk(pixel + gap.yx, background), nearbyInk(pixel - gap.yx, background)));
    float d = 0.70710678 * r;
    vec2 diagA = vec2(d, d);
    vec2 diagB = vec2(d, -d);
    float diagInk = max(max(nearbyInk(pixel + diagA, background), nearbyInk(pixel - diagA, background)),
                        max(nearbyInk(pixel + diagB, background), nearbyInk(pixel - diagB, background)));
    float ink = max(cardInk, diagInk * lightTheme);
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
// ballistic duration (silky smooth pursuit for small typing steps, crisp fast
// sweep for larger jumps), smooth deceleration, and a whisper of organic settle.
float saccade(float age, float jumpNorm) {
    float dur = mix(0.095, 0.215, smoothstep(0.02, 0.65, jumpNorm));
    float u = clamp(age / dur, 0.0, 1.0);
    // Asymmetric bell velocity: brisk acceleration, gentler landing.
    float warped = pow(max(u, 1e-5), 0.82);
    float base = quintic(warped);
    // Subtle ~2.2% physiological settle overshoot only on noticeable gaze shifts.
    float tau = max(0.0, (age - dur * 0.58) / max(dur, 0.08));
    float overAmp = 0.022 * smoothstep(0.14, 0.52, jumpNorm);
    float over = overAmp * tau * tau * exp(2.0 - 2.6 * tau) * sin(2.5 * tau);
    return clamp(base + over, 0.0, 1.035);
}

// Slower, overdamped secondary follow-through for brows & subtle face shift
// (eyes dart first; brows & sockets glide into alignment a beat later).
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
    // Check current and previous cycle so blinks near cycle borders never clip.
    for (int i = -1; i <= 0; i++) {
        float c = cyc + float(i);
        float start = c * period + 0.85 + 2.45 * hash11(c * 31.7 + 2.9);
        float slowRoll = hash11(c * 23.9 + 5.1);
        float durScale = slowRoll > 0.78 ? 1.32 : mix(0.92, 1.08, slowRoll);
        float depth = slowRoll > 0.86 ? 0.94 : 1.0;
        b = max(b, depth * singleBlink(tt - start, durScale));
        // Occasional quick double-blink (second blink slightly lighter & brisker).
        if (hash11(c * 13.1 + 7.4) > 0.74) {
            b = max(b, 0.92 * singleBlink(tt - (start + 0.29 * durScale), 0.88));
        }
    }
    return b;
}

// Strictly-increasing jittered transition timestamps for organic idle dwell times (1.0s–4.3s).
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
        // Tiny organic imperfection even in direct eye contact so it feels human.
        vec2 tiny = vec2(hash11(slot * 9.7 + seed) - 0.5, hash11(slot * 13.3 + seed) - 0.5) * 0.05;
        return tiny;
    }
    directLook = 0.0;
    float baseAng = hash11(seed * 7.1 + 1.3) * 6.2831853 + slot * 2.3999632;
    float jitter = (hash11(slot * 29.7 + seed * 5.3) - 0.5) * 0.95;
    float ang = baseAng + jitter;
    // Mix subtle inquisitive glances (0.24..0.48) with wider suspicious side-eye (0.50..0.72).
    float radRoll = hash11(slot * 41.1 + seed * 3.7);
    float rad = radRoll < 0.62 ? mix(0.24, 0.48, radRoll / 0.62)
                               : mix(0.50, 0.72, (radRoll - 0.62) / 0.38);
    // Natural eye glances favor horizontal arcs slightly over extreme vertical strain.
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

// Left eye sclera socket SDF (3/4 foreshortened, tall & rounded, angled down-right scowl).
float sdLeftSocket(vec2 p, float lidOpenBoost, out float upperY, out float lowerY) {
    vec2 c = vec2(-1.33, -0.15);
    // Rotate +12 deg CCW so ellipse major axis tilts -12 deg down-right.
    vec2 q = rotCCW(p - c, 0.21);
    vec2 r = vec2(0.62, 0.55);
    float oval = (length(q / r) - 1.0) * 0.53;

    // Fierce upper scowl curve sloping down-right toward nose bridge.
    float u = clamp((p.x - (-1.96)) / 1.28, 0.0, 1.0);
    upperY = mix(0.36, -0.14, u) + 0.06 * sin(3.14159265 * u) + lidOpenBoost;
    lowerY = mix(-0.42, -0.50, u) - 0.25 * sin(3.14159265 * u);

    float topClip = (p.y - upperY) * 0.90;
    return smax(oval, topClip, 0.09);
}

// Right eye sclera socket SDF (larger 3/4 closer eye sweeping boldly UP-RIGHT).
float sdRightSocket(vec2 p, float lidOpenBoost, out float upperY, out float lowerY) {
    vec2 c = vec2(1.10, -0.02);
    // Rotate -17 deg CW so ellipse major axis sweeps +17 deg UP-RIGHT.
    vec2 q = rotCCW(p - c, -0.30);
    // Fuller lower-center belly, sleek tapered outer-upper temple curve.
    float uq = clamp(q.x / 1.36, -1.0, 1.0);
    q.y -= 0.06 * uq;
    vec2 r = vec2(1.36, 0.66 * (1.0 - 0.05 * uq));
    float oval = (length(q / r) - 1.0) * 0.59;

    // Dramatic diagonal upper eyelid sweeping from low inner bridge up to high outer temple.
    float u = clamp((p.x - (-0.24)) / 2.68, 0.0, 1.0);
    upperY = mix(-0.14, 0.59, u) + 0.04 * sin(3.14159265 * u) + lidOpenBoost;
    lowerY = mix(-0.44, 0.25, u) - 0.51 * sin(3.14159265 * pow(max(u, 1e-4), 0.85));

    float topClip = (p.y - upperY) * 0.92;
    return smax(oval, topClip, 0.08);
}

// Heavy sculpted left brow hood (~~~~!!!!!!. + X!!: + WX!:).
float sdLeftBrow(vec2 p, float lift, float furrow, float tilt) {
    vec2 A = vec2(-2.40, 0.54 + lift * 0.65 - tilt * 0.03);
    vec2 B = vec2(-1.66, 0.74 + lift - furrow * 0.35);
    vec2 C = vec2(-0.70, -0.06 + lift * 0.30 - furrow + tilt * 0.02);
    vec2 dt = udBezierT(p, A, B, C);
    float t = dt.y;
    float rad = 0.048 + 0.146 * sin(3.14159265 * pow(max(t, 1e-4), 0.74));
    rad += 0.048 * exp(-pow((t - 0.34) / 0.21, 2.0));
    return dt.x - rad;
}

// Heavy sculpted right brow hood (.::!!!!!!!:. + .:!!!!!!!!!!!! + .:!!!!!! + .<!!!!).
float sdRightBrow(vec2 p, float lift, float furrow, float tilt) {
    vec2 A = vec2(-0.30, -0.14 + lift * 0.25 - furrow - tilt * 0.02);
    vec2 B = vec2( 0.96,  0.54 + lift * 0.75 - furrow * 0.30);
    vec2 C = vec2( 2.34,  0.79 + lift + tilt * 0.04);
    vec2 dt = udBezierT(p, A, B, C);
    float t = dt.y;
    float rad = mix(0.050, 0.232, smoothstep(0.0, 0.76, t));
    rad += 0.072 * exp(-pow((t - 0.76) / 0.20, 2.0));
    rad *= 1.0 - 0.28 * smoothstep(0.86, 1.0, t);
    return dt.x - rad;
}

// Subtle under-eye crease strokes ("""" and """"""").
float sdUnderCrease(vec2 p, vec2 A, vec2 B, vec2 C, float maxRad) {
    vec2 dt = udBezierT(p, A, B, C);
    float rad = maxRad * sin(3.14159265 * dt.y);
    return dt.x - rad;
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec4 terminal = texture(iChannel0, fragCoord / iResolution.xy);
    vec2 middle = 0.5 * iResolution.xy;
    float scale = min(0.125 * iResolution.x, 0.34 * iResolution.y);
    float aa = 1.15 / scale;

    // Local Y-up coordinates centered cleanly on the asymmetric pair (Ghostty Metal: y=0 at top).
    vec2 pRaw = vec2(fragCoord.x - middle.x, middle.y - fragCoord.y) / scale;
    pRaw.x += 0.06;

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

    vec2 leftCenterLocal  = vec2(-1.32, -0.22);
    vec2 rightCenterLocal = vec2( 1.08, -0.09);
    vec2 bridgeLocal      = vec2(-0.32, -0.15);
    vec2 bridgePx = middle + vec2((bridgeLocal.x - 0.06) * scale, -bridgeLocal.y * scale);

    // Unified parallel binocular target vector from the eye bridge -> both eyes
    // always stay strictly parallel with zero cross-eyed convergence.
    vec2 dBinoc = vec2(animEyePx.x - bridgePx.x, bridgePx.y - animEyePx.y) / (scale * vec2(1.45, 1.05));
    vec2 binocGaze = currValid ? (dBinoc * inversesqrt(1.0 + dot(dBinoc, dBinoc) * 0.85)) : vec2(0.0);

    vec2 dHead = vec2(animHeadPx.x - bridgePx.x, bridgePx.y - animHeadPx.y) / (scale * vec2(1.55, 1.15));
    vec2 headTarget = currValid ? (dHead * inversesqrt(1.0 + dot(dHead, dHead) * 0.85)) : vec2(0.0);

    // 2. Organic idle gaze: wait ~3.1s so normal thinking pauses stay focused on
    //    the caret, then eyes turn first and brows/face softly follow a beat later.
    float idleStart = 3.1;
    float idleAge = max(0.0, age - idleStart);
    float idleSeed = floor(iTimeCursorChange * 5.0 + 1.0);
    float idleDirect = 0.0;
    vec2 idleEye, idleHead;
    computeIdleGaze(currValid ? idleAge : iTime, idleSeed, idleEye, idleHead, idleDirect);
    float idleBlendEye  = currValid ? quintic((age - idleStart) / 0.62) : 1.0;
    float idleBlendHead = currValid ? quintic((age - (idleStart + 0.12)) / 0.82) : 1.0;

    // Subtle continuous fixational micro-drift (gentle while actively typing, richer at rest).
    vec2 drift = microDrift(iTime) * mix(0.45, 1.0, smoothstep(0.15, 1.2, age));

    vec2 gaze = mix(binocGaze, idleEye, idleBlendEye) + drift;
    vec2 headGaze = mix(headTarget, idleHead, idleBlendHead) + drift * 0.35;

    // Smooth startle widen only on sudden large jumps; soft breathing life rhythm.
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

    // Living face follow-through: sockets and brows subtly shift ~2–3% toward headGaze.
    vec2 faceShift = headGaze * vec2(0.052, 0.032) + vec2(0.0, 0.008 * breath);
    vec2 p = pRaw - faceShift;
    vec2 pBrow = pRaw - faceShift * 1.38;

    // Dynamic brow & eyelid expression (smooth vertical lid tracking, scowl furrow, breathing).
    float lidOpenBoost = 0.070 * max(0.0, gaze.y) + 0.050 * startle;
    float browLift   = 0.105 * max(0.0, headGaze.y) + 0.085 * startle - 0.075 * blinkAvg + 0.010 * breath;
    float browFurrow = 0.045 * max(0.0, -headGaze.y) + 0.025 * directContact;
    float browTilt   = headGaze.x;

    // Theme-harmonized obsidian 90s NO FEAR brush-ink + 3D shading palette (dark & light themes).
    float lightTheme = smoothstep(0.32, 0.76, dot(iBackgroundColor, vec3(0.21, 0.72, 0.07)));
    vec3 lightObsAnchor   = mix(iForegroundColor, vec3(0.05, 0.055, 0.07), 0.38);
    vec3 lightSheenAnchor = mix(iForegroundColor, vec3(0.18, 0.20, 0.24), 0.30);
    vec3 inkCore  = mix(mix(iBackgroundColor * 0.16, vec3(0.014, 0.017, 0.024), 0.86),
                        mix(iBackgroundColor, lightObsAnchor, 0.50), lightTheme);
    vec3 inkSheen = mix(mix(iBackgroundColor, iForegroundColor, 0.18),
                        mix(iBackgroundColor, lightSheenAnchor, 0.22), lightTheme);
    vec3 inkRim   = mix(mix(iBackgroundColor, iForegroundColor, 0.28),
                        mix(iBackgroundColor, lightObsAnchor, 0.34), lightTheme);
    vec3 scleraBright = mix(mix(iBackgroundColor, mix(iForegroundColor, vec3(0.84, 0.91, 0.91), 0.38), 0.56),
                            mix(iBackgroundColor, vec3(1.0), 0.55), lightTheme);
    vec3 scleraShade  = mix(mix(iBackgroundColor, vec3(0.24, 0.33, 0.38), 0.42),
                            mix(iBackgroundColor * 0.82, mix(iBackgroundColor, iForegroundColor, 0.24), 0.52), lightTheme);
    vec3 lidBase = mix(mix(iBackgroundColor, iForegroundColor, 0.17),
                       mix(iBackgroundColor * 0.78, mix(iBackgroundColor, iForegroundColor, 0.30), 0.52), lightTheme);
    vec3 lidHi   = mix(mix(iBackgroundColor, iForegroundColor, 0.30),
                       mix(iBackgroundColor * 0.90, mix(iBackgroundColor, iForegroundColor, 0.16), 0.45), lightTheme);
    vec3 shCol   = mix(vec3(0.010, 0.014, 0.022), iBackgroundColor * 0.66, lightTheme);

    // 4. Evaluate left or right eye depending on side.
    bool isRight = (p.x > -0.48);
    float upperY, lowerY;
    float dEye = isRight ? sdRightSocket(p, lidOpenBoost, upperY, lowerY)
                         : sdLeftSocket(p, lidOpenBoost, upperY, lowerY);

    // Drop shadow behind eye sockets & brow hoods.
    float uSh, lSh;
    vec2 pSh = p - vec2(0.045, -0.065);
    vec2 pBrowSh = pBrow - vec2(0.045, -0.065);
    float dEyeSh = (pSh.x > -0.48) ? sdRightSocket(pSh, lidOpenBoost, uSh, lSh)
                                   : sdLeftSocket(pSh, lidOpenBoost, uSh, lSh);
    float dBrowShL = sdLeftBrow(pBrowSh, browLift, browFurrow, browTilt);
    float dBrowShR = sdRightBrow(pBrowSh, browLift, browFurrow, browTilt);
    float dAllSh = min(dEyeSh, min(dBrowShL, dBrowShR));
    float rawShadow = 1.0 - smoothstep(-0.04, 0.15, dAllSh);
    float dropShadow = 0.36 * rawShadow;

    // Hand-inked obsidian outline around eye socket (slightly thicker along upper rim).
    float inkThick = mix(0.042, 0.060, smoothstep(-0.25, 0.40, p.y - lowerY));
    float dEyeOut = dEye - inkThick;
    float eyeMask   = 1.0 - smoothstep(-aa, aa, dEyeOut);
    float innerMask = 1.0 - smoothstep(-aa, aa, dEye);

    // 5. Eye interior shading (3D sclera + spherical iris/pupil + corneal parallax + lids).
    vec3 eyeArt = inkCore;
    if (eyeMask > 0.001) {
        vec2 eCenter = isRight ? rightCenterLocal : leftCenterLocal;
        vec2 eRadii  = isRight ? vec2(1.36, 0.66) : vec2(0.62, 0.55);
        vec2 q = isRight ? rotCCW(p - vec2(1.10, -0.02), -0.30) / eRadii
                         : rotCCW(p - vec2(-1.33, -0.15), 0.21) / eRadii;
        q = clamp(q, vec2(-1.1), vec2(1.1));

        // Delicate dark-theme outer-edge separation rim along the obsidian socket outline.
        float eyeOuterRim = (1.0 - smoothstep(0.0, 0.032 + aa, -dEyeOut)) * (1.0 - lightTheme);
        float eyeRimKey = 0.45 + 0.55 * clamp(dot(normalize(p - eCenter + vec2(1e-4)), normalize(vec2(-0.48, 0.88))), -0.35, 1.0);
        vec3 socketOutline = mix(inkCore, inkRim, eyeOuterRim * 0.24 * eyeRimKey);

        // Spherical 3D sclera shading (key light from upper-left).
        float r2 = min(dot(q, q), 0.98);
        float dome = sqrt(max(0.0, 1.0 - r2));
        vec3 nSclera = normalize(vec3(q.x * 0.85, q.y * 0.85, dome + 0.38));
        float lightSclera = clamp(0.55 + 0.45 * dot(nSclera, normalize(vec3(-0.35, 0.48, 0.80))), 0.0, 1.0);
        float rimAO = smoothstep(0.0, 0.24, -dEye);
        vec3 sclera = mix(scleraShade, scleraBright, 0.34 + 0.66 * lightSclera * (0.48 + 0.52 * rimAO));

        // 3D spherical eyeball projection so motion eases organically toward socket rims.
        vec2 gSph = gaze * inversesqrt(1.0 + 0.35 * dot(gaze, gaze)) * 1.16;

        // Balanced 3/4 perspective travel so left and right eyes stay in binocular harmony.
        vec2 travel = isRight ? vec2(0.58, 0.22) : vec2(0.39, 0.19);
        float tiltFollow = isRight ? (0.15 * gSph.x) : (-0.09 * gSph.x);
        vec2 pupilCenter = eCenter + vec2(gSph.x * travel.x, gSph.y * travel.y + tiltFollow);

        // Layered cartoon iris & pupil with subtle 3/4 + 3D eyeball foreshortening.
        vec2 rel = p - pupilCenter;
        vec2 perspScale = isRight ? vec2(1.0, 1.0) : vec2(1.14, 1.0);
        vec2 relP = rel * perspScale;

        float gMag = min(length(gSph), 1.0);
        vec2 gDir = gMag > 1e-4 ? gSph / gMag : vec2(1.0, 0.0);
        float squash = 1.0 / (1.0 - 0.15 * gMag * gMag);
        vec2 relForeshort = relP + gDir * (dot(relP, gDir) * (squash - 1.0));

        float irisR = isRight ? 0.355 : 0.300;
        float rIris = length(relForeshort);
        float irisMask = 1.0 - smoothstep(irisR - aa, irisR + aa, rIris);

        if (irisMask > 0.001) {
            float rN = clamp(rIris / irisR, 0.0, 1.0);
            float ang = atan(relForeshort.y, relForeshort.x + 1e-5);

            // Deep NO FEAR ruby-crimson cartoon iris: oxblood upper arch, glowing ruby lower crescent.
            vec3 irisDark = mix(vec3(0.24, 0.038, 0.048), mix(vec3(0.52, 0.13, 0.16), iBackgroundColor, 0.18), lightTheme);
            vec3 irisMid  = mix(vec3(0.56, 0.085, 0.095), mix(vec3(0.78, 0.17, 0.19), iBackgroundColor, 0.14), lightTheme);
            vec3 irisGlow = mix(vec3(0.86, 0.22,  0.17),  mix(vec3(0.95, 0.32, 0.25), iBackgroundColor, 0.10), lightTheme);
            vec3 limbal   = mix(vec3(0.11, 0.020, 0.026), mix(vec3(0.36, 0.11, 0.14), iBackgroundColor, 0.28), lightTheme);

            float upperShade = smoothstep(0.55, -0.65, relForeshort.y / irisR);
            float streaks = 0.5 + 0.5 * cos(ang * 18.0 + 1.4 * sin(ang * 6.0));
            vec3 irisCol = mix(irisDark, irisMid, 0.30 + 0.70 * upperShade);
            irisCol = mix(irisCol, irisGlow, 0.56 * pow(upperShade, 2.1) * (0.65 + 0.35 * streaks) * smoothstep(0.32, 0.85, rN));
            irisCol *= 0.90 + 0.14 * streaks;

            float limbalRing = smoothstep(0.75, 0.92, rN);
            irisCol = mix(irisCol, limbal, 0.88 * limbalRing);

            // Crisp jet-black pupil (softened charcoal-graphite on light themes; dilates subtly on direct eye contact).
            float pupilBase = isRight ? 0.190 : 0.162;
            float pupilR = pupilBase + 0.020 * directContact - 0.015 * max(startle, 0.0);
            float pupilMask = 1.0 - smoothstep(pupilR - aa, pupilR + aa, rIris);
            vec3 pupilCol = mix(vec3(0.035, 0.024, 0.028), mix(vec3(0.18, 0.15, 0.17), iBackgroundColor, 0.22), lightTheme);
            irisCol = mix(irisCol, pupilCol, pupilMask);

            // Double cartoon catchlights with subtle corneal depth parallax.
            float gScale = isRight ? 1.0 : 0.86;
            vec2 relCornea = rel + gSph * 0.032 * gScale;
            vec2 g1 = relCornea - vec2(-0.105, 0.118) * gScale;
            vec2 g1Rot = vec2(0.84 * g1.x - 0.54 * g1.y, 0.54 * g1.x + 0.84 * g1.y);
            float glint1 = 1.0 - smoothstep(0.082 * gScale - aa, 0.082 * gScale + aa, length(g1Rot / vec2(0.82, 1.16)));
            float glint2 = 1.0 - smoothstep(0.033 * gScale - aa, 0.033 * gScale + aa, length(relCornea - vec2(0.098, -0.098) * gScale));

            vec3 glintCol = mix(vec3(0.95, 0.92, 0.92), vec3(0.99, 0.99, 0.99), lightTheme);
            irisCol = mix(irisCol, glintCol, mix(0.86, 0.92, lightTheme) * glint1);
            irisCol = mix(irisCol, glintCol, mix(0.65, 0.74, lightTheme) * glint2);

            sclera = mix(sclera, irisCol, irisMask);
        }

        // Bidirectional eyelid-gaze coupling + organic blink along each eye's tilted scowl.
        float eyeBlink = isRight ? blinkR : blinkL;
        float lidDown = 0.125 * max(0.0, -gSph.y) + 0.025 * directContact;
        float lidSquint = 0.045 * max(0.0, gSph.y) + 0.020 * directContact;
        float restUpper = upperY - lidDown;
        float restLower = lowerY - 0.05 + lidSquint;
        float uEye = isRight ? clamp((p.x - (-0.24)) / 2.68, 0.0, 1.0)
                             : clamp((p.x - (-1.96)) / 1.28, 0.0, 1.0);
        // Relaxed curved closed-eye seam tucking gently downward in the middle.
        float meetY = mix(lowerY, upperY, 0.25) - 0.04 * sin(3.14159265 * uEye);

        float curUpper = mix(restUpper, meetY, eyeBlink);
        float curLower = mix(restLower, meetY, eyeBlink);

        // Soft cast shadow falling from the heavy hooded upper lid onto the eyeball.
        float lidShadowBand = smoothstep(curUpper - 0.28, curUpper + 0.03, p.y);
        sclera *= 1.0 - (mix(0.30, 0.20, lightTheme) + mix(0.10, 0.08, lightTheme) * eyeBlink) * lidShadowBand;

        vec3 upperLidCol = mix(lidBase, lidHi, clamp(0.50 + 0.50 * lightSclera, 0.0, 1.0));
        vec3 lowerLidCol = mix(lidBase * 0.88, lidHi * 0.92, clamp(0.35 + 0.50 * lightSclera, 0.0, 1.0));
        float upperCover = smoothstep(curUpper - aa, curUpper + aa, p.y);
        float lowerCover = 1.0 - smoothstep(curLower - aa, curLower + aa, p.y);

        // Crisp obsidian-inked lash line along active eyelid edges.
        float gapOpen = max(0.0, curUpper - curLower);
        float upperLash = (1.0 - smoothstep(0.0, 0.048 + aa, abs(p.y - curUpper)))
                        * smoothstep(0.0, 0.06, eyeBlink + lidDown + 0.06);
        float lowerLash = (1.0 - smoothstep(0.0, 0.028 + aa, abs(p.y - curLower)))
                        * smoothstep(0.10, 0.28, eyeBlink) * smoothstep(0.04, 0.20, gapOpen);

        vec3 eyeInterior = mix(sclera, lowerLidCol, lowerCover);
        eyeInterior = mix(eyeInterior, upperLidCol, upperCover);
        eyeInterior = mix(eyeInterior, inkCore, clamp(max(upperLash, lowerLash * 0.75), 0.0, 1.0));
        eyeArt = mix(socketOutline, eyeInterior, innerMask);
    }

    // 6. Heavy sculpted obsidian-black NO FEAR brow hoods with subtle delayed parallax.
    float dBrowL = sdLeftBrow(pBrow, browLift, browFurrow, browTilt);
    float dBrowR = sdRightBrow(pBrow, browLift, browFurrow, browTilt);
    float dBrow = min(dBrowL, dBrowR);

    float browInk = 0.038;
    float dBrowOut = dBrow - browInk;
    float browMask = 1.0 - smoothstep(-aa, aa, dBrowOut);

    vec3 browArt = inkCore;
    if (browMask > 0.001) {
        // Outward brow normal for glossy sumi-ink upper bevel sheen + delicate dark-theme rim.
        bool rightBrow = (dBrowR < dBrowL);
        float eps = 0.015;
        float dBx = rightBrow ? sdRightBrow(pBrow + vec2(eps, 0.0), browLift, browFurrow, browTilt)
                              : sdLeftBrow (pBrow + vec2(eps, 0.0), browLift, browFurrow, browTilt);
        float dBy = rightBrow ? sdRightBrow(pBrow + vec2(0.0, eps), browLift, browFurrow, browTilt)
                              : sdLeftBrow (pBrow + vec2(0.0, eps), browLift, browFurrow, browTilt);
        vec2 nBrow = normalize(vec2(dBx - dBrow, dBy - dBrow) + vec2(1e-5));

        float browDepth = max(0.0, -dBrowOut);
        float sheenBand = smoothstep(0.014, 0.082, browDepth) * (1.0 - smoothstep(0.105, 0.215, browDepth));
        float upperFacing = smoothstep(0.08, 0.86, dot(nBrow, normalize(vec2(-0.28, 0.96))));
        float crestHeight = smoothstep(-0.06, 0.52, pBrow.y);
        float browSheen = sheenBand * upperFacing * crestHeight;

        float outerRim = (1.0 - smoothstep(0.0, 0.032 + aa, browDepth)) * (1.0 - lightTheme);
        float rimKey = 0.42 + 0.58 * clamp(dot(nBrow, normalize(vec2(-0.42, 0.91))), -0.35, 1.0);

        browArt = mix(inkCore, inkSheen, browSheen * mix(0.36, 0.62, lightTheme));
        browArt = mix(browArt, inkRim, outerRim * 0.22 * rimKey);
    }

    // 7. Bold obsidian under-eye creases (matching """" and """"""" in eyes.cow).
    float dCreaseL = sdUnderCrease(p, vec2(-1.32, -0.77), vec2(-1.04, -0.81), vec2(-0.74, -0.74), 0.030);
    float dCreaseR = sdUnderCrease(p, vec2( 0.14, -0.77), vec2( 0.58, -0.82), vec2( 1.06, -0.75), 0.032);
    float dCrease = min(dCreaseL, dCreaseR);
    float creaseCov = 1.0 - smoothstep(-aa, aa, dCrease);
    float creaseMask = creaseCov * mix(0.90, 0.68, lightTheme);
    float creaseRim = (1.0 - smoothstep(0.0, 0.016 + aa, max(0.0, -dCrease))) * (1.0 - lightTheme);
    vec3 creaseCol = mix(mix(inkCore, inkRim, creaseRim * 0.26),
                         mix(iBackgroundColor, inkCore, 0.82), lightTheme);

    // Final scene composition over terminal background.
    float shadowAmt = mix(dropShadow * 0.68, rawShadow * 0.22, lightTheme);
    float shadowOpacity = mix(dropShadow * 0.68, smoothstep(0.0, 0.06, rawShadow), lightTheme);
    float creaseOpacity = mix(creaseMask, creaseCov, lightTheme);
    vec3 scene = iBackgroundColor;
    scene = mix(scene, shCol, shadowAmt);
    scene = mix(scene, creaseCol, creaseMask);
    scene = mix(scene, eyeArt, eyeMask);
    scene = mix(scene, browArt, browMask);

    float totalOpacity = max(max(eyeMask, browMask), max(shadowOpacity, creaseOpacity));
    fragColor = vec4(blendBackground(terminal, fragCoord, scene, totalOpacity, lightTheme), terminal.a);
}
