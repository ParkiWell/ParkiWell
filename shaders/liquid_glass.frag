#version 460 core
#include <flutter/runtime_effect.glsl>

// Liquid glass in one pass over the backdrop. The surface is a flat slab
// with a rounded bevel, and an optional droplet that melts into the slab.
// The bevel bends the backdrop and mirrors a soft studio light, so the glass
// keeps its depth over a plain background. All lengths are physical pixels.

precision highp float;

uniform vec2 uSize;       // Set by the engine: size of the backdrop texture.
uniform vec4 uRect;       // Glass bounds in the backdrop: x, y, width, height.
uniform float uRadius;    // Corner radius.
uniform float uBevel;     // Width of the curved edge.
uniform float uRefract;   // Displacement at the outermost edge.
uniform float uBlur;      // Radius of the frosting.
uniform vec4 uTint;       // Straight-alpha tint.
uniform float uSaturate;
uniform float uRim;       // Strength of the edge light.
uniform float uDark;      // 1 in dark mode.
uniform float uAdapt;     // How far the tint thickens over a hard backdrop.
uniform vec4 uDrop;       // Droplet center and half size. Zero width is none.
uniform float uLift;      // 0 resting in the slab, 1 lifted off it.
uniform vec4 uDropTint;

uniform sampler2D uBackdrop;

out vec4 fragColor;

const int kTaps = 30;
const vec2 kLight = vec2(-0.55, -0.83);

vec3 backdrop(vec2 p) {
  // Clamp inside the texture so a bar at the screen edge never samples
  // transparent pixels.
  vec2 uv = clamp(p, vec2(1.0), uSize - 1.0) / uSize;
#if defined(IMPELLER_TARGET_OPENGLES) && !defined(IMPELLER_OPENGLES_UNFLIPPED_DEPRECATED)
  uv.y = 1.0 - uv.y;
#endif
  return texture(uBackdrop, uv).rgb;
}

