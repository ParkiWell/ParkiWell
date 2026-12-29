#version 460 core
#include <flutter/runtime_effect.glsl>

// The ParkiWell mark as a solid object. Each stroke is a round tube,
// ray-marched through a baked distance map, so the mark turns with real
// depth, overlap, and reflections.

precision highp float;

uniform vec2 uSize;
uniform vec2 uTilt;       // Yaw and pitch in radians.
uniform float uGrow;      // 0 nothing, 1 the whole mark.
uniform vec3 uPulse;      // Ripple: x, y of its center, and its radius.
uniform float uPulseAmp;
uniform vec4 uBody;       // Base color of the tubes.
uniform vec4 uSky;        // Reflected from above.
uniform vec4 uGround;     // Reflected from below.
uniform vec4 uGlow;       // The growing tip and the rim.

uniform sampler2D uField;

out vec4 fragColor;

const float kTexels = 384.0;
const float kRange = 0.24;       // Twice RANGE in build-logo-field.py.
const float kHalfWidth = 0.0225; // Stroke half width in the map.
const float kTube = 0.0285;      // Drawn radius. Fuller than the flat mark.

vec3 texel(vec2 cell) {
  return texture(uField, (cell + 0.5) / kTexels).rgb;
}

float decode(vec3 s) {
  return ((s.r * 65280.0 + s.b * 255.0) / 65535.0 - 0.5) * kRange;
}

// Interpolates decoded values. The low byte wraps, so filtering the raw
// texture would tear.
vec2 field(vec2 p) {
  vec2 q = clamp(p + 0.5, 0.004, 0.996) * kTexels - 0.5;
  vec2 cell = floor(q);
  // One sample is exact enough away from a surface.
  vec3 near = texel(cell);
  float rough = decode(near);
  if (rough < -0.03) return vec2(rough + 0.003, near.g);
  vec2 f = q - cell;
  vec3 a = near;
  vec3 b = texel(cell + vec2(1.0, 0.0));
  vec3 c = texel(cell + vec2(0.0, 1.0));
  vec3 d = texel(cell + vec2(1.0, 1.0));
  float dist = mix(mix(decode(a), decode(b), f.x), mix(decode(c), decode(d), f.x), f.y);
  float walk = mix(mix(a.g, b.g, f.x), mix(c.g, d.g, f.x), f.y);
  return vec2(dist, walk);
}

float tubeRadius(vec2 p) {
  float ring = (length(p - uPulse.xy) - uPulse.z) / 0.055;
  return kTube * (1.0 + uPulseAmp * exp(-ring * ring));
}

float solid(vec3 p) {
  vec2 s = field(p.xy);
  float core = max(kHalfWidth - s.x, 0.0);
  float tube = length(vec2(core, p.z)) - tubeRadius(p.xy);
  // The cut that hides the part not drawn yet. Its scale turns map distance
  // along the stroke into length.
  float cut = (s.y - uGrow * 1.06) * 1.4;
  return max(tube, cut);
}

vec3 toObject(vec3 v) {
  float cy = cos(uTilt.x), sy = sin(uTilt.x);
  float cp = cos(uTilt.y), sp = sin(uTilt.y);
  v = vec3(v.x, cp * v.y + sp * v.z, -sp * v.y + cp * v.z);
  return vec3(cy * v.x - sy * v.z, v.y, sy * v.x + cy * v.z);
}

vec3 toView(vec3 v) {
  float cy = cos(uTilt.x), sy = sin(uTilt.x);
  float cp = cos(uTilt.y), sp = sin(uTilt.y);
  v = vec3(cy * v.x + sy * v.z, v.y, -sy * v.x + cy * v.z);
  return vec3(v.x, cp * v.y - sp * v.z, sp * v.y + cp * v.z);
}

