#version 460 core

#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform vec2 uCenter;
uniform float uProjScale;
uniform float uIsOrtho;
uniform float uPixelScale;
uniform float uTime;

uniform float uCamX;
uniform float uCamY;
uniform float uCamZ;

uniform float uFwdX;
uniform float uFwdY;
uniform float uFwdZ;

uniform float uRightX;
uniform float uRightZ;

uniform float uUpX;
uniform float uUpY;
uniform float uUpZ;

uniform float uSlabHalf;
uniform float uSlabY;

uniform float uVoidR;
uniform float uVoidG;
uniform float uVoidB;

uniform float uWallR;
uniform float uWallG;
uniform float uWallB;

uniform float uAccentR;
uniform float uAccentG;
uniform float uAccentB;

uniform float uTlFrames;
uniform float uTlBoard;
uniform float uTlClock;

uniform sampler2D uTimeline;

out vec4 fragColor;

const float CLEAR_R = 16.5;
const float RAMP_SEC = 42.0;
const float DILATION_LEN = 55.0;
const float BASE_MOVES_PER_SEC = 1.35;

float sdMengerCathedral(vec3 p) {
  vec3 z = p / 54.0;
  float d = -1e5;
  float s = 1.0;
  for (int i = 0; i < 5; i++) {
    vec3 a = mod(z * s, 2.0) - 1.0;
    s *= 3.0;
    vec3 r = abs(1.0 - 3.0 * abs(a));
    float da = max(r.x, r.y);
    float db = max(r.y, r.z);
    float dc = max(r.z, r.x);
    float c = (min(da, min(db, dc)) - 1.0) / s;
    d = max(d, c);
  }
  float cavity = CLEAR_R - max(abs(p.x), max(abs(p.y), abs(p.z)));
  return max(d * 54.0, cavity);
}

vec3 calcNormal(vec3 p) {
  const float h = 0.04;
  vec2 k = vec2(1.0, -1.0);
  return normalize(
    k.xyy * sdMengerCathedral(p + k.xyy * h) +
    k.yyx * sdMengerCathedral(p + k.yyx * h) +
    k.yxy * sdMengerCathedral(p + k.yxy * h) +
    k.xxx * sdMengerCathedral(p + k.xxx * h)
  );
}

float hash31(vec3 p) {
  vec3 q = fract(p * vec3(0.1031, 0.1030, 0.0973));
  q += dot(q, q.yxz + 33.33);
  return fract((q.x + q.y) * q.z);
}

// Reconstructs the 3D centre of a single fractal goban tile so every pixel on
// that copy shares the exact same dilated clock (no intra-board time shear).
vec3 tileCenter3D(vec3 pHit, vec3 n, int faceAxis, vec2 tileIdx, float cell) {
  vec2 uvC = tileIdx * cell;
  vec3 pIn = pHit - n * 0.08;
  if (faceAxis == 0) {
    float yQ = floor(pIn.y / 2.0 + 0.5) * 2.0;
    return vec3(uvC.x, yQ, uvC.y);
  } else if (faceAxis == 1) {
    float xQ = floor(pIn.x / 2.0 + 0.5) * 2.0;
    return vec3(xQ, uvC.y, uvC.x);
  } else {
    float zQ = floor(pIn.z / 2.0 + 0.5) * 2.0;
    return vec3(uvC.x, uvC.y, zQ);
  }
}

// Integrated per-copy timeline position (in frames).
// At uTlClock == 0 every copy runs synchronously at rate 1 with zero phase
// offset; over RAMP_SEC each copy's rate eases to exp(-dist / DILATION_LEN)
// while a deterministic per-cell drift smoothly desynchronizes sibling copies
// without ever moving backwards.
float evalCopyFramePos(vec3 cellCenter, int lvl) {
  if (uTlClock < 0.0) {
    return max(0.0, uTlFrames - 1.0);
  }
  float dist = max(0.0, length(cellCenter) - CLEAR_R) + float(lvl) * 24.0;
  float targetRate = exp(-dist / DILATION_LEN);
  float cellHash = hash31(cellCenter + vec3(float(lvl) * 17.0));

  float t1 = min(uTlClock, RAMP_SEC);
  float t2 = max(0.0, uTlClock - RAMP_SEC);
  float rampIntegral = (t1 * t1) / (2.0 * RAMP_SEC) + t2;

  float phi = t1 + (targetRate - 1.0) * rampIntegral;
  float desync = cellHash * 0.35 * targetRate * rampIntegral;
  return (phi + desync) * BASE_MOVES_PER_SEC;
}

