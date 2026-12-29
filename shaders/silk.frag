#version 460 core
#include <flutter/runtime_effect.glsl>

// Slow folds of lit silk, the ParkiWell signature surface. Several
// domain-warped sine sheets form a height field, and its slope is lit from
// the upper left.

precision highp float;

uniform vec2 uSize;
uniform float uTime;
uniform vec2 uTouch;     // 0..1 across the surface.
uniform float uPress;    // 0..1, how strongly the touch lifts the cloth.
uniform float uCalm;     // 0 lively, 1 smooth.
uniform float uHorizon;  // Fraction of the height where the silk fades out.
uniform float uPhase;    // Advances with each step so the folds rearrange.
uniform vec4 uBase;      // Canvas color.
uniform vec4 uDeep;
uniform vec4 uMid;
uniform vec4 uLight;
uniform vec4 uAccent;
uniform float uFloor;    // Brightness of a fold in full shade.
uniform float uGloss;    // Strength of the highlight.
uniform vec3 uBloom;     // Center (0..1) and radius, in widths, of the opening.

out vec4 fragColor;

float field(vec2 p, float t) {
  float amp = mix(1.0, 0.55, uCalm);
  vec2 q = p;
  q.y += 0.34 * amp * sin(q.x * 1.35 + t * 0.55 + uPhase);
  q.x += 0.26 * amp * sin(q.y * 1.9 - t * 0.38 + uPhase * 0.7);
  q.y += 0.16 * amp * sin(q.x * 2.7 - t * 0.43);
  float h = sin(q.y * 3.1 + q.x * 1.1 + t * 0.25);
  h += 0.45 * sin(q.y * 6.3 - q.x * 1.7 + t * 0.31 + uPhase);
  h += 0.13 * sin(q.y * 12.0 + q.x * 3.0 - t * 0.5);
  return h;
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 uv = frag / uSize;
  float aspect = uSize.y / uSize.x;
  vec2 p = vec2(uv.x, uv.y * aspect) * 1.25;
  // The cloth hangs on a diagonal.
  p = mat2(0.88, -0.47, 0.47, 0.88) * p;

  float t = uTime;
  vec2 touch = vec2(uTouch.x, uTouch.y * aspect);
  vec2 toTouch = vec2(uv.x, uv.y * aspect) - touch;
  float dist = length(toTouch);
  float ripple = uPress * exp(-dist * 4.5) * sin(dist * 22.0 - t * 5.0) * 0.16;

  const float e = 0.006;
  float h = field(p, t) + ripple * 6.0;
  float hx = field(p + vec2(e, 0.0), t) + ripple * 6.0;
  float hy = field(p + vec2(0.0, e), t) + ripple * 6.0;
  vec3 n = normalize(vec3((h - hx) / e, (h - hy) / e, 9.0));
  vec3 light = normalize(vec3(-0.45, -0.62, 0.64));
  float diffuse = clamp(dot(n, light), 0.0, 1.0);
  float gloss = pow(clamp(dot(reflect(-light, n), vec3(0.0, 0.0, 1.0)), 0.0, 1.0), 14.0);

  float fold = h * 0.32 + 0.5;
  vec3 color = mix(uDeep.rgb, uMid.rgb, smoothstep(0.05, 0.62, fold));
  color = mix(color, uLight.rgb, smoothstep(0.55, 1.05, fold));
  float teal = smoothstep(0.45, 1.0, sin(p.x * 1.7 - p.y * 0.9 + t * 0.12 + uPhase) * 0.5 + 0.5);
  color = mix(color, uAccent.rgb, teal * 0.5 * smoothstep(0.15, 0.8, fold));
  // Shade shifts toward the deep color, so a dark fold stays blue and never
  // turns gray.
  color = mix(mix(uDeep.rgb, color, uFloor), color, diffuse);
  color *= 0.88 + 0.2 * diffuse;
  color += gloss * uGloss;

  // The hem: a soft wave where the cloth meets the canvas.
  float hem = uHorizon + 0.045 * sin(uv.x * 4.2 + t * 0.4 + uPhase) +
      0.02 * sin(uv.x * 9.0 - t * 0.55);
  float cover = 1.0 - smoothstep(hem - 0.20, hem, uv.y);
  cover *= cover;
  // The opening spreads out from the mark. Its edge follows the folds and
  // carries a line of light.
  vec2 fromBloom = vec2(uv.x, uv.y * aspect) - vec2(uBloom.x, uBloom.y * aspect);
  float angle = atan(fromBloom.y, fromBloom.x);
  float reach = length(fromBloom) + 0.05 * sin(angle * 3.0 + t * 1.6) +
      0.03 * sin(angle * 5.0 - t * 2.1) + 0.05 * h * 0.4;
  float open = 1.0 - smoothstep(uBloom.z - 0.34, uBloom.z, reach);
  float edge = open * (1.0 - open) * 4.0;
  cover *= open;
  color += uLight.rgb * edge * 0.35;
  // Ordered noise hides banding in the long gradients.
  float grain = fract(sin(dot(frag, vec2(12.9898, 78.233))) * 43758.5453) - 0.5;
  color += grain * 0.012;
  fragColor = vec4(clamp(mix(uBase.rgb, color, cover), 0.0, 1.0), 1.0);
}
