#include <metal_stdlib>
using namespace metal;

// Procedural geometry, not a movie: folded Memina glass enclosed by a thin skin.
// Both passes share a clock and camera so the transmitted image remains attached.
struct AmberUniforms {
    float4 motion; // seconds, voice energy, transient, reduced motion
    float4 view;   // yaw, pitch, aspect, transparent background
    float4 deep;
    float4 mid;
    float4 light;
    float4 absorption;
};

struct AmberVertex {
    float4 position [[position]];
    float3 world;
    float3 normal;
    float2 uv;
    float petal;
    float thickness;
};

static float3 amberRotate(float3 p, float3 a) {
    float3 s = sin(a), c = cos(a);
    p.yz = float2(c.x * p.y - s.x * p.z, s.x * p.y + c.x * p.z);
    p.xz = float2(c.y * p.x + s.y * p.z, -s.y * p.x + c.y * p.z);
    p.xy = float2(c.z * p.x - s.z * p.y, s.z * p.x + c.z * p.y);
    return p;
}

static float amberContour(float a, float t) {
    return 0.86 + 0.028 * sin(a * 3.0 + t * 0.61)
                + 0.013 * sin(a * 5.0 - t * 0.44)
                + 0.006 * cos(a * 7.0 + t * 0.32);
}

static float amberAttachment(uint id, constant AmberUniforms &u) {
    float f = float(id);
    float t = u.motion.x;
    float voice = u.motion.y*(1.0-u.motion.w);
    // Every fold can grow into the skin and recede, with staggered smooth handoffs.
    float wave = 0.5+0.5*sin(t*(0.59+0.035*sin(f*1.7))+f*2.399963+1.8);
    // Speech recruits different folds, rather than swelling the whole orb uniformly.
    float receptive = 0.5+0.5*sin(f*2.399963-t*0.71);
    return smoothstep(0.70,0.94,wave+voice*0.18*receptive);
}

