#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;
uniform vec2 uOrigin;
uniform vec2 uBackdropSize;
uniform float uRadius;
uniform float uRefraction;
uniform float uChroma;
uniform vec4 uTint;
uniform vec2 uLight;
uniform float uScale;
uniform float uDark;

uniform sampler2D uBackdrop;

out vec4 fragColor;

float sdRoundedBox(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + vec2(r);
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

vec2 sdNormal(vec2 p, vec2 b, float r) {
  float eps = 0.75;
  float dx = sdRoundedBox(p + vec2(eps, 0.0), b, r) - sdRoundedBox(p - vec2(eps, 0.0), b, r);
  float dy = sdRoundedBox(p + vec2(0.0, eps), b, r) - sdRoundedBox(p - vec2(0.0, eps), b, r);
  vec2 g = vec2(dx, dy);
  float len = length(g);
  return len > 0.0001 ? g / len : vec2(0.0, -1.0);
}

vec3 boostSaturation(vec3 c, float sat) {
  float luma = dot(c, vec3(0.2126, 0.7152, 0.0722));
  return clamp(mix(vec3(luma), c, sat), 0.0, 1.0);
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 halfSize = uSize * 0.5;
  float rad = min(uRadius, min(halfSize.x, halfSize.y));
  vec2 localP = frag - halfSize;

  float sdf = sdRoundedBox(localP, halfSize, rad);
  float mask = 1.0 - smoothstep(-0.75, 0.75, sdf);

  // Distance inward from edge
  float dIn = max(0.0, -sdf);
  float edgeBand = clamp(min(rad, 22.0), 10.0, 22.0);
  float edgeT = clamp(1.0 - dIn / edgeBand, 0.0, 1.0);

  vec2 safeBackdrop = max(uBackdropSize, vec2(1.0));
  float pad = 1.0 / max(min(safeBackdrop.x, safeBackdrop.y) * max(uScale, 0.25), 32.0);
  vec2 uvMin = vec2(pad);
  vec2 uvMax = vec2(1.0 - pad);

  vec2 normPos = frag / max(uSize, vec2(1.0));
  vec3 col;
  float rimStrength = 0.0;

  if (edgeT > 0.005) {
    vec2 n = sdNormal(localP, halfSize, rad);
    float e2 = edgeT * edgeT;
    float dispMag = uRefraction * 14.0 * e2;
    vec2 uvBase = (uOrigin + frag - n * dispMag) / safeBackdrop;

    if (uChroma > 0.001) {
      vec2 chromaOff = (n * (1.2 * uChroma * edgeT)) / safeBackdrop;
      float r = texture(uBackdrop, clamp(uvBase + chromaOff, uvMin, uvMax)).r;
      float g = texture(uBackdrop, clamp(uvBase, uvMin, uvMax)).g;
      float b = texture(uBackdrop, clamp(uvBase - chromaOff, uvMin, uvMax)).b;
      col = vec3(r, g, b);
    } else {
      col = texture(uBackdrop, clamp(uvBase, uvMin, uvMax)).rgb;
    }

    vec2 toLight = normalize(uLight - normPos + vec2(0.0001));
    float lightAlign = clamp(dot(n, toLight) * 0.5 + 0.5, 0.0, 1.0);
    rimStrength = mix(0.28, 0.18, uDark) * (e2 * edgeT) * (0.45 + 0.85 * lightAlign);
  } else {
    vec2 uvBase = (uOrigin + frag) / safeBackdrop;
    col = texture(uBackdrop, clamp(uvBase, uvMin, uvMax)).rgb;
  }

  // Boost vibrancy slightly like Apple vibrancy materials
  col = boostSaturation(col, 1.15);

  // Mix glass tint
  col = mix(col, uTint.rgb, clamp(uTint.a, 0.0, 1.0));
  col += vec3(rimStrength);

  // Soft top specular gradient fading over top 35%
  float topGrad = clamp(1.0 - (normPos.y / 0.35), 0.0, 1.0);
  float specAlpha = mix(0.16, 0.10, uDark) * topGrad * topGrad;
  col += vec3(specAlpha);

  col = clamp(col, 0.0, 1.0);
  // Premultiplied alpha output (single exit for impellerc compatibility)
  fragColor = vec4(col * mask, mask);
}
