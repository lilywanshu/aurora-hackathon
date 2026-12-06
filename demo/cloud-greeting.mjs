import { companionFor } from './companions.mjs';

// All poses are drawn from the same desktop portrait and turnaround artwork.
// The portrait mesh aligns the faces and sleeves. The feet have their own
// depth order so that the far foot can pass behind the near one during a turn.
const size = 540;
const desktopYaw = .51;
const profileYaw = Math.PI / 2;
const duration = 2530;
const clamp = (value) => Math.max(0, Math.min(1, value));
const lerp = (a, b, t) => a + (b - a) * t;
function ease(start, end, value) {
  const t = clamp((value - start) / (end - start));
  return t * t * (3 - 2 * t);
}
const pulse = (start, peak, end, time) => ease(start, peak, time) * (1 - ease(peak, end, time));

const rows = Array.from({ length: 103 }, (_, index) => 96 + index * 4);
const landmarks = [0, .08, .23, .34, .42, .5, .58, .66, .77, .92, 1];
const columns = 43;
const profiles = [
  { yaw: -profileYaw, panel: 0, face: [[165, 242, 3], [175, 252, 4], [188, 237, 5]],
    paws: [[163, 389, 3], [261, 389, 25]] },
  { yaw: -desktopYaw, panel: 3, flipped: true, face: [[191, 239, 6], [217, 257, 12], [251, 247, 7]],
    paws: [[152, 386, 15], [361, 395, 26]] },
  { yaw: 0, panel: 1, face: [[243, 242, 7], [276, 255, 14], [308, 240, 7]],
    paws: [[158, 389, 19], [382, 389, 19]] },
  { yaw: desktopYaw, panel: 3, face: [[289, 247, 7], [323, 257, 12], [349, 239, 6]],
    paws: [[179, 395, 26], [388, 386, 15]] },
  { yaw: profileYaw, panel: 2, face: [[354, 237, 5], [366, 252, 4], [376, 240, 3]],
    paws: [[279, 389, 25], [377, 389, 3]] },
];
const footRanges = [
  [null, [224, 302]],
  [[202, 273], [273, 340]],
  [[238, 317], null],
  [[207, 275], [275, 346]],
];