static float3 amberPetal(float2 uv, uint id, constant AmberUniforms &u) {
    // Angle, reach, breadth and depth were authored against the reference silhouette.
    constexpr float4 folds[17] = {
        {-0.35,0.56,0.205,0.21}, {-0.84,0.43,0.15,-0.48},
        {-1.38,0.58,0.115,0.12}, {-1.88,0.33,0.075,0.62},
        {-2.16,0.44,0.075,-0.29}, {-2.65,0.29,0.078,0.34},
        {-2.88,0.51,0.195,-0.32}, {3.07,0.49,0.070,0.20},
        {0.38,0.43,0.175,-0.30}, {0.66,0.53,0.11,0.35},
        {0.94,0.45,0.076,-0.49}, {1.30,0.46,0.088,0.11},
        {1.64,0.32,0.070,0.62}, {2.06,0.40,0.142,-0.22},
        {2.46,0.53,0.155,0.43}, {2.96,0.35,0.066,-0.55},
        {3.65,0.35,0.103,0.16}
    };
    float t = u.motion.x, f = float(id);
    float attachment = amberAttachment(id,u);
    float voice = u.motion.y*(1.0-u.motion.w);
    float accent = u.motion.z*(1.0-u.motion.w);
    float4 shape = folds[min(id,16u)];
    float along = 0.5 - 0.5 * cos(uv.x * M_PI_F);
    float theta = uv.y;
    float angle = shape.x + 0.16 * sin(t * 0.56 + f * 0.72);
    float reach = shape.y * (1.0 + 0.13 * sin(t * 0.79 + f * 1.47) + voice * 0.22);
    float breadth = shape.z*(1.0+voice*0.12+accent*0.10);
    float tilt = shape.w;
    float roll = 0.3 * sin(f * 1.31) + along * (1.8 + 0.5 * sin(f))
               + 0.34 * sin(t * 0.75 + f * 0.83);
    float tube = (0.10+0.12*(0.5+0.5*sin(f*1.8))) * sin(M_PI_F*uv.x)
               + 0.25*pow(along,12.0)*smoothstep(0.96,1.0,attachment);
    tube *= 1.0+voice*0.80+accent*0.32;
    float span = mix(sin(M_PI_F*uv.x),tube,attachment*smoothstep(0.55,1.0,along));
    float thickness = 0.057 * span;
    float lateral = breadth * span * cos(theta);
    float3 p = float3(along * reach, lateral, thickness * sin(theta));
    // Curved centre lines and a folded cross section replace radial flat blades.
    float crease = lateral * lateral / max(0.02, breadth) * sin(along * 5.3 + f) * 0.65;
    p.z += crease;
    p.yz = float2(cos(roll) * p.y - sin(roll) * p.z,
                 sin(roll) * p.y + cos(roll) * p.z);
    p.z += sin(along * M_PI_F) * (0.10 * sin(f * 1.3) + 0.035 * sin(t + f) + voice*0.085*sin(t*1.4+f*1.9));
    p.y += sin(along * M_PI_F) * along * 0.095 * sin(t * 0.53 + f * 1.73);
    p.x -= sin(along * M_PI_F) * sin(along * M_PI_F) * 0.045;
    p.y += attachment*0.03 * sin(along * 8.0 + t * 0.6) * sin(along * M_PI_F);
    p = amberRotate(p, float3(0, tilt, angle));
    float3 root = float3(0.055 * sin(f * 3.4), 0.045 * cos(f * 1.7), 0.06 * sin(f * 2.1));
    p += root * (1.0 - along) + float3(0.032, -0.032, 0);
    p = amberRotate(p, float3(0.12 * sin(t * 0.39) + u.view.y,
                              0.18 * sin(t * 0.46) + u.view.x,
                              -0.28 * t + 0.05 * sin(t * 0.73)));
    if (attachment > 0.001) {
        float merge = attachment*smoothstep(0.70,1.0,along);
        // The contact slides along the skin on speech while staying joined to it.
        float shellAngle = atan2(p.y, p.x)
            + (voice*0.16*sin(f*1.91+t*1.2)+accent*0.07*cos(f*2.3))*smoothstep(0.45,1.0,along);
        float radius = amberContour(shellAngle,t);
        float2 direction = float2(cos(shellAngle),sin(shellAngle));
        float3 endpoint = float3(direction * (radius - 0.018 + 0.018 * sin(theta)),
                                 0.025 * sin(theta));
        p = mix(p, endpoint, merge);
        // Bend the actual bridge after attachment, so anchoring cannot erase its
        // voice response. Both ends stay continuous; each strand has its own phase.
        float strand = attachment*smoothstep(0.32,0.70,along)*sin(M_PI_F*along);
        float ripple = along*7.0-t*2.3+f*2.399963;
        float2 tangent = float2(-direction.y,direction.x);
        p.xy += tangent*strand*(voice*0.18*sin(ripple)+accent*0.09*cos(ripple*0.7));
        p.z += strand*(voice*0.13*cos(ripple)+accent*0.07*sin(f*1.7));
    }
    return p;
}

vertex AmberVertex amberPetalVertex(const device float2 *coordinates [[buffer(0)]],
                                    constant AmberUniforms &u [[buffer(1)]],
                                    uint vid [[vertex_id]], uint instance [[instance_id]]) {
    float2 uv = coordinates[vid];
    float3 p = amberPetal(uv, instance, u);
    float3 a = amberPetal(float2(clamp(uv.x + 0.001, 0.0001, 0.9999), uv.y), instance, u)
             - amberPetal(float2(clamp(uv.x - 0.001, 0.0001, 0.9999), uv.y), instance, u);
    float3 b = amberPetal(uv + float2(0, 0.002), instance, u)
             - amberPetal(uv - float2(0, 0.002), instance, u);
    AmberVertex out;
    out.world = p;
    out.normal = normalize(cross(a, b) + float3(0, 0, 0.000001));
    float attachment = amberAttachment(instance,u);
    if (attachment > 0.001) {
        float r = length(p.xy)/amberContour(atan2(p.y,p.x),u.motion.x);
        float3 skinNormal = normalize(float3(p.xy,sqrt(max(0.001,1.0-r*r))));
        if(dot(out.normal,skinNormal)<0) skinNormal = -skinNormal;
        out.normal = normalize(mix(out.normal,skinNormal,attachment*smoothstep(0.80,1.0,uv.x)));
    }
    // A very long lens keeps the quiet portrait composition of the reference.
    float projection = 1.0 / (1.0 - p.z * 0.16);
    out.position = float4(p.x * projection / max(1.0, u.view.z),
                         p.y * projection * min(1.0, u.view.z), 0.5 - p.z * 0.32, 1);
    out.uv = uv;
    out.petal = float(instance);
    out.thickness = mix(0.114*max(0.03,sin(uv.x*M_PI_F)),0.065,attachment*pow(uv.x,3.0));
    return out;
}

