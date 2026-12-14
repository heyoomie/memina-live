#include <metal_stdlib>
using namespace metal;

// Independent procedural reconstruction of the radial particle reference
// No video frames, image textures or sampled animation are used by this renderer
namespace meminaParticle {
// Matches the five SIMD4 vectors in MeminaOrbEmission
struct Palette {
    float4 particle;
    float4 secondary;
    float4 halo;
    float4 core;
    float4 exposure;
};
constant float2 corners[6] = {{-1,-1},{1,-1},{-1,1},{-1,1},{1,-1},{1,1}};
static float random(uint value) {
    value ^= value >> 16; value *= 0x7feb352d;
    value ^= value >> 15; value *= 0x846ca68b;
    value ^= value >> 16;
    return float(value & 0xffffff) / 16777216.0;
}
struct Vertex {
    float4 position [[position]];
    float2 local;
    float brightness;
    float depth;
    float2 fieldPosition;
};
}

vertex meminaParticle::Vertex meminaParticleVertex(uint vertexID [[vertex_id]], uint particle [[instance_id]],
                                                   constant float4 &params [[buffer(0)]]) {
    using namespace meminaParticle;
    float a = random(particle * 11 + 1), b = random(particle * 11 + 2);
    float c = random(particle * 11 + 3), d = random(particle * 11 + 4);
    float e = random(particle * 11 + 5), f = random(particle * 11 + 6);
    float time = params.x;
    bool nucleus = particle >= 2700;
    bool rim = particle < 1100;
    bool foreground = particle >= 2150 && !nucleus;
    float z = 2.0 * a - 1.0;
    float angle = b * 6.2831853;
    float xy = sqrt(max(0.0, 1.0 - z*z));
    float3 direction = float3(xy*cos(angle), xy*sin(angle), z);
    float rotation = time * 0.12;
    direction.xz = float2(direction.x*cos(rotation) + direction.z*sin(rotation),
                         direction.z*cos(rotation) - direction.x*sin(rotation));
    // The reference has both inward and outward foreground motion
    // Uses the observed direction mix, not recovered source trajectories
    float travel = random(particle * 11 + 7) < 0.38 ? -1.0 : 1.0;
    float phase = fract(c + travel * time * (0.22 + d * 0.28));
    float radius = nucleus ? (0.02 + 0.27 * pow(phase, 0.75)) :
                            (0.16 + 0.64 * (1.0 - pow(1.0-phase, 2.0)));
    float2 p = direction.xy * radius;
    float swirl = 0.025 * sin(phase * 8.0 + time * 0.7 + b * 12.0);
    p += float2(-direction.y, direction.x) * swirl * (1.0-phase);
    if (nucleus) {
        p += float2(0.018*sin(time*1.7), -0.025 + 0.022*cos(time*1.2));
    }
    if (rim) {
        float rimAngle = angle + time * 0.018;
        float rimRadius = 0.735 + 0.045*sin(phase*6.2831853 + a*4.0);
        p = float2(cos(rimAngle),sin(rimAngle))*rimRadius;
    }
    float brightness = nucleus ? (0.75 + e * 1.1) : (0.45 + 1.5 * e * e);
    if (!foreground && !nucleus && !rim) { brightness *= 0.12; }
    if (foreground) {
        float cluster = 0.10 + 0.90*pow(0.5+0.5*cos(angle*2.4 + 0.6*sin(time*0.4)), 3.0);
        float highlight = e > 0.64 ? 5.2 : 0.14;
        brightness *= cluster * highlight;
    }
    brightness *= pow(max(0.0,sin(phase*3.1415926)), 0.32);
    // Ease particles completely out before their wrapped trajectory restarts.
    // The previous fractional-power envelope had a sharp brightness derivative.
    brightness *= smoothstep(0.0, 0.10, phase) * smoothstep(0.0, 0.10, 1.0-phase);
    float width = nucleus ? (0.006 + f*0.006) : (0.007 + pow(f,4.0)*0.03);
    float streak = nucleus ? width*(1.8+d*1.6) : (0.018 + f*f*0.065);
    if (rim) { width = 0.006 + f*0.009; streak = 0.015 + d*0.022; brightness *= 0.28; }
    float front = 0.65 + 0.65*(direction.z+1.0)*0.5;
    width *= front; streak *= front;
    float defocus = 1.0 + pow(direction.z - 0.45, 2.0) * (foreground ? 0.25 : 0.8);
    width *= defocus; streak *= sqrt(defocus);
    brightness /= defocus;
    float2 radial = normalize(p + float2(0.0001,0.0001));
    float2 tangent = float2(-radial.y,radial.x);
    float2 uv = corners[vertexID];
    float2 position = p + radial*uv.x*streak + tangent*uv.y*width;
    Vertex out;
    out.position = float4(position, 0, 1);
    out.local = uv;
    out.brightness = brightness;
    out.depth = direction.z;
    out.fieldPosition = position;
    return out;
}

