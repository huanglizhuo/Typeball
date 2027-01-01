// WebGL (Three.js) 1:1 port of the latest iOS/Android R45–R51 mechanics:
// - SelectricElement.swift: single-pass fixed plano-convex lens shader (lensRadius=0.56),
//   warm ivory selected-die highlighting, 4 interchangeable typewheels with drop/latch/rise
//   swap physics (letters, lowercase, numbers, symbols), and LensEdgeView bevel ring.
// - SelectricKeybedView.swift: R48–R50 trimmed portrait bay (40/56), paneHalfWidth=41,
//   and GlassPaneView sliding bevelled glass window riding in front of the sphere.

import * as THREE from 'https://cdn.jsdelivr.net/npm/three@0.170.0/build/three.module.js';

export const CAMERA_SPAN = 2.24;
export const ELEMENT_RADIUS = 22.93 * 1.095 * 0.92; // 23.099732
export const PANE_HALF_WIDTH = 41; // carrier units (R48)
export const TRIMMED_BAY_RATIO = 40 / 56; // R50 portrait opening trim

const CAMERA_DISTANCE = 8.22;
const LENS_RADIUS = 0.56;
const COLUMNS = 14;
const LATITUDES = [29.5815625, -7.0625, -43.7065625];

export const WHEELS = {
  letters: {
    bands: ['1234RETYZUQW56', '7890FGHIJPOX,.', '?!#@VALKMNBCDS'],
    home: 'T',
  },
  lowercase: {
    bands: ['1234retyzuqw56', '7890fghijpox,.', '?!#@valkmnbcds'],
    home: 't',
  },
  numbers: {
    bands: ['1234567890@#$_', '&-+()/*"\':;!?,', '.、“”1234567890'],
    home: '5',
  },
  symbols: {
    bands: ['~`|•√π÷×§∆£¢€¥', '^°={}\\%©®™✓[]<', '>*「」‘’~`|•√π÷×'],
    home: '%',
  },
};

export function foldGlyph(text) {
  switch (text) {
    case '，': return ',';
    case '。': return '.';
    case '：': return ':';
    case '；': return ';';
    case '！': return '!';
    case '？': return '?';
    case '（': return '(';
    case '）': return ')';
    case '［': case '【': return '[';
    case '］': case '】': return ']';
    case '《': return '<';
    case '》': return '>';
    case '…': return '.';
    case '—': return '-';
    default: return text;
  }
}

export function mapCharacterOnWheel(raw, wheelName = 'letters', { caseFallback = false } = {}) {
  const wheel = WHEELS[wheelName] || WHEELS.letters;
  if (!raw || raw.length === 0) return null;
  const ch = foldGlyph(raw[0]);

  const findExact = (target) => {
    for (let r = 0; r < wheel.bands.length; r++) {
      const c = wheel.bands[r].indexOf(target);
      if (c >= 0) {
        const yaw = (0.5 - (c + 0.5) / COLUMNS) * 2 * Math.PI;
        const tilt = Math.atan(0.975 * Math.tan((LATITUDES[r] * Math.PI) / 180));
        return { row: r, column: c, slot: r * COLUMNS + c, glyph: target, yaw, tilt };
      }
    }
    return null;
  };

  let cell = findExact(ch);
  if (!cell && wheelName === 'letters' && ch >= 'a' && ch <= 'z') {
    cell = findExact(ch.toUpperCase());
  }
  if (!cell && caseFallback) {
    const alt = ch === ch.toUpperCase() ? ch.toLowerCase() : ch.toUpperCase();
    cell = findExact(alt);
  }
  return cell;
}

export const SelectricMotion = {
  contact: 0.044,
  rebound: 0.096,
  escapement: 0.064,
  spinDuration: 0.108,
  downDuration: 0.13,
  latchDuration: 0.02,
  upDuration: 0.16,
  ribbonClear: 0.14,
  ease(t) {
    const u = Math.min(1, Math.max(0, t));
    return u * u * (3 - 2 * u);
  },
  carriage(t) {
    if (t < 0.76) return 1.018 * this.ease(t / 0.76);
    return 1 + 0.018 * (1 - this.ease((t - 0.76) / 0.24));
  },
  turn(t) {
    if (t < 0.8) return 1.016 * this.ease(t / 0.8);
    return 1 + 0.016 * (1 - this.ease((t - 0.8) / 0.2));
  },
  ribbon(elapsed) {
    if (elapsed < 0.03) return this.ease(elapsed / 0.03);
    if (elapsed < this.escapement) return 1;
    return 1 - this.ease((elapsed - this.escapement) / 0.065);
  },
  ink(elapsed) {
    return this.ease((elapsed - 0.025) / (this.contact - 0.025));
  },
  strike(elapsed) {
    if (elapsed < this.contact) return this.ease(elapsed / this.contact);
    if (elapsed < this.rebound) return 1 - 1.125 * this.ease((elapsed - this.contact) / (this.rebound - this.contact));
    if (elapsed < 0.14) return -0.125 + 0.155 * this.ease((elapsed - this.rebound) / (0.14 - this.rebound));
    return 0.03 * (1 - this.ease((elapsed - 0.14) / 0.034));
  },
};

function smoothstep(a, b, x) {
  const t = Math.min(1, Math.max(0, (x - a) / (b - a)));
  return t * t * (3 - 2 * t);
}

