#include <metal_stdlib>
using namespace metal;

// The welcome picture's slow movements, as Mochy bends its mesh. Values from GirlRig.kt.
// Each function gets a place in the finished picture and says where in the drawing its colour comes from.
static float2 turned(float2 p, float2 about, float degrees) {
    float a = degrees * M_PI_F / 180.0;
    float2 d = p - about;
    return about + float2(d.x * cos(a) - d.y * sin(a), d.x * sin(a) + d.y * cos(a));
}

static float inside(float2 p, float2 center, float2 radius, float fade) {
    return 1.0 - smoothstep(1.0, fade, length((p - center) / radius));
}

static float cord(float2 p, float2 top, float2 tip) {
    float along = (p.y - top.y) / (tip.y - top.y);
    if (along <= 0.0 || along > 1.1) return 0.0;
    float x = mix(top.x, tip.x, min(along, 1.0));
    return pow(min(along, 1.0), 1.3) * (1.0 - smoothstep(9.0, 24.0, abs(p.x - x))) * (1.0 - smoothstep(1.0, 1.1, along));
}

[[ stitchable ]] float2 girlBase(float2 position, float scale, float turn, float head, float phone, float2 move) {
    float2 origin = float2(255.0, 208.0);
    float2 p = position / scale + origin;
    float left = cord(p, float2(512.0, 995.0), float2(495.0, 1392.0)), right = cord(p, float2(840.0, 930.0), float2(860.0, 1310.0));
    p.x -= 3.2 * (left > right ? left * sin(turn * 2.0) : right * sin(turn * 2.0 + 1.1));
    float hand = inside(p, float2(462.0, 1675.0), float2(100.0, 125.0), 1.3);
    p = turned(p, float2(405.0, 1600.0), -hand * (1.1 * sin(turn + 0.6) + 0.3 * sin(turn * 2.0)));
    float cuff = smoothstep(0.0, 1.0, 1.0 - length(p - float2(1125.0, 1135.0)) / 190.0);
    p = mix(p, turned(p - move, float2(1125.0, 1120.0), -phone), cuff);
    p = turned(p, float2(725.0, 812.0), -head * inside(p, float2(720.0, 542.0), float2(230.0, 250.0), 1.25));
    return (p - origin) * scale;
}

[[ stitchable ]] float2 girlHair(float2 position, float scale, float turn) {
    float2 origin = float2(421.0, 210.0);
    float2 p = position / scale + origin;
    float f = pow(clamp((p.y - 352.0) / 730.0, 0.0, 1.0), 1.35);
    float phase = turn * 2.0 - 2.4 * f + 0.5 * (p.x - 742.0) / 320.0;
    float dx = 5.5 * (1.0 + 0.22 * sin(turn)) * f * sin(phase) + 1.6 * f * sin(2.0 * phase + 0.7);
    p -= float2(dx, -0.25 * abs(dx) * f);
    return (p - origin) * scale;
}
