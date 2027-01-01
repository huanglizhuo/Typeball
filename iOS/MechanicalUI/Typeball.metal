#include <metal_stdlib>
using namespace metal;

// The type ball. Matches Android TypeballRenderer SCENE_VERTEX and SCENE_FRAGMENT.

struct Vertex {
    packed_float3 position;
    packed_float3 normal;
    packed_float2 uv;
};

struct Uniforms {
    float4x4 modelView;
    float4x4 projection;
    float4 pose;
    float selectedSlot;
    float inkAmount;
    float lensRadius;
};

// Normal and die are interpolated at the pixel centre, not the centroid: that is what
// the previous renderer did, and the picture must not change.
struct Varyings {
    float4 position [[position]];
    float3 viewPosition;
    float3 normal;
    float2 die;
};

vertex Varyings typeballVertex(uint index [[vertex_id]],
                               const device Vertex *vertices [[buffer(0)]],
                               constant Uniforms &u [[buffer(1)]]) {
    Vertex v = vertices[index];
    Varyings out;
    out.viewPosition = (u.modelView * float4(float3(v.position), 1.0)).xyz;
    out.normal = (u.modelView * float4(float3(v.normal), 0.0)).xyz;
    out.die = float2(v.uv);
    float3 projected = out.viewPosition;
    // A fixed plano-convex button ground into the glass: 2x in the middle, squeezed at its rim.
    float s = length(projected.xy) / u.lensRadius;
    // The front half of whichever ball this is: a strike moves its centre back.
    float centreZ = u.modelView[3].z;
    if (u.lensRadius > 0.0 && s > 0.0 && s < 1.0 && projected.z > centreZ) {
        float t = 2.05 * s;
        projected.xy = projected.xy / s * t / pow(1.0 + pow(t, 5.0), 0.2) * pow(1.0 + pow(2.05, 5.0), 0.2) / 2.05;
    }
    out.position = u.projection * float4(projected, 1.0);
    return out;
}