const vertexSource = `
  attribute vec2 point;
  attribute vec2 sourceA;
  attribute vec2 sourceB;
  attribute float outlineDistance;
  varying vec2 uvA;
  varying vec2 uvB;
  varying vec2 position;
  varying float edge;
  void main() {
    uvA = sourceA;
    uvB = sourceB;
    position = point;
    edge = outlineDistance;
    gl_Position = vec4(point.x * 2.0 - 1.0, 1.0 - point.y * 2.0, 0.0, 1.0);
  }
`;
const fragmentSource = `
  precision mediump float;
  uniform sampler2D atlas;
  uniform sampler2D silhouette;
  uniform float mixAmount;
  uniform vec2 sleeveCenter;
  uniform float sleeveSide;
  uniform float sleeveTurn;
  varying vec2 uvA;
  varying vec2 uvB;
  varying vec2 position;
  varying float edge;
  vec2 cuffNormal(vec2 uv, vec2 pixel) {
    vec2 dx = vec2(pixel.x, 0.0);
    vec2 dy = vec2(0.0, pixel.y);
    vec2 slope = vec2(texture2D(silhouette, uv + dx).g - texture2D(silhouette, uv - dx).g,
      texture2D(silhouette, uv + dy).g - texture2D(silhouette, uv - dy).g);
    return pixel * slope / max(0.01, length(slope));
  }

  vec3 cuffColor(vec2 portraitUv, vec2 profileUv, float blend, vec3 base) {
    vec2 distances = 25.5 * (vec2(texture2D(silhouette, portraitUv).g,
      texture2D(silhouette, profileUv).g) - 128.0 / 255.0);
    if (min(distances.x, distances.y) > 5.0 || max(distances.x, distances.y) < -10.0) return base;

    // Sample clean color on both sides of each original seam, then paint one
    // interpolated outline. This gets rid of the light strip between seams.
    vec2 pixel = 1.0 / vec2(1620.0, 1080.0);
    vec2 portraitNormal = cuffNormal(portraitUv, pixel);
    vec2 profileNormal = cuffNormal(profileUv, pixel);
    vec2 intoCuff = clamp(3.5 - distances, 0.0, 12.0);
    vec2 intoSleeve = clamp(7.0 + distances, 0.0, 17.0);
    vec4 mitten = mix(texture2D(atlas, portraitUv + portraitNormal * intoCuff.x),
      texture2D(atlas, profileUv + profileNormal * intoCuff.y), blend);
    vec4 fur = mix(texture2D(atlas, portraitUv - portraitNormal * intoSleeve.x),
      texture2D(atlas, profileUv - profileNormal * intoSleeve.y), blend);
    float seam = mix(distances.x, distances.y, blend);
    vec4 paint = mix(fur, mitten, smoothstep(-0.82, 0.95, seam));
    float overlap = smoothstep(0.0, 0.8, max(distances.x, distances.y))
      * (1.0 - smoothstep(-0.8, 0.0, min(distances.x, distances.y)));
    float cleanFur = smoothstep(-10.0, -4.0, seam);
    float cleanCuff = 1.0 - smoothstep(2.0, 5.0, seam);
    float repair = max(overlap, cleanFur * cleanCuff);
    return mix(base, paint.rgb / max(0.001, paint.a), repair * smoothstep(0.04, 0.30, paint.a));
  }

  vec4 sleeveMaterial() {
    // Register the entire sleeve from shoulder to mitten. Both pieces of
    // artwork already paint the sleeve and torso together. Sample below the
    // joint in the same local coordinates so neither crease is drawn twice.
    vec2 local = (position - sleeveCenter) * 540.0;
    local.x *= sleeveSide;
    float rise = max(0.0, -local.y - 8.0);
    float shoulder = mix(0.47, 0.045, sleeveTurn);
    float across = local.x - shoulder * rise;
    float radius = mix(25.0, 24.0, sleeveTurn);
    vec2 portraitPoint = vec2(179.0 + across * 25.0 / radius + rise * 0.47, 395.0 + local.y);
    vec2 profilePoint = vec2(mix(261.0, 1359.0, step(0.0, sleeveSide))
      + (across * 24.0 / radius + rise * 0.045) * sleeveSide, 389.0 + local.y);
    vec2 portraitUv = (portraitPoint + vec2(0.0, 540.0)) / vec2(1620.0, 1080.0);
    vec2 profileUv = profilePoint / vec2(1620.0, 1080.0);
    vec4 portrait = texture2D(atlas, portraitUv);
    vec4 profile = texture2D(atlas, profileUv);
    // Where the sleeve moves clear of the outline, fill in the newly visible
    // strip of torso from the side view. Coverage still comes from the mesh.
    float blend = mix(0.065, 0.965, smoothstep(0.05, 0.93, sleeveTurn));
    float openTorso = (1.0 - smoothstep(-37.0, -24.0, across)) * smoothstep(0.04, 0.16, sleeveTurn);
    blend = mix(blend, 0.99, openTorso);
    vec4 paint = mix(portrait, profile, blend);
    float area = 1.0 - smoothstep(0.68, 1.16, length(vec2(across / 61.0, (local.y + 22.0) / 65.0)));
    float strength = smoothstep(0.0, 0.087, sleeveTurn) * (1.0 - smoothstep(0.88, 1.0, sleeveTurn));
    float available = smoothstep(0.18, 0.84, max(portrait.a, profile.a));
    vec3 color = paint.rgb / max(0.001, paint.a);
    if (sleeveSide < 0.0) {
      color = cuffColor(portraitUv, profileUv, blend, color);
    }
    return vec4(color, area * strength * available);
  }

  void main() {
    vec4 aColor = texture2D(atlas, uvA);
    vec4 bColor = texture2D(atlas, uvB);
    float aQuality = 1.0;
    float bQuality = 1.0;
    #ifdef CHECK_STRETCH
      // Favor the view that actually shows a newly exposed surface. A narrow
      // strip from the other view would stretch its edge and painted detail.
      float a = smoothstep(0.12, 0.88, abs(dFdx(uvA.x)) * 1620.0);
      float b = smoothstep(0.12, 0.88, abs(dFdx(uvB.x)) * 1620.0);
      aQuality = 0.025 + a * a;
      bQuality = 0.025 + b * b;
    #endif
    float aWeight = (1.0 - mixAmount) * aQuality * aColor.a;
    float bWeight = mixAmount * bQuality * bColor.a;
    vec3 coat = (aColor.rgb * (1.0 - mixAmount) * aQuality + bColor.rgb * mixAmount * bQuality)
      / max(0.001, aWeight + bWeight);
    float distance = mix(texture2D(silhouette, uvA).r, texture2D(silhouette, uvB).r, mixAmount);
    float coverage = smoothstep(0.465, 0.535, distance);
    // Resolve the contour separately from the material. The two reference
    // fringes no longer show through one another around the near sleeve.
    float contour = smoothstep(0.0, 0.08, min(mixAmount, 1.0 - mixAmount));
    float raw = mix(aColor.a, bColor.a, mixAmount);
    float alpha = mix(raw, min(coverage, max(aColor.a, bColor.a) * 5.0), contour);
    if (sleeveTurn > 0.0 && sleeveTurn < 1.0) {
      vec4 material = sleeveMaterial();
      coat = mix(coat, material.rgb, material.a);
      // Use the same continuous contour around the sleeve and the newly
      // exposed torso, independent of either photo's transparent fringe.
      alpha = mix(alpha, smoothstep(0.05, 1.45, edge), material.a);
    }
    gl_FragColor = vec4(coat * alpha, alpha);
  }
`;

