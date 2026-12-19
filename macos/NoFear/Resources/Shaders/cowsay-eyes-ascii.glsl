// Classic `cowsay -f eyes` ASCII art brought to life for Ghostty 1.3+.
// Preserves the exact canonical 48x9 eyes.cow character matrix with
// analytical vector SDF monospace glyphs (infinite Retina sharpness),
// column-locked symmetric pure-ASCII rounded sclera openings (`"`/`'` upper
// arch + `b`/`_`/`d` lower bowl, zero sub-cell ghosting, zero asymmetric
// popping), selectable minimalist ASCII pupils (block cursor '█' default,
// star '*', corner dot '·', or pure empty socket), main-sequence saccades,
// delayed brow follow-through, organic ASCII blinking, CRT phosphor glow,
// and automatic dark/light adaptation.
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
    return mix(terminal.rgb, paint * terminal.a, clamp(opacity, 0.0, 1.0) * mask);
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

float headFollow(float age, float jumpNorm) {
    float dur = mix(0.25, 0.52, smoothstep(0.02, 0.65, jumpNorm));
    float u = clamp(age / dur, 0.0, 1.0);
    return quintic(pow(max(u, 1e-5), 0.88));
}

vec2 microDrift(float t) {
    float dx = 0.011 * sin(0.73 * t + 0.4)
             + 0.006 * sin(1.91 * t + 2.1)
             + 0.0025 * cos(4.13 * t);
    float dy = 0.008 * cos(0.61 * t + 1.2)
             + 0.0045 * sin(1.57 * t + 3.7)
             + 0.0020 * sin(3.67 * t);
    return vec2(dx, dy);
}

float singleBlink(float dt, float durScale) {
    float dur = 0.265 * durScale;
    if (dt <= 0.0 || dt >= dur) return 0.0;
    float u = dt / dur;
    float down = quintic(u / 0.30);
    float up = 1.0 - quintic((u - 0.43) / 0.57);
    return clamp(min(down, up), 0.0, 1.0);
}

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

float idleEdge(float k, float seed) {
    if (k <= 0.5) return 0.0;
    float j = hash11(k * 19.37 + seed * 7.13) - 0.5;
    return k * 2.65 + j * 1.60;
}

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

void computeIdleGaze(float idleAge, float seed, out vec2 eyeGaze, out vec2 headGaze, out float directLook) {
    float k = floor(idleAge / 2.65);
    if (idleAge < idleEdge(k, seed)) k -= 1.0;
    else if (idleAge >= idleEdge(k + 1.0, seed)) k += 1.0;
    k = max(k, 0.0);

    float t0 = idleEdge(k, seed);
    float localT = max(0.0, idleAge - t0);

    float dPrev = 1.0;
    float dCurr = 1.0;
    vec2 pPrev = k < 0.5 ? vec2(0.0) : idlePose(k - 1.0, seed, dPrev);
    if (k < 0.5) dPrev = 1.0;
    vec2 pCurr = idlePose(k, seed, dCurr);
    float dist = length(pCurr - pPrev);

    float sEye = saccade(localT, max(dist * 0.75, 0.12));
    float sHead = headFollow(localT, max(dist * 0.75, 0.12));
    eyeGaze = mix(pPrev, pCurr, sEye);
    headGaze = mix(pPrev, pCurr, sHead);
    directLook = mix(dPrev, dCurr, quintic(localT / 0.28));
}

