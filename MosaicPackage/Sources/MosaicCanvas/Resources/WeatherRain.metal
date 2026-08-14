#include <metal_stdlib>
using namespace metal;

struct WeatherBackgroundUniforms {
  float4 topColor;
  float4 bottomColor;
  float4 effects;
};

struct WeatherViewportUniforms {
  float2 size;
  float2 padding;
};

struct WeatherDropInstance {
  float2 position;
  float2 size;
  float opacity;
  float slant;
  float shimmer;
  float padding;
};

struct WeatherLayerUniforms {
  float4 color;
};

struct WeatherVertexOut {
  float4 position [[position]];
  float2 uv;
  float opacity;
  float shimmer;
};

vertex WeatherVertexOut weatherBackgroundVertex(uint vertexID [[vertex_id]]) {
  const float2 positions[3] = {
    float2(-1.0, -1.0),
    float2(3.0, -1.0),
    float2(-1.0, 3.0)
  };
  WeatherVertexOut out;
  float2 position = positions[vertexID];
  out.position = float4(position, 0.0, 1.0);
  out.uv = float2((position.x + 1.0) * 0.5, 1.0 - (position.y + 1.0) * 0.5);
  out.opacity = 1.0;
  out.shimmer = 0.0;
  return out;
}

fragment half4 weatherBackgroundFragment(
  WeatherVertexOut in [[stage_in]],
  constant WeatherBackgroundUniforms &uniforms [[buffer(0)]]
) {
  float3 sky = mix(uniforms.topColor.rgb, uniforms.bottomColor.rgb, pow(in.uv.y, 1.25));
  float2 centered = (in.uv - 0.5) * float2(1.1, 0.9);
  float vignette = smoothstep(0.22, 0.78, length(centered));
  sky *= 1.0 - vignette * uniforms.effects.x;
  return half4(half3(sky), 1.0h);
}

vertex WeatherVertexOut weatherDropVertex(
  uint vertexID [[vertex_id]],
  uint instanceID [[instance_id]],
  constant WeatherViewportUniforms &viewport [[buffer(0)]],
  const device WeatherDropInstance *instances [[buffer(1)]]
) {
  const float2 corners[6] = {
    float2(0.0, 0.0), float2(1.0, 0.0), float2(0.0, 1.0),
    float2(1.0, 0.0), float2(1.0, 1.0), float2(0.0, 1.0)
  };
  WeatherDropInstance instance = instances[instanceID];
  float2 uv = corners[vertexID];
  float2 point = instance.position;
  point.x += (uv.x - 0.5) * instance.size.x + uv.y * instance.slant;
  point.y += uv.y * instance.size.y;

  WeatherVertexOut out;
  out.position = float4(
    point.x / max(viewport.size.x, 1.0) * 2.0 - 1.0,
    1.0 - point.y / max(viewport.size.y, 1.0) * 2.0,
    0.0,
    1.0
  );
  out.uv = uv;
  out.opacity = instance.opacity;
  out.shimmer = instance.shimmer;
  return out;
}

fragment half4 weatherDropFragment(
  WeatherVertexOut in [[stage_in]],
  constant WeatherLayerUniforms &layer [[buffer(0)]]
) {
  float edge = 1.0 - smoothstep(0.18, 0.50, abs(in.uv.x - 0.5));
  float tail = smoothstep(0.0, 0.18, in.uv.y);
  float head = 1.0 - smoothstep(0.90, 1.0, in.uv.y);
  float body = pow(saturate(in.uv.y), 0.72);
  float highlight = exp(-pow((in.uv.y - 0.84) / 0.13, 2.0)) * in.shimmer;
  float alpha = edge * tail * head * (0.16 + body * 0.64 + highlight * 0.34);
  alpha *= in.opacity * layer.color.a;
  return half4(half3(layer.color.rgb), half(alpha));
}