int sampleStoneCode(float uCoord, float frameIdx) {
  float vCoord = (frameIdx + 0.5) / max(1.0, uTlFrames);
  float raw = texture(uTimeline, vec2(uCoord, vCoord)).r;
  return int(floor(raw * (255.0 / 63.0) + 0.5));
}

vec3 stonePalette(int code, vec3 accentCol, bool isLightWall) {
  if (isLightWall) {
    if (code == 1) return vec3(0.07, 0.07, 0.08);
    if (code == 2) return vec3(0.95, 0.95, 0.93);
    if (code == 3) return accentCol;
    return vec3(0.42, 0.44, 0.48);
  }
  if (code == 1) return accentCol;
  if (code == 2) return vec3(0.72, 0.25, 0.88);
  if (code == 3) return vec3(0.45, 0.72, 0.24);
  return vec3(0.80, 0.44, 0.19);
}

float evalGobanLevel(
  vec2 uv,
  vec3 pHit,
  vec3 n,
  int faceAxis,
  float cell,
  int lvl,
  float pxWorld,
  vec3 accentCol,
  bool isLightWall,
  out float hoshiGlow,
  out vec4 stoneRgba
) {
  hoshiGlow = 0.0;
  stoneRgba = vec4(0.0);

  float g = cell / 9.0;
  float fade = clamp(1.0 - (pxWorld * 2.1) / g, 0.0, 1.0);
  if (fade <= 0.005) {
    return 0.0;
  }

  vec2 shifted = uv + vec2(0.5 * cell);
  vec2 tileIdx = floor(shifted / cell);
  vec2 tile = (shifted - tileIdx * cell) / g - vec2(0.5);
  float inBounds =
      step(-0.12, tile.x) * step(tile.x, 8.12) *
      step(-0.12, tile.y) * step(tile.y, 8.12);

  vec2 nearest = clamp(floor(tile + 0.5), 0.0, 8.0);
  vec2 dVec = (tile - nearest) * g;
  vec2 dCell = abs(dVec);
  float dLine = min(dCell.x, dCell.y);
  float lw = max(0.025 * g, pxWorld * 0.65);
  float line = (1.0 - smoothstep(lw * 0.5, lw * 1.45, dLine)) * inBounds * fade;

  // Canonical 9x9 hoshi star points: (2,2), (6,2), (4,4), (2,6), (6,6)
  float isHoshi = 0.0;
  if (abs(nearest.x - 4.0) < 0.1 && abs(nearest.y - 4.0) < 0.1) {
    isHoshi = 1.0;
  } else if ((abs(nearest.x - 2.0) < 0.1 || abs(nearest.x - 6.0) < 0.1) &&
             (abs(nearest.y - 2.0) < 0.1 || abs(nearest.y - 6.0) < 0.1)) {
    isHoshi = 1.0;
  }
  float dDot = max(dCell.x, dCell.y);
  float dotR = max(0.095 * g, pxWorld * 0.85);
  hoshiGlow = isHoshi * (1.0 - smoothstep(dotR * 0.5, dotR * 1.4, dDot)) * fade;

  // Subtle recessed border around each 9x9 Goban tile
  float edgeDist = min(
    min(abs(tile.x + 0.25), abs(tile.x - 8.25)),
    min(abs(tile.y + 0.25), abs(tile.y - 8.25))
  ) * g;
  float border = (1.0 - smoothstep(lw * 0.7, lw * 1.8, edgeDist)) * fade * 0.75;

  // Render animated time-dilated stones on levels 0..2.
  if (uTlFrames > 0.5 && inBounds > 0.5) {
    float baseR = 0.36 * g;
    float rDist = length(dVec);
    if (rDist < baseR + pxWorld * 1.4) {
      vec3 cCenter = tileCenter3D(pHit, n, faceAxis, tileIdx, cell);
      float fPos = evalCopyFramePos(cCenter, lvl);
      float frameA = mod(floor(fPos), uTlFrames);
      float frameB = uTlClock < 0.0 ? frameA : mod(frameA + 1.0, uTlFrames);
      float blend = uTlClock < 0.0 ? 0.0 : smoothstep(0.14, 0.86, fract(fPos));

      float bMax = max(1.0, uTlBoard - 1.0);
      vec2 boardPt = floor(nearest * (bMax / 8.0) + 0.5);
      float cellLinear = boardPt.y * uTlBoard + boardPt.x;
      float uCoord = (cellLinear + 0.5) / max(1.0, uTlBoard * uTlBoard);

      int codeA = sampleStoneCode(uCoord, frameA);
      int codeB = frameB == frameA ? codeA : sampleStoneCode(uCoord, frameB);

      if (codeA > 0 || codeB > 0) {
        float presence = 1.0;
        float radiusScale = 1.0;
        float placeFlash = 0.0;
        vec3 baseCol;

        if (codeA == 0) {
          // Stone materializing onto the fractal intersection.
          presence = blend;
          radiusScale = mix(0.56, 1.0, blend);
          placeFlash = 3.6 * blend * (1.0 - blend);
          baseCol = stonePalette(codeB, accentCol, isLightWall);
        } else if (codeB == 0) {
          // Stone captured / fading away.
          presence = 1.0 - blend;
          radiusScale = mix(1.0, 0.52, blend);
          baseCol = stonePalette(codeA, accentCol, isLightWall);
        } else if (codeA == codeB) {
          baseCol = stonePalette(codeA, accentCol, isLightWall);
        } else {
          placeFlash = 2.5 * blend * (1.0 - blend);
          baseCol = mix(
            stonePalette(codeA, accentCol, isLightWall),
            stonePalette(codeB, accentCol, isLightWall),
            blend
          );
        }

        float effR = baseR * radiusScale;
        float aa = max(pxWorld * 0.85, 0.03 * g);
        float disc = 1.0 - smoothstep(effR - aa, effR + aa * 0.6, rDist);
        if (disc > 0.004) {
          // Convex stone dome highlight + cyber rim.
          vec2 localUv = dVec / max(effR, 1e-4);
          float dome = clamp(1.0 - dot(localUv, localUv), 0.0, 1.0);
          float spec = pow(clamp(1.0 - length(localUv - vec2(-0.28, -0.28)), 0.0, 1.0), 2.4);
          float rim = smoothstep(0.55, 0.96, length(localUv));
          vec3 shaded;
          if (isLightWall) {
            shaded = baseCol * (0.78 + 0.24 * dome) + vec3(0.18 * spec);
            shaded = mix(shaded, vec3(0.08), rim * 0.45);
          } else {
            shaded = baseCol * (0.34 + 0.56 * dome) + baseCol * (0.45 * rim + 0.55 * placeFlash) + vec3(0.24 * spec);
          }
          stoneRgba = vec4(shaded, disc * presence * fade);
        }
      }
    }
  }

  return max(line, border);
}