function makeCanvas(width = size, height = size) {
  const canvas = document.createElement('canvas');
  canvas.width = width;
  canvas.height = height;
  return canvas;
}

function separateFeet(body, ranges) {
  const context = body.getContext('2d', { willReadFrequently: true });
  const pixels = context.getImageData(0, 0, size, size);
  const start = 444;
  const height = 491 - start;
  const feet = ranges.map((range) => {
    if (!range) return null;
    const [left, right] = range;
    const image = makeCanvas(right - left, height);
    const footContext = image.getContext('2d');
    const foot = footContext.createImageData(image.width, height);
    for (let x = left; x < right; x++) {
      let belongsToFoot = false;
      for (let y = start; y < start + height; y++) {
        const source = (y * size + x) * 4;
        if (!belongsToFoot && pixels.data[source + 3] > 12 && pixels.data[source] < 151) belongsToFoot = true;
        if (!belongsToFoot) continue;
        const target = ((y - start) * image.width + x - left) * 4;
        foot.data[target] = pixels.data[source];
        foot.data[target + 1] = pixels.data[source + 1];
        foot.data[target + 2] = pixels.data[source + 2];
        foot.data[target + 3] = pixels.data[source + 3];
        pixels.data[source + 3] = 0;
      }
    }
    footContext.putImageData(foot, 0, 0);
    return { image, x: left + image.width / 2, y: start, width: image.width };
  });
  context.putImageData(pixels, 0, 0);
  return feet;
}

function separateExpression(body, profile) {
  const context = body.getContext('2d', { willReadFrequently: true });
  const pixels = context.getImageData(0, 0, size, size);
  const marks = profile.face.map(([x, y, radius], index) => {
    const hidden = profile.yaw === -profileYaw && index === 0 || profile.yaw === profileYaw && index === 2;
    const top = y - 9;
    const width = (radius + 3) * 2;
    const mark = { x, y: top, width, height: 18 };
    if (hidden) return mark;
    const image = makeCanvas(width, mark.height);
    const ink = image.getContext('2d');
    const part = ink.createImageData(width, image.height);
    const left = x - width / 2;
    for (let col = 0; col < width; col++) {
      const above = ((top - 1) * size + left + col) * 4;
      const below = ((top + image.height) * size + left + col) * 4;
      for (let row = 0; row < image.height; row++) {
        const offset = ((top + row) * size + left + col) * 4;
        const alpha = pixels.data[offset + 3];
        if (alpha < 160 || pixels.data[offset] > 192) continue;
        const fraction = (row + 1) / (image.height + 1);
        const base = [0, 1, 2].map((channel) => lerp(
          pixels.data[(pixels.data[above + 3] > 160 ? above : below) + channel],
          pixels.data[(pixels.data[below + 3] > 160 ? below : above) + channel], fraction));
        const darkness = base[0] - pixels.data[offset];
        if (darkness <= 12) continue;
        const blend = ease(12, 31, darkness);
        const weight = ease(7, 59, darkness);
        const target = (row * width + col) * 4;
        for (let channel = 0; channel < 3; channel++) {
          const source = pixels.data[offset + channel];
          const fur = lerp(source, base[channel], blend);
          pixels.data[offset + channel] = fur;
          part.data[target + channel] = (source - fur * (1 - weight)) / weight;
        }
        part.data[target + 3] = weight * alpha;
      }
    }
    ink.putImageData(part, 0, 0);
    return { ...mark, image };
  });
  context.putImageData(pixels, 0, 0);
  return marks;
}