function parseMeshBinary(buffer) {
  const view = new DataView(buffer);
  const count = view.getUint32(0, true);
  const strideBytes = 8 * 4;
  const start = 4 + count * strideBytes;
  if (count <= 0 || start >= buffer.byteLength) {
    throw new Error('Invalid typeball mesh binary');
  }
  const interleaved = new Float32Array(buffer, 4, count * 8);
  const positions = new Float32Array(count * 3);
  const normals = new Float32Array(count * 3);
  const uvs = new Float32Array(count * 2);

  for (let i = 0; i < count; i++) {
    const b = i * 8;
    const p = i * 3;
    const t = i * 2;
    positions[p] = interleaved[b];
    positions[p + 1] = interleaved[b + 1];
    positions[p + 2] = interleaved[b + 2];
    normals[p] = interleaved[b + 3];
    normals[p + 1] = interleaved[b + 4];
    normals[p + 2] = interleaved[b + 5];
    uvs[t] = interleaved[b + 6];
    uvs[t + 1] = interleaved[b + 7];
  }

  const indexCount = (buffer.byteLength - start) / 2;
  const indices = new Uint16Array(buffer.slice(start, start + indexCount * 2));

  const geom = new THREE.BufferGeometry();
  geom.setAttribute('position', new THREE.BufferAttribute(positions, 3));
  geom.setAttribute('normal', new THREE.BufferAttribute(normals, 3));
  geom.setAttribute('uv', new THREE.BufferAttribute(uvs, 2));
  geom.setIndex(new THREE.BufferAttribute(indices, 1));
  return geom;
}

// Exact port of SelectricElement.lensGeometry (single-pass fixed plano-convex lens)
const LENS_VERTEX_SHADER = `
uniform float uLensEnabled;
varying vec3 vOrigViewPos;
varying vec3 vViewNormal;
varying vec2 vDieUv;

void main() {
  vec3 vPos = (modelViewMatrix * vec4(position, 1.0)).xyz;
  vOrigViewPos = vPos;
  vViewNormal = normalize(normalMatrix * normal);
  vDieUv = uv;

  vec3 outPos = vPos;
  float s = length(vPos.xy) / ${LENS_RADIUS.toFixed(6)};
  if (uLensEnabled > 0.5 && s > 0.0 && s < 1.0 && vPos.z > -${CAMERA_DISTANCE.toFixed(2)}) {
    float t = 2.05 * s;
    float scale = (t / pow(1.0 + pow(t, 5.0), 0.2)) * (pow(1.0 + pow(2.05, 5.0), 0.2) / 2.05);
    outPos.xy = (vPos.xy / s) * scale;
  }
  gl_Position = projectionMatrix * vec4(outPos, 1.0);
}
`;