// ---------------------------------------------------------------------------
// Canonical `cowsay -f eyes` (eyes.cow) 48x9 matrix packed 6 cells x 5 bits
// per uint (8 uints/row x 9 rows = 72 uints). Rest-pupil spaces are prefilled
// with `$` so negative-space pupils can glide dynamically across each socket
// while reproducing eyes.cow character-for-character at neutral gaze.
//
// Glyph palette (0..26):
//  0:' '  1:'.'  2:':'  3:'!'  4:'~'  5:'$'  6:'N'  7:'W'  8:'X'  9:'#'
// 10:'U' 11:'P' 12:'<' 13:'"' 14:'4' 15:'*' 16:'^' 17:'B' 18:'\' 19:'b'
// 20:'d' 21:'R' 22:''' 23:'o' 24:'+' 25:'-' 26:'_'
// ---------------------------------------------------------------------------
const uint ASCII_GRID[72] = uint[72](
    0x00000000u, 0x00000000u, 0x00000000u, 0x00000000u, 0x00000000u, 0x02000000u, 0x06318c42u, 0x00110c63u,
    0x06318400u, 0x00008863u, 0x00000000u, 0x00000000u, 0x00000000u, 0x04100000u, 0x06318c63u, 0x06318c63u,
    0x08421000u, 0x06318c63u, 0x00000001u, 0x00000000u, 0x00000000u, 0x06318c41u, 0x14318c63u, 0x0a529ce7u,
    0x00000000u, 0x107314a2u, 0x00000863u, 0x00000000u, 0x06310400u, 0x14818c63u, 0x0a5294e7u, 0x165294a5u,
    0x00000000u, 0x125294a5u, 0x0021a0e9u, 0x02000000u, 0x14318c6cu, 0x1a5294a7u, 0x0a5294a5u, 0x009294a5u,
    0x00000000u, 0x0a5294a5u, 0x10a294a5u, 0x06310000u, 0x0a5294eau, 0x0a5294a5u, 0x0a52b8a5u, 0x00003ca5u,
    0x00000000u, 0x0b1294b0u, 0x245294a5u, 0x0a000000u, 0x0a5294a5u, 0x0a5294a5u, 0x2a52d0a5u, 0x0000000du,
    0x00000000u, 0x2657b400u, 0x005294b4u, 0x2c000000u, 0x0a5294afu, 0x0a5294a5u, 0x0006a717u, 0x00000000u,
    0x00000000u, 0x00000000u, 0x00d6b5a0u, 0x00000000u, 0x1ad68000u, 0x0006b5adu, 0x00000000u, 0x00000000u
);

int asciiBaseGlyph(int col, int row) {
    if (col < 0 || col >= 48 || row < 0 || row >= 9) return 0;
    uint word = ASCII_GRID[row * 8 + (col / 6)];
    return int((word >> uint((col % 6) * 5)) & 31u);
}

int asciiScleraGlyph(int col, int row) {
    int g = asciiBaseGlyph(col, row);
    // Normalize the 4 static neutral-hole corner glyphs in eyes.cow ('B', '"', '4', 'd')
    // to '$' so the interior sclera stays seamless wherever the dynamic iris glides.
    if ((row == 4 && col == 35) || (row == 5 && col == 38) || (row == 6 && col == 38) || (row == 6 && col == 10)) {
        return 5;
    }
    return g;
}

bool isBrowGlyph(int gid) {
    // `.` `:` `!` `~` `<` form the angry furrowed brows / upper hood in eyes.cow.
    return (gid == 1 || gid == 2 || gid == 3 || gid == 4 || gid == 12);
}

// ---------------------------------------------------------------------------
// Analytical SDF primitives for crisp Retina monospace vector glyphs.
// Cell space: q.x in [-0.5, 0.5], q.y in [-0.96, 0.96] (Y-up).
// ---------------------------------------------------------------------------
float sdSeg(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a;
    vec2 ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
    return length(pa - ba * h);
}

// Distance to a circular arc centered at c with radius r, spanning angles [a0, a1].
float sdArc(vec2 p, vec2 c, float r, float a0, float a1) {
    vec2 q = p - c;
    float mid = 0.5 * (a0 + a1);
    float halfSpan = 0.5 * (a1 - a0);
    vec2 dir = vec2(cos(mid), sin(mid));
    vec2 loc = vec2(dot(q, dir), q.y * dir.x - q.x * dir.y);
    loc.y = abs(loc.y);
    vec2 sc = vec2(cos(halfSpan), sin(halfSpan));
    if (sc.y * loc.x > sc.x * loc.y) {
        return abs(length(loc) - r);
    }
    return length(loc - r * sc);
}

float sdEllipseOutline(vec2 p, vec2 c, vec2 ab) {
    vec2 q = (p - c) / ab;
    float len = max(length(q), 1e-5);
    float k = length(q / ab);
    return abs(len - 1.0) * len / max(k, 1e-5);
}

// Upper-eyelid scowl line following the actual eyes.cow brow boundary (Y increases downward).
float asciiLeftUpperLidRow(float gx) {
    float u = clamp((gx - 12.5) / 3.5, 0.0, 1.0);
    return mix(3.92, 4.92, u);
}