function writeDistanceField(region, target, channel) {
  const count = size * size;
  const distance = new Float32Array(count);
  const diagonal = Math.SQRT2;
  for (const flag of [1, 0]) {
    for (let i = 0; i < count; i++) distance[i] = region[i] === flag ? 12 : 0;
    for (const step of [1, -1]) {
      const start = step > 0 ? 0 : size - 1;
      const end = step > 0 ? size : -1;
      for (let row = start; row !== end; row += step) {
        for (let col = start; col !== end; col += step) {
          const i = row * size + col;
          let d = distance[i];
          if (d === 0) continue;
          if (col !== start) d = Math.min(d, distance[i - step] + 1);
          if (row !== start) {
            const previous = i - step * size;
            d = Math.min(d, distance[previous] + 1);
            if (col !== start) d = Math.min(d, distance[previous - step] + diagonal);
            if (col + step !== end) d = Math.min(d, distance[previous + step] + diagonal);
          }
          distance[i] = d;
        }
      }
    }
    for (let i = 0; i < count; i++) {
      if (distance[i] === 0) continue;
      const signed = (flag === 1 ? 1 : -1) * (distance[i] - .5);
      target[i * 4 + channel] = Math.round(128 + signed * 10);
    }
  }
}

function softenCuffField(image) {
  // Smooth the binary tint boundary to subpixel coverage before interpolating
  // it. The green channel is independent of the outer portrait silhouette.
  const pass = new Float32Array(size * size);
  const data = image.data;
  function blur(fetch) {
    return (fetch(-2) + 4 * fetch(-1) + 6 * fetch(0) + 4 * fetch(1) + fetch(2)) / 16;
  }
  for (let y = 0; y < size; y++) {
    for (let x = 2; x < size - 2; x++) {
      const index = y * size + x;
      pass[index] = blur((offset) => data[(index + offset) * 4 + 1]);
    }
  }
  for (let y = 2; y < size - 2; y++) {
    for (let x = 2; x < size - 2; x++) {
      const index = y * size + x;
      data[index * 4 + 1] = blur((offset) => pass[index + offset * size]);
    }
  }
}

function makeSilhouette(context, atlas) {
  const matte = makeCanvas(atlas.width, atlas.height);
  const matteContext = matte.getContext('2d');
  const count = size * size;
  const visible = new Uint8Array(count);
  const cuff = new Uint8Array(count);
  for (let panel = 0; panel < 5; panel++) {
    const x = (panel % 3) * size;
    const y = Math.floor(panel / 3) * size;
    const source = context.getImageData(x, y, size, size).data;
    const image = matteContext.createImageData(size, size);
    for (let i = 0; i < count; i++) {
      const offset = i * 4;
      visible[i] = Number(source[offset + 3] >= 128);
      image.data[offset + 3] = 255;
    }
    writeDistanceField(visible, image.data, 0);
    if (panel === 0 || panel === 3) {
      for (let i = 0; i < count; i++) cuff[i] = Number(visible[i] && source[i * 4] < 146);
      writeDistanceField(cuff, image.data, 1);
      softenCuffField(image);
    }
    matteContext.putImageData(image, x, y);
  }
  return matte;
}

function makeWaveArtwork(front, atlasContext) {
  // Lift the actual plush sleeve from the front portrait. The round part of the
  // belly beneath it is filled with adjacent fur from the same image.
  const outline = new Path2D('M 108 310 L 172 307 C 190 305 202 317 199 335 C 195 353 183 369 180 383 C 178 398 172 406 158 411 L 108 416 Z');
  const torso = new Path2D('M 187 298 C 176 320 166 348 167 377 C 169 410 179 435 205 450 L 254 451 L 254 298 Z');
  const sleeveGap = new Path2D('M 104 307 L 173 307 C 190 308 202 317 198 336 C 192 365 182 390 180 413 C 180 420 173 420 104 424 Z');
  const mask = makeCanvas();
  const maskContext = mask.getContext('2d');
  maskContext.filter = 'blur(2px)';
  maskContext.fill(outline);

  const arm = makeCanvas();
  const armContext = arm.getContext('2d');
  armContext.drawImage(front, 0, 0);
  armContext.globalCompositeOperation = 'destination-in';
  armContext.drawImage(mask, 0, 0);

  const body = makeCanvas();
  const bodyContext = body.getContext('2d');
  bodyContext.drawImage(front, 0, 0);
  bodyContext.globalCompositeOperation = 'destination-out';
  bodyContext.drawImage(mask, 0, 0);
  bodyContext.filter = 'blur(1px)';
  bodyContext.fill(sleeveGap);
  bodyContext.filter = 'none';
  bodyContext.globalCompositeOperation = 'destination-over';
  bodyContext.clip(torso);
  bodyContext.drawImage(front, 202, 298, 52, 155, 164, 298, 90, 155);
  atlasContext.drawImage(body, size, size);
  return arm;
}

