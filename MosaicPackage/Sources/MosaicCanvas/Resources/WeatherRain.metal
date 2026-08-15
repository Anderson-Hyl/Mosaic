#include <metal_stdlib>
using namespace metal;

struct WeatherBackgroundUniforms {
  float4 topColor;
  float4 bottomColor;
  float4 cloudColor;
  float4 effects;
  float4 extras;
  float4 lightning;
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

float weatherHash(float2 p) {
  return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453123);
}

float weatherNoise(float2 p) {
  float2 i = floor(p);
  float2 f = fract(p);
  float2 u = f * f * (3.0 - 2.0 * f);
  float a = weatherHash(i);
  float b = weatherHash(i + float2(1.0, 0.0));
  float c = weatherHash(i + float2(0.0, 1.0));
  float d = weatherHash(i + float2(1.0, 1.0));
  return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float weatherFbm(float2 p) {
  float value = 0.0;
  float amplitude = 0.5;
  for (int octave = 0; octave < 5; octave++) {
    value += amplitude * weatherNoise(p);
    p = p * 2.03 + float2(17.2, 9.1);
    amplitude *= 0.5;
  }
  return value;
}

float weatherSegmentDistance(float2 point, float2 start, float2 end) {
  float2 span = end - start;
  float length2 = max(dot(span, span), 1e-5);
  float t = saturate(dot(point - start, span) / length2);
  return length(point - start - span * t);
}

float weatherBolt(float2 uv, float originX, float seed, float aspect) {
  float2 point = float2(originX, 0.02);
  float minDist = 10.0;
  for (int index = 0; index < 8; index++) {
    float choice = weatherHash(float2(seed * 13.7, float(index) * 19.1));
    float sway = weatherHash(float2(seed * 5.3, float(index) * 7.9));
    float2 next = point + float2(
      (choice - 0.5) * 0.24 / max(aspect, 0.4),
      0.065 + sway * 0.055
    );
    minDist = min(minDist, weatherSegmentDistance(uv, point, next));
    if (sway > 0.58) {
      float2 branch = point + float2(
        (choice - 0.48) * 0.32 / max(aspect, 0.4),
        0.04 + sway * 0.05
      );
      minDist = min(minDist, weatherSegmentDistance(uv, point, branch) + 0.0015);
    }
    point = next;
  }
  float core = exp(-minDist * 320.0);
  float glow = exp(-minDist * 36.0);
  return core + glow * 0.55;
}

fragment half4 weatherBackgroundFragment(
  WeatherVertexOut in [[stage_in]],
  constant WeatherBackgroundUniforms &uniforms [[buffer(0)]]
) {
  float coverage = uniforms.effects.y;
  float time = uniforms.effects.z;
  float thickness = uniforms.effects.w;
  float aspect = max(uniforms.extras.x, 0.2);
  float cloudField = uniforms.extras.y;
  float cloudHeight = uniforms.extras.z;
  float mist = uniforms.extras.w;

  float3 sky = mix(
    uniforms.topColor.rgb,
    uniforms.bottomColor.rgb,
    smoothstep(0.08, 0.96, pow(in.uv.y, 1.08))
  );
  sky = mix(sky, uniforms.bottomColor.rgb * 1.04, smoothstep(0.74, 1.0, in.uv.y) * 0.35);

  float2 cloudUV = float2(in.uv.x * aspect * 1.65 + time * 0.014 + cloudField * 4.0, in.uv.y * 2.15);
  float warp = weatherFbm(cloudUV * 0.62);
  float shape = weatherFbm(cloudUV + float2(warp * 1.55, warp * 0.75));
  float heightMask = 1.0 - smoothstep(cloudHeight * 0.42, cloudHeight, in.uv.y);
  float threshold = mix(1.04, 0.26, saturate(coverage));
  float cloud = saturate((shape - threshold) / 0.34) * heightMask;
  cloud = saturate(cloud * (0.45 + thickness * 0.7));
  float lit = saturate(0.42 + shape * 0.7);
  float3 cloudRgb = mix(uniforms.cloudColor.rgb * 0.52, uniforms.cloudColor.rgb * 1.12, lit);
  sky = mix(sky, cloudRgb, cloud * uniforms.cloudColor.a);
  sky = mix(sky, uniforms.cloudColor.rgb * 0.55, mist);

  float flash = uniforms.lightning.x;
  if (flash > 0.002) {
    float3 flashColor = float3(0.82, 0.88, 1.0);
    sky += flashColor * flash * (0.22 + cloud * 0.85);
    sky += flashColor * weatherBolt(
      in.uv,
      uniforms.lightning.y,
      uniforms.lightning.z,
      aspect
    ) * flash;
  }

  float2 centered = (in.uv - 0.5) * float2(1.05, 0.88);
  float vignette = smoothstep(0.28, 0.86, length(centered));
  sky *= 1.0 - vignette * uniforms.effects.x;
  return half4(half3(min(sky, float3(1.0))), 1.0h);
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
