#version 460 core

#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uPixelScale;
uniform float uColorLevels;
uniform float uDitherOn;
uniform float uScanlinesOn;
uniform float uGlitchOn;
uniform float uTime;
uniform float uDpr;
uniform sampler2D uTexture;

out vec4 fragColor;

float hash12(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * 0.1031);
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.x + p3.y) * p3.z);
}

float bayer2(vec2 c) {
  float x = mod(floor(c.x), 2.0);
  float y = mod(floor(c.y), 2.0);
  return x * 2.0 + y * 3.0 - 4.0 * x * y;
}

float bayer4(vec2 coord) {
  vec2 lo = mod(floor(coord), 2.0);
  vec2 hi = floor(mod(floor(coord), 4.0) * 0.5);
  return 4.0 * bayer2(lo) + bayer2(hi);
}

void main() {
  vec2 fragCoord = FlutterFragCoord().xy;
  vec2 safeSize = max(uSize, vec2(1.0));
  float scale = max(1.0, uPixelScale);

  // Low-res grid cell coordinates matching offscreen canvas pixels.
  vec2 lowSize = max(vec2(1.0), floor(safeSize / scale));
  vec2 lowCoord = floor(fragCoord / scale);
  vec2 uv = clamp((lowCoord + 0.5) * scale / safeSize, vec2(0.001), vec2(0.999));

  vec3 cacheTint = vec3(0.0);
  float cacheMix = 0.0;
  float chromaShift = 0.0;

  // Real UV-displaced macroblock copy, sync-slip RGB tear & cache sliver glitches.
  if (uGlitchOn > 0.5) {
    // Slot 0: displaced macroblock copy (rare ~0.5% duty window)
    float w0 = floor(uTime * 5.5);
    float active0 = step(0.995, hash12(vec2(w0, 1.0)));
    if (active0 > 0.5) {
      vec2 boxMin = vec2(
        0.10 + hash12(vec2(w0, 2.0)) * 0.72,
        0.10 + hash12(vec2(w0, 3.0)) * 0.72
      ) * lowSize;
      vec2 boxDim = vec2(
        8.0 + floor(hash12(vec2(w0, 4.0)) * 14.0),
        4.0 + floor(hash12(vec2(w0, 5.0)) * 7.0)
      );
      if (lowCoord.x >= boxMin.x && lowCoord.x < boxMin.x + boxDim.x &&
          lowCoord.y >= boxMin.y && lowCoord.y < boxMin.y + boxDim.y) {
        float dirX = hash12(vec2(w0, 6.0)) < 0.5 ? -1.0 : 1.0;
        float dirY = hash12(vec2(w0, 7.0)) < 0.5 ? -1.0 : 1.0;
        vec2 delta = vec2(
          dirX * (5.0 + floor(hash12(vec2(w0, 8.0)) * 10.0)),
          dirY * (2.0 + floor(hash12(vec2(w0, 9.0)) * 4.0))
        ) * scale / safeSize;
        uv = clamp(uv + delta, vec2(0.001), vec2(0.999));
        chromaShift = (1.5 * scale) / safeSize.x;
      }
    }

    // Slot 1: horizontal sync-slip tear band with RGB chromatic aberration (rare ~0.7% duty window)
    float w1 = floor(uTime * 6.0);
    float active1 = step(0.993, hash12(vec2(w1, 11.0)));
    if (active1 > 0.5) {
      float tearY = (0.12 + hash12(vec2(w1, 12.0)) * 0.76) * lowSize.y;
      float tearH = 2.0 + floor(hash12(vec2(w1, 13.0)) * 4.0);
      if (lowCoord.y >= tearY && lowCoord.y < tearY + tearH) {
        float dirX = hash12(vec2(w1, 14.0)) < 0.5 ? -1.0 : 1.0;
        float dxPx = 3.0 + floor(hash12(vec2(w1, 15.0)) * 7.0);
        float dx = dirX * dxPx * scale / safeSize.x;
        uv.x = clamp(uv.x + dx, 0.001, 0.999);
        chromaShift = max(chromaShift, (2.4 * scale) / safeSize.x);
      }
    }

    // Slot 2: interlaced thin jitter slices (gated behind rare burst) + cache sliver
    float w2 = floor(uTime * 6.5);
    float sliceBurst = step(0.994, hash12(vec2(w2, 19.0)));
    if (sliceBurst > 0.5) {
      float sliceY = floor(lowCoord.y / 3.0);
      float sliceRoll = hash12(vec2(sliceY, w2));
      if (sliceRoll > 0.965) {
        float dirS = hash12(vec2(sliceY + 3.0, w2)) < 0.5 ? -1.0 : 1.0;
        uv.x = clamp(uv.x + dirS * (2.0 * scale) / safeSize.x, 0.001, 0.999);
        chromaShift = max(chromaShift, (1.8 * scale) / safeSize.x);
      }
    }

    float active2 = step(0.996, hash12(vec2(w2, 21.0)));
    if (active2 > 0.5) {
      vec2 cMin = vec2(
        0.12 + hash12(vec2(w2, 22.0)) * 0.72,
        0.12 + hash12(vec2(w2, 23.0)) * 0.72
      ) * lowSize;
      vec2 cDim = vec2(
        6.0 + floor(hash12(vec2(w2, 24.0)) * 8.0),
        2.0 + floor(hash12(vec2(w2, 25.0)) * 2.0)
      );
      if (lowCoord.x >= cMin.x && lowCoord.x < cMin.x + cDim.x &&
          lowCoord.y >= cMin.y && lowCoord.y < cMin.y + cDim.y) {
        float tintRoll = hash12(vec2(w2, 26.0));
        cacheTint = tintRoll < 0.42
            ? vec3(0.10, 0.78, 0.85)
            : (tintRoll < 0.84 ? vec3(0.84, 0.14, 0.24) : vec3(0.82, 0.86, 0.90));
        cacheMix = 0.36;
      }
    }
  }

  vec4 centerCol = texture(uTexture, uv);
  vec3 sampledRgb = centerCol.rgb;
  if (chromaShift > 0.0) {
    vec2 uvR = clamp(uv + vec2(chromaShift, 0.0), vec2(0.001), vec2(0.999));
    vec2 uvB = clamp(uv - vec2(chromaShift, 0.0), vec2(0.001), vec2(0.999));
    sampledRgb = vec3(
      texture(uTexture, uvR).r,
      centerCol.g,
      texture(uTexture, uvB).b
    );
  }
  vec4 col = vec4(sampledRgb, centerCol.a);
  col.rgb = mix(col.rgb, cacheTint, cacheMix);

  // Per-pixel 4x4 Bayer ordered dithering + color palette quantization.
  if (uColorLevels > 1.5) {
    float stepVal = 1.0 / (uColorLevels - 1.0);
    vec3 rgb = col.rgb;
    if (uDitherOn > 0.5) {
      float b = (bayer4(lowCoord) / 16.0 - 0.5) * stepVal * 0.94;
      rgb = clamp(rgb + vec3(b), 0.0, 1.0);
    }
    col.rgb = floor(rgb / stepVal + 0.5) * stepVal;
  } else if (uDitherOn > 0.5) {
    float b = (bayer4(lowCoord) / 16.0 - 0.5) * 0.055;
    col.rgb = clamp(col.rgb + vec3(b), 0.0, 1.0);
  }

  // Crisp CRT horizontal scanline mask (every 3rd logical pixel row).
  if (uScanlinesOn > 0.5 && mod(floor(fragCoord.y / max(1.0, uDpr)), 3.0) < 1.0) {
    col.rgb *= 0.84;
  }

  fragColor = vec4(clamp(col.rgb, 0.0, 1.0), col.a);
}
