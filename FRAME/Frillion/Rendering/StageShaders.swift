/// FRILLION's shaders. Kept as source and compiled when the stage first appears: the project builds
/// without Xcode's optional Metal Toolchain, and the OS caches the result after the first launch.
///
/// Units: the plane z = 0 spans x ∈ [-1, 1] across the screen; "pt" values are screen points from
/// the top left. All shading is in linear light; `finish` tone-maps.
enum StageShaders {
    static let source = #"""
#include <metal_stdlib>
using namespace metal;

struct U {
    float4x4 vp;
    float4 eye;      // xyz eye, w time
    float4 view;     // width pt, height pt, height/width, render scale
    float4 beam;     // lens x, y (pt), far x, y (pt)
    float4 beamB;    // half width at lens, at far end (pt), intensity, flicker
    float4 lamp;     // rgb tint, w lamp on film/reel
    float4 light;    // key, fill, exposure, grain
    float4 tier;     // rgb, w amount
    float4 room;     // progress 0...7, miss vignette, metal reflection, film gloss
    float4 quiet0;   // text regions (pt): x, y, w, h
    float4 quiet1;
    float4 quietB;   // quiet amounts, dust gain, dust speed
    float4 curtain;  // seconds into the opening, amount visible, footlight, idle sway
    float4 wave;     // perforation light: position, width, strength, develop amount
    float4 sweep;    // specular sweep position, strength, key swing, spare
};
struct D { float4x4 model; float4 a; float4 b; float4 c; float4 d; };
struct V { packed_float3 p; packed_float3 n; packed_float2 uv; float m; };
struct VO {
    float4 pos [[position]];
    float3 wp; float3 n; float2 uv; float2 lp;
    float m [[flat]]; float layer [[flat]];
};

// MARK: Noise

static float hash11(float p) { p = fract(p * .1031); p *= p + 33.33; p *= p + p; return fract(p); }
static float hash21(float2 p) { float3 q = fract(float3(p.xyx) * .1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
static float vnoise(float2 p) {
    float2 i = floor(p), f = fract(p); f = f * f * (3 - 2 * f);
    return mix(mix(hash21(i), hash21(i + float2(1, 0)), f.x), mix(hash21(i + float2(0, 1)), hash21(i + 1), f.x), f.y);
}
static float fbm(float2 p) { float a = .5, s = 0; for (int i = 0; i < 4; i++) { s += a * vnoise(p); p = p * 2.03 + 17.1; a *= .5; } return s; }

// MARK: Light

/// A softbox seen in direction `d`: an elliptical highlight that spreads and dims with roughness.
static float lobe(float3 d, float3 axis, float3 up, float2 size, float rough) {
    float3 x = normalize(cross(up, axis)), y = cross(axis, x);
    float2 q = float2(dot(d, x), dot(d, y));
    float2 s2 = size * size + rough * rough * .8;
    float k = (size.x * size.y) / sqrt(s2.x * s2.y);
    return exp(-dot(q * q / s2, float2(1))) * k * smoothstep(-.1, .3, dot(d, axis));
}
/// The booth: a champagne strip upper left, a thin overhead bar, a dim cool bounce from below and a
/// narrow amber edge from behind right. Everything metal in the scene reflects this one room.
static float3 env(float3 d, float rough, constant U& u) {
    float3 k = normalize(float3(-.36 + u.sweep.z, .88, .34));
    float3 c = float3(1.0, .80, .52) * 17 * u.light.x * lobe(d, k, float3(0, 0, 1), float2(.13, .34), rough);
    c += float3(1.0, .74, .46) * 2.6 * u.light.x * lobe(d, normalize(float3(-.99, -.02, .02)), float3(0, 1, 0), float2(.05, .60), rough);
    c += float3(1.0, .86, .66) * 6 * u.light.x * lobe(d, normalize(float3(.10, .95, -.18)), float3(0, 0, 1), float2(.65, .07), rough);
    c += float3(.26, .38, .62) * 1.5 * u.light.y * lobe(d, normalize(float3(.35, -.84, .42)), float3(0, 0, 1), float2(.6, .22), rough);
    c += float3(1.0, .55, .28) * 3.2 * u.light.x * lobe(d, normalize(float3(.90, .12, -.40)), float3(0, 1, 0), float2(.06, .6), rough);
    c += u.tier.rgb * u.tier.w * 2.2 * lobe(d, normalize(float3(.35, .1, .93)), float3(0, 1, 0), float2(.5, .5), rough);
    return c + float3(.010, .010, .014) * (1.1 + d.y);
}
/// How much of Flick's beam reaches a screen point.
static float beamAt(float2 pt, constant U& u) {
    float2 a = u.beam.xy, ab = u.beam.zw - a;
    float len = length(ab), t = dot(pt - a, ab) / (len * len);
    float across = abs((pt.x - a.x) * ab.y - (pt.y - a.y) * ab.x) / len;
    float w = mix(u.beamB.x, u.beamB.y, saturate(t));
    return exp(-pow(across / w, 2) * 2.4) * smoothstep(-.02, .05, t) * pow(saturate(1.08 - t), .8) * u.beamB.z;
}
static float2 ptOf(float4 pos, constant U& u) { return pos.xy / u.view.w; }

/// Brushed or spun metal: the room, blurred across the brushing direction.
static float3 brushed(float3 N, float3 Vw, float3 across, float3 f0, float rough, float spread, constant U& u) {
    float3 c = 0; float tw = 0;
    for (int i = -4; i <= 4; i++) {
        float s = float(i) / 4, w = exp(-s * s * 2.2);
        c += env(reflect(-Vw, normalize(N + across * s * spread)), rough, u) * w; tw += w;
    }
    float fr = pow(1 - saturate(dot(N, Vw)), 5);
    return c / tw * mix(f0, float3(1), fr * .6) * u.room.z;
}
static float3 aces(float3 x) { return saturate((x * (2.51 * x + .03)) / (x * (2.43 * x + .59) + .14)); }
/// Exposure, filmic curve, and a fine still grain that also hides banding. Scenery only.
static float3 finish(float3 c, float4 pos, constant U& u) {
    c = aces(c * u.light.z);
    float g = hash21(floor(pos.xy) + floor(u.eye.w * 9) * 7.13) - .5;
    float l = sqrt(max(max(c.r, c.g), c.b));
    return max(c + g * u.light.w * l * (.25 + l), 0) + (g * .0011);
}
static float fogOf(float3 wp) { return exp(-max(0.0, -.35 - wp.z) * 1.15); }

// MARK: Meshes

vertex VO meshV(uint id [[vertex_id]], uint inst [[instance_id]], const device V* v [[buffer(0)]],
                constant U& u [[buffer(1)]], constant D& d [[buffer(2)]]) {
    V i = v[id]; float3 p = float3(i.p);
    float layers = max(d.d.x, 1.0);
    float layer = layers > 1 ? float(inst) / (layers - 1) : 1;
    if (layers > 1) p.z += (layer - 1) * d.d.y;          // stacked shells give plates real thickness
    float4 w = d.model * float4(p, 1);
    float3x3 m = float3x3(d.model[0].xyz, d.model[1].xyz, d.model[2].xyz);
    VO o; o.pos = u.vp * w; o.wp = w.xyz; o.n = m * float3(i.n); o.uv = float2(i.uv); o.lp = float3(i.p).xy; o.m = i.m; o.layer = layer;
    return o;
}

// MARK: Reel plates (also gears)

/// Rounded openings between parallel-sided spokes; negative inside an opening.
static float cutSDF(float2 p, float n, float r0, float r1, float gap, float round) {
    float r = length(p), sec = 2 * M_PI_F / n, h = sec / 2;
    float a = atan2(p.y, p.x); a = a - sec * floor(a / sec + .5);
    float dr = max(r0 - r, r - r1) + round, ds = gap - r * sin(max(h - abs(a), 0.0)) + round;
    return min(max(dr, ds), 0.0) + length(max(float2(dr, ds), 0)) - round;
}
static float plateSDF(float2 p, constant D& d) {
    float r = length(p), rim = 1;
    if (d.c.y > 0) { float a = atan2(p.y, p.x) * d.c.y; rim = 1 - d.c.z * (.5 - .5 * clamp(sin(a) * 2.6, -1.0, 1.0)); }
    float s = r - rim;
    if (d.b.x > 0) s = max(s, -cutSDF(p, d.b.x, d.b.y, d.b.z, d.b.w, d.c.x));
    return s;
}
static float groove(float r, float at, float w) { float x = (r - at) / w; return x * exp(-x * x); }

fragment float4 plateF(VO in [[stage_in]], constant U& u [[buffer(1)]], constant D& d [[buffer(2)]]) {
    float2 p = in.lp; float s = plateSDF(p, d), aa = max(fwidth(s), 1e-4);
    float alpha = saturate(.5 - s / aa); if (alpha < .02) discard_fragment();
    float r = length(p); float2 rad = p / max(r, 1e-3);
    const float e = .004;
    float2 g = float2(plateSDF(p + float2(e, 0), d) - plateSDF(p - float2(e, 0), d), plateSDF(p + float2(0, e), d) - plateSDF(p - float2(0, e), d));
    g = length(g) > 1e-6 ? normalize(g) : rad;
    float3x3 m = float3x3(normalize(d.model[0].xyz), normalize(d.model[1].xyz), normalize(d.model[2].xyz));
    float3 Vw = normalize(u.eye.xyz - in.wp);
    float detail = d.c.w;                                    // 1 for the hero reel, 0 for tiny ones
    float3 c;
    if (in.layer < .97) {                                    // the cut wall
        float3 N = m * normalize(float3(g, .15));
        c = brushed(N, Vw, m * float3(0, 0, 1), d.a.rgb * .8, .3, .35, u) * mix(.35, 1.0, in.layer);
    } else {
        float bevel = smoothstep(-.020, -.002, s);
        float tilt = groove(r, .905, .010) * 1.3 + groove(r, .945, .006) + groove(r, .300, .010) * 1.4 + groove(r, .262, .006);
        // Fine concentric machining, only where it can be resolved.
        float lines = (vnoise(float2(r * 380, 3)) - .5) * .07 + (vnoise(float2(r * 150, 9)) - .5) * .022;
        float3 Nl = normalize(float3(g * bevel * .95 + rad * (tilt * .55 + lines * detail), 1));
        float3 N = m * Nl;
        c = brushed(N, Vw, m * float3(rad, 0), d.a.rgb, d.a.w, mix(.40, .10, bevel), u);
        c *= 1 + (vnoise(float2(r * 420, 2)) - .5) * .07 * detail;
        // Wear: faint darker smudges and the shadow pooled around the hub.
        c *= .86 + .14 * fbm(p * 5 + 3);
        c *= mix(.45, 1.0, smoothstep(.20, .34, r)) * (1 + .55 * smoothstep(.90, .93, r));
        float sw = exp(-pow((dot(p, normalize(float2(.8, .6))) - u.sweep.x) / .10, 2)) * u.sweep.y;
        c += d.a.rgb * float3(1, .86, .62) * sw * 1.6;
    }
    float2 pt = ptOf(in.pos, u);
    c += d.a.rgb * u.lamp.rgb * beamAt(pt, u) * u.lamp.w * .5;
    return float4(finish(mix(float3(.006, .006, .008), c, fogOf(in.wp) * d.d.z), in.pos, u), alpha * (1 - d.d.w));
}

/// The wound film seen edge-on between the plates: hundreds of dark layers, sheened like a record.
fragment float4 packF(VO in [[stage_in]], constant U& u [[buffer(1)]], constant D& d [[buffer(2)]], constant float4* films [[buffer(3)]]) {
    float2 p = in.lp; float r = length(p); float2 rad = p / max(r, 1e-3);
    float3x3 m = float3x3(normalize(d.model[0].xyz), normalize(d.model[1].xyz), normalize(d.model[2].xyz));
    float3 Vw = normalize(u.eye.xyz - in.wp);
    float3 N = normalize(in.n);
    float face = smoothstep(.5, .8, abs(dot(N, m[2])));
    float layers = .30 + vnoise(float2(r * 260, 1)) * .22 + vnoise(float2(r * 520, 5)) * .26 + .16 * smoothstep(.2, .8, vnoise(float2(r * 31, 8)));
    float3 across = face > .5 ? m * float3(rad, 0) : m[2];
    float3 c = brushed(N, Vw, across, float3(.112, .084, .068) * (.35 + .8 * layers), .11, .26, u);
    c += float3(.0040, .0021, .0013) * layers;
    // The front plate's shadow, offset by the gap between plate and film.
    float3 L = transpose(m) * normalize(float3(-.50 + u.sweep.z, .80, .62));
    float2 q = p * d.b.x + L.xy / max(L.z, .25) * d.b.y;
    float sh = smoothstep(.05, -.045, cutSDF(q, d.c.x, d.c.y, d.c.z, d.c.w, .045));
    c *= face > .5 ? mix(.10, 1.0, max(sh, d.d.w)) : .5;
    // The finished reel: seven equal films, each developed outward from the hub by its score.
    if (d.d.w > .001 && face > .5) {
        float turn = atan2(p.x, p.y) / 6.2831853; turn = fract(turn + 1) * 7;
        int i = clamp(int(turn), 0, 6);
        float side = min(fract(turn), 1 - fract(turn)) / 7 * 6.2831853 * r, w = fwidth(r) + .004;
        float inner = .335, outer = mix(inner + .02, .985, films[i].w);
        float on = smoothstep(outer + w, outer - w, r) * step(.001, films[i].w) * smoothstep(.014, .014 + w, side);
        float3 lit = films[i].rgb;
        float sheen = pow(saturate(dot(normalize(float2(-.45, .89)), normalize((m * float3(rad, 0)).xy))), 6) + .5 * pow(saturate(-dot(normalize(float2(-.45, .89)), normalize((m * float3(rad, 0)).xy))), 8);
        float3 dev = lit * (.12 + .30 * layers) + lit * sheen * (.35 + .55 * layers) + float3(1, .85, .62) * sheen * layers * .10;
        dev += lit * .30 * smoothstep(outer - .035, outer - .008, r);
        float3 raw = float3(.012, .0085, .0062) * (.5 + layers) + float3(.05, .036, .024) * sheen * layers;
        raw *= smoothstep(.004, .004 + w, side);
        c = mix(c, mix(raw, dev, on), d.d.w);
    }
    return float4(finish(c * d.d.z, in.pos, u), 1);
}

// MARK: Turned and moulded parts

struct Mat { float3 f0; float rough; float spread; float3 base; };
static Mat material(int k) {
    switch (k) {
        case 1: return { float3(.80, .58, .29), .20, .40, float3(0) };                 // brass
        case 2: return { float3(.34, .33, .34), .26, .45, float3(.004) };              // gunmetal
        case 3: return { float3(.72, .71, .69), .16, .35, float3(0) };                 // steel
        case 4: return { float3(.05), .55, .1, float3(.006, .006, .007) };             // rubber
        case 6: return { float3(.110, .108, .108), .27, .10, float3(.0058, .0058, .0066) };// graphite enamel
        case 7: return { float3(.12), .36, .1, float3(.0095, .0094, .0100) };          // lighter enamel
        default: return { float3(.5), .3, .3, float3(0) };
    }
}
fragment float4 partF(VO in [[stage_in]], bool front [[front_facing]], constant U& u [[buffer(1)]], constant D& d [[buffer(2)]]) {
    int k = int(in.m + .5);
    float3 Vw = normalize(u.eye.xyz - in.wp), N = normalize(in.n);
    if (dot(N, Vw) < 0) N = -N;
    float3x3 m = float3x3(normalize(d.model[0].xyz), normalize(d.model[1].xyz), normalize(d.model[2].xyz));
    float3 c;
    if (k == 5) {                                            // lens glass: d.a = lamp tint, brightness
        float2 q = in.uv; float r = length(q);
        float iris = smoothstep(.64 + d.b.x * .16, .50 + d.b.x * .16, r);
        float blades = .86 + .14 * cos(atan2(q.y, q.x) * 6 + r * 5);
        float3 warm = d.a.rgb * (exp(-r * r * 11) * 5.0 + iris * blades * (.16 + .55 * exp(-r * r * 4))) * d.a.w;
        float ring = exp(-pow((r - .70) / .05, 2)) * .25;
        float curve = exp(-pow((length(q - float2(.22, -.26)) - .80) / .055, 2)) * smoothstep(.1, .75, dot(normalize(q + 1e-4), normalize(float2(-.7, .7))));
        c = warm + float3(.006, .007, .011) + float3(.45, .60, .85) * ring * .30 + float3(1, .96, .9) * curve * 1.3;
        c += env(reflect(-Vw, normalize(N + float3(q * .5, 0))), .12, u) * .08;
        return float4(finish(c, in.pos, u), 1);
    }
    Mat t = material(k);
    float3 axis = m[2], across = normalize(cross(cross(axis, N) + 1e-4, N));
    if (k == 6 || k == 7) across = m[1];
    c = t.base * (1.0 + 4 * u.light.x * saturate(dot(N, normalize(float3(-.5, .75, .45)))));
    c += brushed(N, Vw, across, t.f0, t.rough, t.spread, u);
    c *= d.b.y > 0 ? d.b.y : 1;                              // part brightness
    // Warm spill from the lens onto nearby parts.
    float3 toLens = d.c.xyz - in.wp; float dl = length(toLens) + 1e-4;
    c += d.a.rgb * d.a.w * d.c.w * saturate(dot(N, toLens / dl)) / (1 + dl * dl * 1500) * (t.f0 * .5 + t.base * 5) * 1.0;
    c += t.f0 * u.lamp.rgb * beamAt(ptOf(in.pos, u), u) * u.lamp.w * .25 * (1 - d.b.z);
    return float4(finish(mix(float3(.006, .006, .008), c, fogOf(in.wp)), in.pos, u), 1);
}

// MARK: Film

static float rrect(float2 p, float2 h, float r) { float2 q = abs(p) - h + r; return min(max(q.x, q.y), 0.0) + length(max(q, 0)) - r; }
constant float kPitch = .1357;                                // perforation spacing, in film widths

/// uv = (distance along the strip in film widths, 0...1 across). d.a = scroll, sharpness, dim, cup.
/// d.b = artwork frame index, artwork amount, developed-from index, developed amount.
/// d.c = picture length in film widths, clear amount (a blank window for text), alpha.
fragment float4 filmF(VO in [[stage_in]], constant U& u [[buffer(1)]], constant D& d [[buffer(2)]],
                      texture2d<float> art [[texture(0)]]) {
    constexpr sampler smp(filter::linear, mip_filter::linear, address::clamp_to_edge);
    float s = in.uv.x - d.a.x, t = in.uv.y, kFrame = d.c.x;
    float edge = min(t, 1 - t);
    // True holes.
    float2 hp = float2((fract(s / kPitch) - .5) * kPitch, edge - .098);
    float hole = rrect(hp, float2(.036, .041), .016);
    float aa = max(fwidth(hole), 1e-4);
    float alpha = saturate(.5 + hole / aa); if (alpha < .02) discard_fragment();

    float3 Vw = normalize(u.eye.xyz - in.wp), N = normalize(in.n);
    bool back = dot(N, Vw) < 0; if (back) N = -N;
    float3 T = normalize(dfdx(in.wp) * dfdy(in.uv.y) - dfdy(in.wp) * dfdx(in.uv.y));
    float3 W = normalize(cross(N, T));
    // The strip cups slightly across its width, and lips up around each hole.
    float3 n = normalize(N + W * (t - .5) * d.a.w * (back ? -1 : 1));
    float lip = smoothstep(.016, .0, hole);
    n = normalize(n + (T * sign(hp.x) * step(abs(hp.y), .04) + W * sign(hp.y) * (t < .5 ? 1.0 : -1.0)) * lip * .7);

    // Emulsion: dark coffee, thinner (more amber) in the margins, denser in the picture area.
    float idx = floor(s / kFrame), fx = (fract(s / kFrame) - .5) * kFrame;
    float win = rrect(float2(fx, t - .5), float2(kFrame * .5 - .022, .335), .018);
    float inWin = smoothstep(.004, -.004, win);
    float blur = 1 - d.a.y;
    float3 margin = float3(.052, .0235, .0085), dense = float3(.0100, .0050, .0034);
    // A latent image: soft, unreadable shapes unique to each frame.
    float2 q = float2(t * 3.2 + idx * 7.7, fx * 7 + idx * 3.1);
    float latent = smoothstep(.32, .75, fbm(q)) * .8 + .2 * smoothstep(.0, .24, fx + (fbm(float2(t * 6, idx)) - .5) * .25);
    float3 body = mix(margin, dense * (.55 + 2.1 * latent * latent), inWin * (1 - blur * .6));
    float dev = saturate((d.b.z + 1 - idx) * 1.0) * d.b.w * step(d.b.z - 1.5, idx);
    body = mix(body, u.tier.rgb * (.05 + .60 * latent) / (1 + 3.2 * max(0.0, dot(u.tier.rgb, float3(.33)) - .25)), inWin * saturate(dev) * .85);
    body = mix(body, float3(.0075, .0062, .0066) + float3(.030, .018, .008) * exp(-win * win * 900), inWin * d.c.y);

    // Light through the film (from behind) and off it (gloss).
    float2 pt = ptOf(in.pos, u);
    float bm = beamAt(pt, u) * u.lamp.w;
    float behind = .55 + .9 * saturate(dot(-N, normalize(float3(.5, .35, -.8)))) ;
    float3 c = body * (behind * (.55 + .8 * u.light.x) + bm * 9 * u.lamp.rgb);
    float scr = smoothstep(.80, .97, vnoise(float2(t * 190, s * .55))) * .16 + smoothstep(.985, 1.0, hash21(floor(float2(s * 60, t * 44)))) * .25;
    float3 f0 = mix(float3(.44, .285, .135), float3(.20, .135, .080), inWin) * (back ? 1.15 : 1.0);
    float3 gloss = env(reflect(-Vw, n), mix(.13, .34, inWin * .5 + scr), u) * .7 + env(reflect(-Vw, normalize(n + T * .10)), .3, u) * .3;
    float fr = pow(1 - saturate(dot(n, Vw)), 4);
    c += gloss * mix(f0, float3(1, .86, .66), fr * .75) * u.room.w * (1 + scr);
    // Metal-bright edges: the cut sides of the strip and the rims of the holes.
    float rimE = smoothstep(.014, .002, edge), rimH = smoothstep(.013, .003, hole) * d.a.y;
    float lit = .22 + 1.5 * dot(env(normalize(n + W * (t < .5 ? -.6 : .6) + float3(-.2, .3, .3)), .45, u), float3(.33));
    c += float3(1.0, .74, .42) * (rimE * .17 + rimH * .10) * lit;
    // Frame lines.
    c += float3(.35, .20, .085) * smoothstep(.006, .001, abs(win)) * .10 * d.a.y;
    // Tier light running through the holes.
    float along = exp(-pow((in.uv.x - u.wave.x) / u.wave.y, 2)) * u.wave.z;
    c += u.tier.rgb * along * (rimH * 3.2 + smoothstep(.06, .0, hole) * .7 + .12);

    c *= mix(float3(1), float3(.42), inWin * d.c.y);
    if (d.b.y > 0 && idx == d.b.x) {
        // The solved film, developed into this frame.
        float2 h = float2(kFrame * .5 - .022, .335), a = float2((t - .5) / (h.y * 2) + .5, fx / (h.x * 2) + .5);
        float ratio = float(art.get_width()) / float(art.get_height()), cell = h.y / h.x;
        a = ratio > cell ? float2((a.x - .5) * cell / ratio + .5, a.y) : float2(a.x, (a.y - .5) * ratio / cell + .32);
        float3 pic = art.sample(smp, a).rgb;
        float grain = fbm(float2(t * 26, fx * 60) + 4.0);
        float k = smoothstep(grain * .7, grain * .7 + .3, d.b.y);
        c = mix(c, pic * float3(1.0, .93, .82) * .95 + gloss * .05, inWin * k);
    }
    c = mix(float3(.006, .006, .008), c, fogOf(in.wp)) * d.a.z;
    return float4(finish(c, in.pos, u), alpha);
}

// MARK: Curtain

static float curtainPull(float t) {
    float x = saturate((t - .75) / 1.10);
    float e = mix(x * x * (3 - 2 * x), 1 - pow(1 - x, 3.0), x);           // heavy start, long ease out
    float after = max(t - 1.80, 0.0);
    return saturate(e) + .014 * exp(-5 * after) * sin(13 * after) * step(1.80, t);
}
struct Cloth { float3 p; float h; float o; };
static Cloth cloth(float a, float v, float side, constant U& u) {
    float asp = u.view.z, t = u.curtain.x;
    float o = curtainPull(t - .13 * pow(v, 1.3)), lead = curtainPull(t);
    float drift = .22 * sin(v * 2.6 + a * 7) + .10 * sin(v * 5 + a * 19 + 2);
    float ph = 2 * M_PI_F * (11 * a + .42 * sin(6.28 * 2.3 * a + 1.1 + side) + .24 * sin(6.28 * 5.1 * a + .4)) + drift * (1 - .4 * o);
    float amp = .72 + .28 * sin(ph * .37 + 2 + side * 1.7);
    float h = (sin(ph) + .24 * sin(2 * ph + .7)) * amp;
    float span = mix(1.15, .135, o), outer = 1.13;
    float gather = mix(a, pow(a, .82), o);
    float flare = .75 + .45 * v;
    float x = outer - gather * span + cos(ph) * .15 * span / 11 * flare * amp * (1 + o);
    // Leading edge swings back as the cloth is dragged, then hangs straight.
    float pull = (lead - o);
    x -= pull * .10 * a;
    x += .0035 * sin(u.eye.w * .7 + v * 3 + a * 5) * u.curtain.w;
    float z = 1.05 + h * mix(.034, .060, o) * flare;
    float y = mix(asp + .12, -asp * .905, v) + (v > .5 ? pull * .10 * (v - .5) : 0) + .012 * h * smoothstep(.9, 1.0, v);
    float k = (u.eye.z - 1.05) / u.eye.z;
    Cloth c; c.p = float3(side * x * k, y * k, z); c.h = h; c.o = o; return c;
}
struct CO { float4 pos [[position]]; float3 wp; float3 n; float2 uv; float h; float o; float side; };
vertex CO curtainV(uint id [[vertex_id]], const device V* v [[buffer(0)]], constant U& u [[buffer(1)]], constant D& d [[buffer(2)]]) {
    float2 q = float2(v[id].uv); float side = d.a.x;
    Cloth c = cloth(q.x, q.y, side, u), cu = cloth(q.x + .0012, q.y, side, u), cv = cloth(q.x, q.y + .01, side, u);
    float3 n = normalize(cross(cu.p - c.p, cv.p - c.p)); if (n.z < 0 && abs(n.z) > .02) n = -n;
    CO o; o.pos = u.vp * float4(c.p, 1); o.wp = c.p; o.n = n; o.uv = q; o.h = c.h; o.o = c.o; o.side = side; return o;
}
fragment float4 curtainF(CO in [[stage_in]], constant U& u [[buffer(1)]]) {
    float3 N = normalize(in.n), Vw = normalize(u.eye.xyz - in.wp); if (dot(N, Vw) < 0) N = -N;
    float v = in.uv.y, a = in.uv.x;
    const float3 dark = float3(.0028, .0006, .0011), mid = float3(.034, .0030, .0064), hi = float3(.120, .0150, .0230);
    float3 L = normalize(float3(-.74 * in.side, .34, .46));
    float nl = pow(saturate(dot(N, L) * .74 + .20), 1.5), nv = saturate(dot(N, Vw));
    float ao = smoothstep(-1.15, .75, in.h); ao = mix(ao * ao, ao, .35);
    // Nap: long vertical fibres with slow patches where the pile lies the other way.
    float nap = .80 + .40 * fbm(float2(a * 260, v * 9)) + .22 * (fbm(float2(a * 34, v * 3.2 + 4)) - .5);
    float sheen = pow(1 - nv, 2.2) * 1.15 + pow(saturate(dot(N, normalize(L + Vw))), 5) * .20;
    float room = mix(.42, 1.0, smoothstep(0.0, .28, v)) * mix(1.0, .62, smoothstep(.55, 1.0, v));
    float3 c = mix(dark, mid, nl * ao) + hi * (nl * nl * .62 + sheen * (.05 + .50 * nl)) * ao;
    c *= nap * room * (.9 + .5 * u.light.x);
    // Footlights: low amber from below, only on the lower cloth.
    float foot = pow(saturate((v - .52) / .48), 2.1) * saturate(dot(N, normalize(float3(0, -.72, .55))) * .9 + .32);
    c += float3(.40, .120, .036) * foot * ao * u.curtain.z * .26 * nap;
    // Weighted hem: a stitched fold.
    float hem = smoothstep(.948, .953, v);
    c *= 1 - .55 * exp(-pow((v - .950) / .0028, 2));
    c *= 1 + hem * .22;
    // The parting edge turns inward and catches a thread of light.
    float e = smoothstep(.985, 1.0, a);
    c = mix(c, c * .30 + hi * .07, e);
    c *= 1 - .45 * in.o * smoothstep(.5, 0.0, a);
    c *= u.curtain.y * (in.side < 0 ? .82 : 1.0);
    return float4(finish(c, in.pos, u), 1);
}

// MARK: Room, beam, dust, mattes

struct QO { float4 pos [[position]]; float2 uv; float4 k [[flat]]; };
vertex QO fullV(uint id [[vertex_id]]) {
    float2 p = float2(id == 1 ? 3 : -1, id == 2 ? 3 : -1); QO o; o.pos = float4(p, 1, 1); o.uv = p; o.k = 0; return o;
}
/// A dark theatre beyond the booth: a plaster arch, fluted piers and a lit floor line, all barely there.
fragment float4 roomF(QO in [[stage_in]], constant U& u [[buffer(1)]]) {
    float asp = u.view.z; float2 p = float2(in.uv.x, in.uv.y * asp);
    float3 c = float3(.0022, .0023, .0031);
    c += float3(.012, .0085, .0068) * exp(-dot(pow((p - float2(-.55, .85)) / float2(1.3, .9), 2), float2(1))) * u.light.x;
    c += float3(.0040, .0046, .0070) * exp(-dot(pow((p - float2(.5, -1.1)) / float2(1.4, .8), 2), float2(1)));
    float2 ctr = float2(.05, .30); float R = .98;
    float2 q = p - ctr; float arch = q.y > 0 ? length(q) - R : abs(q.x) - R;
    float2 nrm = q.y > 0 ? normalize(q + 1e-4) : float2(sign(q.x), 0);
    float relief = 0;
    for (int i = 0; i < 4; i++) { float at = -.02 + .075 * i, x = (arch - at) / .020; relief += x * exp(-x * x) * (1 - .15 * i); }
    float lit = dot(nrm, normalize(float2(-.6, .75)));
    float fall = exp(-pow((p.y - .75) / 1.0, 2)) * exp(-pow((p.x + .45) / 1.0, 2));
    c += float3(.050, .037, .026) * max(relief * lit, 0.0) * fall * u.light.x * .55;
    c *= mix(.45, 1.0, smoothstep(-.06, .10, -arch)) * .4 + .6;
    float m = fbm(p * 3.1); c *= .75 + .5 * m;
    // Missed: burgundy creeps in from the frame's edges.
    float2 ed = 1 - abs(float2(in.uv.x, in.uv.y)); float cr = min(ed.x, ed.y * asp) + (fbm(p * 4 + 2) - .5) * .35;
    c += float3(.030, .0050, .0110) * smoothstep(.55, -.08, cr) * u.room.y;
    c += u.tier.rgb * u.tier.w * .012 * exp(-dot(p * p, float2(.9)));
    return float4(finish(c, in.pos, u), 1);
}
/// Floor and footlight glow below the closed curtain.
fragment float4 floorF(QO in [[stage_in]], constant U& u [[buffer(1)]]) {
    float2 pt = ptOf(in.pos, u); float y = pt.y / u.view.y;
    float a = smoothstep(.945, .955, y) * u.curtain.y * (1 - saturate((u.curtain.x - 1.0) / .9));
    float x = pt.x / u.view.x * 2 - 1;
    float3 c = float3(.150, .056, .017) * exp(-pow((y - .953) / .010, 2)) * (1 - .55 * x * x) * u.curtain.z;
    c += float3(.0085, .0040, .0022) * u.curtain.z * (1 - .5 * x * x);
    return float4(finish(c, in.pos, u), a);
}
vertex QO beamV(uint id [[vertex_id]], constant U& u [[buffer(1)]]) {
    float2 c = float2(id & 1, id >> 1), a = u.beam.xy, b = u.beam.zw, dir = normalize(b - a), nrm = float2(-dir.y, dir.x);
    float w = mix(u.beamB.x, u.beamB.y, c.x) * 2.2;
    float2 pt = mix(a, b, c.x) + nrm * (c.y * 2 - 1) * w;
    QO o; o.pos = float4(pt.x / u.view.x * 2 - 1, 1 - pt.y / u.view.y * 2, .5, 1); o.uv = c; o.k = 0; return o;
}
fragment float4 beamF(QO in [[stage_in]], constant U& u [[buffer(1)]]) {
    float2 pt = ptOf(in.pos, u); float b = beamAt(pt, u);
    float haze = .55 + .9 * fbm(pt * .011 + float2(-u.eye.w * .045, u.eye.w * .016));
    float2 a = u.beam.xy, ab = u.beam.zw - a; float t = dot(pt - a, ab) / dot(ab, ab);
    float near = exp(-t * 7) * .9;
    float3 c = u.lamp.rgb * float3(1.0, .90, 1.10) * b * haze * (.105 + near * .30);
    c += (hash21(in.pos.xy) - .5) * .004 * b;
    return float4(max(c, 0), 0);
}
/// The lens's own bloom, kept local.
struct GO { float4 pos [[position]]; float2 uv; };
vertex GO glowV(uint id [[vertex_id]], constant U& u [[buffer(1)]], constant D& d [[buffer(2)]]) {
    float2 c = float2(id & 1, id >> 1) * 2 - 1; float2 pt = d.b.xy + c * d.b.z;
    GO o; o.pos = float4(pt.x / u.view.x * 2 - 1, 1 - pt.y / u.view.y * 2, .4, 1); o.uv = c; return o;
}
fragment float4 glowF(GO in [[stage_in]], constant D& d [[buffer(2)]]) {
    float r = length(in.uv); float g = pow(saturate(1 - r), 3.2) * .34 + exp(-r * r * 90) * .22;
    return float4(d.a.rgb * d.a.w * g, 0);
}

struct PO { float4 pos [[position]]; float2 uv; float a; float soft; float3 c; };
/// 40 distant, 24 middle and 6 foreground motes. Stateless: position, drift and fade come only from
/// the mote's number and the time, so any moment can be frozen and drawn again.
vertex PO dustV(uint id [[vertex_id]], uint i [[instance_id]], constant U& u [[buffer(1)]]) {
    float2 q = float2(id & 1, id >> 1) * 2 - 1; float n = float(i);
    int depth = i % 70 < 40 ? 0 : (i % 70 < 64 ? 1 : 2);
    float r1 = hash11(n * 1.7 + 3), r2 = hash11(n * 2.9 + 11), r3 = hash11(n * 5.3 + 23), r4 = hash11(n * 7.1 + 31);
    float life = mix(11.0, 24.0, r1), tm = u.eye.w * u.quietB.w, age = tm / life + r2, cyc = floor(age), f = age - cyc;
    float h1 = hash21(float2(n, cyc)), h2 = hash21(float2(cyc + 5, n)), h3 = hash21(float2(n + 9, cyc * 3));
    float2 size = depth == 0 ? float2(.5, 1.5) : (depth == 1 ? float2(1.0, 2.5) : float2(2.0, 5.0));
    float2 speed = depth == 0 ? float2(.5, 2) : (depth == 1 ? float2(1, 4) : float2(2, 6));
    float dir = h3 * 6.2832, sp = mix(speed.x, speed.y, r3), t = f * life;
    float2 pt = float2(h1, h2) * float2(u.view.x + 40, u.view.y * .96) - 20;
    pt += float2(cos(dir), sin(dir)) * sp * t;
    pt += float2(sin(t * mix(.10, .23, r4) + n) + .5 * sin(t * .37 + n * 2), cos(t * mix(.08, .19, r1) + n * 1.3) + .5 * cos(t * .31 + n)) * sp * 2.4;
    float fade = smoothstep(0.0, .22, f) * smoothstep(1.0, .72, f);
    float lit = beamAt(pt, u);
    float twinkle = .8 + .2 * sin(t * mix(.5, 1.1, r2) + n * 4);
    float a = (.050 + (depth == 2 ? .035 : 0.0) + lit * (depth == 1 ? 1.25 : .85) + u.tier.w * .30 * exp(-pow((pt.y / u.view.y - .42) / .26, 2))) * fade * twinkle;
    for (int k = 0; k < 2; k++) {
        float4 z = k == 0 ? u.quiet0 : u.quiet1; float am = k == 0 ? u.quietB.x : u.quietB.y;
        float2 o = max(max(z.xy - pt, pt - z.xy - z.zw), 0); a *= 1 - am * (1 - smoothstep(0.0, 34.0, length(o)));
    }
    float rad = mix(size.x, size.y, r4) * (depth == 1 ? 1.25 : 1.6);
    float2 at = pt + q * max(rad, .75);
    PO o; o.pos = float4(at.x / u.view.x * 2 - 1, 1 - at.y / u.view.y * 2, depth == 0 ? .92 : (depth == 1 ? .6 : .1), 1);
    o.uv = q; o.soft = depth == 1 ? 2.2 : (depth == 0 ? 1.4 : .9); o.a = a * u.quietB.z * (depth == 2 ? .40 : 1.0);
    o.c = mix(float3(1, .84, .60), u.tier.rgb * 1.5 + .1, saturate(u.tier.w * .8));
    return o;
}
fragment float4 dustF(PO in [[stage_in]]) {
    float r = length(in.uv); float g = pow(saturate(1 - r), in.soft) ; return float4(in.c * in.a * g, 0);
}
/// A soft dark matte behind text. d.b = rect in points, d.a.w = amount, d.a.x = feather.
vertex GO matteV(uint id [[vertex_id]], constant U& u [[buffer(1)]], constant D& d [[buffer(2)]]) {
    float2 c = float2(id & 1, id >> 1); float f = d.a.x; float2 pt = d.b.xy - f + c * (d.b.zw + 2 * f);
    GO o; o.pos = float4(pt.x / u.view.x * 2 - 1, 1 - pt.y / u.view.y * 2, .3, 1); o.uv = pt; return o;
}
fragment float4 matteF(GO in [[stage_in]], constant D& d [[buffer(2)]]) {
    float2 o = max(max(d.b.xy - in.uv, in.uv - d.b.xy - d.b.zw), 0);
    float k = 1 - smoothstep(0.0, d.a.x, length(o)); k = k * k * (3 - 2 * k);
    return float4(float3(.0021, .0022, .0030), k * d.a.w);
}
"""#
}