// Exact port of SelectricElement.metalFinish (R48–R51 brushed nickel + warm ivory selected die)
const METAL_FRAGMENT_SHADER = `
precision highp float;

uniform sampler2D uSatinStudio;
uniform sampler2D uFrostStudio;
uniform sampler2D uBevelStudio;
uniform sampler2D uDieVisibility;
uniform sampler2D uGrainField;
uniform float uSelectedSlot;
uniform float uInkAmount;
uniform vec4 uPose;

varying vec3 vOrigViewPos;
varying vec3 vViewNormal;
varying vec2 vDieUv;

vec3 toLinear(vec3 c) {
  return pow(max(c, vec3(0.0)), vec3(2.2));
}

vec3 toSrgb(vec3 c) {
  return pow(max(c, vec3(0.0)), vec3(1.0 / 2.2));
}

void main() {
  vec3 vPos = vOrigViewPos;
  vec2 die = vDieUv;
  vec3 n = normalize(vViewNormal);

  vec3 p = vPos + vec3(0.0, uPose.z, uPose.w);
  vec3 north = vec3(0.0, cos(uPose.y), sin(uPose.y));
  float z = dot(p, vec3(0.0, -north.z, north.y));
  vec3 local = vec3(
    p.x * cos(uPose.x) - z * sin(uPose.x),
    dot(p, north),
    p.x * sin(uPose.x) + z * cos(uPose.x)
  );

  vec3 grit = texture2D(uGrainField, (local.xy + local.z * vec2(0.73, -0.41)) * 2.66).rgb
            + texture2D(uGrainField, (local.yz + local.x * vec2(-0.51, 0.68)) * 2.21).rgb - 1.0;
  vec3 vis = texture2D(uDieVisibility, die + vec2(10.0, 0.0)).rgb;

  vec3 up = normalize(p);
  vec3 key = normalize(vec3(-0.36, 0.55, 0.76));
  float lean = length(n - up);
  float grain = die.x >= 0.0 ? 0.065 : 0.026;
  vec3 micro = normalize(n + grain * grit);
  vec2 disc = micro.xy;
  disc *= min(1.0, 0.977 / max(0.001, length(disc)));
  vec2 uv = 0.5 + vec2(0.48, -0.48) * disc;

  vec3 color;
  if (die.x >= 0.0) {
    vec3 frost = toLinear(texture2D(uFrostStudio, uv).rgb);
    vec3 bevel = toLinear(texture2D(uBevelStudio, uv).rgb);
    float tall = smoothstep(0.03, 0.92, die.y);
    float shoulder = smoothstep(0.72, 0.90, die.y) * (1.0 - smoothstep(0.94, 1.0, die.y));
    float light = max(0.0, dot(n, key));
    vec3 wall = bevel * (0.05 + 0.68 * tall) + 0.018 * tall * light;
    wall += shoulder * (0.025 + 0.63 * light * light);
    float face = smoothstep(0.945, 0.998, die.y);
    vec3 nickel = frost * (0.92 + 0.15 * light);
    color = mix(wall, nickel, face);

    // Selected die glows warm ivory while its neighbors recede slightly through the lens
    float ink = (1.0 - step(0.5, abs(die.x - uSelectedSlot))) * uInkAmount;
    vec3 ivory = vec3(0.86, 0.76, 0.56) * (0.62 + 0.50 * light) + 0.12 * frost;
    color = mix(color, mix(wall * vec3(0.95, 0.86, 0.68), ivory, smoothstep(0.90, 0.985, die.y)), ink);
    if (uSelectedSlot >= 0.0) color *= mix(0.80, 1.0, ink);
  } else if (die.x < -3.5 && die.x > -6.0) {
    color = die.x < -4.5 ? toLinear(texture2D(uBevelStudio, uv).rgb) * 0.68 : vec3(0.005);
  } else if (die.x < -2.5 && die.x > -6.0) {
    float r = length(local.xz);
    vec3 steel = toLinear(texture2D(uBevelStudio, uv).rgb);
    float front = dot(vec2(p.x, z), vec2(-0.33, 0.944)) / max(0.001, r);
    float streak = pow(max(0.0, front), 3.0) + 0.35 * pow(max(0.0, -front), 4.0);
    steel = (0.22 + 0.25 * steel + 0.79 * streak * smoothstep(0.23, 0.36, r)) * vec3(0.79, 0.74, 0.65);
    steel *= 1.0 - 0.84 * smoothstep(0.488, 0.508, r);
    float edge = smoothstep(0.235, 0.25, r) * (1.0 - smoothstep(0.25, 0.268, r));
    color = mix(toLinear(texture2D(uSatinStudio, uv).rgb) * 0.48 + 0.008, steel, smoothstep(0.25, 0.26, r)) * (1.0 - 0.6 * edge);
  } else if (die.x < -1.5 && die.x > -6.0) {
    color = toLinear(texture2D(uSatinStudio, uv).rgb)
          * mix(0.10, 0.55, smoothstep(0.93, 0.95, -local.y / length(p))) + 0.004;
  } else {
    color = toLinear(texture2D(uSatinStudio, uv).rgb);
    float roll = dot(n - up, key);
    color += smoothstep(0.07, 0.49, roll) * (color * 0.32 + 0.16);
    color *= 1.0 - 0.76 * smoothstep(0.07, 0.40, lean) * (1.0 - smoothstep(-0.08, 0.10, roll));
    if (die.x < -6.0) {
      vec3 east = normalize(cross(north, n));
      vec2 light2 = vec2(dot(key, east), dot(key, cross(n, east)));
      float blocked = clamp(vis.r + 1.1 * dot(vis.gb - 0.5, light2), 0.0, 1.0);
      color *= 0.16 + 0.84 * pow(1.0 - blocked, 2.1);
    }
  }

  vec2 seat = vPos.xy;
  float rim = smoothstep(0.70, 0.99, abs(seat.x)) * (1.0 - smoothstep(-0.36, 0.08, seat.y));
  float base = 1.0 - smoothstep(-0.95, -0.48, seat.y);
  vec3 finalLin = color * (1.0 - 0.18 * rim - 0.15 * base) * (1.0 + grain * 2.3 * grit.z);
  gl_FragColor = vec4(toSrgb(finalLin), 1.0);
}
`;

// Exact port of SelectricKeybedView.GlassPaneView (R48 bevelled sliding glass window)
export class GlassPaneRenderer {
  constructor(canvas) {
    this.canvas = canvas;
    this.ctx = canvas ? canvas.getContext('2d') : null;
    this.cssWidth = 368;
    this.cssHeight = 40;
    this.paneWidth = 82;
    this.paneLeft = 0;
    this.unit = 1;
    this.cornerX = 9.3;
    this.cornerY = 9.3;
    this.visible = true;
  }

  configure({ width, height, paneWidth, unit, cornerX, cornerY }) {
    if (!this.canvas || width <= 0 || height <= 0) return;
    this.cssWidth = width;
    this.cssHeight = height;
    this.paneWidth = paneWidth;
    this.unit = unit;
    this.cornerX = Math.min(cornerX, paneWidth / 2);
    this.cornerY = Math.min(cornerY, height / 2);
    const dpr = Math.min(window.devicePixelRatio || 1, 2.5);
    const pw = Math.round(width * dpr);
    const ph = Math.round(height * dpr);
    if (this.canvas.width !== pw || this.canvas.height !== ph) {
      this.canvas.width = pw;
      this.canvas.height = ph;
    }
    this.draw();
  }

  setPaneLeft(left) {
    if (Math.abs(left - this.paneLeft) < 0.02) return;
    this.paneLeft = left;
    this.draw();
  }