// Level >= 3 collapses sub-board geometry into a time-dilated dithered density
// grain so deep fractal cavities shimmer with historical board occupancy
// without sub-pixel aliasing.
vec3 evalDeepFractalTexture(
  vec2 uv,
  vec3 pHit,
  vec3 n,
  int faceAxis,
  float pxWorld,
  vec3 wallBase,
  vec3 accentCol,
  bool isLightWall
) {
  if (uTlFrames <= 0.5) {
    return wallBase;
  }
  const float deepCell = 4.0 / 3.0;
  float micro = deepCell / 9.0;
  float vis = clamp(1.0 - (pxWorld * 0.45) / micro, 0.0, 1.0);
  if (vis <= 0.01) {
    return wallBase;
  }
  vec2 tileIdx = floor((uv + vec2(0.5 * deepCell)) / deepCell);
  vec2 microIdx = floor(mod(uv + vec2(0.5 * deepCell), deepCell) / micro);
  vec3 cCenter = tileCenter3D(pHit, n, faceAxis, tileIdx, deepCell);
  float fPos = evalCopyFramePos(cCenter, 3);
  float frameIdx = mod(floor(fPos), uTlFrames);

  float bMax = max(1.0, uTlBoard - 1.0);
  vec2 boardPt = clamp(floor(microIdx * (bMax / 8.0) + 0.5), vec2(0.0), vec2(bMax));
  float uCoord = (boardPt.y * uTlBoard + boardPt.x + 0.5) / max(1.0, uTlBoard * uTlBoard);
  int code = sampleStoneCode(uCoord, frameIdx);
  if (code <= 0) {
    return wallBase;
  }
  float checker = mod(microIdx.x + microIdx.y, 2.0);
  vec3 tint = stonePalette(code, accentCol, isLightWall);
  return mix(wallBase, tint, (0.16 + 0.16 * checker) * vis);
}