function makeAtlas(portrait, views) {
  const atlas = makeCanvas(size * 3, size * 2);
  const context = atlas.getContext('2d', { willReadFrequently: true });
  const sourceSize = views.naturalHeight;
  let front;
  const faces = [];
  const feet = [1, 0, 2, null].map((view, panel) => {
    const body = makeCanvas();
    const bodyContext = body.getContext('2d', { willReadFrequently: true });
    if (view === null) {
      bodyContext.imageSmoothingQuality = 'high';
      bodyContext.drawImage(portrait, 0, 0, size, size);
    } else {
      bodyContext.drawImage(views, sourceSize * view, 0, sourceSize, sourceSize, 0, 0, size, size);
    }
    const parts = separateFeet(body, footRanges[panel]);
    faces.push(separateExpression(body, profiles.find((profile) => profile.panel === panel && !profile.flipped)));
    context.drawImage(body, (panel % 3) * size, Math.floor(panel / 3) * size);
    if (view === 0) front = body;
    return parts;
  });
  const arm = makeWaveArtwork(front, context);
  return { atlas, context, feet, faces, arm, silhouette: makeSilhouette(context, atlas) };
}

function outlineAt(pixels, y) {
  y = Math.max(112, Math.min(452, Math.round(y)));
  const start = y * size * 4 + 3;
  let left = 0;
  let right = size - 1;
  while (left < right && pixels[start + left * 4] < 32) left++;
  while (right > left && pixels[start + right * 4] < 32) right--;
  return [left, right];
}

// Cubic interpolation of registration marks keeps changes in curvature
// continuous between facial features and the outer contour.
function sampleRow(values, column) {
  const index = landmarks.findIndex((end, mark) => mark > 0 && end >= column) - 1;
  const span = landmarks[index + 1] - landmarks[index];
  const from = values[index];
  const to = values[index + 1];
  const before = Math.max(0, index - 1);
  const after = Math.min(landmarks.length - 1, index + 2);
  const slope = (to - from) / span;
  const start = Math.min(slope * 2, (to - values[before]) / (landmarks[index + 1] - landmarks[before]));
  const end = Math.min(slope * 2, (values[after] - from) / (landmarks[after] - landmarks[index]));
  const t = (column - landmarks[index]) / span;
  return lerp(from, to, t * t * (3 - 2 * t))
    + span * t * (1 - t) * ((1 - t) * start - t * end);
}

function meshFor(profile, context) {
  const panelX = (profile.panel % 3) * size;
  const panelY = Math.floor(profile.panel / 3) * size;
  const pixels = context.getImageData(panelX, panelY, size, size).data;
  const meanY = (points) => points.reduce((total, point) => total + point[1], 0) / points.length;
  const faceY = meanY(profile.face) - 245.67;
  const pawY = meanY(profile.paws) - 389;
  return rows.flatMap((row) => {
    const face = ease(195, 224, row) * (1 - ease(266, 298, row));
    const arm = ease(327, 365, row) * (1 - ease(411, 435, row));
    const y = row + faceY * face + pawY * arm;
    const [low, high] = outlineAt(pixels, y);
    const left = profile.flipped ? size - high : low;
    const right = profile.flipped ? size - low : high;
    let xs = landmarks.map((column) => lerp(left, right, column));
    // Match both edges of every dark detail. Matching only its center can
    // stretch a near mitten or leave a second eye during the perspective turn.
    for (const [points, weight] of [
      [profile.face, face],
      [profile.paws, arm],
    ]) {
      if (weight === 0) continue;
      const [[a, , aWidth], [b, , bWidth], far] = points;
      const [c, , cWidth] = far ?? points[1];
      const center = far ? b : (a + c) / 2;
      const span = far ? bWidth : (c - a - aWidth - cWidth) / 3;
      const marks = [left, a - aWidth, a - aWidth * .52, a, a + aWidth, center,
        c - cWidth, c, c + cWidth * .55, c + cWidth, right];
      if (far) {
        marks[2] = a - aWidth * .55;
        marks[4] = Math.min(a + aWidth, center - span);
        marks[6] = Math.max(c - cWidth, center + span);
      }
      xs = xs.map((x, index) => lerp(x, marks[index], weight));
    }
    for (let index = 1; index < xs.length - 1; index++) {
      xs[index] = Math.max(xs[index - 1] + .3, Math.min(right - (10 - index) * .3, xs[index]));
    }
    return Array.from({ length: columns }, (_, index) => {
      const column = clamp((index - 1) / (columns - 3));
      const x = index === 0 ? left - 12 : index === columns - 1 ? right + 12 : sampleRow(xs, column);
      const u = profile.flipped ? size - x : x;
      return { x, y, u: (panelX + u) / (size * 3), v: (panelY + y) / (size * 2),
        edge: Math.min(x - left, right - x) };
    });
  });
}