  setVisible(flag) {
    this.visible = !!flag;
    if (this.canvas) this.canvas.style.opacity = this.visible ? '1' : '0';
    if (this.visible) this.draw();
  }

  _roundedRectPath(ctx, x, y, w, h, rx, ry) {
    const rX = Math.max(0, Math.min(rx, w / 2));
    const rY = Math.max(0, Math.min(ry, h / 2));
    ctx.beginPath();
    ctx.moveTo(x + rX, y);
    ctx.lineTo(x + w - rX, y);
    ctx.ellipse(x + w - rX, y + rY, rX, rY, 0, -Math.PI / 2, 0);
    ctx.lineTo(x + w, y + h - rY);
    ctx.ellipse(x + w - rX, y + h - rY, rX, rY, 0, 0, Math.PI / 2);
    ctx.lineTo(x + rX, y + h);
    ctx.ellipse(x + rX, y + h - rY, rX, rY, 0, Math.PI / 2, Math.PI);
    ctx.lineTo(x, y + rY);
    ctx.ellipse(x + rX, y + rY, rX, rY, 0, Math.PI, Math.PI * 1.5);
    ctx.closePath();
  }

  draw() {
    if (!this.ctx || !this.canvas || !this.visible) return;
    const ctx = this.ctx;
    const dpr = this.canvas.width / Math.max(1, this.cssWidth);
    const W = this.cssWidth;
    const H = this.cssHeight;
    const pw = this.paneWidth;
    const hw = pw / 2;
    const hh = H / 2;
    const cx = this.paneLeft + hw;
    const cy = hh;
    const u = this.unit;

    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.clearRect(0, 0, W, H);

    ctx.save();
    this._roundedRectPath(ctx, 0, 0, W, H, this.cornerX, this.cornerY);
    ctx.clip();
    ctx.translate(cx, cy);

    // Side shadows outside the sliding window
    const reach = 8 * u;
    ctx.save();
    ctx.beginPath();
    ctx.rect(-hw - reach - 2, -hh - 2, pw + 2 * reach + 4, H + 4);
    const rX = Math.min(this.cornerX, hw);
    const rY = Math.min(this.cornerY, hh);
    // Cut out windowPath via evenodd
    ctx.moveTo(-hw + rX, -hh);
    ctx.lineTo(hw - rX, -hh);
    ctx.ellipse(hw - rX, -hh + rY, rX, rY, 0, -Math.PI / 2, 0);
    ctx.lineTo(hw, hh - rY);
    ctx.ellipse(hw - rX, hh - rY, rX, rY, 0, 0, Math.PI / 2);
    ctx.lineTo(-hw + rX, hh);
    ctx.ellipse(-hw + rX, hh - rY, rX, rY, 0, Math.PI / 2, Math.PI);
    ctx.lineTo(-hw, -hh + rY);
    ctx.ellipse(-hw + rX, -hh + rY, rX, rY, 0, Math.PI, Math.PI * 1.5);
    ctx.closePath();
    ctx.clip('evenodd');

    // Left shadow
    const gL = ctx.createLinearGradient(-hw, 0, -hw - reach, 0);
    gL.addColorStop(0, 'rgba(0,0,0,0.55)');
    gL.addColorStop(2.15 / 8, 'rgba(0,0,0,0.20)');
    gL.addColorStop(4.3 / 8, 'rgba(0,0,0,0.074)');
    gL.addColorStop(1, 'rgba(0,0,0,0)');
    ctx.fillStyle = gL;
    ctx.fillRect(-hw - reach, -hh, reach + rX, H);

    // Right shadow
    const gR = ctx.createLinearGradient(hw, 0, hw + reach, 0);
    gR.addColorStop(0, 'rgba(0,0,0,0.55)');
    gR.addColorStop(2.15 / 8, 'rgba(0,0,0,0.20)');
    gR.addColorStop(4.3 / 8, 'rgba(0,0,0,0.074)');
    gR.addColorStop(1, 'rgba(0,0,0,0)');
    ctx.fillStyle = gR;
    ctx.fillRect(hw - rX, -hh, reach + rX, H);
    ctx.restore();

    // Ground glass bevel: outer bright edge, dark thickness line, inner bright edge
    const strokeBrightEdge = (inset, lineWidth, fromA, toA) => {
      const ew = Math.max(0, pw - 2 * inset);
      const eh = Math.max(0, H - 2 * inset);
      const grad = ctx.createLinearGradient(-14.2 * u, -27.7 * u, 14.2 * u, 27.7 * u);
      grad.addColorStop(0, `rgba(224,240,255,${fromA})`);
      grad.addColorStop(1, `rgba(224,240,255,${toA})`);
      this._roundedRectPath(ctx, -hw + inset, -hh + inset, ew, eh, Math.max(0, rX - inset), Math.max(0, rY - inset));
      ctx.strokeStyle = grad;
      ctx.lineWidth = Math.max(1, lineWidth);
      ctx.stroke();
    };

    strokeBrightEdge(0.34 * u, 0.55 * u, 0.90, 0.28);

    const midInset = 1.25 * u;
    this._roundedRectPath(
      ctx,
      -hw + midInset,
      -hh + midInset,
      Math.max(0, pw - 2 * midInset),
      Math.max(0, H - 2 * midInset),
      Math.max(0, rX - midInset),
      Math.max(0, rY - midInset)
    );
    ctx.strokeStyle = 'rgba(0,0,0,0.34)';
    ctx.lineWidth = Math.max(1, 1.3 * u);
    ctx.stroke();

    strokeBrightEdge(2.15 * u, 0.45 * u, 0.52, 0.12);

    ctx.restore();
  }
}

