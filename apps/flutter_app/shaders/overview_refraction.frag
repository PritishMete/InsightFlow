#version 460 core
#include <flutter/runtime_effect.glsl>
precision highp float;
uniform vec2 uSize;
uniform vec2 uBackdropSize;
uniform vec2 uOrigin;
uniform float uRadius;
uniform float uThickness;
uniform float uRefractiveIndex;
uniform float uCaptureScale;
uniform sampler2D uBackdrop;
out vec4 fragColor;

float roundedBox(vec2 p, vec2 halfSize, float radius) {
  vec2 q = abs(p) - halfSize + vec2(radius);
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
}

vec4 bilinearBackdrop(vec2 pixel) {
  vec2 bounded = clamp(pixel, vec2(0.5), uBackdropSize - vec2(0.5));
  vec2 base = floor(bounded - vec2(0.5)) + vec2(0.5);
  vec2 blend = clamp(bounded - base, vec2(0.0), vec2(1.0));
  vec2 a = clamp(base, vec2(0.5), uBackdropSize - vec2(0.5));
  vec2 b = clamp(base + vec2(1.0, 0.0), vec2(0.5), uBackdropSize - vec2(0.5));
  vec2 c = clamp(base + vec2(0.0, 1.0), vec2(0.5), uBackdropSize - vec2(0.5));
  vec2 d = clamp(base + vec2(1.0, 1.0), vec2(0.5), uBackdropSize - vec2(0.5));
  return mix(mix(texture(uBackdrop, a / uBackdropSize), texture(uBackdrop, b / uBackdropSize), blend.x),
             mix(texture(uBackdrop, c / uBackdropSize), texture(uBackdrop, d / uBackdropSize), blend.x), blend.y);
}

void main() {
  vec2 p = FlutterFragCoord().xy;
  if (uOrigin.y < 200.0) { fragColor = texture(uBackdrop, p / uSize); return; }
  vec2 centered = p - uSize * 0.5;
  vec2 halfSize = uSize * 0.5;
  float distanceToEdge = roundedBox(centered, halfSize, uRadius);
  float gradientStep = 1.0;
  vec2 normal = normalize(vec2(
    roundedBox(centered + vec2(gradientStep, 0.0), halfSize, uRadius) -
      roundedBox(centered - vec2(gradientStep, 0.0), halfSize, uRadius),
    roundedBox(centered + vec2(0.0, gradientStep), halfSize, uRadius) -
      roundedBox(centered - vec2(0.0, gradientStep), halfSize, uRadius)
  ) + vec2(0.00001));
  float rim = smoothstep(-uThickness, -2.0, distanceToEdge);
  float convex = rim * rim * (3.0 - 2.0 * rim);
  float displacement = (uRefractiveIndex - 1.0) * uThickness * 0.85 * convex;
  vec2 sourceOrigin = uOrigin.y < 200.0 ? vec2(uOrigin.x, 298.0) : uOrigin;
  vec2 pixel = (sourceOrigin + p - normal * displacement) * uCaptureScale;
  vec2 uv = clamp(pixel / uBackdropSize,
    vec2(0.5) / uBackdropSize,
    vec2(1.0) - vec2(0.5) / uBackdropSize);
  vec4 sampleColor = bilinearBackdrop(uv * uBackdropSize);
  float highlight = pow(max(dot(normal, normalize(vec2(-0.7, -0.7))), 0.0), 7.0) * rim * 0.19;
  vec3 lit = mix(sampleColor.rgb, vec3(0.65, 0.82, 0.93), 0.13);
  fragColor = vec4(lit + vec3(highlight), 1.0);
}