float asciiRightUpperLidRow(float gx) {
    float u = clamp((gx - 28.0) / 5.5, 0.0, 1.0);
    return mix(4.92, 3.92, u);
}

float sdAsciiGlyph(int id, vec2 q) {
    const float PI = 3.14159265;
    float d = 1e4;
    if (id == 1) { // '.'
        return max(0.0, length(q - vec2(0.0, -0.47)) - 0.042);
    }
    if (id == 2) { // ':'
        float d1 = max(0.0, length(q - vec2(0.0, 0.22)) - 0.038);
        float d2 = max(0.0, length(q - vec2(0.0, -0.43)) - 0.038);
        return min(d1, d2);
    }
    if (id == 3) { // '!'
        d = sdSeg(q, vec2(0.0, 0.62), vec2(0.0, -0.14));
        return min(d, max(0.0, length(q - vec2(0.0, -0.47)) - 0.040));
    }
    if (id == 4) { // '~' (smooth continuous C1 dual-arc wave)
        float dL = sdArc(q, vec2(-0.16, 0.0), 0.16, 0.0, PI * 0.88);
        float dR = sdArc(q, vec2( 0.16, 0.0), 0.16, -PI, -PI * 0.12);
        return min(dL, dR);
    }
    if (id == 5) { // '$' (smooth G1-tangent S-arcs + vertical bar)
        float topArc = sdArc(q, vec2(0.0, 0.24), 0.24, 0.15, PI * 1.50);
        float botArc = sdArc(q, vec2(0.0, -0.24), 0.24, -PI * 0.85, PI * 0.50);
        float bar = sdSeg(q, vec2(0.0, 0.72), vec2(0.0, -0.68));
        return min(min(topArc, botArc), bar);
    }
    if (id == 6) { // 'N'
        d = sdSeg(q, vec2(-0.27, -0.56), vec2(-0.27, 0.62));
        d = min(d, sdSeg(q, vec2(-0.27, 0.62), vec2(0.27, -0.56)));
        return min(d, sdSeg(q, vec2(0.27, -0.56), vec2(0.27, 0.62)));
    }
    if (id == 7) { // 'W'
        d = sdSeg(q, vec2(-0.35, 0.62), vec2(-0.20, -0.56));
        d = min(d, sdSeg(q, vec2(-0.20, -0.56), vec2(0.0, 0.26)));
        d = min(d, sdSeg(q, vec2(0.0, 0.26), vec2(0.20, -0.56)));
        return min(d, sdSeg(q, vec2(0.20, -0.56), vec2(0.35, 0.62)));
    }
    if (id == 8) { // 'X'
        return min(sdSeg(q, vec2(-0.28, 0.62), vec2(0.28, -0.56)),
                   sdSeg(q, vec2( 0.28, 0.62), vec2(-0.28, -0.56)));
    }
    if (id == 9) { // '#'
        d = sdSeg(q, vec2(-0.16, -0.54), vec2(-0.09, 0.60));
        d = min(d, sdSeg(q, vec2(0.09, -0.54), vec2(0.16, 0.60)));
        d = min(d, sdSeg(q, vec2(-0.33, 0.21), vec2(0.33, 0.21)));
        return min(d, sdSeg(q, vec2(-0.33, -0.17), vec2(0.33, -0.17)));
    }
    if (id == 10) { // 'U'
        d = sdSeg(q, vec2(-0.27, 0.62), vec2(-0.27, -0.28));
        d = min(d, sdSeg(q, vec2(0.27, 0.62), vec2(0.27, -0.28)));
        return min(d, sdArc(q, vec2(0.0, -0.28), 0.27, -PI, 0.0));
    }
    if (id == 11) { // 'P'
        d = sdSeg(q, vec2(-0.25, -0.56), vec2(-0.25, 0.62));
        d = min(d, sdSeg(q, vec2(-0.25, 0.62), vec2(0.04, 0.62)));
        d = min(d, sdSeg(q, vec2(-0.25, 0.04), vec2(0.04, 0.04)));
        return min(d, sdArc(q, vec2(0.04, 0.33), 0.29, -0.5 * PI, 0.5 * PI));
    }
    if (id == 12) { // '<'
        return min(sdSeg(q, vec2(0.26, 0.44), vec2(-0.27, 0.03)),
                   sdSeg(q, vec2(-0.27, 0.03), vec2(0.26, -0.38)));
    }
    if (id == 13) { // '"'
        return min(sdSeg(q, vec2(-0.13, 0.64), vec2(-0.13, 0.24)),
                   sdSeg(q, vec2( 0.13, 0.64), vec2( 0.13, 0.24)));
    }
    if (id == 14) { // '4'
        d = sdSeg(q, vec2(0.15, 0.62), vec2(0.15, -0.56));
        d = min(d, sdSeg(q, vec2(0.15, 0.62), vec2(-0.30, -0.15)));
        return min(d, sdSeg(q, vec2(-0.30, -0.15), vec2(0.32, -0.15)));
    }
    if (id == 15) { // '*'
        vec2 c = vec2(0.0, 0.25);
        d = sdSeg(q, c + vec2(0.0, -0.27), c + vec2(0.0, 0.27));
        d = min(d, sdSeg(q, c + vec2(-0.24, -0.14), c + vec2(0.24, 0.14)));
        return min(d, sdSeg(q, c + vec2(-0.24, 0.14), c + vec2(0.24, -0.14)));
    }
    if (id == 16) { // '^'
        return min(sdSeg(q, vec2(-0.26, 0.14), vec2(0.0, 0.62)),
                   sdSeg(q, vec2(0.0, 0.62), vec2(0.26, 0.14)));
    }
    if (id == 17) { // 'B'
        d = sdSeg(q, vec2(-0.26, -0.56), vec2(-0.26, 0.62));
        d = min(d, sdSeg(q, vec2(-0.26, 0.62), vec2(0.02, 0.62)));
        d = min(d, sdSeg(q, vec2(-0.26, 0.05), vec2(0.05, 0.05)));
        d = min(d, sdSeg(q, vec2(-0.26, -0.56), vec2(0.05, -0.56)));
        d = min(d, sdArc(q, vec2(0.02, 0.335), 0.285, -0.5 * PI, 0.5 * PI));
        return min(d, sdArc(q, vec2(0.05, -0.255), 0.305, -0.5 * PI, 0.5 * PI));
    }
    if (id == 18) { // '\'
        return sdSeg(q, vec2(-0.26, 0.62), vec2(0.26, -0.56));
    }
    if (id == 19) { // 'b'
        d = sdSeg(q, vec2(-0.25, -0.56), vec2(-0.25, 0.64));
        return min(d, sdEllipseOutline(q, vec2(0.01, -0.17), vec2(0.26, 0.39)));
    }
    if (id == 20) { // 'd'
        d = sdSeg(q, vec2(0.25, -0.56), vec2(0.25, 0.64));
        return min(d, sdEllipseOutline(q, vec2(-0.01, -0.17), vec2(0.26, 0.39)));
    }
    if (id == 21) { // 'R'
        d = sdSeg(q, vec2(-0.25, -0.56), vec2(-0.25, 0.62));
        d = min(d, sdSeg(q, vec2(-0.25, 0.62), vec2(0.04, 0.62)));
        d = min(d, sdSeg(q, vec2(-0.25, 0.04), vec2(0.04, 0.04)));
        d = min(d, sdArc(q, vec2(0.04, 0.33), 0.29, -0.5 * PI, 0.5 * PI));
        return min(d, sdSeg(q, vec2(0.02, 0.04), vec2(0.28, -0.56)));
    }
    if (id == 22) { // '''
        return sdSeg(q, vec2(0.0, 0.64), vec2(0.0, 0.24));
    }
    if (id == 23) { // 'o'
        return sdEllipseOutline(q, vec2(0.0, -0.17), vec2(0.27, 0.39));
    }
    if (id == 24) { // '+'
        return min(sdSeg(q, vec2(-0.28, 0.03), vec2(0.28, 0.03)),
                   sdSeg(q, vec2(0.0, -0.28), vec2(0.0, 0.34)));
    }
    if (id == 25) { // '-' (closed blink seam)
        return sdSeg(q, vec2(-0.30, 0.03), vec2(0.30, 0.03));
    }
    if (id == 26) { // '_' (lower sclera opening curve)
        return sdSeg(q, vec2(-0.30, -0.56), vec2(0.30, -0.56));
    }
    return d;
}