// A studio: open sky, a dark floor, and two soft lamps.
vec3 studio(vec3 d) {
  float up = -d.y;
  vec3 color = mix(uGround.rgb, uSky.rgb, smoothstep(-0.75, 0.65, up));
  float lamp = smoothstep(0.52, 0.72, dot(d, normalize(vec3(-0.55, -0.72, 0.42))));
  float strip = smoothstep(0.80, 0.90, dot(d, normalize(vec3(0.86, -0.10, 0.50))));
  return color + lamp * 0.95 + strip * 0.55;
}

void main() {
  vec2 uv = (FlutterFragCoord().xy - 0.5 * uSize) / min(uSize.x, uSize.y);
  float pixel = 1.0 / min(uSize.x, uSize.y);

  vec3 eye = toObject(vec3(uv * 0.5, 2.2));
  vec3 look = toObject(normalize(vec3(uv * 0.5, -2.2)));
  float travel = 1.76;
  float nearest = 1.0;
  float nearestTravel = travel;
  float hit = 0.0;
  for (int i = 0; i < 52; i++) {
    vec3 p = eye + look * travel;
    float d = solid(p);
    if (d < nearest) {
      nearest = d;
      nearestTravel = travel;
    }
    if (d < 0.0006) {
      hit = 1.0;
      break;
    }
    travel += max(d * 0.82, 0.0009);
    if (travel > 2.66) break;
  }

  // Outside the outline, the nearest pass of the ray gives a soft edge. Its
  // color comes from that point too, so the edge has no stray outline.
  float cover = hit > 0.5 ? 1.0 : 1.0 - smoothstep(0.0, pixel * 1.6, nearest);
  if (hit < 0.5) travel = nearestTravel;
  vec3 color = vec3(0.0);
  if (cover > 0.001) {
    vec3 p = eye + look * travel;
    const vec2 e = vec2(0.0052, 0.0);
    vec3 n = normalize(vec3(
      solid(p + e.xyy) - solid(p - e.xyy),
      solid(p + e.yxy) - solid(p - e.yxy),
      solid(p + e.yyx) - solid(p - e.yyx)));
    n = toView(n);
    vec3 view = vec3(0.0, 0.0, 1.0);
    float facing = clamp(n.z, 0.0, 1.0);
    float fresnel = pow(1.0 - facing, 3.0);
    vec3 mirror = studio(reflect(-view, n));
    float lit = clamp(dot(n, normalize(vec3(-0.42, -0.70, 0.58))) * 0.62 + 0.38, 0.0, 1.0);

    // Pearl: a white core whose shade is a saturated blue, with a film that
    // shifts between blue, violet, and aqua as the surface turns.
    float film = n.x * 0.9 + n.y * 1.3 + p.x * 1.6 - p.y * 1.1 + uTilt.x * 1.2;
    vec3 sheen = 0.5 + 0.5 * cos(6.2831853 * (film * 0.55 + vec3(0.02, 0.24, 0.40)));
    sheen = mix(vec3(0.36, 0.62, 1.0), vec3(0.62, 0.97, 1.0), sheen.g) + vec3(0.18, 0.0, 0.05) * sheen.r;
    vec3 body = mix(uGround.rgb, uBody.rgb, smoothstep(0.02, 0.78, lit));
    body = mix(body, body * sheen * 1.12, 0.62 * (1.0 - facing * 0.55));
    color = mix(body, mirror, 0.10 + 0.42 * fresnel);
    float spark = pow(clamp(dot(reflect(-view, n), normalize(vec3(-0.50, -0.66, 0.56))), 0.0, 1.0), 26.0);
    color += spark * 0.75;
    // Strokes that dip behind others lose a little light.
    color *= 0.90 + 0.10 * smoothstep(-0.12, 0.10, toView(p).z);

    float tip = field(p.xy).y - uGrow;
    float growing = 1.0 - smoothstep(0.92, 1.0, uGrow);
    color += uGlow.rgb * growing * (1.6 * exp(-tip * tip * 900.0) + 0.25);
    float ring = (length(p.xy - uPulse.xy) - uPulse.z) / 0.06;
    color += uGlow.rgb * uPulseAmp * 1.5 * exp(-ring * ring);
  }

  fragColor = vec4(clamp(color, 0.0, 1.0) * cover, cover);
}