export class Typeball3D {
  constructor(canvas, lensEdgeCanvas, baseUrl = '/assets/selectric', onFrame = null) {
    this.canvas = canvas;
    this.lensEdgeCanvas = lensEdgeCanvas;
    this.lensEdgeCtx = lensEdgeCanvas ? lensEdgeCanvas.getContext('2d') : null;
    this.baseUrl = baseUrl;
    this.onFrame = onFrame;
    this.ready = false;
    this.destroyed = false;

    this.showsLoupe = true;
    this.activeWheel = 'letters';
    this.pendingWheel = null;
    this.wheelCache = new Map(); // wheelName -> { geom, occlusion }
    this.loadingWheels = new Map();

    // Wheel exchange drop-and-rise animation state (matches SelectricElement.swift)
    this.exchange = null; // { start, stowed, rise, end, from, retract }
    this.dropDepth = 0;

    // Spin & strike state
    this.yaw = 0;
    this.tilt = 0;
    this.initialYaw = 0;
    this.initialTilt = 0;
    this.destYaw = 0;
    this.destTilt = 0;
    this.startTime = 0;
    this.travelTime = 0;
    this.sameKeyKick = 0;

    this.strikeActive = false;
    this.strikeStart = 0;
    this.strikeStrength = 1;
    this.strikeDepth = 0;
    this.ribbonLift = 0;
    this.inkAmount = 0;
    this.inkedSlot = -1;
    this.inkOnArrival = false;

    this.cssWidth = 104;
    this.cssHeight = 104;
    this.lastEdgeSize = '';

    this.initScene();
  }

  get escapementTime() {
    if (!this.strikeActive || this.strikeStrength !== 1) return null;
    return this.strikeStart + SelectricMotion.escapement;
  }

  get isAnimating() {
    return this.exchange !== null || this.travelTime > 0 || this.strikeActive;
  }

  initScene() {
    this.renderer = new THREE.WebGLRenderer({
      canvas: this.canvas,
      alpha: true,
      antialias: true,
      powerPreference: 'high-performance',
    });
    this.renderer.setClearColor(0x000000, 0);

    this.scene = new THREE.Scene();
    const half = CAMERA_SPAN / 2;
    this.camera = new THREE.OrthographicCamera(-half, half, half, -half, 0.5, 20);
    this.camera.position.set(0, 0, CAMERA_DISTANCE);
    this.camera.lookAt(0, 0, 0);

    this.carriagePivot = new THREE.Group();
    this.ballPivot = new THREE.Group();
    this.diesMesh = null;
    this.carriagePivot.add(this.ballPivot);
    this.scene.add(this.carriagePivot);

    this.resize();
  }

  resize() {
    if (!this.renderer || !this.canvas) return;
    const rect = this.canvas.getBoundingClientRect();
    const w = Math.max(40, rect.width || this.cssWidth);
    const h = Math.max(40, rect.height || this.cssHeight);
    this.cssWidth = w;
    this.cssHeight = h;

    const dpr = Math.min(window.devicePixelRatio || 1, 2.5);
    this.renderer.setPixelRatio(dpr);
    this.renderer.setSize(w, h, false);

    const halfY = CAMERA_SPAN / 2;
    const halfX = halfY * (w / h);
    this.camera.left = -halfX;
    this.camera.right = halfX;
    this.camera.top = halfY;
    this.camera.bottom = -halfY;
    this.camera.updateProjectionMatrix();

    if (this.lensEdgeCanvas) {
      const pw = Math.round(w * dpr);
      const ph = Math.round(h * dpr);
      const key = `${pw}x${ph}`;
      if (this.lastEdgeSize !== key) {
        this.lastEdgeSize = key;
        this.lensEdgeCanvas.width = pw;
        this.lensEdgeCanvas.height = ph;
        this.renderLensEdge(pw, ph);
      }
    }
    if (this.ready) this.applyTransforms();
  }