struct AmberLayers {
    half4 accumulated [[color(0)]];
    half4 transmission [[color(1)]];
};

// A small studio environment with deliberately dark gaps between the luminous panels.
// It is reflected through the curved normals, never painted directly in screen space.
static float3 amberEnvironment(float3 r, constant AmberUniforms &u) {
    float icePanel = pow(max(0.0,dot(r,normalize(float3(-0.38,0.64,0.68)))),5.0);
    float iceEdge = pow(max(0.0,dot(r,normalize(float3(-0.61,0.22,0.77)))),42.0);
    float bluePanel = pow(max(0.0,dot(r,normalize(float3(0.81,-0.28,0.48)))),9.0);
    float floorLine = pow(max(0.0,dot(r,normalize(float3(-0.18,-0.84,0.52)))),75.0);
    return u.light.rgb*2.2*icePanel + u.light.rgb*3.4*iceEdge
         + u.mid.rgb*6.0*bluePanel + u.light.rgb*0.7*floorLine;
}

static float3 amberIllumination(AmberVertex in, constant AmberUniforms &u) {
    float3 delta = in.world-float3(0.035,-0.015,-0.08);
    // Illumination follows depth and the normal of each folded interface.
    float hot = exp(-length(delta)*5.2);
    float top = smoothstep(0.05,0.38,in.world.y-in.world.x*0.5);
    float3 key = normalize(float3(-0.4,0.7,1));
    float shading = 0.28 + 0.72*pow(abs(dot(normalize(in.normal),key)),0.7);
    float3 body = u.deep.rgb*16.0*(0.28+hot*1.2);
    body = mix(body,u.light.rgb*3.0,top);
    body += (u.mid.rgb*10.0+u.light.rgb*0.65)*hot;
    return body*shading*(1.0+u.motion.y*0.68+u.motion.z*0.26);
}

fragment AmberLayers amberPetalFragment(AmberVertex in [[stage_in]], constant AmberUniforms &u [[buffer(0)]]) {
    float3 n = normalize(in.normal);
    float3 eye = normalize(float3(0,0,4)-in.world);
    float facing = abs(dot(n,eye));
    float path = in.thickness/max(0.15,facing);
    float3 transmitted = exp(-u.absorption.rgb*path);
    float opacity = clamp(1.0-exp(-path*2.4),0.025,0.76);
    // Back surfaces carry attenuated light, without duplicating their reflection.
    float3 color = amberIllumination(in,u)*mix(float3(1),transmitted,0.72);
    float weight = exp(clamp(in.world.z*5.0,-3.0,3.0));
    float alphaWeight = opacity*weight;
    return {half4(half3(color*alphaWeight),half(alphaWeight)),half4(half(opacity))};
}

fragment half4 amberReflectionFragment(AmberVertex in [[stage_in]], constant AmberUniforms &u [[buffer(0)]]) {
    float3 eye = normalize(float3(0,0,4)-in.world);
    float3 n = normalize(in.normal);
    if(dot(n,eye)<0) n = -n;
    float facing = max(0.0,dot(n,eye));
    float fresnel = 0.035+0.965*pow(1.0-facing,3.0);
    float3 reflected = reflect(-eye,n);
    float3 environment = amberEnvironment(reflected,u);
    float path = in.thickness/max(0.14,facing);
    float absorption = 1.0-exp(-path*2.0);
    float edge = pow(1.0-facing,6.0);
    float3 radiance = environment*(0.008+fresnel*0.85);
    // The dark reflection band is an occluding front interface, not dark pigment.
    float iceLight = smoothstep(0.08,0.30,in.world.y-in.world.x*0.35);
    float darkBand = exp(-pow((reflected.y+0.38)/0.40,2.0))*(1.0-iceLight*0.93);
    float blocking = saturate(fresnel + absorption*2.35);
    radiance += amberIllumination(in,u)*absorption*(0.32+iceLight*0.45)*(1.0-darkBand*0.85);
    radiance += u.light.rgb*0.5*edge*0.3;
    return half4(half3(radiance),half(blocking));
}

struct AmberQuad {
    float4 position [[position]];
    float2 uv;
};
vertex AmberQuad amberCompositeVertex(uint id [[vertex_id]], constant AmberUniforms &u [[buffer(0)]]) {
    float2 p = float2((id << 1) & 2, id & 2);
    return {float4(p*2-1,0,1),float2(p.x,1-p.y)};
}

