#version 460 core

#include <flutter/runtime_effect.glsl>

// Auto-bound by Flutter Impeller ImageFilter.shader:
// float indices 0..1: size of the bound backdrop texture in physical pixels.
uniform vec2 uSize;

// Custom uniforms (float indices 2..15):
// 2..5: widget bounds in physical pixels (left, top, width, height)
uniform vec4 uRect;
// 6: corner radius in physical pixels
uniform float uRadius;
// 7: refraction strength (0.0..1.0)
uniform float uRefraction;
// 8: chromatic dispersion strength (0.0..1.0)
uniform float uChromatic;
// 9: convex lens magnification (0.0..0.18)
uniform float uMagnify;
// 10..13: glass tint RGBA (unpremultiplied)
uniform vec4 uTint;
// 14: 1.0 in dark mode, 0.0 in light mode
uniform float uIsDark;
// 15: specular rim intensity (0.0..1.5)
uniform float uSpecular;

// Auto-bound by Flutter Impeller ImageFilter.shader:
uniform sampler2D uTexture;

out vec4 fragColor;

// Signed distance to a rounded rectangle centered at origin with half-extents `b`
// and corner radius `r`. Negative inside, 0 on boundary, positive outside.
float sdRoundedBox(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + vec2(r);
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

// Analytical gradient (outward unit normal) of the rounded-box SDF.
vec2 sdRoundedBoxNormal(vec2 p, vec2 b, float r) {
  vec2 s = sign(p);
  vec2 q = abs(p) - b + vec2(r);
  vec2 g;
  if (q.x > 0.0 && q.y > 0.0) {
    g = normalize(q);
  } else if (q.x > q.y) {
    g = vec2(1.0, 0.0);
  } else {
    g = vec2(0.0, 1.0);
  }
  return g * s;
}

void main() {
  vec2 fragCoord = FlutterFragCoord().xy;
  vec2 safeSize = max(uSize, vec2(1.0));
  vec2 baseUv = clamp(fragCoord / safeSize, vec2(0.001), vec2(0.999));

  vec2 rectPos = uRect.xy;
  vec2 rectSize = max(uRect.zw, vec2(2.0));
  vec2 halfSize = rectSize * 0.5;
  vec2 center = rectPos + halfSize;
  float radius = clamp(uRadius, 1.0, min(halfSize.x, halfSize.y));

  vec2 p = fragCoord - center;
  float d = sdRoundedBox(p, halfSize, radius);

  // Outside the clipped glass shape: pass through untouched (no early return
  // so shader compiles cleanly across Vulkan, Metal, GLES, and D3D/Windows).
  if (d > 1.0) {
    fragColor = texture(uTexture, baseUv);
  } else {
    // Broad optical glass bevel that visibly bends backdrop light around the rim.
    float minDim = min(halfSize.x, halfSize.y);
    float bevel = clamp(min(minDim * 0.76, max(radius * 0.85, 22.0)), 8.0, 58.0);

    // 0.0 in the flat optical center -> 1.0 right at the curved meniscus edge.
    float edgeT = clamp(1.0 + d / bevel, 0.0, 1.0);
    float slope = edgeT * edgeT * (3.0 - 2.0 * edgeT);
    float rimCurve = pow(slope, 1.65);

    vec2 normal = sdRoundedBoxNormal(p, halfSize, radius);

    // Convex glass dome magnification + pronounced Snell meniscus edge bend.
    vec2 centerPull = -p * (uMagnify * 0.36) * (1.0 - 0.30 * slope);
    float displacePx = uRefraction * bevel * 1.48 * rimCurve;
    vec2 refractedCoord = fragCoord + centerPull - normal * displacePx;

    // Prismatic RGB chromatic dispersion along the curved bevel (3-tap fast RGB split).
    float chromaPx = uChromatic * 6.8 * rimCurve;
    vec2 uvR = clamp((refractedCoord + normal * chromaPx) / safeSize, vec2(0.001), vec2(0.999));
    vec2 uvG = clamp(refractedCoord / safeSize, vec2(0.001), vec2(0.999));
    vec2 uvB = clamp((refractedCoord - normal * chromaPx) / safeSize, vec2(0.001), vec2(0.999));

    vec4 sampleG = texture(uTexture, uvG);
    float r = texture(uTexture, uvR).r;
    float g = sampleG.g;
    float b = texture(uTexture, uvB).b;
    vec3 refracted = vec3(r, g, b);

    // Crystal-clear glass tint (keeps refracted icons & artwork razor-sharp).
    vec3 glassColor = mix(refracted, uTint.rgb, clamp(uTint.a, 0.0, 0.85));

    // Two-light Apple Liquid Glass specular rim (opposing diagonal light arcs).
    vec2 lightDir = normalize(vec2(-0.62, -0.78));
    float ndl = dot(normal, lightDir);
    float primaryArc = pow(max(ndl, 0.0), 2.6);
    float bounceArc = pow(max(-ndl, 0.0), 3.4) * 0.68;

    float rimBand = smoothstep(0.56, 0.99, edgeT);
    float sideGlow = smoothstep(0.30, 0.98, edgeT) * 0.18;

    // Subtle top Fresnel sheen across upper half of the glass capsule.
    float topSheen = smoothstep(0.18, -0.95, p.y / max(halfSize.y, 1.0)) *
                     (uIsDark > 0.5 ? 0.08 : 0.16);

    float specStrength = uSpecular * (uIsDark > 0.5 ? 0.54 : 0.68);
    vec3 specColor = vec3(1.0);
    glassColor += specColor * (rimBand * (primaryArc + bounceArc) * specStrength + sideGlow * uSpecular * 0.24 + topSheen);

    // Premultiplied alpha output required by Flutter shaders.
    fragColor = vec4(clamp(glassColor, 0.0, 1.0), 1.0);
  }
}