void main() {
  vec2 fragCoord = FlutterFragCoord().xy;
  vec2 safeSize = max(uSize, vec2(1.0));
  float scale = max(1.0, uPixelScale);
  vec2 snapped = clamp(
    (floor(fragCoord / scale) + 0.5) * scale,
    vec2(0.0),
    safeSize
  );

  float ndcX = snapped.x - uCenter.x;
  float ndcY = uCenter.y - snapped.y;

  vec3 camPos = vec3(uCamX, uCamY, uCamZ);
  vec3 fwd = vec3(uFwdX, uFwdY, uFwdZ);
  vec3 right = vec3(uRightX, 0.0, uRightZ);
  vec3 up = vec3(uUpX, uUpY, uUpZ);

  vec3 ro;
  vec3 rd;
  if (uIsOrtho > 0.5) {
    float invScale = 1.0 / max(1e-4, uProjScale);
    ro = camPos + right * (ndcX * invScale) + up * (ndcY * invScale);
    rd = normalize(fwd);
  } else {
    float invFov = 1.0 / max(1e-4, uProjScale);
    ro = camPos;
    rd = normalize(right * (ndcX * invFov) + up * (ndcY * invFov) + fwd);
  }

  vec3 voidBg = vec3(uVoidR, uVoidG, uVoidB);

  // Early-out pixels occluded by the opaque outer board basin slab.
  if (uSlabHalf > 0.0 && ro.y > uSlabY && rd.y < -1e-4) {
    float tSlab = (uSlabY - ro.y) / rd.y;
    if (tSlab > 0.0) {
      vec3 hitSlab = ro + rd * tSlab;
      if (max(abs(hitSlab.x), abs(hitSlab.z)) < uSlabHalf) {
        fragColor = vec4(voidBg, 1.0);
        return;
      }
    }
  }

  // Analytically skip empty air inside the central cathedral sanctuary box.
  float t = 0.2;
  if (max(abs(ro.x), max(abs(ro.y), abs(ro.z))) < CLEAR_R) {
    float tx = abs(rd.x) > 1e-5 ? ((rd.x > 0.0 ? CLEAR_R : -CLEAR_R) - ro.x) / rd.x : 1e5;
    float ty = abs(rd.y) > 1e-5 ? ((rd.y > 0.0 ? CLEAR_R : -CLEAR_R) - ro.y) / rd.y : 1e5;
    float tz = abs(rd.z) > 1e-5 ? ((rd.z > 0.0 ? CLEAR_R : -CLEAR_R) - ro.z) / rd.z : 1e5;
    t = max(t, min(tx, min(ty, tz)));
  }

  const float maxDist = 420.0;
  bool hit = false;
  int hitSteps = 34;

  for (int stepIdx = 0; stepIdx < 34; stepIdx++) {
    vec3 p = ro + rd * t;
    float d = sdMengerCathedral(p);
    float eps = max(0.004, 0.0018 * t);
    if (d < eps) {
      hit = true;
      hitSteps = stepIdx;
      break;
    }
    t += d;
    if (t > maxDist) {
      break;
    }
  }

  if (!hit) {
    fragColor = vec4(voidBg, 1.0);
    return;
  }

  vec3 pHit = ro + rd * t;
  vec3 n = calcNormal(pHit);
  vec3 an = abs(n);
  vec2 uvFace;
  int faceAxis;
  if (an.y >= an.x && an.y >= an.z) {
    uvFace = pHit.xz;
    faceAxis = 0;
  } else if (an.x >= an.z) {
    uvFace = pHit.zy;
    faceAxis = 1;
  } else {
    uvFace = pHit.xy;
    faceAxis = 2;
  }

  float pxWorld = uIsOrtho > 0.5
      ? (scale / max(1e-4, uProjScale))
      : ((t * scale) / max(1e-4, uProjScale));

  vec3 wallCol = vec3(uWallR, uWallG, uWallB);
  vec3 accentCol = vec3(uAccentR, uAccentG, uAccentB);
  bool isLightWall = (uWallR + uWallG + uWallB) > 1.5;

  // Evaluate levels 0 (36.0), 1 (12.0), and 2 (4.0).
  float hoshi0 = 0.0;
  float hoshi1 = 0.0;
  float hoshi2 = 0.0;
  vec4 stone0 = vec4(0.0);
  vec4 stone1 = vec4(0.0);
  vec4 stone2 = vec4(0.0);

  float grid0 = evalGobanLevel(
    uvFace, pHit, n, faceAxis, 36.0, 0, pxWorld, accentCol, isLightWall, hoshi0, stone0
  );
  float grid1 = evalGobanLevel(
    uvFace, pHit, n, faceAxis, 12.0, 1, pxWorld, accentCol, isLightWall, hoshi1, stone1
  );
  float grid2 = evalGobanLevel(
    uvFace, pHit, n, faceAxis, 4.0, 2, pxWorld, accentCol, isLightWall, hoshi2, stone2
  );

  float grid = clamp(grid0 * 0.88 + grid1 * 0.62 + grid2 * 0.58, 0.0, 1.0);
  float hoshi = clamp(max(hoshi0, max(hoshi1 * 0.85, hoshi2 * 0.72)), 0.0, 1.0);

  // Directional studio key + cavity AO from raymarch step count.
  vec3 lightDir = normalize(vec3(0.42, 0.84, 0.34));
  float diff = clamp(dot(n, lightDir) * 0.45 + 0.55, 0.20, 1.0);
  float ao = clamp(1.0 - float(hitSteps) / 36.0, 0.14, 1.0);

  float pulse = uTime > 0.0
      ? (0.82 + 0.18 * sin(uTime * 1.9 + floor(pHit.x * 0.12) + floor(pHit.z * 0.12)))
      : 1.0;

  // Level >= 3 density texture forms the base wall patina.
  vec3 texturedWall = evalDeepFractalTexture(
    uvFace, pHit, n, faceAxis, pxWorld, wallCol, accentCol, isLightWall
  );
  vec3 surface = texturedWall * diff * ao;
  surface = mix(surface, accentCol * (0.42 + 0.48 * diff) * ao, grid * 0.68);
  surface += accentCol * hoshi * pulse * (0.65 * ao + 0.25);

  // Composite stones from macro (level 0) -> mid (level 1) -> micro (level 2).
  float shade = (0.45 + 0.55 * diff) * (0.35 + 0.65 * ao);
  surface = mix(surface, stone0.rgb * shade, clamp(stone0.a * 0.88, 0.0, 1.0));
  surface = mix(surface, stone1.rgb * shade, clamp(stone1.a * 0.82, 0.0, 1.0));
  surface = mix(surface, stone2.rgb * shade, clamp(stone2.a * 0.76, 0.0, 1.0));

  float fog = exp(-0.0068 * max(0.0, t - 18.0));
  vec3 finalCol = mix(voidBg, surface, clamp(fog, 0.0, 1.0));
  fragColor = vec4(clamp(finalCol, 0.0, 1.0), 1.0);
}