  // Exact port of SelectricElement.LensEdgeView.makeImage
  renderLensEdge(width, height) {
    if (!this.lensEdgeCtx || width <= 0 || height <= 0) return;
    const img = this.lensEdgeCtx.createImageData(width, height);
    const bytes = img.data;
    const px = CAMERA_SPAN / height;
    const ulx = -0.6;
    const uly = 0.8;
    const halfW = width * 0.5;
    const halfH = height * 0.5;

    for (let y = 0; y < height; y++) {
      const qy = (halfH - (y + 0.5)) * px;
      for (let x = 0; x < width; x++) {
        const qx = ((x + 0.5) - halfW) * px;
        const r = Math.hypot(qx, qy);
        const invR = 1 / Math.max(r, 0.001);
        const ul = (qx * ulx + qy * uly) * invR;
        const e = (r - LENS_RADIUS) / px;
        const bev = Math.exp((-e * e) / 1.1);
        const inner = Math.exp((-(e + 2.4) * (e + 2.4)) / 2.2);
        const outer = Math.exp((-(e - 2.2) * (e - 2.2)) / 3.5);
        const dark = 0.42 * inner + 0.26 * outer;
        let glow = bev * (0.10 + 0.62 * Math.pow(Math.max(ul, 0), 1.5) + 0.36 * Math.pow(Math.max(-ul, 0), 2.0));
        const k = r / LENS_RADIUS;
        glow += 0.42 * smoothstep(0.80, 0.85, k) * (1 - smoothstep(0.90, 0.94, k)) * smoothstep(0.72, 0.95, ul);
        glow += 0.16 * smoothstep(0.84, 0.95, k) * (1 - smoothstep(0.95, 1.0, k)) * smoothstep(0.80, 0.97, -ul);
        glow = Math.min(1, Math.max(0, glow));
        const alpha = Math.min(1, Math.max(0, glow + dark * (1 - glow)));
        if (alpha <= 0.001) continue;
        // Canvas ImageData uses straight (non-premultiplied) RGBA
        const invA = 1 / alpha;
        const o = (y * width + x) * 4;
        bytes[o] = Math.min(255, Math.round(0.88 * glow * invA * 255));
        bytes[o + 1] = Math.min(255, Math.round(0.94 * glow * invA * 255));
        bytes[o + 2] = Math.min(255, Math.round(1.00 * glow * invA * 255));
        bytes[o + 3] = Math.min(255, Math.round(alpha * 255));
      }
    }
    this.lensEdgeCtx.putImageData(img, 0, 0);
  }

  _loadTex(file, { repeat = false, mipmaps = false } = {}) {
    return new Promise((resolve, reject) => {
      this.texLoader.load(
        `${this.baseUrl}/${file}`,
        (tex) => {
          tex.flipY = false;
          tex.colorSpace = THREE.NoColorSpace;
          tex.wrapS = repeat ? THREE.RepeatWrapping : THREE.ClampToEdgeWrapping;
          tex.wrapT = repeat ? THREE.RepeatWrapping : THREE.ClampToEdgeWrapping;
          tex.magFilter = THREE.LinearFilter;
          tex.minFilter = mipmaps ? THREE.LinearMipmapLinearFilter : THREE.LinearFilter;
          tex.generateMipmaps = mipmaps;
          tex.needsUpdate = true;
          resolve(tex);
        },
        undefined,
        reject
      );
    });
  }

  async _loadBin(file) {
    const res = await fetch(`${this.baseUrl}/${file}`);
    if (!res.ok) throw new Error(`Failed to load ${file}`);
    return parseMeshBinary(await res.arrayBuffer());
  }

  loadWheelAsset(wheelName) {
    if (this.wheelCache.has(wheelName)) return Promise.resolve(this.wheelCache.get(wheelName));
    if (this.loadingWheels.has(wheelName)) return this.loadingWheels.get(wheelName);
    const p = Promise.all([
      this._loadBin(`typeball-${wheelName}.bin`),
      this._loadTex(`typeball-${wheelName}-occlusion.png`, { mipmaps: true }),
    ]).then(([geom, occlusion]) => {
      const asset = { geom, occlusion };
      this.wheelCache.set(wheelName, asset);
      this.loadingWheels.delete(wheelName);
      return asset;
    });
    this.loadingWheels.set(wheelName, p);
    return p;
  }

  async load() {
    this.texLoader = new THREE.TextureLoader();

    const [shellGeom, lettersAsset, satin, face, edge, grain] = await Promise.all([
      this._loadBin('typeball-shell.bin'),
      this.loadWheelAsset('letters'),
      this._loadTex('typeball-satin.png'),
      this._loadTex('typeball-face.png'),
      this._loadTex('typeball-edge.png'),
      this._loadTex('typeball-grain.png', { repeat: true, mipmaps: true }),
    ]);

    if (this.destroyed) return;

    this.ballMaterial = new THREE.ShaderMaterial({
      vertexShader: LENS_VERTEX_SHADER,
      fragmentShader: METAL_FRAGMENT_SHADER,
      uniforms: {
        uSatinStudio: { value: satin },
        uFrostStudio: { value: face },
        uBevelStudio: { value: edge },
        uDieVisibility: { value: lettersAsset.occlusion },
        uGrainField: { value: grain },
        uSelectedSlot: { value: -1 },
        uInkAmount: { value: 0 },
        uPose: { value: new THREE.Vector4(0, 0, 0, CAMERA_DISTANCE) },
        uLensEnabled: { value: this.showsLoupe ? 1 : 0 },
      },
      transparent: false,
      depthTest: true,
      depthWrite: true,
    });

    this.shellMesh = new THREE.Mesh(shellGeom, this.ballMaterial);
    this.diesMesh = new THREE.Mesh(lettersAsset.geom, this.ballMaterial);
    this.ballPivot.add(this.shellMesh);
    this.ballPivot.add(this.diesMesh);

    this.ready = true;
    const home = mapCharacterOnWheel(WHEELS.letters.home, 'letters');
    if (home) {
      this.yaw = home.yaw;
      this.tilt = home.tilt;
      this.inkedSlot = home.slot;
      this.inkAmount = 1;
    }
    this.resize();
    this.applyTransforms();

    // Background-preload the other 3 wheels (matching TypeWheelAssetCache)
    for (const w of ['lowercase', 'numbers', 'symbols']) {
      this.loadWheelAsset(w).catch(() => {});
    }
  }