static float3 amberResolve(texture2d<half> layers, texture2d<half> transmission, texture2d<half> reflection, float2 uv) {
    constexpr sampler s(address::clamp_to_edge,filter::linear);
    float4 value = float4(layers.sample(s,uv));
    float4 front = float4(reflection.sample(s,uv));
    float3 through = value.rgb/max(value.a,0.00001)*(1.0-float(transmission.sample(s,uv).r));
    return through*(1.0-front.a)+front.rgb;
}

struct AmberRadiance {
    half4 color [[color(0)]];
    half4 bright [[color(1)]];
};
fragment AmberRadiance amberRadianceFragment(AmberQuad in [[stage_in]],
    texture2d<half> layers [[texture(0)]], texture2d<half> transmission [[texture(1)]],
    texture2d<half> reflection [[texture(2)]]) {
    float3 color = amberResolve(layers,transmission,reflection,in.uv);
    float luminance = dot(color,float3(0.2126,0.7152,0.0722));
    float bright = smoothstep(0.8,1.6,luminance);
    return {half4(half3(color),1),half4(half3(color*bright),1)};
}

fragment half4 amberCompositeFragment(AmberQuad in [[stage_in]],
                                      texture2d<half> radiance [[texture(0)]],
                                      texture2d<half> bloom [[texture(1)]],
                                      constant AmberUniforms &u [[buffer(0)]]) {
    constexpr sampler s(address::clamp_to_edge, filter::linear);
    float t = u.motion.x;
    float2 p = (in.uv - 0.5) * float2(2.0 * max(1.0, u.view.z), -2.0 / min(1.0, u.view.z));
    float a = atan2(p.y, p.x);
    float radius = amberContour(a, t);
    float r = length(p) / radius;
    float aa = max(fwidth(r), 0.001);
    float mask = 1 - smoothstep(1 - aa, 1 + aa, r);
    if (r > 1.06) return half4(0,0,0,1.0-u.view.w);

    // Thin-skin transmission bends the inner surfaces, particularly at the edge.
    float bend = 0.008 * pow(saturate(r), 3.0);
    float2 refracted = in.uv + p * float2(-bend, bend);
    float3 inner = float3(radiance.sample(s,refracted).rgb);
    float3 glow = float3(bloom.sample(s,refracted).rgb)*0.12;
    float z = sqrt(max(0.0001, 1.0 - r * r));
    float3 n = normalize(float3(p / radius, z));
    float3 reflected = reflect(float3(0, 0, -1), n);
    float fresnel = pow(1.0 - z, 3.0);
    float innerRadius = 0.930 + 0.022*sin(a*3.0+t*0.37) + 0.009*sin(a*7.0-t*0.50);
    float opticalPath = sqrt(max(0.0,1.0-r*r)) - sqrt(max(0.0,innerRadius*innerRadius-r*r));
    float3 absorbed = mix(u.deep.rgb,u.mid.rgb,0.65)*(1.0-exp(-opticalPath*7.0))*5.0;
    float edge = exp(-pow((r-0.996)/0.0036,2.0));
    float angleLight = 0.06 + 0.94*pow(abs(sin(a-0.40+t*0.11)),4.0);
    float3 shell = absorbed*angleLight*0.24*smoothstep(0.81,0.965,r);
    shell += amberEnvironment(reflected,u)*fresnel*0.14;
    shell += u.light.rgb*1.8*edge*(0.012+pow(angleLight,2.0)*0.34);
    float shoulder = exp(-pow((r-0.95)/0.04,2.0));
    float glint = exp(-pow(sin((a+1.34-t*0.10)*0.5)/0.022,2.0));
    shell += u.light.rgb*1.9*glint*shoulder*0.35;
    // Bloom is normalized spatial filtering of the resolved radiance, without ghosts.
    float3 color = (inner*(1.0-fresnel*0.1)+shell)*mask+glow;
    color = 1.0 - exp(-color * 1.42);
    color = pow(max(color, 0.0), float3(1.0 / 2.2));
    // Preserve the glass's dark interior, but let light/dark app surfaces show
    // around its silhouette rather than drawing a black rectangular canvas
    float glowCoverage = saturate(max(glow.r,max(glow.g,glow.b))*4.0);
    float coverage = mix(1.0,max(mask,glowCoverage),u.view.w);
    return half4(half3(color*coverage),half(coverage));
}
