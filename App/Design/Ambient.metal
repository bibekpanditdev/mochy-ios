#include <metal_stdlib>
using namespace metal;

// Mochy's drifting player background: a 4x4 grid of cover colours, turned, stretched and warped.
// Values from AmbientBackdrop.kt; see docs/UI_SPEC.md, section 5.
[[ stitchable ]] half4 ambient(float2 position, half4 color, float4 bounds, float t,
                               device const half4 *grid, int count) {
    float2 uv = (position - bounds.xy) / bounds.zw;
    float2 p = uv - 0.5;
    float a = 0.32 * sin(t) + 0.12 * sin(3.0 * t + 1.1);
    float s = 1.0 + 0.07 * sin(2.0 * t + 0.6);
    float2 q = float2(cos(a) * p.x - sin(a) * p.y, sin(a) * p.x + cos(a) * p.y) * s;
    q += 0.06 * float2(sin(q.y * 4.5 + 2.0 * t), cos(q.x * 4.0 - 3.0 * t));
    q += 0.035 * float2(sin((q.x + q.y) * 7.0 - 4.0 * t), cos((q.x - q.y) * 6.0 + 5.0 * t));
    float2 g = clamp((q + 0.5) * 4.0 - 0.5, -1.0, 4.0);

    float3 sum = 0.0;
    float total = 0.0;
    for (int i = 0; i < min(count, 16); i++) {
        float2 d = g - float2(i % 4, i / 4);
        float w = exp(-1.25 * dot(d, d));
        sum += float3(grid[i].rgb) * w;
        total += w;
    }
    float3 c = sum / max(total, 1e-4) * (1.0 - 0.16 * smoothstep(0.6, 1.0, uv.y));
    return half4(half3(c), 1.0);
}
