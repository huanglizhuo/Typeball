// WebGL (Three.js) port of iOS/MechanicalUI/SelectricElement.swift & SelectricLayout.swift.
// Uses the exact Blender meshes (.bin), studio probes (.png), character band map,
// easing curves, shortest-path rotation, tilt, strike recoil, and carbon-ink shader.

import * as THREE from 'https://cdn.jsdelivr.net/npm/three@0.170.0/build/three.module.js';

const CAMERA_SPAN = 2.24;
const CAMERA_DISTANCE = 8.22;
const COLUMNS = 14;
const LATITUDES = [29.5815625, -7.0625, -43.7065625];

const LETTERS_BANDS = [
  '1234RETYZUQW56',
  '7890FGHIJPOX,.',
  '?!#@VALKMNBCDS',
];

const HOME_CHAR = 'T';

function foldGlyph(text) {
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

export function mapCharacter(raw) {
  if (!raw || raw.length === 0) return null;
  const ch = foldGlyph(raw[0]).toUpperCase();
  for (let r = 0; r < LETTERS_BANDS.length; r++) {
    const c = LETTERS_BANDS[r].indexOf(ch);
    if (c >= 0) {
      const yaw = (0.5 - (c + 0.5) / COLUMNS) * 2 * Math.PI;
      const tilt = Math.atan(0.975 * Math.tan((LATITUDES[r] * Math.PI) / 180));
      return { row: r, column: c, slot: r * COLUMNS + c, glyph: ch, yaw, tilt };
    }
  }
  return null;
}

// SelectricMotion curves (verbatim from SelectricLayout.swift)
const Motion = {
  contact: 0.044,
  rebound: 0.096,
  escapement: 0.064,
  ease(t) {
    const u = Math.min(1, Math.max(0, t));
    return u * u * (3 - 2 * u);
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

const VERTEX_SHADER = `
varying vec3 vViewPos;
varying vec3 vViewNormal;
varying vec2 vDieUv;

void main() {
  vec4 mvPosition = modelViewMatrix * vec4(position, 1.0);
  vViewPos = mvPosition.xyz;
  vViewNormal = normalize(normalMatrix * normal);
  vDieUv = uv;
  gl_Position = projectionMatrix * mvPosition;
}
`;

// GLSL port of SelectricElement.metalFinish(magnified: false)
const FRAGMENT_SHADER = `
precision highp float;

uniform sampler2D uSatinStudio;
uniform sampler2D uFrostStudio;
uniform sampler2D uBevelStudio;
uniform sampler2D uDieVisibility;
uniform sampler2D uGrainField;
uniform float uSelectedSlot;
uniform float uInkAmount;
uniform vec4 uPose;

varying vec3 vViewPos;
varying vec3 vViewNormal;
varying vec2 vDieUv;

vec3 toLinear(vec3 c) {
  return pow(max(c, vec3(0.0)), vec3(2.2));
}

vec3 toSrgb(vec3 c) {
  return pow(max(c, vec3(0.0)), vec3(1.0 / 2.2));
}

void main() {
  vec2 die = vDieUv;
  vec3 n = normalize(vViewNormal);

  // Undo view and carriage transforms so the brushed grain stays locked to the metal.
  vec3 p = vViewPos + vec3(0.0, uPose.z, uPose.w);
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
    vec3 wall = bevel * (0.19 + 0.84 * tall) + 0.035 * tall * light;
    wall += shoulder * (0.10 + 0.28 * light);
    float face = smoothstep(0.945, 0.998, die.y);
    color = mix(wall, frost * (0.87 + 0.16 * light), face);
    float ink = (1.0 - step(0.5, abs(die.x - uSelectedSlot))) * uInkAmount;
    vec3 carbon = vec3(0.007, 0.006, 0.005) + 0.024 * bevel + shoulder * 0.036 * light;
    color = mix(color, carbon, ink);
  } else if (die.x < -3.5 && die.x > -6.0) {
    color = die.x < -4.5 ? toLinear(texture2D(uSatinStudio, uv).rgb) * 0.51 : vec3(0.005);
  } else if (die.x < -2.5 && die.x > -6.0) {
    float r = length(local.xz);
    vec3 steel = toLinear(texture2D(uBevelStudio, uv).rgb);
    float front = z / max(0.001, length(vec2(p.x, z)));
    float streak = pow(max(0.0, front), 5.0) + 0.35 * pow(max(0.0, -front), 4.0);
    steel = (0.16 + 0.34 * steel + 0.85 * streak * smoothstep(0.22, 0.46, r)) * vec3(0.66, 0.61, 0.545);
    float edge = smoothstep(0.235, 0.25, r) * (1.0 - smoothstep(0.25, 0.268, r));
    color = mix(toLinear(texture2D(uSatinStudio, uv).rgb) * vec3(0.16, 0.22, 0.32), steel, smoothstep(0.25, 0.26, r)) * (1.0 - 0.6 * edge);
  } else if (die.x < -1.5 && die.x > -6.0) {
    color = toLinear(texture2D(uSatinStudio, uv).rgb) * vec3(0.56, 0.74, 1.0)
          * mix(0.10, 0.55, smoothstep(0.93, 0.95, -local.y / length(p))) + 0.004;
  } else {
    color = toLinear(texture2D(uSatinStudio, uv).rgb);
    float roll = dot(n - up, key);
    color += smoothstep(0.07, 0.49, roll) * (color * 0.32 + 0.028);
    color *= 1.0 - 0.46 * smoothstep(0.07, 0.40, lean) * (1.0 - smoothstep(-0.08, 0.10, roll));
    if (die.x < -6.0) {
      vec3 east = normalize(cross(north, n));
      vec2 light2 = vec2(dot(key, east), dot(key, cross(n, east)));
      float blocked = clamp(vis.r + 1.1 * dot(vis.gb - 0.5, light2), 0.0, 1.0);
      color *= 0.28 + 0.72 * pow(1.0 - blocked, 1.55);
    }
  }

  vec2 seat = vViewPos.xy;
  float rim = smoothstep(0.70, 0.99, abs(seat.x)) * (1.0 - smoothstep(-0.36, 0.08, seat.y));
  float base = 1.0 - smoothstep(-0.95, -0.48, seat.y);
  vec3 finalLin = color * (1.0 - 0.15 * rim - 0.12 * base) * (1.0 + grain * 2.3 * grit.z);
  gl_FragColor = vec4(toSrgb(finalLin), 1.0);
}
`;

export class Typeball3D {
  constructor(canvas, baseUrl = '/assets/selectric') {
    this.canvas = canvas;
    this.baseUrl = baseUrl;
    this.ready = false;
    this.destroyed = false;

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
    this.rafId = 0;

    this.initScene();
  }

  initScene() {
    this.renderer = new THREE.WebGLRenderer({
      canvas: this.canvas,
      alpha: true,
      antialias: true,
      powerPreference: 'high-performance',
    });
    this.renderer.setClearColor(0x000000, 0);
    this.renderer.outputColorSpace = THREE.NoColorSpace;

    this.scene = new THREE.Scene();
    const half = CAMERA_SPAN / 2;
    this.camera = new THREE.OrthographicCamera(-half, half, half, -half, 0.5, 20);
    this.camera.position.set(0, 0, CAMERA_DISTANCE);
    this.camera.lookAt(0, 0, 0);

    this.carriagePivot = new THREE.Group();
    this.ballPivot = new THREE.Group();
    this.carriagePivot.add(this.ballPivot);
    this.scene.add(this.carriagePivot);
    this.resize();
  }

  resize() {
    if (!this.renderer || !this.canvas) return;
    const rect = this.canvas.getBoundingClientRect();
    const size = Math.max(80, Math.round(Math.min(rect.width || 110, rect.height || 110)));
    const dpr = Math.min(window.devicePixelRatio || 1, 2.5);
    this.renderer.setPixelRatio(dpr);
    this.renderer.setSize(size, size, false);
  }

  async load() {
    const texLoader = new THREE.TextureLoader();
    const loadTex = (file, { repeat = false, mipmaps = false } = {}) =>
      new Promise((resolve, reject) => {
        texLoader.load(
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

    const loadBin = async (file) => {
      const res = await fetch(`${this.baseUrl}/${file}`);
      if (!res.ok) throw new Error(`Failed to load ${file}`);
      return parseMeshBinary(await res.arrayBuffer());
    };

    const [
      shellGeom,
      diesGeom,
      satin,
      face,
      edge,
      grain,
      occlusion,
    ] = await Promise.all([
      loadBin('typeball-shell.bin'),
      loadBin('typeball-letters.bin'),
      loadTex('typeball-satin.png'),
      loadTex('typeball-face.png'),
      loadTex('typeball-edge.png'),
      loadTex('typeball-grain.png', { repeat: true, mipmaps: true }),
      loadTex('typeball-letters-occlusion.png', { mipmaps: true }),
    ]);

    if (this.destroyed) return;

    this.material = new THREE.ShaderMaterial({
      vertexShader: VERTEX_SHADER,
      fragmentShader: FRAGMENT_SHADER,
      uniforms: {
        uSatinStudio: { value: satin },
        uFrostStudio: { value: face },
        uBevelStudio: { value: edge },
        uDieVisibility: { value: occlusion },
        uGrainField: { value: grain },
        uSelectedSlot: { value: -1 },
        uInkAmount: { value: 0 },
        uPose: { value: new THREE.Vector4(0, 0, 0, CAMERA_DISTANCE) },
      },
      transparent: false,
      depthTest: true,
      depthWrite: true,
    });

    const shellMesh = new THREE.Mesh(shellGeom, this.material);
    const diesMesh = new THREE.Mesh(diesGeom, this.material);
    this.ballPivot.add(shellMesh);
    this.ballPivot.add(diesMesh);

    this.ready = true;
    const home = mapCharacter(HOME_CHAR);
    if (home) {
      this.yaw = home.yaw;
      this.tilt = home.tilt;
      this.inkedSlot = home.slot;
      this.inkAmount = 1;
    }
    this.applyTransforms();
  }

  select(key, { duration = 0.088, strike = true, inkOnArrival = false } = {}) {
    if (!this.ready) return;
    const cell = mapCharacter(key);
    if (!cell) return;

    const now = performance.now() / 1000;
    this.advance(now);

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
      this.strikeStart = now + Math.max(0, this.travelTime - Motion.contact);
      this.strikeActive = true;
    } else if (duration === 0) {
      this.yaw = this.destYaw;
      this.tilt = this.destTilt;
      this.inkAmount = 1;
      this.applyTransforms();
      return;
    }

    this.scheduleFrame();
  }

  backspace(prevChar) {
    if (!this.ready) return;
    const cell = mapCharacter(prevChar) || mapCharacter(HOME_CHAR);
    if (!cell) return;

    const now = performance.now() / 1000;
    this.select(cell.glyph, { duration: 0.086, strike: false, inkOnArrival: true });
    this.strikeStart = now;
    this.strikeStrength = 0.44;
    this.strikeActive = true;
    this.scheduleFrame();
  }

  aimForCursor(ch) {
    if (!this.ready) return;
    const cell = mapCharacter(ch);
    if (!cell) return;
    this.select(cell.glyph, { duration: 0.075, strike: false, inkOnArrival: true });
  }

  scheduleFrame() {
    if (this.rafId) return;
    const tick = () => {
      this.rafId = 0;
      if (this.destroyed) return;
      const now = performance.now() / 1000;
      const active = this.advance(now);
      if (active) this.scheduleFrame();
    };
    this.rafId = requestAnimationFrame(tick);
  }

  advance(now) {
    let needsRender = false;
    let keepRunning = false;

    if (this.strikeActive) {
      const elapsed = now - this.strikeStart;
      if (elapsed >= 0) {
        this.strikeDepth = this.strikeStrength * Motion.strike(elapsed);
        this.ribbonLift = this.strikeStrength === 1 ? Motion.ribbon(elapsed) : 0;
        if (this.strikeStrength === 1 && this.inkedSlot >= 0) {
          this.inkAmount = Math.max(this.inkAmount, Motion.ink(elapsed));
        }
        if (elapsed >= 0.212) {
          this.strikeActive = false;
          this.strikeDepth = 0;
          this.ribbonLift = 0;
        }
      }
      needsRender = true;
      if (this.strikeActive) keepRunning = true;
    }

    if (this.travelTime > 0) {
      const t = Math.min(1, Math.max(0, (now - this.startTime) / this.travelTime));
      const k = Motion.turn(t);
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
      } else {
        keepRunning = true;
      }
      needsRender = true;
    }

    if (needsRender) this.applyTransforms();
    return keepRunning;
  }

  applyTransforms() {
    if (!this.ready || !this.material) return;
    const strike = this.strikeDepth;
    const offsetY = strike * 0.048 + this.ribbonLift * 0.038;
    const offsetZ = -strike * 0.207;
    const pitch = this.tilt - 0.089 * strike;
    const spin = this.yaw;

    this.carriagePivot.position.set(0, offsetY, offsetZ);
    this.carriagePivot.rotation.set(pitch, 0, 0);
    this.ballPivot.rotation.set(0, spin, 0);

    this.material.uniforms.uSelectedSlot.value = this.inkedSlot;
    this.material.uniforms.uInkAmount.value = this.inkAmount;
    this.material.uniforms.uPose.value.set(spin, pitch, -offsetY, CAMERA_DISTANCE - offsetZ);

    this.renderer.render(this.scene, this.camera);
  }

  destroy() {
    this.destroyed = true;
    if (this.rafId) cancelAnimationFrame(this.rafId);
    this.renderer?.dispose();
  }
}