float sdAsciiBox(vec2 p, vec2 b) {
    vec2 d = abs(p) - b;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}

// Minimalist typographic ASCII pupil inside each carved eyes.cow socket.
// pupilMode: 0 = none (pure empty cutout), 1 = star '*', 2 = corner dot '·', 3 = block cursor '█'
void evalAsciiPupil(
    vec2 q,
    int pupilMode,
    float rStroke,
    float aa,
    float inten,
    float lightTheme,
    float breathGlow,
    vec3 mainCol,
    out vec3 pupilRgb,
    out float pupilAlpha
) {
    pupilRgb = mainCol;
    pupilAlpha = 0.0;
    if (pupilMode <= 0) return;

    float intenT = clamp((inten - 0.4) / 1.2, 0.0, 1.0);
    float glowBase = mix(0.14, 0.30, intenT) * (1.0 - lightTheme) * breathGlow;
    vec3 lightInk = mainCol * 0.88;

    if (pupilMode == 1) { // Minimalist '*' catchlight (centered 6-arm asterisk)
        vec2 qs = q * 1.04;
        float d = sdSeg(qs, vec2(0.0, -0.35), vec2(0.0, 0.35));
        d = min(d, sdSeg(qs, vec2(-0.303, -0.175), vec2(0.303, 0.175)));
        d = min(d, sdSeg(qs, vec2(-0.303, 0.175), vec2(0.303, -0.175)));
        float sr = rStroke * 0.96;
        float g = 1.0 - smoothstep(sr - aa, sr + aa, d);
        float h = exp(-max(d - sr, 0.0) * 7.0) * (glowBase * 1.25);
        pupilAlpha = clamp(max(g, h), 0.0, 1.0);
        vec3 darkTint = mix(mainCol, vec3(1.0), 0.62 * g);
        pupilRgb = mix(darkTint, lightInk, lightTheme);
    } else if (pupilMode == 2) { // Subtle pinpoint '·' glint in upper-left of iris
        float dDot = length(q - vec2(-0.30, 0.32)) - 0.165;
        float g = 1.0 - smoothstep(-aa, aa, dDot);
        float h = exp(-max(dDot, 0.0) * 7.5) * (glowBase * 1.15);
        pupilAlpha = clamp(max(g, h), 0.0, 1.0);
        vec3 darkTint = mix(mainCol, vec3(1.0), 0.66 * g);
        pupilRgb = mix(darkTint, lightInk, lightTheme);
    } else { // Ghostty-style terminal block cursor '█' (default = 3)
        float dBox = sdAsciiBox(q, vec2(0.30, 0.50)) - 0.03;
        float g = 1.0 - smoothstep(-aa, aa, dBox);
        float h = exp(-max(dBox, 0.0) * 7.0) * glowBase;
        pupilAlpha = clamp(max(g, h), 0.0, 1.0);
        vec3 darkTint = mix(mainCol, vec3(1.0), 0.30 * g);
        pupilRgb = mix(darkTint, lightInk, lightTheme);
    }
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec2 uv = fragCoord / iResolution.xy;
    vec4 terminal = texture(iChannel0, uv);
    vec2 middle = 0.5 * iResolution.xy;

    // 1. Cursor saccades, delayed follow-through, micro-drift, idle glances.
    bool currValid = hasCaret(iCurrentCursor);
    bool prevValid = hasCaret(iPreviousCursor);
    vec2 currCenter = currValid ? caretCenter(iCurrentCursor) : middle;
    vec2 prevCenter = prevValid ? caretCenter(iPreviousCursor) : currCenter;
    float age = max(0.0, iTime - iTimeCursorChange);
    float jumpNorm = length(currCenter - prevCenter) / max(min(iResolution.x, iResolution.y), 1.0);

    vec2 eyeCursor = mix(prevCenter, currCenter, saccade(age, jumpNorm));
    vec2 headCursor = mix(prevCenter, currCenter, headFollow(age, jumpNorm));

    float scale = min(0.125 * iResolution.x, 0.34 * iResolution.y);
    // Match Ghostty's top-down fragCoord convention used across all shaders in this pack.
    vec2 pRaw = vec2(fragCoord.x - middle.x, middle.y - fragCoord.y) / scale;
    vec2 bridgePx = middle + vec2(-0.22 * scale, -0.08 * scale);

    vec2 activeEyeGaze = vec2(0.0);
    vec2 activeHeadGaze = vec2(0.0);
    if (currValid) {
        vec2 dEye = vec2(eyeCursor.x - bridgePx.x, bridgePx.y - eyeCursor.y) / (scale * vec2(1.45, 1.05));
        vec2 dHead = vec2(headCursor.x - bridgePx.x, bridgePx.y - headCursor.y) / (scale * vec2(1.55, 1.15));
        activeEyeGaze = dEye * inversesqrt(1.0 + dot(dEye, dEye) * 0.85);
        activeHeadGaze = dHead * inversesqrt(1.0 + dot(dHead, dHead) * 0.85);
    }

    float idleStart = 3.1;
    float idleAge = max(0.0, age - idleStart);
    float idleEyeBlend = currValid ? quintic(idleAge / 0.62) : 1.0;
    float idleHeadBlend = currValid ? quintic(max(0.0, age - (idleStart + 0.12)) / 0.82) : 1.0;
    float idleSeed = floor(iTimeCursorChange * 5.0 + 1.0);

    vec2 idleEye = vec2(0.0);
    vec2 idleHead = vec2(0.0);
    float idleDirect = 0.0;
    if (idleEyeBlend > 0.001 || idleHeadBlend > 0.001) {
        computeIdleGaze(currValid ? idleAge : iTime, idleSeed, idleEye, idleHead, idleDirect);
    }
    float directContact = idleEyeBlend * idleDirect;

    float driftWeight = mix(0.45, 1.0, smoothstep(0.15, 1.2, age));
    vec2 drift = microDrift(iTime) * driftWeight;

    // Steady discrete gaze (zero resting character popping); micro-drift applied smoothly inside iris clearance.
    vec2 steadyGaze = mix(activeEyeGaze, idleEye, idleEyeBlend);
    vec2 headGaze   = mix(activeHeadGaze, idleHead, idleHeadBlend);

    float breath = sin(1.38 * iTime);
    vec2 faceShift = headGaze * vec2(0.032, 0.068);
    vec2 p = pRaw - faceShift;

    // 2. Organic variable-interval blinking with subtle L/R lag and jump synergy.
    float blinkL = computeBlink(iTime, 0.0);
    float blinkR = computeBlink(iTime, 0.011);
    float jumpBlink = 0.0;
    if (currValid) {
        float jumpBlinkChance = step(0.62, hash11(floor(iTimeCursorChange * 11.3) * 17.1 + 3.7));
        jumpBlink = jumpBlinkChance * smoothstep(0.62, 0.95, jumpNorm) * 0.72 * singleBlink(age, 0.85);
    }
    blinkL = max(blinkL, jumpBlink);
    blinkR = max(blinkR, jumpBlink);

    // 3. Theme adaptation & classic CRT phosphor green palette.
    float lightTheme = smoothstep(0.32, 0.76, dot(iBackgroundColor, vec3(0.2126, 0.7152, 0.0722)));
    vec3 asciiMain = mix(vec3(0.00, 0.84, 0.24), mix(vec3(0.08, 0.09, 0.11), iBackgroundColor, 0.04), lightTheme);
    vec3 asciiBrow = asciiMain;
    float asciiIntensity = 1.0;
    int asciiPupil = 3;

    // 4. Map pixel into the canonical 48x9 eyes.cow character grid.
    float cellW = 5.20 / 48.0;
    float cellAspect = 1.92;
    float cellH = cellW * cellAspect;

    float gxF = p.x / cellW + 24.4;
    float gyF = 4.5 - p.y / cellH;

    int col = int(floor(gxF));
    int row = int(floor(gyF));

    float inten = clamp(asciiIntensity, 0.4, 1.6);
    float intenT = clamp((inten - 0.4) / 1.2, 0.0, 1.0);
    float breathGlow = 1.0 + 0.06 * breath * (1.0 - lightTheme);
    float cellPx = max(cellW * scale, 1.0);
    float aaCell = 1.15 / cellPx;
    float rStroke = 0.072 * mix(0.74, 1.28, intenT);
    float glowStr = mix(0.11, 0.28, intenT) * (1.0 - lightTheme) * breathGlow;
    vec3 accumRgb = vec3(0.0);
    float accumAlpha = 0.0;

    // Harmonized continuous 3/4-perspective eye centers in grid coordinates (col+0.5, row+0.5).
    // Column-locked symmetric sclera framing tracks steadyGaze (zero resting character pop,
    // zero sub-cell ghosting, and zero single-sided bevel flicker), while the minimalist
    // pupil glides continuously with subtle micro-drift inside the sculpted opening.
    vec2 lSteadyG = vec2(
        clamp(11.50 + steadyGaze.x * 1.65, 9.75, 12.85),
        clamp(5.54 - steadyGaze.y * 0.64 + steadyGaze.x * 0.04, 4.86, 6.08)
    );
    vec2 rSteadyG = vec2(
        clamp(36.00 + steadyGaze.x * 2.40, 33.65, 38.35),
        clamp(5.53 - steadyGaze.y * 0.65 - steadyGaze.x * 0.05, 4.88, 6.06)
    );
    vec2 lCenterG = vec2(
        clamp(lSteadyG.x + drift.x * 1.50, 9.75, 12.85),
        clamp(lSteadyG.y - drift.y * 0.45, 4.84, 6.10)
    );
    vec2 rCenterG = vec2(
        clamp(rSteadyG.x + drift.x * 2.20, 33.65, 38.35),
        clamp(rSteadyG.y - drift.y * 0.50, 4.86, 6.08)
    );

    // Deterministic column-locked symmetric opening anchors:
    // Left eye (3 cols: lCol-1..lCol+1, center lCol+0.5), Right eye (4 cols: rCol-1..rCol+2, center rCol+1.0).
    int lCol = clamp(int(floor(lSteadyG.x)), 9, 12);
    int rCol = clamp(int(floor(rSteadyG.x - 0.5)), 33, 37);

    bool pixelIsLidSeam = false;

    if (col >= 0 && col < 48 && row >= 0 && row < 9) {
        int baseGid = asciiScleraGlyph(col, row);
        bool browCell = isBrowGlyph(baseGid);
        bool inLeftSclera = (col >= 6 && col <= 17 && row >= 3 && row <= 7 && baseGid != 0 && !browCell);
        bool inRightSclera = (col >= 22 && col <= 47 && row >= 2 && row <= 7 && baseGid != 0 && !browCell);

        vec2 browOffset = browCell ? vec2(0.0, headGaze.y * 0.24) : vec2(0.0);
        vec2 q = vec2(fract(gxF) - 0.5, (0.5 - fract(gyF)) * cellAspect) - browOffset;

        int gid = baseGid;
        bool isLidSeam = false;

        // 5. Organic ASCII eyelid blink closure (independent L/R with 11ms phase lag).
        float eyeBlink = (col < 20) ? blinkL : blinkR;
        if (eyeBlink > 0.04 && (inLeftSclera || inRightSclera)) {
            float topLid = mix(2.0, 6.0, eyeBlink);
            float botLid = mix(7.4, 6.0, eyeBlink);
            float rf = float(row);
            if (rf < topLid - 0.50 || rf > botLid + 0.35) {
                gid = 0;
            } else if (abs(rf - topLid) <= 0.50 && eyeBlink > 0.18) {
                gid = (eyeBlink > 0.72) ? 25 : 4;
                isLidSeam = true;
            }
        }
        pixelIsLidSeam = isLidSeam;

        // 6. Clean rounded pure-ASCII sclera opening (`"`/`'` upper arch + `b`/`_`/`d` lower bowl)
        // locked symmetrically to integer grid columns (zero sub-cell ghosting, zero lopsided bevels,
        // 3/4 perspective 3-wide left / 4-wide right, binocularly synchronized vertical gaze opening).
        if (gid != 0 && !isLidSeam && eyeBlink < 0.625 && row >= 4 && row <= 6) {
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
                    q.y -= steadyGaze.y * 0.14;
                    if (isInner) {
                        if (canSculpt) gid = 22; // ''' upper arch center (always solid, zero vertical pop)
                    } else if (canSculpt) {
                        gid = 13; // '"' upper-corner sclera bevel
                    }
                } else if (row == 6) {
                    if (isInner) {
                        q.y -= steadyGaze.y * 0.10;
                        if (canSculpt) gid = 26; // '_' lower sclera curve (always closed, zero gap)
                    } else if (canSculpt) {
                        gid = isOuterL ? 19 : 20; // 'b' / 'd' authentic eyes.cow lower-corner bevels
                    }
                }
            }
        }

        if (gid != 0) {
            float dGlyph = sdAsciiGlyph(gid, q);
            float glyphCov = 1.0 - smoothstep(rStroke - aaCell, rStroke + aaCell, dGlyph);
            float halo = exp(-max(dGlyph - rStroke, 0.0) * 8.2) * glowStr;
            float cov = clamp(max(glyphCov, halo), 0.0, 1.0);

            vec3 glyphCol = browCell ? asciiBrow : asciiMain;
            vec3 coreLift = mix(glyphCol, min(glyphCol * 1.10 + vec3(0.03), vec3(1.0)), 0.26 * glyphCov * (1.0 - lightTheme));
            accumRgb = coreLift * cov;
            accumAlpha = cov;
        }
    }

    // 7. Selectable minimalist ASCII pupils centered cleanly inside each sculpted sclera opening.
    if (!pixelIsLidSeam && asciiPupil > 0) {
        vec2 lCenterP = vec2((lCenterG.x - 24.4) * cellW, (4.5 - lCenterG.y) * cellH);
        vec2 rCenterP = vec2((rCenterG.x - 24.4) * cellW, (4.5 - rCenterG.y) * cellH);

        float lTopRow = mix(2.0, 6.0, blinkL);
        float lBotRow = mix(7.4, 6.0, blinkL);
        float lBlinkTop = mix(0.0, lTopRow + 1.00, smoothstep(0.46, 0.58, blinkL));
        float lTopLid = max(asciiLeftUpperLidRow(gxF), lBlinkTop);
        float lBotLid = min(7.00, lBotRow - 0.08);
        float lEyeVis = (1.0 - smoothstep(0.56, 0.625, blinkL))
                      * smoothstep(lTopLid - 0.05, lTopLid + 0.08, gyF)
                      * (1.0 - smoothstep(lBotLid - 0.10, lBotLid + 0.05, gyF));

        float rTopRow = mix(2.0, 6.0, blinkR);
        float rBotRow = mix(7.4, 6.0, blinkR);
        float rBlinkTop = mix(0.0, rTopRow + 1.00, smoothstep(0.46, 0.58, blinkR));
        float rTopLid = max(asciiRightUpperLidRow(gxF), rBlinkTop);
        float rBotLid = min(7.00, rBotRow - 0.08);
        float rEyeVis = (1.0 - smoothstep(0.56, 0.625, blinkR))
                      * smoothstep(rTopLid - 0.05, rTopLid + 0.08, gyF)
                      * (1.0 - smoothstep(rBotLid - 0.10, rBotLid + 0.05, gyF));

        vec2 qL = ((p - lCenterP) / cellW) / 0.96;
        if (lEyeVis > 0.01 && length(qL) < 2.2) {
            vec3 pRgb;
            float pAlp;
            evalAsciiPupil(qL, asciiPupil, rStroke, aaCell / 0.96, inten, lightTheme, breathGlow, asciiMain, pRgb, pAlp);
            pAlp *= lEyeVis;
            if (pAlp > 0.001) {
                accumRgb = pRgb * pAlp + accumRgb * (1.0 - pAlp);
                accumAlpha = pAlp + accumAlpha * (1.0 - pAlp);
            }
        }

        vec2 qR = ((p - rCenterP) / cellW) / 1.12;
        if (rEyeVis > 0.01 && length(qR) < 2.2) {
            vec3 pRgb;
            float pAlp;
            evalAsciiPupil(qR, asciiPupil, rStroke, aaCell / 1.12, inten, lightTheme, breathGlow, asciiMain, pRgb, pAlp);
            pAlp *= rEyeVis;
            if (pAlp > 0.001) {
                accumRgb = pRgb * pAlp + accumRgb * (1.0 - pAlp);
                accumAlpha = pAlp + accumAlpha * (1.0 - pAlp);
            }
        }
    }

    float totalOpacity = clamp(accumAlpha, 0.0, 1.0);
    vec3 scene = (accumAlpha > 1e-4) ? clamp(accumRgb / accumAlpha, 0.0, 1.0) : iBackgroundColor;

    fragColor = vec4(blendBackground(terminal, fragCoord, scene, totalOpacity, lightTheme), terminal.a);
}
