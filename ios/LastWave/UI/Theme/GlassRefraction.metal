#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Signed distance field for a rounded rectangle centered at the origin.
static float lwRoundedBox(float2 p, float2 halfSize, float radius) {
    float r = min(radius, min(halfSize.x, halfSize.y));
    float2 q = abs(p) - halfSize + r;
    return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

/// Liquid Glass backdrop refraction used through SwiftUI's `.layerEffect`.
/// - Samples the layer with an edge-concentrated lens offset (inner rim refraction).
/// - Adds subtle chromatic dispersion and a directional specular rim highlight.
/// - `position` is in user-space points; `size`, `strength`, `radius` are Swift-side arguments.
[[ stitchable ]] half4 lwGlassRefraction(
    float2 position,
    SwiftUI::Layer layer,
    float2 size,
    float time,
    float strength,
    float radius,
    float3 tint
) {
    float2 halfSize = max(size * 0.5, float2(1.0));
    float2 center = position - halfSize;
    float dist = lwRoundedBox(center, halfSize, radius);

    // Lens band hugging the inside of the rounded rim.
    float bandWidth = max(radius * 0.24, 6.0);
    float bandCenter = -radius * 0.42;
    float band = exp(-pow((dist - bandCenter) / bandWidth, 2.0));
    band *= smoothstep(1.5, -1.5, dist);

    float2 dir = normalize(center + float2(0.0001, 0.0001));
    float breathe = 0.86 + 0.14 * sin(time * 0.9 + (center.x + center.y) * 0.015);
    float2 offset = dir * band * strength * breathe;

    // Slight dispersion along the refraction vector.
    half4 base = layer.sample(position + offset);
    half r = layer.sample(position + offset * 1.08).r;
    half b = layer.sample(position + offset * 0.92).b;
    half4 out = half4(r, base.g, b, base.a);

    // Cool glass tint caught at the rim.
    out.rgb = mix(out.rgb, half3(tint), 0.07 * band);

    // Specular arc in the top-left corner plus a faint counter-arc bottom-right.
    float angle = atan2(center.y, center.x);
    float specA = smoothstep(0.55, 1.0, cos(angle + 2.35));
    float specB = smoothstep(0.72, 1.0, cos(angle - 0.78)) * 0.35;
    float rim = exp(-pow((dist + 1.0) / 2.2, 2.0));
    float spec = clamp((specA + specB) * rim * (0.65 + 0.35 * band), 0.0, 1.0);
    out.rgb += half3(spec * 0.55);

    // Subtle soft inner shadow at the bottom edge gives glass physical thickness.
    float innerShade = smoothstep(-radius * 0.95, -radius * 0.25, dist) * smoothstep(1.0, -1.0, dist);
    float bottomBias = clamp(center.y / halfSize.y, -1.0, 1.0) * 0.5 + 0.5;
    out.rgb *= half(1.0 - 0.14 * innerShade * bottomBias);

    return out;
}

/// Slow liquid sheen for the Now Playing artwork / hero cards (also used via `.layerEffect`).
[[ stitchable ]] half4 lwLiquidSheen(
    float2 position,
    SwiftUI::Layer layer,
    float2 size,
    float time,
    float intensity
) {
    float2 uv = position / max(size, float2(1.0));
    half4 base = layer.sample(position);

    float wave = sin((uv.x * 3.2 + uv.y * 1.6) * 6.2831 - time * 0.85);
    float caustic = pow(max(0.0, wave * 0.5 + 0.5), 3.0);
    float sweep = smoothstep(0.0, 1.0, sin((uv.x * 1.4 - uv.y * 0.8) * 3.1415 + time * 0.35) * 0.5 + 0.5);
    float band = exp(-pow((uv.x + uv.y - (0.55 + 0.35 * sin(time * 0.4))) * 3.4, 2.0));

    half3 sheen = half3(0.86, 0.92, 1.0) * half((caustic * 0.10 + band * 0.16 + sweep * sweep * 0.05) * intensity);
    base.rgb = min(half3(1.0), base.rgb + sheen);
    return base;
}