function turnBetween(yaw) {
  const angle = Math.max(-profileYaw, Math.min(profileYaw, yaw));
  const upper = Math.max(1, profiles.findIndex((profile) => profile.yaw >= angle));
  const lower = upper - 1;
  const t = (angle - profiles[lower].yaw) / (profiles[upper].yaw - profiles[lower].yaw);
  return { lower, upper, t, towardProfile: lower === 0 || upper === profiles.length - 1 };
}

function createMorph(canvas, artwork) {
  const gl = canvas.getContext('webgl', { alpha: true, antialias: true, powerPreference: 'low-power' });
  if (!gl) return null;
  function shader(kind, source) {
    const shader = gl.createShader(kind);
    gl.shaderSource(shader, source);
    gl.compileShader(shader);
    if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) throw Error(gl.getShaderInfoLog(shader));
    return shader;
  }
  const program = gl.createProgram();
  gl.attachShader(program, shader(gl.VERTEX_SHADER, vertexSource));
  const derivatives = gl.getExtension('OES_standard_derivatives')
    ? '#extension GL_OES_standard_derivatives : enable\n#define CHECK_STRETCH\n'
    : '';
  gl.attachShader(program, shader(gl.FRAGMENT_SHADER, derivatives + fragmentSource));
  gl.linkProgram(program);
  if (!gl.getProgramParameter(program, gl.LINK_STATUS)) throw Error(gl.getProgramInfoLog(program));
  gl.useProgram(program);
  gl.viewport(0, 0, size, size);
  gl.clearColor(0, 0, 0, 0);
  gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, true);
  [artwork.atlas, artwork.silhouette].forEach((image, index) => {
    gl.activeTexture(gl.TEXTURE0 + index);
    gl.bindTexture(gl.TEXTURE_2D, gl.createTexture());
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, image);
    gl.uniform1i(gl.getUniformLocation(program, index === 0 ? 'atlas' : 'silhouette'), index);
  });
  const mixAmount = gl.getUniformLocation(program, 'mixAmount');
  const sleeveCenter = gl.getUniformLocation(program, 'sleeveCenter');
  const sleeveSide = gl.getUniformLocation(program, 'sleeveSide');
  const sleeveTurn = gl.getUniformLocation(program, 'sleeveTurn');
  const array = gl.createBuffer();
  gl.bindBuffer(gl.ARRAY_BUFFER, array);
  const stride = 7;
  const data = new Float32Array(rows.length * columns * stride);
  gl.bufferData(gl.ARRAY_BUFFER, data.byteLength, gl.DYNAMIC_DRAW);
  [['point', 2, 0], ['sourceA', 2, 2], ['sourceB', 2, 4], ['outlineDistance', 1, 6]].forEach(([name, length, offset]) => {
    const location = gl.getAttribLocation(program, name);
    gl.enableVertexAttribArray(location);
    gl.vertexAttribPointer(location, length, gl.FLOAT, false, stride * 4, offset * 4);
  });
  const indices = [];
  for (let y = 0; y < rows.length - 1; y++) {
    for (let x = 0; x < columns - 1; x++) {
      const i = y * columns + x;
      const below = i + columns;
      indices.push(i, below, i + 1, i + 1, below, below + 1);
    }
  }
  gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, gl.createBuffer());
  gl.bufferData(gl.ELEMENT_ARRAY_BUFFER, new Uint16Array(indices), gl.STATIC_DRAW);
  const meshes = profiles.map((profile) => meshFor(profile, artwork.context));

  return function paint({ lower, upper, t, towardProfile }, lift) {
    const a = meshes[lower];
    const b = meshes[upper];
    for (let i = 0; i < a.length; i++) {
      const from = a[i];
      const to = b[i];
      const offset = i * stride;
      data[offset] = lerp(from.x, to.x, t) / size;
      data[offset + 1] = lerp(from.y, to.y, t) / size;
      data[offset + 2] = lift > 0 ? to.u : from.u;
      data[offset + 3] = lift > 0 ? to.v : from.v;
      data[offset + 4] = to.u;
      data[offset + 5] = to.v + (lift > 0 ? .5 : 0);
      data[offset + 6] = lerp(from.edge, to.edge, t);
    }
    gl.uniform1f(mixAmount, lift > 0 ? ease(0, .19, lift) : ease(0, 1, t));
    if (towardProfile) {
      const left = lower === 0;
      const near = left ? 1 : 0;
      const [start, startY] = profiles[lower].paws[near];
      const [end, endY] = profiles[upper].paws[near];
      const depth = left ? 1 - t : t;
      gl.uniform2f(sleeveCenter, lerp(start, end, t) / size, lerp(startY, endY, t) / size);
      gl.uniform1f(sleeveSide, left ? -1 : 1);
      gl.uniform1f(sleeveTurn, depth);
    } else {
      gl.uniform1f(sleeveTurn, 0);
    }
    gl.bufferSubData(gl.ARRAY_BUFFER, 0, data);
    gl.clear(gl.COLOR_BUFFER_BIT);
    gl.drawElements(gl.TRIANGLES, indices.length, gl.UNSIGNED_SHORT, 0);
  };
}