  setShowsLoupe(enabled) {
    this.showsLoupe = !!enabled;
    if (this.lensEdgeCanvas) {
      this.lensEdgeCanvas.style.opacity = this.showsLoupe ? '1' : '0';
    }
    if (this.ready) this.applyTransforms();
  }

  _installWheel(wheelName) {
    const asset = this.wheelCache.get(wheelName);
    if (!asset || !this.diesMesh || !this.ballMaterial) return;
    this.activeWheel = wheelName;
    this.diesMesh.geometry = asset.geom;
    this.ballMaterial.uniforms.uDieVisibility.value = asset.occlusion;
    if (this.travelTime === 0) {
      const home = mapCharacterOnWheel(WHEELS[wheelName].home, wheelName);
      if (home) {
        this.yaw = home.yaw;
        this.tilt = home.tilt;
        this.inkedSlot = -1;
        this.inkAmount = 0;
      }
    }
    this.applyTransforms();
  }

  // Exact port of SelectricElement.setWheel(_:animated:)
  setWheel(wheelName, { animated = true } = {}) {
    if (!this.ready || !WHEELS[wheelName]) return false;
    const targetNow = this.pendingWheel || this.activeWheel;
    if (wheelName === targetNow && !this.exchange) return false;

    const finishSwap = () => {
      const now = performance.now() / 1000;
      this.advance(now);
      if (!animated) {
        this.exchange = null;
        this.pendingWheel = null;
        this.dropDepth = 0;
        this._installWheel(wheelName);
        return;
      }
      if (this.exchange && !this.exchange.retract && now < this.exchange.stowed && wheelName === this.activeWheel) {
        this.pendingWheel = null;
        const up = Math.max(0.04, SelectricMotion.upDuration * this.dropDepth);
        this.exchange = { start: now, stowed: now, rise: now, end: now + up, from: this.dropDepth, retract: true };
        return;
      }
      if (wheelName === (this.pendingWheel || this.activeWheel)) return;
      this.pendingWheel = wheelName;
      const delay = this.strikeActive ? Math.max(0, this.strikeStart + SelectricMotion.ribbonClear - now) : 0;
      this._scheduleExchange(now + delay, this.dropDepth);
    };

    if (this.wheelCache.has(wheelName)) {
      finishSwap();
    } else {
      this.loadWheelAsset(wheelName).then(finishSwap).catch(() => {});
    }
    return true;
  }

  _scheduleExchange(start, from, budget = null) {
    let down = SelectricMotion.downDuration * Math.max(0, 1 - from);
    let latch = SelectricMotion.latchDuration;
    let up = SelectricMotion.upDuration;
    if (budget !== null && budget > 0) {
      const total = down + latch + up;
      const scale = Math.min(1, budget / total);
      down *= scale;
      latch *= scale;
      up *= scale;
    }
    const stowed = start + down;
    const rise = stowed + latch;
    this.exchange = { start, stowed, rise, end: rise + up, from, retract: false };
  }

  select(key, { duration = SelectricMotion.spinDuration, strike = true, inkOnArrival = false, caseFallback = false } = {}) {
    if (!this.ready) return false;
    const wheelName = this.pendingWheel || this.activeWheel;
    const cell = mapCharacterOnWheel(key, wheelName, { caseFallback });
    if (!cell) return false;

    const now = performance.now() / 1000;
    this.advance(now);

    // If a wheel swap is still dropping, compress it cleanly within the spin budget
    if (this.exchange && duration > 0 && this.pendingWheel && this.pendingWheel !== this.activeWheel) {
      this._scheduleExchange(now, this.dropDepth, duration);
    }

    this.inkOnArrival = inkOnArrival;
    this.strikeActive = false;
    this.strikeDepth = 0;
    this.ribbonLift = 0;

    if (cell.slot !== this.inkedSlot) {
      this.inkAmount = 0;
    }
    this.inkedSlot = cell.slot;

    this.initialYaw = this.yaw;
    this.initialTilt = this.tilt;
    const delta = cell.yaw - this.yaw;
    const wrapped = Math.atan2(Math.sin(delta), Math.cos(delta));
    this.destYaw = this.yaw + wrapped;
    this.destTilt = cell.tilt;
    const travel = Math.max(Math.abs(wrapped), Math.abs(this.destTilt - this.initialTilt));
    this.sameKeyKick = travel < 0.05 ? 0.16 : 0;

    this.startTime = now;
    this.travelTime = Math.max(0, duration);

    if (strike) {
      this.strikeStrength = 1;
      const alignAt = now + this.travelTime;
      const readyAt = this.exchange ? Math.max(alignAt, this.exchange.end) : alignAt;
      this.strikeStart = Math.max(now, readyAt - SelectricMotion.contact);
      this.strikeActive = true;
    } else if (duration === 0) {
      this.yaw = this.destYaw;
      this.tilt = this.destTilt;
      this.inkAmount = 1;
      this.applyTransforms();
      return true;
    }

    return true;
  }