fragment half4 meminaParticleFragment(meminaParticle::Vertex in [[stage_in]],
                                      constant meminaParticle::Palette &palette [[buffer(1)]]) {
    float r2 = dot(in.local,in.local);
    float sharp = exp(-r2 * 5.5);
    float bloom = exp(-r2 * 2.1) * 0.22;
    float energy = (sharp + bloom) * in.brightness;
    energy *= 1.0 - smoothstep(0.745, 0.825, length(in.fieldPosition));
    float blend = smoothstep(-0.6, 0.6, in.fieldPosition.x*0.85 + in.fieldPosition.y*0.4 + in.depth*0.16);
    float3 color = mix(palette.particle.rgb, palette.secondary.rgb, blend);
    return half4(half3(color*energy), half(energy));
}

vertex meminaParticle::Vertex meminaGlowVertex(uint id [[vertex_id]]) {
    meminaParticle::Vertex out;
    out.position = float4(meminaParticle::corners[id],0,1);
    out.local = meminaParticle::corners[id];
    out.brightness=1; out.depth=0; out.fieldPosition=out.local;
    return out;
}

fragment half4 meminaGlowFragment(meminaParticle::Vertex in [[stage_in]],
                                  constant float4 &params [[buffer(0)]],
                                  constant meminaParticle::Palette &palette [[buffer(1)]]) {
    float r = length(in.local);
    float breathing = 0.95 + 0.05*sin(params.x*1.4);
    float halo = exp(-r*r*1.7)*0.20*breathing;
    float core = exp(-r*r*32.0)*0.22;
    float edge = 1.0-smoothstep(0.85,1.0,r);
    float3 rgb = (palette.halo.rgb*halo + palette.core.rgb*core)*edge;
    return half4(half3(rgb),half((halo+core)*edge));
}

fragment half4 meminaCompositeFragment(meminaParticle::Vertex in [[stage_in]],
                                      texture2d<float> field [[texture(0)]],
                                      texture2d<float> focus [[texture(1)]],
                                      texture2d<float> bloom [[texture(2)]],
                                      constant meminaParticle::Palette &palette [[buffer(1)]]) {
    constexpr sampler linearSample(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 uv = float2(in.local.x*0.5+0.5, 0.5-in.local.y*0.5);
    float3 sharp = field.sample(linearSample,uv).rgb;
    float3 soft = focus.sample(linearSample,uv).rgb;
    float3 halo = bloom.sample(linearSample,uv).rgb;
    float3 energy = sharp*0.80 + soft*0.45 + halo*0.40;
    // Match the reference's bright granular transition and quieter rim
    float radius = length(in.local);
    float coreShoulder = 0.50 * exp(-pow((radius - 0.24) / 0.10, 2.0));
    float rimAttenuation = 0.20 * exp(-pow((radius - 0.74) / 0.09, 2.0));
    energy *= 1.0 + coreShoulder - rimAttenuation;
    // Keep colored midtones while emissive highlights approach white
    float3 rgb = 1.0-exp(-energy*palette.exposure.rgb);
    return half4(half3(rgb), half(max(rgb.r,max(rgb.g,rgb.b))));
}
