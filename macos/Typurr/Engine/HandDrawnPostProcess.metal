#include <metal_stdlib>
using namespace metal;
#include <SceneKit/scn_metal>

struct HandDrawnVertexIn {
    float4 position [[attribute(SCNVertexSemanticPosition)]];
};

struct HandDrawnVertexOut {
    float4 position [[position]];
    float2 uv;
};

static inline float hdHash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

static inline float hdNoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hdHash21(i);
    float b = hdHash21(i + float2(1.0, 0.0));
    float c = hdHash21(i + float2(0.0, 1.0));
    float d = hdHash21(i + float2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

static inline float hdFbm(float2 p) {
    return hdNoise(p) * 0.65 + hdNoise(p * 2.07 + 13.4) * 0.35;
}

vertex HandDrawnVertexOut handDrawnPostVertex(HandDrawnVertexIn in [[stage_in]]) {
    HandDrawnVertexOut out;
    out.position = float4(in.position.xy, 0.0, 1.0);
    out.uv = float2(in.position.x * 0.5 + 0.5, 0.5 - in.position.y * 0.5);
    return out;
}

fragment float4 handDrawnPostFragment(
    HandDrawnVertexOut in [[stage_in]],
    texture2d<float, access::sample> colorSampler [[texture(0)]]
) {
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 res = max(float2(colorSampler.get_width(), colorSampler.get_height()), float2(1.0));
    float2 px = 1.0 / res;

    // Gentle static organic hand-drawn edge wobble (breaks sterile CG straight segments without flicker)
    float2 wCoord = in.uv * res * 0.032;
    float2 wobble = (float2(hdFbm(wCoord), hdFbm(wCoord + float2(19.7, 7.3))) - 0.5) * 1.15 * px;

    float4 cL = colorSampler.sample(s, in.uv - float2(px.x * 1.4, 0.0));
    float4 cR = colorSampler.sample(s, in.uv + float2(px.x * 1.4, 0.0));
    float4 cU = colorSampler.sample(s, in.uv + float2(0.0, px.y * 1.4));
    float4 cD = colorSampler.sample(s, in.uv - float2(0.0, px.y * 1.4));
    float edge = length(cR - cL) + length(cU - cD);
    float edgeMask = smoothstep(0.04, 0.30, edge);

    float4 col = colorSampler.sample(s, in.uv + wobble * (0.25 + 0.75 * edgeMask));
    if (col.a < 0.004) {
        return float4(0.0);
    }

    // Subtle matte gouache / illustration paper micro-grain (multiplicative so dark fur & black pupils stay velvety-smooth!)
    float grain = (hdNoise(in.uv * res * 0.42) - 0.5) * 0.032;
    float aEdge = abs(cR.a - cL.a) + abs(cU.a - cD.a);
    float inkKiss = smoothstep(0.15, 0.85, aEdge) * 0.04;

    float3 rgb = clamp(col.rgb * (1.0 + grain) - float3(inkKiss * col.a), 0.0, 1.0);
    return float4(rgb, col.a);
}