function createPartPainter(context) {
  const patch = makeCanvas(96, 60);
  const layer = patch.getContext('2d');

  function paintSprite(part, width, height, weight) {
    if (weight <= 0) return;
    layer.save();
    layer.globalAlpha = weight;
    if (part.flipped) {
      layer.translate(width, 0);
      layer.scale(-1, 1);
    }
    layer.drawImage(part.image, 0, 0, width, height);
    layer.restore();
  }

  return function paint(a, b, mix, x, y, width, height, opacity = 1) {
    layer.clearRect(0, 0, patch.width, patch.height);
    layer.globalCompositeOperation = 'lighter';
    paintSprite(a, width, height, 1 - mix);
    paintSprite(b, width, height, mix);
    context.globalAlpha = opacity;
    context.drawImage(patch, x - width / 2, y);
    context.globalAlpha = 1;
  };
}

function mirror(part) {
  return { ...part, x: size - part.x, flipped: true };
}

function createFootPainter(artwork, paintPart) {
  const feet = profiles.map((profile) => {
    const sprites = artwork.feet[profile.panel];
    return profile.flipped ? [mirror(sprites[1]), mirror(sprites[0])] : sprites;
  });

  return function paint({ lower, upper, t, towardProfile }, yaw) {
    const first = feet[lower];
    const second = feet[upper];
    const blend = ease(0, 1, t);
    const order = yaw < 0 ? [0, 1] : [1, 0];
    for (const [layer, index] of order.entries()) {
      const a = first[index];
      const b = second[index];
      const present = a && b ? 1 : a ? 1 - ease(.80, 1, t) : ease(0, .20, t);
      if (present === 0) continue;
      const start = a ?? first[1 - index];
      const end = b ?? second[1 - index];
      const shift = towardProfile ? (lower === 0 ? 1 - t : t) : 0;
      const depth = shift * (.42 + .58 * shift);
      const placement = towardProfile ? (lower === 0 ? 1 - depth : depth) : t;
      const x = lerp(start.x, end.x, placement);
      const y = lerp(start.y, end.y, t) - Math.sin(Math.PI * t) * 1.5;
      const foreshorten = 1 - (layer === 0 ? .17 : .075) * Math.sin(Math.PI * shift);
      const width = lerp(a ? start.width : start.width * .75, b ? end.width : end.width * .75, t) * foreshorten;
      paintPart(a ?? b, b ?? a, blend, x, y, width, start.image.height, present);
    }
  };
}

function createExpressionPainter(artwork, paintPart) {
  const faces = profiles.map((profile) => {
    const marks = artwork.faces[profile.panel];
    return profile.flipped ? [mirror(marks[2]), mirror(marks[1]), mirror(marks[0])] : marks;
  });

  return function paint({ lower, upper, t }) {
    const blend = ease(0, 1, t);
    for (let index = 0; index < 3; index++) {
      const a = faces[lower][index];
      const b = faces[upper][index];
      const opacity = a.image && b.image ? 1 : a.image ? 1 - ease(.45, .90, t) : ease(.1, .55, t);
      if (opacity === 0) continue;
      paintPart(a.image ? a : b, b.image ? b : a, blend,
        lerp(a.x, b.x, t), lerp(a.y, b.y, t),
        lerp(a.width, b.width, t), lerp(a.height, b.height, t), opacity);
    }
  };
}

const hops = [
  [28, 111, 301, 19, 12, -1],
  [308, 395, 588, 22, 13, 1],
  [597, 678, 856, 13, 12, -1],
  [1732, 1815, 2011, 19, -19, 1],
  [2025, 2116, 2374, 17, -18, -1],
];

function greetingPose(elapsed, idleYaw, time) {
  let x = 0;
  let y = Math.sin(time / 610) * 4.2;
  let lean = 0;
  let settle = 0;
  for (const [crouch, takeoff, land, peak, distance, side] of hops) {
    const flight = clamp((elapsed - takeoff) / (land - takeoff));
    x += distance * ease(0, 1, flight);
    y -= peak * 4 * flight * (1 - flight);
    lean += side * .052 * pulse(crouch, takeoff + 90, land + 92, elapsed);
    settle += pulse(crouch, takeoff - 22, takeoff + 20, elapsed) * .025
      + pulse(land - 8, land + 25, land + 86, elapsed) * .032;
  }

  const faceForward = ease(92, 820, elapsed) * (1 - ease(1714, 2420, elapsed));
  const lift = ease(912, 1125, elapsed) * (1 - ease(1460, 1690, elapsed));
  const wave = Math.sin((elapsed - 1102) / 42) * pulse(1085, 1280, 1510, elapsed);
  return { yaw: lerp(idleYaw, 0, faceForward), x, y, lean, settle, lift, wave };
}

