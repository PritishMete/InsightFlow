#version 460 core
#include <flutter/runtime_effect.glsl>
precision highp float;
uniform vec2 uSize;
uniform vec2 uBackdropSize;
uniform vec2 uOrigin;
uniform float uRadius;
uniform float uThickness;
uniform float uRefractiveIndex;
uniform vec2 uCaptureScale;
uniform sampler2D uBackdrop;
out vec4 fragColor;

float roundedBox(vec2 p, vec2 halfSize, float radius) {
  vec2 q = abs(p) - halfSize + vec2(radius);
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
}

void main() {
  vec2 p = FlutterFragCoord().xy;
  vec2 centered = p - uSize * 0.5;
  vec2 halfSize = uSize * 0.5;
  float distanceToEdge = roundedBox(centered, halfSize, uRadius);
  vec2 edgeGradient = vec2(
    roundedBox(centered + vec2(1.0, 0.0), halfSize, uRadius) -
      roundedBox(centered - vec2(1.0, 0.0), halfSize, uRadius),
    roundedBox(centered + vec2(0.0, 1.0), halfSize, uRadius) -
      roundedBox(centered - vec2(0.0, 1.0), halfSize, uRadius)
  );
  float gradientLength = length(edgeGradient);
  vec2 normal = edgeGradient / max(gradientLength, 0.0001);
  float rim = smoothstep(-uThickness, -2.0, distanceToEdge);
  float convex = rim * rim * (3.0 - 2.0 * rim);
  float displacement = clamp((uRefractiveIndex - 1.0) * uThickness * 0.85 * convex, 0.0, 12.0);
  vec2 rawUv = (uOrigin + p) * uCaptureScale / uBackdropSize;
  vec2 offsetUv = normal * displacement * uCaptureScale / uBackdropSize;
  vec2 displacedUv = rawUv - offsetUv;
  // A bad panel-to-capture mapping must not be hidden by edge clamping.
  if (any(lessThan(rawUv, vec2(0.0))) ||
      any(greaterThan(rawUv, vec2(1.0))) ||
      any(lessThan(displacedUv, vec2(-0.02))) ||
      any(greaterThan(displacedUv, vec2(1.02)))) {
    fragColor = vec4(0.0);
    return;
  }
  // Clamp only the small, valid edge displacement to texture texel centres.
  vec2 uv = clamp(displacedUv,
    vec2(0.5) / uBackdropSize,
    vec2(1.0) - vec2(0.5) / uBackdropSize);
  vec4 sampleColor = texture(uBackdrop, uv);
  float highlight = pow(max(dot(normal, normalize(vec2(-0.7, -0.7))), 0.0), 7.0) * rim * 0.19;
  vec3 lit = mix(sampleColor.rgb, vec3(0.65, 0.82, 0.93), 0.13);
  fragColor = vec4(lit + vec3(highlight), 1.0);
}