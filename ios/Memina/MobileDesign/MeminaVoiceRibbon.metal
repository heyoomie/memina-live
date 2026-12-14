#include <metal_stdlib>
using namespace metal;

struct SilkUniforms {
    float4 viewport; // pixels, seconds, form (0 card, 1 voice)
    float4 signal;
    float4 color0; float4 color1; float4 color2;
    float4 anchor0; float4 anchor1; float4 anchor2;
};
struct SilkSheet {
    float4 placement; float4 wave; float4 phase;
    float4 fold; float4 fan; float4 envelope;
};
struct SilkVertex { float4 position [[position]]; float2 uv; float across; float sheet; };

// Exact reps.trading sheet construction, normalized from its 1200 x 630 canvas.
// Only a tiny bounded phase sway is added: the personal composition never rerolls.
static float2 cardPoint(float t, float i, constant SilkSheet &s, float time) {
    float drift = sin(time * 0.17) * 0.025;
    float along = (t - 0.5) * 2304.75;
    float env = 0.85 + 0.45 * sin(t * M_PI_F * s.fan.w + s.envelope.x + drift);
    float wave = s.wave.x * sin(t * M_PI_F * s.wave.z + s.phase.x + drift)
               + s.wave.y * sin(t * M_PI_F * s.wave.w + s.phase.y + drift);
    float fold = s.fold.x * sin(t * s.fold.z + s.phase.z + i * s.fan.y + drift)
               + s.fold.y * sin(t * s.fold.w + s.phase.w + i * s.fan.z + drift);
    float offset = (i - (s.placement.w - 1) * 0.5) * s.fan.x;
    float2 direction = float2(cos(s.placement.x), sin(s.placement.x));
    float2 perpendicular = float2(-direction.y, direction.x);
    return (s.placement.yz + direction * along + perpendicular * (wave + offset * env + fold)) / float2(1200,630);
}

static float2 voicePoint(float x, float i, uint sheet, constant SilkSheet &s,
                         constant SilkUniforms &p) {
    float energy = p.signal.x;
    float strand = (i / (s.placement.w - 1) - 0.5) * 2;
    float phase = s.phase.x * 0.18 + float(sheet) * 0.48;
    // Fixed horizontal nodes; only vertical amplitude changes with voice and time.
    float breath = sin(p.viewport.z * 1.5 + float(sheet)) * 0.0025;
    float pulse = sin(p.viewport.z * 8.2 + phase);
    float contour = sin(x * 9.0 + phase) * 0.72
                  + sin(x * 17.0 + s.phase.y) * 0.28;
    float center = contour * (breath + energy * (0.17 + pulse * 0.075));
    float fan = strand * (0.65 + 0.35 * sin(x * 7.0 + phase)) * (0.014 + energy * 0.105);
    float fold = sin(x * 12.2 + i * s.fan.y + s.phase.z) * (0.003 + energy * 0.032);
    return float2(x, 0.5 + center + fan + fold);
}

vertex SilkVertex meminaSilkVertex(uint id [[vertex_id]], uint sheet [[instance_id]],
                                    constant SilkUniforms &p [[buffer(0)]],
                                    constant SilkSheet *sheets [[buffer(1)]]) {
    constexpr uint segments = 192;
    uint strand = id / (segments * 6);
    uint segment = (id / 6) % segments;
    uint corner = id % 6;
    const float2 corners[] = {float2(0,-1),float2(1,-1),float2(0,1),float2(1,-1),float2(1,1),float2(0,1)};
    float2 local = corners[corner];
    constant SilkSheet &s = sheets[sheet];
    if (float(strand) >= s.placement.w) { SilkVertex out; out.position = float4(3,3,0,1); out.uv = 0; out.across = 0; out.sheet = 0; return out; }
    float t = (float(segment) + local.x) / segments;
    float2 point, ahead;
    if (p.viewport.w != 1) {
        point = cardPoint(t, strand, s, p.viewport.z);
        ahead = cardPoint(t + 0.0005, strand, s, p.viewport.z);
    } else {
        float x = t * 1.08 - 0.04;
        point = voicePoint(x, strand, sheet, s, p);
        ahead = voicePoint(x + 0.0005, strand, sheet, s, p);
    }
    float2 direction = normalize((ahead - point) * p.viewport.xy);
    // A fine, constant stroke; no lighting model, occluding surface or glints.
    float radius = p.viewport.w != 1 ? 0.70 : 1.12;
    float2 offset = float2(-direction.y, direction.x) * local.y * radius / p.viewport.xy;
    SilkVertex out;
    out.position = float4((point.x + offset.x) * 2 - 1, 1 - (point.y + offset.y) * 2, 0, 1);
    out.uv = point; out.across = local.y; out.sheet = float(sheet);
    return out;
}

fragment float4 meminaSilkFragment(SilkVertex in [[stage_in]], constant SilkUniforms &p [[buffer(0)]]) {
    float coverage = 1 - smoothstep(0.2, 1.0, abs(in.across));
    float3 color = mix(p.color0.rgb, p.color1.rgb, in.sheet * 0.75);
    if (p.viewport.w > 1.5) color = mix(float3(0.16,0.22,0.08), float3(0.28,0.33,0.16), in.sheet);
    float alpha = coverage * (p.viewport.w != 1 ? 0.34 : 0.40);
    return float4(color * alpha, alpha);
}

vertex SilkVertex meminaSilkBackgroundVertex(uint id [[vertex_id]]) {
    float2 uv = float2((id << 1) & 2, id & 2);
    SilkVertex out;
    out.position = float4(uv.x * 2 - 1, 1 - uv.y * 2, 0, 1);
    out.uv = uv; out.across = 0; out.sheet = 0;
    return out;
}

fragment float4 meminaSilkBackgroundFragment(SilkVertex in [[stage_in]], constant SilkUniforms &p [[buffer(0)]]) {
    float2 uv = in.uv;
    float2 warp = float2(sin(uv.y * 4.2 + p.anchor1.y * 4), cos(uv.x * 3.7 + p.anchor0.x * 5)) * 0.06;
    float2 a = uv + warp - p.anchor0.xy;
    float2 b = uv + warp - p.anchor1.xy;
    float2 c = uv + warp - p.anchor2.xy;
    float w0 = exp(-dot(a * float2(1,1.1), a * float2(1,1.1)) * 4.2);
    float w1 = exp(-dot(b,b) * 5.2);
    float w2 = exp(-dot(c,c) * 8.0);
    float3 pigment = (p.color0.rgb * w0 + p.color1.rgb * w1 + p.color2.rgb * w2) / max(0.001, w0+w1+w2);
    if (p.viewport.w > 1.5) {
        // Changelog's pearl, Citron and pale lime, without the former grey veil.
        float light = 0.48 + max(w0, w1) * 0.52;
        return float4(mix(float3(0.082,0.086,0.075), pigment, light), 1);
    }
    float light = 0.11 + w0 * 0.31 + w1 * 0.18;
    float3 base = mix(float3(0.055,0.064,0.060), pigment, light);
    return float4(base, 1);
}