function createPortraitPainter(canvas, morphCanvas, art) {
  const context = canvas.getContext('2d');
  if (!context) return null;
  const artwork = makeAtlas(art.portrait, art.views);
  const morph = createMorph(morphCanvas, artwork);
  if (!morph) return null;
  const paintPart = createPartPainter(context);
  const paintFeet = createFootPainter(artwork, paintPart);
  const paintExpression = createExpressionPainter(artwork, paintPart);
  const footLine = 482;
  return function paint(pose) {
    const turn = turnBetween(pose.yaw);
    morph(turn, pose.lift);
    context.clearRect(0, 0, canvas.width, canvas.height);
    context.save();
    context.scale(canvas.width / size, canvas.height / size);
    context.translate(size / 2 + pose.x, footLine + pose.y);
    context.rotate(pose.lean);
    context.scale(1 + pose.settle * .45, 1 - pose.settle);
    context.translate(-size / 2, -footLine);
    paintFeet(turn, pose.yaw);
    context.drawImage(morphCanvas, 0, 0);
    paintExpression(turn);
    if (pose.lift > 0) {
      context.translate(190, 325);
      context.rotate((1.42 + .24 * pose.wave) * pose.lift);
      context.drawImage(artwork.arm, -190, -325);
    }
    context.restore();
  };
}

export function mountCloudGreeting({ canvas, button, enabled, reduceMotion }) {
  const morphCanvas = makeCanvas();
  let paint;
  let loaded = false;
  let frame = 0;
  let wavedAt = -Infinity;
  let lastFrame = 0;
  let yaw = desktopYaw;
  let targetYaw = desktopYaw;
  const portrait = new Image();
  const views = new Image();

  function draw(time) {
    const elapsed = Math.min(duration, time - wavedAt);
    const response = 1 - Math.exp(-Math.min(50, time - lastFrame) / 105);
    yaw = lerp(yaw, targetYaw, response);
    lastFrame = time;
    paint(greetingPose(elapsed, yaw, time));
    frame = requestAnimationFrame(draw);
  }

  function refresh() {
    const show = enabled() && !document.hidden && !reduceMotion.matches;
    if (show && !loaded) {
      loaded = true;
      portrait.src = companionFor('cloud').still;
      views.src = new URL('./assets/tuanyun-views.webp', import.meta.url).href;
    }
    if (show && paint === undefined && portrait.naturalWidth && views.naturalWidth) {
      try { paint = createPortraitPainter(canvas, morphCanvas, { portrait, views }); } catch { paint = null; }
    }
    const active = Boolean(show && paint);
    canvas.hidden = !active;
    button.dataset.cloudMotion = String(active);
    if (active && !frame) {
      lastFrame = performance.now();
      draw(lastFrame);
    } else if (!active && frame) {
      cancelAnimationFrame(frame);
      frame = 0;
      yaw = targetYaw = desktopYaw;
      wavedAt = -Infinity;
    }
  }

  window.addEventListener('pointermove', (event) => {
    if (!frame || event.pointerType === 'touch') return;
    const rect = button.getBoundingClientRect();
    const dx = (event.clientX - rect.left - rect.width * .5) / (rect.width * .43);
    const dy = (event.clientY - rect.top - rect.height * .47) / (rect.height * .58);
    const attention = 1 - ease(1.19, 1.95, Math.hypot(dx, dy));
    const facing = Math.sign(dx) * profileYaw * ease(.12, .95, Math.abs(dx));
    targetYaw = lerp(desktopYaw, facing, attention);
  }, { passive: true });
  document.documentElement.addEventListener('pointerleave', () => { targetYaw = desktopYaw; });
  document.addEventListener('visibilitychange', refresh);
  reduceMotion.addEventListener('change', refresh);
  portrait.addEventListener('load', refresh);
  views.addEventListener('load', refresh);
  morphCanvas.addEventListener('webglcontextlost', (event) => {
    event.preventDefault();
    paint = null;
    refresh();
  });
  morphCanvas.addEventListener('webglcontextrestored', () => { paint = undefined; refresh(); });
  return {
    refresh,
    wave() {
      if (!frame) return false;
      const now = performance.now();
      if (now - wavedAt >= duration) wavedAt = now;
      return true;
    },
  };
}
