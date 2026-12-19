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
  float edge = smoothstep(-uThickness, -1.0, distanceToEdge);
  float convex = edge * edge * (3.0 - 2.0 * edge);
  // A shallow lens keeps broad color fields stable while bending pixels near
  // the rounded perimeter. The centre has no displacement.
  float displacement = clamp((uRefractiveIndex - 1.0) * uThickness * 0.5 * convex, 0.0, 3.5);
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
  float surroundings = dot(sampleColor.rgb, vec3(0.2126, 0.7152, 0.0722));
  float fresnel = pow(edge, 3.0) * (0.035 + 0.025 * surroundings);
  float reflection = pow(max(dot(normal, normalize(vec2(-0.6, -0.8))), 0.0), 3.0) * fresnel;
  vec3 lit = mix(sampleColor.rgb, vec3(0.72, 0.82, 0.89), 0.055);
  fragColor = vec4(lit + vec3(reflection), 1.0);
}