  returnHome() {
    if (!this.ready) return;
    const wheelName = this.pendingWheel || this.activeWheel;
    const home = mapCharacterOnWheel(WHEELS[wheelName].home, wheelName);
    if (!home) return;
    this.inkedSlot = -1;
    this.inkAmount = 0;
    this.select(home.glyph, { duration: SelectricMotion.spinDuration * 2.2, strike: false, inkOnArrival: false });
    this.inkedSlot = -1;
  }

  backspace(prevChar) {
    if (!this.ready) return;
    const wheelName = this.pendingWheel || this.activeWheel;
    const cell = mapCharacterOnWheel(prevChar, wheelName, { caseFallback: true })
      || mapCharacterOnWheel(WHEELS[wheelName].home, wheelName);
    if (!cell) return;

    const now = performance.now() / 1000;
    this.select(cell.glyph, { duration: 0.086, strike: false, inkOnArrival: true, caseFallback: true });
    this.strikeStart = now;
    this.strikeStrength = 0.44;
    this.strikeActive = true;
  }

  aimForCursor(ch) {
    if (!this.ready) return;
    const wheelName = this.pendingWheel || this.activeWheel;
    const cell = mapCharacterOnWheel(ch, wheelName, { caseFallback: true });
    if (!cell) return;
    this.select(cell.glyph, { duration: 0.078, strike: false, inkOnArrival: true, caseFallback: true });
  }

  advance(now) {
    let needsRender = false;

    if (this.exchange) {
      const ex = this.exchange;
      if (ex.retract) {
        const t = Math.min(1, Math.max(0, (now - ex.start) / Math.max(0.0001, ex.end - ex.start)));
        this.dropDepth = ex.from * (1 - t) * (1 - t);
        if (now >= ex.end) {
          this.exchange = null;
          this.pendingWheel = null;
          this.dropDepth = 0;
        }
      } else if (now < ex.start) {
        this.dropDepth = ex.from;
      } else if (now < ex.stowed) {
        const u = (now - ex.start) / Math.max(0.0001, ex.stowed - ex.start);
        this.dropDepth = ex.from + (1 - ex.from) * (u * u);
      } else {
        if (this.pendingWheel && this.activeWheel !== this.pendingWheel && this.wheelCache.has(this.pendingWheel)) {
          this._installWheel(this.pendingWheel);
        }
        if (now < ex.rise) {
          this.dropDepth = 1;
        } else if (now < ex.end) {
          const u = (now - ex.rise) / Math.max(0.0001, ex.end - ex.rise);
          this.dropDepth = (1 - u) * (1 - u);
        } else {
          this.exchange = null;
          this.pendingWheel = null;
          this.dropDepth = 0;
        }
      }
      needsRender = true;
    }

    if (this.strikeActive) {
      const elapsed = now - this.strikeStart;
      if (elapsed >= 0) {
        this.strikeDepth = this.strikeStrength * SelectricMotion.strike(elapsed);
        this.ribbonLift = this.strikeStrength === 1 ? SelectricMotion.ribbon(elapsed) : 0;
        if (this.strikeStrength === 1 && this.inkedSlot >= 0) {
          this.inkAmount = Math.max(this.inkAmount, SelectricMotion.ink(elapsed));
        }
        if (elapsed >= 0.212) {
          this.strikeActive = false;
          this.strikeDepth = 0;
          this.ribbonLift = 0;
        }
      }
      needsRender = true;
    }

    if (this.travelTime > 0) {
      const t = Math.min(1, Math.max(0, (now - this.startTime) / this.travelTime));
      const k = SelectricMotion.turn(t);
      const kick = this.sameKeyKick * Math.sin(Math.PI * t) * (1 - t);
      this.yaw = this.initialYaw + (this.destYaw - this.initialYaw) * k + kick;
      this.tilt = this.initialTilt + (this.destTilt - this.initialTilt) * k;
      if (t >= 1) {
        this.travelTime = 0;
        this.sameKeyKick = 0;
        if (this.inkOnArrival) {
          this.inkAmount = 1;
          this.inkOnArrival = false;
        }
      }
      needsRender = true;
    }

    if (needsRender) {
      this.applyTransforms();
      if (this.onFrame) this.onFrame(this.ribbonLift);
    }
    return this.isAnimating;
  }

  applyTransforms() {
    if (!this.ready || !this.ballMaterial) return;
    const strike = this.strikeDepth;
    const offsetY = strike * 0.048 + this.ribbonLift * 0.038 - this.dropDepth * 2.25;
    const offsetZ = -strike * 0.207;
    const pitch = this.tilt - 0.089 * strike;
    const spin = this.yaw;

    this.carriagePivot.position.set(0, offsetY, offsetZ);
    this.carriagePivot.rotation.set(pitch, 0, 0);
    this.ballPivot.rotation.set(0, spin, 0);

    this.ballMaterial.uniforms.uSelectedSlot.value = this.inkedSlot;
    this.ballMaterial.uniforms.uInkAmount.value = this.inkAmount;
    this.ballMaterial.uniforms.uPose.value.set(spin, pitch, -offsetY, CAMERA_DISTANCE - offsetZ);
    this.ballMaterial.uniforms.uLensEnabled.value = this.showsLoupe ? 1 : 0;

    this.renderer.render(this.scene, this.camera);
  }

  destroy() {
    this.destroyed = true;
    this.renderer?.dispose();
  }
}
