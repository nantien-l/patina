#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// 楓木背板（flamed maple）：一塊上了透明漆的小提琴背板。
// 虎紋是木纖維起伏造成的「光學」紋路：光的角度一變，亮帶和暗帶就互換。
// 每一拍是一道光的波前掠過木頭，經過的地方虎紋翻面，就像在燈下轉動琴身。
// 座標是 SwiftUI 的「左上角原點、y 往下」。

namespace maple {
    float h(float2 p) { return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453); }
    float n(float2 p) {
        float2 i = floor(p), f = fract(p);
        f = f * f * (3.0 - 2.0 * f);
        return mix(mix(h(i), h(i + float2(1, 0)), f.x), mix(h(i + float2(0, 1)), h(i + float2(1, 1)), f.x), f.y);
    }
    float fbm(float2 p) {
        float s = 0.0, a = 0.5;
        for (int i = 0; i < 4; i++) { s += a * n(p); p = p * 2.03 + 17.0; a *= 0.5; }
        return s;
    }
}

/// beats：每拍 5 個 float（經過秒數、力道、準度 0…1、方向 −1…1、出發時的拍距秒數），最多 8 拍。
/// 每道光用自己的拍距決定速度，在下一拍來之前掃完整片；之後速度變了也不會跳位。
/// tilt：手機傾斜（弧度）＝光的角度，讓虎紋跟著翻面。lit：曲終整片亮起（0…1）。
[[ stitchable ]] half4 mapleFlame(float2 position, half4 color,
                                  float2 size, float time, float varnish, float reveal,
                                  float breath, float flash, float tilt, float lit,
                                  device const float *beats, int count) {
    float2 uv = position / size;
    uv.y = 1.0 - uv.y;
    float2 p = (float2(position.x, size.y - position.y) - 0.5 * size) / size.y;
    float ax = abs(p.x);
    // 左右對拼，但兩半不是完全一樣
    float side = p.x > 0.0 ? 0.0 : 1.0;
    float2 g = float2(ax, p.y) + side * float2(0.0, 0.013);
    float bend = (maple::fbm(float2(g.x * 1.3, g.y * 0.8) + 2.0) - 0.5) * 0.08;
    float phase = (g.y + g.x * 0.18 + bend) * 230.0 + maple::fbm(float2(g.x * 2.2, g.y * 18.0) + side * 3.0) * 7.0;
    // 虎紋強弱：大區塊有強有弱，細看每一條也會斷續、淡出
    float zone = smoothstep(0.28, 0.70, maple::fbm(float2(g.x * 0.9, g.y * 2.2) + 7.3));
    float streak = smoothstep(0.25, 0.75, maple::n(float2(g.x * 5.0 + side * 9.0, g.y * 9.0)));
    float figure = zone * (0.35 + 0.65 * streak);

    float light = time * 0.04 + tilt;
    float3 sheenCol = float3(0.0);
    for (int i = 0; i + 4 < count; i += 5) {
        float age = beats[i], strength = beats[i + 1], accuracy = beats[i + 2], dir = beats[i + 3];
        if (age < 0.0 || age > 4.0) continue;
        float period = beats[i + 4] > 0.0 ? beats[i + 4] : 0.6;
        float s = clamp(period / 0.6, 0.5, 1.5);
        float speed = clamp(1.4 / period, 1.0, 3.2);
        float front = 1.25 - age * speed;
        float d = uv.y - front + (uv.x - 0.5) * 0.25 * dir;
        // 波前已經經過的地方翻面，之後慢慢轉回來（4 秒後這一拍就不算了，要在那之前轉完）
        light += M_PI_F * smoothstep(-0.15, 0.15, d) * strength * 0.9 * (1.0 - smoothstep(1.2 * s, min(3.8 * s, 3.95), age));
        float w = (0.07 + 0.06 * strength) * mix(0.7, 1.0, saturate(s - 0.5));
        float k = exp(-d * d / (w * w)) * exp(-age * 0.9 / s) * strength;
        sheenCol += k * mix(float3(0.80, 0.60, 0.40), float3(1.0, 0.90, 0.74), accuracy);
    }
    float chat = sin(phase + light) * 0.5 + 0.5;

    float rings = maple::n(float2(ax * 300.0, p.y * 3.0)) * 0.6 + maple::n(float2(ax * 70.0, p.y)) * 0.4;
    float fleck = smoothstep(0.85, 0.97, maple::n(float2(ax * 90.0, p.y * 1100.0))) * 0.5;

    // 金色底 + 透明漆：漆越上越深，從金黃轉成琥珀紅棕
    float3 ground = float3(0.88, 0.68, 0.38);
    float3 varnishLight = mix(float3(0.82, 0.55, 0.26), float3(0.72, 0.36, 0.16), varnish);
    float3 varnishDark = mix(float3(0.55, 0.33, 0.15), float3(0.42, 0.17, 0.08), varnish);
    // 曲終亮起後光很平均，虎紋對比要加強，不然會像木皮
    float tone = 0.55 + (chat - 0.5) * 0.30 * figure * (1.0 + 1.3 * lit) + (rings - 0.5) * 0.14 + fleck * 0.06;
    float3 col = mix(varnishDark, mix(varnishLight, ground, 0.35 * (1.0 - varnish)), clamp(tone, 0.0, 1.0));
    col *= 1.0 - 0.22 * exp(-ax * 1400.0);              // 中線接縫

    // 舞台燈：木頭在暗處隱約可見，演得越久越亮
    float vig = 1.0 - smoothstep(0.05, 1.25, length(p * float2(0.9, 0.72)));
    float base = 0.20 + reveal * 0.32 * vig + flash * 0.25 * vig + lit * 0.40 * vig;
    float3 outc = col * base * (0.55 + 0.45 * vig);
    // 漆面反光：一盞柔和的頂光，亮帶反光多一點
    float2 lp = float2(-0.18 + 0.10 * sin(time * 0.2) + tilt * 0.15, 0.38);
    float gloss = exp(-dot(p - lp, p - lp) * 5.0) * (0.10 + 0.08 * reveal) * (1.0 + 0.8 * lit);
    outc += float3(1.0, 0.88, 0.70) * gloss * (0.5 + 0.5 * chat * figure);
    outc += col * sheenCol * (0.75 + 0.35 * chat * figure);

    float e = min(min(uv.x, 1.0 - uv.x) * size.x / size.y, min(uv.y, 1.0 - uv.y));
    outc += float3(0.74, 0.70, 0.62) * exp(-e * 26.0) * (0.04 + 0.12 * breath);   // 很淡的珍珠母邊光
    outc += (maple::h(position + fract(time)) - 0.5) / 255.0;
    return half4(half3(outc), 1.0h);
}