// Output is linear light; the sRGB render target encodes it.
fragment float4 typeballFragment(Varyings in [[stage_in]],
                                 constant Uniforms &u [[buffer(1)]],
                                 texture2d<float> grainField [[texture(0)]],
                                 texture2d<float> satinStudio [[texture(1)]],
                                 texture2d<float> frostStudio [[texture(2)]],
                                 texture2d<float> bevelStudio [[texture(3)]],
                                 texture2d<float> dieVisibility [[texture(4)]]) {
    float3 vPos = in.viewPosition;
    constexpr sampler studio(coord::normalized, address::clamp_to_edge, filter::linear);
    constexpr sampler relief(coord::normalized, address::clamp_to_edge, filter::linear, mip_filter::linear);
    constexpr sampler brushed(coord::normalized, address::repeat, filter::linear, mip_filter::linear);
    float2 die = in.die;
    float3 n = normalize(in.normal);

    // Undo the view and carriage transforms so the grain stays on the metal.
    float3 p = vPos + float3(0, u.pose.z, u.pose.w);
    float3 north = float3(0, cos(u.pose.y), sin(u.pose.y));
    float z = dot(p, float3(0, -north.z, north.y));
    float3 local = float3(p.x * cos(u.pose.x) - z * sin(u.pose.x), dot(p, north),
                          p.x * sin(u.pose.x) + z * cos(u.pose.x));
    // Two oblique planes avoid a cylindrical seam at the poles. Mip filtering
    // keeps the fine pits stable as the die moves through the highlight.
    float3 grit = grainField.sample(brushed, (local.xy + local.z * float2(0.73, -0.41)) * 2.66).rgb
                + grainField.sample(brushed, (local.yz + local.x * float2(-0.51, 0.68)) * 2.21).rgb - 1.0;
    float3 vis = dieVisibility.sample(relief, die + float2(10, 0)).rgb;
    // View-normal MatCaps from scripts/bake-typeball-metal.py. Keep the
    // surface texture in object space and its reflection in camera space.
    float3 up = normalize(p);
    float3 key = normalize(float3(-0.36, 0.55, 0.76));
    float lean = length(n - up);
    float grain = die.x >= 0.0 ? 0.065 : 0.026;
    float3 micro = normalize(n + grain * grit);
    float2 disc = micro.xy;
    disc *= min(1.0, 0.977 / max(0.001, length(disc)));
    float2 uv = 0.5 + float2(0.48, -0.48) * disc;
    float3 color;
    if (die.x >= 0.0) {
        // A blasted face, polished bevel and occluded foot on the same raised die.
        float3 frost = frostStudio.sample(studio, uv).rgb;
        float3 bevel = bevelStudio.sample(studio, uv).rgb;
        float tall = smoothstep(0.03, 0.92, die.y);
        float shoulder = smoothstep(0.72, 0.90, die.y) * (1.0 - smoothstep(0.94, 1.0, die.y));
        float light = max(0.0, dot(n, key));
        // Dark recessed foot, warm nickel face and a narrow light-facing chamfer.
        float3 wall = bevel * (0.05 + 0.68 * tall) + 0.018 * tall * light;
        wall += shoulder * (0.025 + 0.63 * light * light);
        float face = smoothstep(0.945, 0.998, die.y);
        float3 nickel = frost * (0.92 + 0.15 * light);
        color = mix(wall, nickel, face);
        // The chosen die is ivory and its neighbours recede, so it reads through the lens.
        float ink = (1.0 - step(0.5, abs(die.x - u.selectedSlot))) * u.inkAmount;
        float3 ivory = float3(0.86, 0.76, 0.56) * (0.62 + 0.50 * light) + 0.12 * frost;
        color = mix(color, mix(wall * float3(0.95, 0.86, 0.68), ivory, smoothstep(0.90, 0.985, die.y)), ink);
        if (u.selectedSlot >= 0.0) color *= mix(0.80, 1.0, ink);
    } else if (die.x < -3.5 && die.x > -6.0) {
        color = die.x < -4.5 ? bevelStudio.sample(studio, uv).rgb * 0.68 : float3(0.005);
    } else if (die.x < -2.5 && die.x > -6.0) {
        float r = length(local.xz);
        float3 steel = bevelStudio.sample(studio, uv).rgb;
        // Turned finish: the streak faces the viewer whatever the ball's spin.
        float front = dot(float2(p.x, z), float2(-0.33, 0.944)) / max(0.001, r);
        float streak = pow(max(0.0, front), 3.0) + 0.35 * pow(max(0.0, -front), 4.0);
        steel = (0.22 + 0.25 * steel + 0.79 * streak * smoothstep(0.23, 0.36, r)) * float3(0.79, 0.74, 0.65);
        steel *= 1.0 - 0.84 * smoothstep(0.488, 0.508, r);
        float edge = smoothstep(0.235, 0.25, r) * (1.0 - smoothstep(0.25, 0.268, r));
        color = mix(satinStudio.sample(studio, uv).rgb * 0.48 + 0.008, steel, smoothstep(0.25, 0.26, r)) * (1.0 - 0.6 * edge);
    } else if (die.x < -1.5 && die.x > -6.0) {
        color = satinStudio.sample(studio, uv).rgb
              * mix(0.10, 0.55, smoothstep(0.93, 0.95, -local.y / length(p))) + 0.004;
    } else {
        color = satinStudio.sample(studio, uv).rgb;
        // A shallow rolled lip catches the upper-left softbox. Deep grooves
        // stay dark, without a bright outline on both sides of every seam.
        float roll = dot(n - up, key);
        color += smoothstep(0.07, 0.49, roll) * (color * 0.32 + 0.16);
        color *= 1.0 - 0.76 * smoothstep(0.07, 0.40, lean) * (1.0 - smoothstep(-0.08, 0.10, roll));
        if (die.x < -6.0) {
            float3 east = normalize(cross(north, n));
            float2 light = float2(dot(key, east), dot(key, cross(n, east)));
            float blocked = clamp(vis.r + 1.1 * dot(vis.gb - 0.5, light), 0.0, 1.0);
            color *= 0.16 + 0.84 * pow(1.0 - blocked, 2.1);
        }
    }
    // The lower seat and fork hide part of the light. Stay in carriage
    // space while the engraved panels rotate through the contact area.
    float2 seat = vPos.xy;
    float rim = smoothstep(0.70, 0.99, abs(seat.x)) * (1.0 - smoothstep(-0.36, 0.08, seat.y));
    float base = 1.0 - smoothstep(-0.95, -0.48, seat.y);
    return float4(color * (1.0 - 0.18 * rim - 0.15 * base) * (1.0 + grain * 2.3 * grit.z), 1.0);
}