float roundedBox(vec2 p, vec2 halfSize, float r) {
  vec2 q = abs(p) - halfSize + r;
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

float luminance(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }

float slab(vec2 frag) {
  vec2 halfSize = uRect.zw * 0.5;
  return roundedBox(frag - uRect.xy - halfSize, halfSize,
                    min(uRadius, min(halfSize.x, halfSize.y)));
}

float droplet(vec2 frag) {
  if (uDrop.z < 1.0) return 1e4;
  return roundedBox(frag - uDrop.xy, uDrop.zw, min(uDrop.z, uDrop.w));
}

// The two shapes join with a smooth neck, as two drops of water do.
float body(vec2 frag) {
  float a = slab(frag);
  float b = droplet(frag);
  float k = 0.45 * uBevel * uLift + 0.001;
  float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
  return mix(b, a, h) - k * h * (1.0 - h);
}

vec2 slope(float here, float right, float down) {
  vec2 n = vec2(right - here, down - here);
  float l = length(n);
  return l > 0.0001 ? n / l : vec2(0.0);
}

float bendAt(float d, float bevel) {
  float inv = 1.0 - clamp(-d / bevel, 0.0, 1.0);
  return 1.0 - sqrt(max(1.0 - inv * inv, 0.0));
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  float d = body(frag);
  if (d > 1.0) {
    // A lifted droplet shades the content just outside the slab.
    float shade = uLift * 0.16 * smoothstep(uBevel * 1.5, 0.0, droplet(frag - vec2(0.0, uBevel * 0.25)));
    fragColor = vec4(backdrop(frag) * (1.0 - shade), 1.0);
    return;
  }
  vec2 n = slope(d, body(frag + vec2(1.0, 0.0)), body(frag + vec2(0.0, 1.0)));
  float bend = bendAt(d, uBevel);

  float drop = droplet(frag);
  vec2 dn = slope(drop, droplet(frag + vec2(1.0, 0.0)), droplet(frag + vec2(0.0, 1.0)));
  float inDrop = 1.0 - smoothstep(-1.0, 1.0, drop);
  float dropBend = inDrop * bendAt(drop, uBevel * 0.8);

  vec2 source = frag - n * bend * uRefract - dn * dropBend * uRefract * (0.35 + 0.5 * uLift);
  source = mix(source, uDrop.xy + (source - uDrop.xy) * 0.88, inDrop * uLift);

  // Frosting: a disk of samples, turned by a different angle at each pixel so
  // that no ghost edges form. The samples split by color toward the rim, as
  // thick glass does.
  float turn = fract(52.9829189 * fract(dot(frag, vec2(0.06711056, 0.00583715)))) * 6.2831853;
  float spread = uBlur * mix(1.0, 0.25, inDrop * uLift);
  vec2 split = n * bend * uRefract * 0.30 + dn * dropBend * uRefract * 0.22;
  float prism = smoothstep(0.05, 0.45, max(bend, dropBend));
  vec3 color = vec3(0.0);
  vec3 weight = vec3(0.0);
  for (int i = 0; i < kTaps; i++) {
    float f = (float(i) + 0.5) / float(kTaps);
    float a = float(i) * 2.3999632 + turn;
    // Color separates only where the surface is steep.
    float fan = 2.0 * (f - 0.5) * prism;
    vec3 w = vec3(1.0 + fan, 1.0, 1.0 - fan);
    w *= 1.25 - f;
    vec2 at = source + vec2(cos(a), sin(a)) * sqrt(f) * spread + split * (f - 0.5);
    color += backdrop(at) * w;
    weight += w;
  }
  color /= weight;

  float l = luminance(color);
  color = clamp(mix(vec3(l), color, uSaturate), 0.0, 1.0);

  // The tint thickens over a backdrop that would fight the labels: dark
  // content in light mode and bright content in dark mode.
  float conflict = mix(1.0 - l, l, uDark);
  float alpha = uTint.a + (1.0 - uTint.a) * smoothstep(0.25, 1.0, conflict) * uAdapt;
  color = mix(color, uTint.rgb, alpha);
  // Light pools at the bottom of a clear slab: a cool band low in the glass
  // and a faint lift near the top.
  float height = clamp((frag.y - uRect.y) / uRect.w, 0.0, 1.0);
  float along = clamp((frag.x - uRect.x) / uRect.z, 0.0, 1.0);
  vec3 cool = mix(vec3(0.36, 0.60, 1.0), vec3(0.36, 0.90, 0.92), along);
  float pool = smoothstep(0.35, 1.0, height) * (0.45 + 0.55 * bend);
  color = mix(color, cool, pool * mix(0.15, 0.12, uDark));
  color += (1.0 - smoothstep(0.0, 0.5, height)) * mix(0.03, 0.05, uDark);

  color = mix(color, uDropTint.rgb, uDropTint.a * inDrop);

  // The rim: a hairline of shade just inside a hairline of light. Light
  // enters at the upper left and leaves at the lower right, so those two arcs
  // are the brightest.
  float facing = dot(n, kLight);
  float line = smoothstep(-3.0, -1.5, d) * (1.0 - smoothstep(-0.8, 0.5, d));
  float inner = smoothstep(-9.0, -4.5, d) * (1.0 - smoothstep(-4.0, -2.2, d));
  color -= inner * mix(vec3(0.16, 0.115, 0.045), vec3(0.06), uDark) * (1.0 - 0.55 * max(facing, 0.0));
  color += bend * bend * max(facing, 0.0) * 0.20 * uRim;
  color += line * (0.30 + 0.9 * pow(abs(facing), 1.6)) * uRim;

  // The droplet has its own rim, faint at rest and full when lifted.
  float dropFacing = dot(dn, kLight);
  float dropLine = smoothstep(-3.2, -1.4, drop) * (1.0 - smoothstep(-0.9, 0.5, drop));
  float dropRim = mix(0.62, 1.0, uLift) * uRim;
  color += dropLine * (0.12 + 0.88 * pow(abs(dropFacing), 1.7)) * dropRim;
  color += dropBend * dropBend * max(dropFacing, 0.0) * 0.26 * dropRim;
  color -= dropBend * max(-dropFacing, 0.0) * 0.09 * vec3(1.0, 0.75, 0.35);

  // Antialias against the untouched backdrop.
  float cover = 1.0 - smoothstep(-0.5, 0.9, d);
  if (cover < 1.0) color = mix(backdrop(frag), color, cover);
  fragColor = vec4(clamp(color, 0.0, 1.0), 1.0);
}
