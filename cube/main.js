import './style.css';
import * as THREE from 'three';
import { OrbitControls } from 'three/addons/controls/OrbitControls.js';
import { RoundedBoxGeometry } from 'three/addons/geometries/RoundedBoxGeometry.js';

const COLORS = [
  { id: 0, ch: 'W', name: 'White',  hex: 0xf4f6fa, css: '#f4f6fa', fg: '#111827' },
  { id: 1, ch: 'Y', name: 'Yellow', hex: 0xffd500, css: '#ffd500', fg: '#111827' },
  { id: 2, ch: 'G', name: 'Green',  hex: 0x00c853, css: '#00c853', fg: '#ffffff' },
  { id: 3, ch: 'B', name: 'Blue',   hex: 0x1d6bff, css: '#1d6bff', fg: '#ffffff' },
  { id: 4, ch: 'R', name: 'Red',    hex: 0xff2929, css: '#ff2929', fg: '#ffffff' },
  { id: 5, ch: 'O', name: 'Orange', hex: 0xff7b00, css: '#ff7b00', fg: '#111827' },
];

const CORNER_NAMES = ['urf', 'ufl', 'ulb', 'ubr', 'dfr', 'drb', 'dbl', 'dlf'];
const EDGE_NAMES   = ['ur', 'uf', 'ul', 'ub', 'dr', 'db', 'dl', 'df', 'fr', 'fl', 'bl', 'br'];

const MOVES = [
  { id: 0,  label: "U",  axis: 'y', layer:  1, angle: -Math.PI / 2, inv: 1  },
  { id: 1,  label: "U'", axis: 'y', layer:  1, angle:  Math.PI / 2, inv: 0  },
  { id: 2,  label: "U2", axis: 'y', layer:  1, angle: -Math.PI,     inv: 2  },
  { id: 3,  label: "D",  axis: 'y', layer: -1, angle:  Math.PI / 2, inv: 4  },
  { id: 4,  label: "D'", axis: 'y', layer: -1, angle: -Math.PI / 2, inv: 3  },
  { id: 5,  label: "D2", axis: 'y', layer: -1, angle:  Math.PI,     inv: 5  },
  { id: 6,  label: "R",  axis: 'x', layer:  1, angle: -Math.PI / 2, inv: 7  },
  { id: 7,  label: "R'", axis: 'x', layer:  1, angle:  Math.PI / 2, inv: 6  },
  { id: 8,  label: "R2", axis: 'x', layer:  1, angle: -Math.PI,     inv: 8  },
  { id: 9,  label: "L",  axis: 'x', layer: -1, angle:  Math.PI / 2, inv: 10 },
  { id: 10, label: "L'", axis: 'x', layer: -1, angle: -Math.PI / 2, inv: 9  },
  { id: 11, label: "L2", axis: 'x', layer: -1, angle:  Math.PI,     inv: 11 },
  { id: 12, label: "F",  axis: 'z', layer:  1, angle: -Math.PI / 2, inv: 13 },
  { id: 13, label: "F'", axis: 'z', layer:  1, angle:  Math.PI / 2, inv: 12 },
  { id: 14, label: "F2", axis: 'z', layer:  1, angle: -Math.PI,     inv: 14 },
  { id: 15, label: "B",  axis: 'z', layer: -1, angle:  Math.PI / 2, inv: 16 },
  { id: 16, label: "B'", axis: 'z', layer: -1, angle: -Math.PI / 2, inv: 15 },
  { id: 17, label: "B2", axis: 'z', layer: -1, angle:  Math.PI,     inv: 17 },
];

const SLOT_DEFS_2X2 = [
  { byteIdx: 0, pos: [ 1,  1,  1], stickers: [{ dir: [0, 1, 0], idx: 3 }, { dir: [ 1, 0, 0], idx: 16 }, { dir: [0, 0,  1], idx: 9  }] },
  { byteIdx: 1, pos: [-1,  1,  1], stickers: [{ dir: [0, 1, 0], idx: 2 }, { dir: [ 0, 0, 1], idx: 8  }, { dir: [-1, 0, 0], idx: 21 }] },
  { byteIdx: 2, pos: [-1,  1, -1], stickers: [{ dir: [0, 1, 0], idx: 0 }, { dir: [-1, 0, 0], idx: 20 }, { dir: [0, 0, -1], idx: 13 }] },
  { byteIdx: 3, pos: [ 1,  1, -1], stickers: [{ dir: [0, 1, 0], idx: 1 }, { dir: [0, 0, -1], idx: 12 }, { dir: [ 1, 0, 0], idx: 17 }] },
  { byteIdx: 4, pos: [ 1, -1,  1], stickers: [{ dir: [0,-1, 0], idx: 5 }, { dir: [ 0, 0, 1], idx: 11 }, { dir: [ 1, 0, 0], idx: 18 }] },
  { byteIdx: 5, pos: [ 1, -1, -1], stickers: [{ dir: [0,-1, 0], idx: 7 }, { dir: [ 1, 0, 0], idx: 19 }, { dir: [0, 0, -1], idx: 14 }] },
  { byteIdx: 6, pos: [-1, -1, -1], stickers: [{ dir: [0,-1, 0], idx: 6 }, { dir: [0, 0, -1], idx: 15 }, { dir: [-1, 0, 0], idx: 22 }] },
  { byteIdx: 7, pos: [-1, -1,  1], stickers: [{ dir: [0,-1, 0], idx: 4 }, { dir: [-1, 0, 0], idx: 23 }, { dir: [ 0, 0, 1], idx: 10 }] },
];

function facelet3x3Index(x, y, z, nx, ny, nz) {
  if (ny ===  1) return 0  + (z + 1) * 3 + (x + 1); // U
  if (ny === -1) return 9  + (1 - z) * 3 + (x + 1); // D
  if (nz ===  1) return 18 + (1 - y) * 3 + (x + 1); // F
  if (nz === -1) return 27 + (1 - y) * 3 + (1 - x); // B
  if (nx ===  1) return 36 + (1 - y) * 3 + (1 - z); // R
  return         45 + (1 - y) * 3 + (z + 1);        // L
}

function cornerIndexFrom3D(x, y, z) {
  const key = `${x},${y},${z}`;
  const map = {
    "1,1,1": 0, "-1,1,1": 1, "-1,1,-1": 2, "1,1,-1": 3,
    "1,-1,1": 4, "1,-1,-1": 5, "-1,-1,-1": 6, "-1,-1,1": 7,
  };
  return map[key] ?? -1;
}

function edgeIndexFrom3D(x, y, z) {
  const key = `${x},${y},${z}`;
  const map = {
    "1,1,0": 0, "0,1,1": 1, "-1,1,0": 2, "0,1,-1": 3,
    "1,-1,0": 4, "0,-1,-1": 5, "-1,-1,0": 6, "0,-1,1": 7,
    "1,0,1": 8, "-1,0,1": 9, "-1,0,-1": 10, "1,0,-1": 11,
  };
  return map[key] ?? -1;
}

// =========================================================================
// Three.js Scene Setup (Low-Power & On-Demand Render Architecture)
// =========================================================================
const container = document.getElementById('canvas-container');
const renderer = new THREE.WebGLRenderer({
  antialias: true,
  alpha: true,
  powerPreference: 'low-power',
});
renderer.setPixelRatio(Math.min(window.devicePixelRatio, 1.25));
renderer.setSize(window.innerWidth, window.innerHeight);
renderer.toneMapping = THREE.ACESFilmicToneMapping;
renderer.toneMappingExposure = 0.98;
container.appendChild(renderer.domElement);

const scene = new THREE.Scene();

const camera = new THREE.PerspectiveCamera(38, window.innerWidth / window.innerHeight, 0.1, 100);
camera.position.set(4.1, 3.3, 4.7);

const controls = new OrbitControls(camera, renderer.domElement);
controls.enableDamping = true;
controls.dampingFactor = 0.08;
controls.enablePan = false;
controls.minDistance = 2.8;
controls.maxDistance = 11.5;

let rafId = 0;
let isOrbiting = false;
function requestRender() {
  if (rafId === 0 && !document.hidden) {
    rafId = requestAnimationFrame(renderFrame);
  }
}

controls.addEventListener('change', requestRender);
controls.addEventListener('start', () => { isOrbiting = true; requestRender(); });
controls.addEventListener('end', () => { isOrbiting = false; requestRender(); });
window.addEventListener('pointerup', () => { isOrbiting = false; });
window.addEventListener('pointercancel', () => { isOrbiting = false; });
renderer.domElement.addEventListener('wheel', requestRender, { passive: true });
document.addEventListener('visibilitychange', () => { if (!document.hidden) requestRender(); });

// Balanced, low-glare lighting without expensive IBL cubemap shaders
scene.add(new THREE.AmbientLight(0xffffff, 2.25));
const keyLight = new THREE.DirectionalLight(0xffffff, 0.80);
keyLight.position.set(5, 8, 6);
scene.add(keyLight);

const rimLight = new THREE.DirectionalLight(0xffffff, 0.40);
rimLight.position.set(-6, -4, -5);
scene.add(rimLight);

const coreMesh = new THREE.Mesh(
  new THREE.SphereGeometry(0.75, 16, 12),
  new THREE.MeshLambertMaterial({ color: 0x110c0f })
);
scene.add(coreMesh);

const axisSprites = [];
function makeAxisSprite(text, colorCss, dir) {
  const canvas = document.createElement('canvas');
  canvas.width = 128; canvas.height = 128;
  const ctx = canvas.getContext('2d');
  ctx.fillStyle = 'rgba(24, 18, 22, 0.80)';
  ctx.beginPath(); ctx.arc(64, 64, 46, 0, Math.PI * 2); ctx.fill();
  ctx.strokeStyle = colorCss; ctx.lineWidth = 4; ctx.stroke();
  ctx.fillStyle = colorCss;
  ctx.font = 'bold 50px Fira Code, monospace';
  ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
  ctx.fillText(text, 64, 66);
  const tex = new THREE.CanvasTexture(canvas);
  const sprite = new THREE.Sprite(new THREE.SpriteMaterial({ map: tex, transparent: true, opacity: 0.74 }));
  sprite.userData = { dir };
  sprite.scale.set(0.36, 0.36, 0.36);
  scene.add(sprite);
  axisSprites.push(sprite);
}
makeAxisSprite('U', '#f4f6fa', [0, 1, 0]);
makeAxisSprite('F', '#00c853', [0, 0, 1]);
makeAxisSprite('R', '#ff2929', [1, 0, 0]);

// Lightweight Phong shaders (~5x cheaper per pixel than MeshPhysicalMaterial + clearcoat + IBL)
const stickerColorMaterials = COLORS.map(c => new THREE.MeshPhongMaterial({
  color: c.hex,
  specular: 0x161616,
  shininess: 22,
}));
const basePlasticMat = new THREE.MeshPhongMaterial({
  color: 0x151013,
  specular: 0x35252d,
  shininess: 30,
});
const glowPlasticMat = new THREE.MeshPhongMaterial({
  color: 0x151013,
  specular: 0x35252d,
  shininess: 30,
  emissive: 0x6e1025,
});

const cubeRoot = new THREE.Group();
scene.add(cubeRoot);

const pivotGroup = new THREE.Group();
cubeRoot.add(pivotGroup);

// =========================================================================
// Dynamic 2x2 / 3x3 Mesh Builder & State
// =========================================================================
let wasm = null;
let mode = '2x2'; // '2x2' or '3x3'
let solver3Ready = false;

// 2x2 state (u64)
let raw2x2 = 0x0706050403020100n;
// 3x3 state (corners u64 + edges u64)
let raw3Corners = 0x0706050403020100n;
let raw3Edges   = 0n;

let activeCubies = [];
let cornerSlotMeshes = [];
let edgeSlotMeshes = [];
let stickerMeshes = [];
let allClickableStickers = [];
let currentStepDist = 0.500;

// Extrudes a true square 2D rounded-rect with lean vertex count
function makeStickerGeo(size, radius, depth, bevel = 0.0035) {
  const half = size / 2 - bevel;
  const r = Math.min(half * 0.9, Math.max(0.004, radius - bevel));
  const s = new THREE.Shape();
  s.moveTo(-half + r, -half);
  s.lineTo( half - r, -half);
  s.absarc( half - r, -half + r, r, -Math.PI / 2, 0, false);
  s.lineTo( half,      half - r);
  s.absarc( half - r,  half - r, r, 0, Math.PI / 2, false);
  s.lineTo(-half + r,  half);
  s.absarc(-half + r,  half - r, r, Math.PI / 2, Math.PI, false);
  s.lineTo(-half,     -half + r);
  s.absarc(-half + r, -half + r, r, Math.PI, Math.PI * 1.5, false);
  const geo = new THREE.ExtrudeGeometry(s, {
    depth,
    bevelEnabled: true,
    bevelSegments: 1,
    steps: 1,
    bevelSize: bevel,
    bevelThickness: bevel,
    curveSegments: 4,
  });
  geo.center();
  return geo;
}

const cubieGeo2   = new RoundedBoxGeometry(0.985, 0.985, 0.985, 2, 0.060);
const stickerGeo2 = makeStickerGeo(0.88, 0.055, 0.024);
const cubieGeo3   = new RoundedBoxGeometry(0.74,  0.74,  0.74,  2, 0.045);
const stickerGeo3 = makeStickerGeo(0.665, 0.042, 0.020, 0.003);

function rebuildCubeGeometry() {
  for (const c of activeCubies) cubeRoot.remove(c);
  activeCubies = [];
  cornerSlotMeshes = [];
  edgeSlotMeshes = [];
  stickerMeshes = [];
  allClickableStickers = [];

  if (mode === '2x2') {
    currentStepDist = 0.500;
    coreMesh.scale.setScalar(0.9);
    axisSprites.forEach(s => s.position.set(s.userData.dir[0]*1.54, s.userData.dir[1]*1.54, s.userData.dir[2]*1.54));

    for (const def of SLOT_DEFS_2X2) {
      const group = new THREE.Group();
      group.position.set(def.pos[0] * currentStepDist, def.pos[1] * currentStepDist, def.pos[2] * currentStepDist);
      const cubieMesh = new THREE.Mesh(cubieGeo2, basePlasticMat);
      group.add(cubieMesh);
      group.userData = { pos: def.pos, cubieMesh };

      for (const st of def.stickers) {
        const sMesh = new THREE.Mesh(stickerGeo2, stickerColorMaterials[0]);
        sMesh.position.set(st.dir[0] * 0.486, st.dir[1] * 0.486, st.dir[2] * 0.486);
        if (st.dir[0] !== 0) sMesh.rotation.y = Math.PI / 2;
        if (st.dir[1] !== 0) sMesh.rotation.x = Math.PI / 2;
        sMesh.userData = { faceletIdx: st.idx, isCenter: false };
        group.add(sMesh);
        stickerMeshes[st.idx] = sMesh;
        allClickableStickers.push(sMesh);
      }

      cubeRoot.add(group);
      activeCubies.push(group);
      cornerSlotMeshes[def.byteIdx] = group;
    }
  } else {
    // 3x3: 26 cubies (x, y, z in {-1, 0, 1} except 0,0,0)
    currentStepDist = 0.751;
    coreMesh.scale.setScalar(1.35);
    axisSprites.forEach(s => s.position.set(s.userData.dir[0]*1.88, s.userData.dir[1]*1.88, s.userData.dir[2]*1.88));

    for (let x = -1; x <= 1; x++) {
      for (let y = -1; y <= 1; y++) {
        for (let z = -1; z <= 1; z++) {
          if (x === 0 && y === 0 && z === 0) continue;
          const group = new THREE.Group();
          group.position.set(x * currentStepDist, y * currentStepDist, z * currentStepDist);
          const cubieMesh = new THREE.Mesh(cubieGeo3, basePlasticMat);
          group.add(cubieMesh);
          group.userData = { pos: [x, y, z], cubieMesh };

          const dirs = [];
          if (x !== 0) dirs.push([x, 0, 0]);
          if (y !== 0) dirs.push([0, y, 0]);
          if (z !== 0) dirs.push([0, 0, z]);
          const isCenter = dirs.length === 1;

          for (const d of dirs) {
            const fIdx = facelet3x3Index(x, y, z, d[0], d[1], d[2]);
            const sMesh = new THREE.Mesh(stickerGeo3, stickerColorMaterials[0]);
            sMesh.position.set(d[0] * 0.366, d[1] * 0.366, d[2] * 0.366);
            if (d[0] !== 0) sMesh.rotation.y = Math.PI / 2;
            if (d[1] !== 0) sMesh.rotation.x = Math.PI / 2;
            sMesh.userData = { faceletIdx: fIdx, isCenter };
            group.add(sMesh);
            stickerMeshes[fIdx] = sMesh;
            allClickableStickers.push(sMesh);
          }

          cubeRoot.add(group);
          activeCubies.push(group);

          const cIdx = cornerIndexFrom3D(x, y, z);
          if (cIdx >= 0) cornerSlotMeshes[cIdx] = group;
          const eIdx = edgeIndexFrom3D(x, y, z);
          if (eIdx >= 0) edgeSlotMeshes[eIdx] = group;
        }
      }
    }
  }
  requestRender();
}

// =========================================================================
// Register Inspector (Pre-Built DOM Cards — Zero Allocations per Move)
// =========================================================================
const animQueue = [];
let activeAnim = null;
let turnDurationMs = 210;

let solutionMoves = [];
let solutionPhase1Len = 0;
let solutionStep = 0;
let isPlayingSolution = false;

let paintMode = false;
let selectedPaintColor = 0;
let paintedFacelets = new Uint8Array(54);

function showToast(msg, kind = 'info') {
  const el = document.getElementById('toast');
  el.textContent = msg;
  el.className = `show ${kind}`;
  clearTimeout(showToast._timer);
  showToast._timer = setTimeout(() => { el.className = ''; }, 3400);
}

function formatU64Hex(big) {
  const unsigned = BigInt.asUintN(64, big);
  const hex = unsigned.toString(16).toUpperCase().padStart(16, '0');
  return `0x${hex.slice(0,4)}_${hex.slice(4,8)}_${hex.slice(8,12)}_${hex.slice(12,16)}`;
}

function highlightMesh(meshGroup, on) {
  const cubieMesh = meshGroup?.userData?.cubieMesh;
  if (!cubieMesh) return;
  const targetMat = on ? glowPlasticMat : basePlasticMat;
  if (cubieMesh.material !== targetMat) {
    cubieMesh.material = targetMat;
    requestRender();
  }
}

const cornerCardRefs = [];
const edgeCardRefs = [];
(function initInspectorDOM() {
  const cGrid = document.getElementById('corner-grid');
  for (let b = 7; b >= 0; b--) {
    const card = document.createElement('div');
    card.className = 'byte-card';
    card.innerHTML = `
      <div class="byte-top">
        <span class="slot-name">B${b}:${CORNER_NAMES[b]}</span>
        <span class="byte-hex"></span>
      </div>
      <div><span class="bit-pad"></span>_<span class="bit-twist"></span>_<span class="bit-id"></span></div>
      <div class="piece-desc"></div>
    `;
    card.addEventListener('mouseenter', () => highlightMesh(cornerSlotMeshes[b], true));
    card.addEventListener('mouseleave', () => highlightMesh(cornerSlotMeshes[b], false));
    cGrid.appendChild(card);
    cornerCardRefs[b] = {
      hexEl: card.querySelector('.byte-hex'),
      padEl: card.querySelector('.bit-pad'),
      twistEl: card.querySelector('.bit-twist'),
      idEl: card.querySelector('.bit-id'),
      descEl: card.querySelector('.piece-desc'),
    };
  }

  const eGrid = document.getElementById('edge-grid');
  for (let s = 11; s >= 0; s--) {
    const card = document.createElement('div');
    card.className = 'byte-card';
    card.innerHTML = `
      <div class="byte-top">
        <span class="slot-name">${EDGE_NAMES[s]}</span>
        <span class="byte-hex"></span>
      </div>
      <div><span class="bit-twist"></span>_<span class="bit-id"></span></div>
      <div class="piece-desc"></div>
    `;
    card.addEventListener('mouseenter', () => highlightMesh(edgeSlotMeshes[s], true));
    card.addEventListener('mouseleave', () => highlightMesh(edgeSlotMeshes[s], false));
    eGrid.appendChild(card);
    edgeCardRefs[s] = {
      hexEl: card.querySelector('.byte-hex'),
      flipEl: card.querySelector('.bit-twist'),
      idEl: card.querySelector('.bit-id'),
      descEl: card.querySelector('.piece-desc'),
    };
  }
})();

const statusBadgeEl = document.getElementById('status-badge');
const cornersHexEl  = document.getElementById('corners-hex');
const edgesSecEl    = document.getElementById('edges-section');
const edgesHexEl    = document.getElementById('edges-hex');

function syncVisualsFromZig() {
  if (!wasm) return;
  const count = mode === '2x2' ? 24 : 54;
  const ptr = mode === '2x2'
    ? wasm.cube_to_facelets(raw2x2)
    : wasm.cube3_to_facelets(raw3Corners, raw3Edges);

  const facelets = new Uint8Array(wasm.memory.buffer, ptr, count);
  for (let i = 0; i < count; i++) {
    stickerMeshes[i].material = stickerColorMaterials[facelets[i]];
    paintedFacelets[i] = facelets[i];
  }

  const solved = mode === '2x2'
    ? Boolean(wasm.cube_is_solved(raw2x2))
    : Boolean(wasm.cube3_is_solved(raw3Corners, raw3Edges));
  statusBadgeEl.textContent = solved ? 'SOLVED' : 'SCRAMBLED';
  statusBadgeEl.className = solved ? 'badge solved' : 'badge';

  // Corners u64 inspector (updates cached text nodes in-place)
  const activeCornersRaw = BigInt.asUintN(64, mode === '2x2' ? raw2x2 : raw3Corners);
  cornersHexEl.textContent = formatU64Hex(activeCornersRaw);
  for (let b = 7; b >= 0; b--) {
    const byteVal = Number((activeCornersRaw >> BigInt(b * 8)) & 0xFFn);
    const twistVal = (byteVal >> 3) & 0x3;
    const idVal = byteVal & 0x7;
    const ref = cornerCardRefs[b];
    ref.hexEl.textContent   = `0x${byteVal.toString(16).toUpperCase().padStart(2, '0')}`;
    ref.padEl.textContent   = ((byteVal >> 5) & 0x7).toString(2).padStart(3, '0');
    ref.twistEl.textContent = twistVal.toString(2).padStart(2, '0');
    ref.idEl.textContent    = idVal.toString(2).padStart(3, '0');
    ref.descEl.textContent  = `${CORNER_NAMES[idVal]} (tw ${twistVal})`;
  }

  // Edges u64 inspector (3x3 mode)
  if (mode === '3x3') {
    edgesSecEl.style.display = 'flex';
    const unsignedEdges = BigInt.asUintN(64, raw3Edges);
    edgesHexEl.textContent = formatU64Hex(unsignedEdges);
    for (let s = 11; s >= 0; s--) {
      const u5 = Number((unsignedEdges >> BigInt(s * 5)) & 0x1Fn);
      const flipVal = (u5 >> 4) & 0x1;
      const idVal = u5 & 0xF;
      const ref = edgeCardRefs[s];
      ref.hexEl.textContent  = `f:${flipVal}`;
      ref.flipEl.textContent = String(flipVal);
      ref.idEl.textContent   = idVal.toString(2).padStart(4, '0');
      ref.descEl.textContent = EDGE_NAMES[idVal] || '?';
    }
  } else {
    edgesSecEl.style.display = 'none';
  }

  requestRender();
}

// =========================================================================
// Smooth Zero-Drift 3D Animation Engine
// =========================================================================
function enqueueMove(moveId, onComplete = null) {
  if (paintMode) return;
  animQueue.push({ moveId, onComplete });
  requestRender();
}

function startNextAnimation(now) {
  if (activeAnim || animQueue.length === 0) return;
  const job = animQueue.shift();
  const move = MOVES[job.moveId];

  pivotGroup.rotation.set(0, 0, 0);
  const affected = [];
  for (const group of activeCubies) {
    const pos = group.userData.pos;
    const coord = move.axis === 'x' ? pos[0] : (move.axis === 'y' ? pos[1] : pos[2]);
    if (coord === move.layer) {
      pivotGroup.attach(group);
      affected.push(group);
    }
  }

  const duration = Math.abs(move.angle) > 2.0 ? turnDurationMs * 1.25 : turnDurationMs;
  activeAnim = { move, affected, startTime: now, duration, onComplete: job.onComplete };
}

function easeInOutCubic(t) {
  return t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2;
}

function updateAnimation(now) {
  if (!activeAnim) {
    startNextAnimation(now);
    return;
  }
  const t = Math.min(1, (now - activeAnim.startTime) / activeAnim.duration);
  pivotGroup.rotation[activeAnim.move.axis] = activeAnim.move.angle * easeInOutCubic(t);

  if (t >= 1) {
    const mId = activeAnim.move.id;
    if (mode === '2x2') {
      raw2x2 = BigInt.asUintN(64, wasm.cube_apply_move(raw2x2, mId));
    } else {
      raw3Corners = BigInt.asUintN(64, wasm.cube3_apply_move_corners(raw3Corners, mId));
      raw3Edges   = BigInt.asUintN(64, wasm.cube3_apply_move_edges(raw3Edges, mId));
    }

    pivotGroup.rotation.set(0, 0, 0);
    for (const group of activeAnim.affected) {
      cubeRoot.attach(group);
      const p = group.userData.pos;
      group.position.set(p[0] * currentStepDist, p[1] * currentStepDist, p[2] * currentStepDist);
      group.rotation.set(0, 0, 0);
    }
    syncVisualsFromZig();

    const cb = activeAnim.onComplete;
    activeAnim = null;
    if (cb) cb();
    startNextAnimation(now);
  }
}

// =========================================================================
// Solver UI & Mode Switching
// =========================================================================
function clearSolutionUI() {
  isPlayingSolution = false;
  solutionMoves = [];
  solutionPhase1Len = 0;
  solutionStep = 0;
  document.getElementById('solution-chips').innerHTML =
    '<span style="font-size:0.75rem;color:var(--text-muted);">Click Solve to compute solution.</span>';
  document.getElementById('stat-visited').textContent = 'Visited: —';
  document.getElementById('stat-time').textContent = 'Time: —';
  updateStepperButtons();
}

function renderSolutionChips() {
  const box = document.getElementById('solution-chips');
  box.innerHTML = '';
  if (solutionMoves.length === 0) {
    box.innerHTML = '<span style="font-size:0.78rem;color:#34d399;font-weight:600;">Already Solved (0 moves)</span>';
    return;
  }
  solutionMoves.forEach((mId, idx) => {
    if (mode === '3x3' && solutionPhase1Len > 0 && idx === solutionPhase1Len) {
      const sep = document.createElement('span');
      sep.className = 'phase-sep';
      sep.title = 'Entered Kociemba Subgroup G1 <U, D, R2, L2, F2, B2>';
      sep.textContent = 'G1 \u2192';
      box.appendChild(sep);
    }
    const span = document.createElement('span');
    span.className = 'chip' + (idx < solutionStep ? ' done' : (idx === solutionStep ? ' current' : ''));
    span.textContent = MOVES[mId].label;
    box.appendChild(span);
  });
}

function updateStepperButtons() {
  const hasSol = solutionMoves.length > 0;
  document.getElementById('btn-step-back').disabled = !hasSol || solutionStep === 0 || isPlayingSolution;
  document.getElementById('btn-step-fwd').disabled = !hasSol || solutionStep >= solutionMoves.length || isPlayingSolution;
  const playBtn = document.getElementById('btn-play-pause');
  playBtn.disabled = !hasSol || (solutionStep >= solutionMoves.length && !isPlayingSolution);
  playBtn.textContent = isPlayingSolution ? 'Pause' : 'Play';
}

function stepSolutionForward() {
  if (solutionStep >= solutionMoves.length) {
    isPlayingSolution = false;
    updateStepperButtons();
    return;
  }
  const moveId = solutionMoves[solutionStep];
  enqueueMove(moveId, () => {
    solutionStep++;
    renderSolutionChips();
    updateStepperButtons();
    if (isPlayingSolution) {
      if (solutionStep < solutionMoves.length) stepSolutionForward();
      else { isPlayingSolution = false; updateStepperButtons(); }
    }
  });
}

function ensureSolver3Init() {
  if (solver3Ready || !wasm) return true;
  const ok = Boolean(wasm.cube3_init());
  solver3Ready = ok;
  return ok;
}

function runZigSolver() {
  if (!wasm || paintMode || activeAnim || animQueue.length > 0) return;
  isPlayingSolution = false;

  if (mode === '3x3' && !solver3Ready) {
    ensureSolver3Init();
  }

  const t0 = performance.now();
  const len = mode === '2x2'
    ? wasm.cube_solve(raw2x2)
    : wasm.cube3_solve(raw3Corners, raw3Edges);
  const t1 = performance.now();

  if (len < 0) {
    showToast('Cube state is physically unsolvable!', 'error');
    return;
  }

  if (mode === '2x2') {
    const visited = wasm.cube_last_nodes_explored();
    const rawMoves = new Uint8Array(wasm.memory.buffer, wasm.cube_solution_moves(), len);
    solutionMoves = Array.from(rawMoves);
    solutionPhase1Len = 0;
    document.getElementById('stat-visited').textContent = `States: ${visited.toLocaleString()}`;
  } else {
    const nodes = wasm.cube3_last_nodes_explored();
    const rawMoves = new Uint8Array(wasm.memory.buffer, wasm.cube3_solution_moves(), len);
    solutionMoves = Array.from(rawMoves);
    solutionPhase1Len = wasm.cube3_last_phase1_len();
    document.getElementById('stat-visited').textContent = `Nodes: ${nodes.toLocaleString()} (${len}m)`;
  }

  solutionStep = 0;
  document.getElementById('stat-time').textContent = `Time: ${(t1 - t0).toFixed(2)} ms`;
  renderSolutionChips();
  updateStepperButtons();

  if (len > 0) {
    isPlayingSolution = true;
    updateStepperButtons();
    stepSolutionForward();
  } else {
    showToast('Cube is already solved!', 'info');
  }
}

function switchMode(newMode) {
  if (mode === newMode || activeAnim || animQueue.length > 0) return;
  if (paintMode) setPaintMode(false);
  mode = newMode;

  document.getElementById('mode-2x2').classList.toggle('active', mode === '2x2');
  document.getElementById('mode-3x3').classList.toggle('active', mode === '3x3');

  if (mode === '2x2') {
    document.getElementById('engine-title').textContent = 'Zig 64-Bit 2x2 Engine';
    document.getElementById('solver-header').textContent = 'Meet-in-the-Middle Solver (WASM)';
    document.getElementById('btn-solve').innerHTML = 'Solve Optimal (&le; 11 Moves)';
  } else {
    document.getElementById('engine-title').textContent = 'Zig 128-Bit 3x3 Engine';
    document.getElementById('solver-header').textContent = 'Kociemba Two-Phase IDA* (WASM)';
    document.getElementById('btn-solve').innerHTML = 'Solve Two-Phase (~20 Moves)';
  }

  clearSolutionUI();
  rebuildCubeGeometry();
  syncVisualsFromZig();
}

document.getElementById('mode-2x2').addEventListener('click', () => switchMode('2x2'));
document.getElementById('mode-3x3').addEventListener('click', () => switchMode('3x3'));

// =========================================================================
// Controls & Paint Mode
// =========================================================================
const movesGrid = document.getElementById('moves-grid');
MOVES.forEach(m => {
  const btn = document.createElement('button');
  btn.textContent = m.label;
  btn.addEventListener('click', () => {
    if (paintMode) return;
    clearSolutionUI();
    enqueueMove(m.id);
  });
  movesGrid.appendChild(btn);
});

document.getElementById('btn-solve').addEventListener('click', runZigSolver);

document.getElementById('btn-scramble').addEventListener('click', () => {
  if (!wasm || paintMode || activeAnim) return;
  clearSolutionUI();
  const len = mode === '2x2' ? 11 : 20;
  let lastFace = -1;
  for (let i = 0; i < len; i++) {
    let face;
    do { face = Math.floor(Math.random() * 6); } while (face === lastFace);
    lastFace = face;
    enqueueMove(face * 3 + Math.floor(Math.random() * 3));
  }
});

document.getElementById('btn-reset').addEventListener('click', () => {
  if (!wasm || paintMode || activeAnim) return;
  animQueue.length = 0;
  clearSolutionUI();
  if (mode === '2x2') {
    raw2x2 = BigInt.asUintN(64, wasm.cube_solved());
  } else {
    raw3Corners = BigInt.asUintN(64, wasm.cube3_solved_corners());
    raw3Edges   = BigInt.asUintN(64, wasm.cube3_solved_edges());
  }
  syncVisualsFromZig();
});

document.getElementById('btn-play-pause').addEventListener('click', () => {
  if (solutionMoves.length === 0) return;
  isPlayingSolution = !isPlayingSolution;
  updateStepperButtons();
  if (isPlayingSolution && !activeAnim) stepSolutionForward();
});

document.getElementById('btn-step-fwd').addEventListener('click', () => {
  if (activeAnim || solutionStep >= solutionMoves.length) return;
  stepSolutionForward();
});

document.getElementById('btn-step-back').addEventListener('click', () => {
  if (activeAnim || solutionStep <= 0) return;
  const prevMoveId = solutionMoves[solutionStep - 1];
  enqueueMove(MOVES[prevMoveId].inv, () => {
    solutionStep--;
    renderSolutionChips();
    updateStepperButtons();
  });
});

const speedSlider = document.getElementById('speed-slider');
speedSlider.addEventListener('input', () => {
  turnDurationMs = Number(speedSlider.value);
  document.getElementById('speed-val').textContent = `${turnDurationMs}ms`;
});

const swatchesEl = document.getElementById('swatches');
function renderSwatches() {
  swatchesEl.innerHTML = '';
  COLORS.forEach(c => {
    const div = document.createElement('div');
    div.className = 'swatch' + (c.id === selectedPaintColor ? ' selected' : '');
    div.style.background = c.css;
    div.style.color = c.fg;
    div.textContent = c.ch;
    div.addEventListener('click', () => { selectedPaintColor = c.id; renderSwatches(); });
    swatchesEl.appendChild(div);
  });
}
renderSwatches();

function setPaintMode(enabled) {
  if (activeAnim || animQueue.length > 0) return;
  paintMode = enabled;
  document.getElementById('paint-panel').classList.toggle('visible', enabled);
  document.getElementById('btn-paint-toggle').classList.toggle('active-toggle', enabled);
  if (enabled) {
    clearSolutionUI();
    showToast(mode === '3x3' ? 'Paint corners & edges (centers are fixed WCA)!' : 'Paint Mode: click any 3D sticker!', 'info');
  } else {
    syncVisualsFromZig();
  }
}

document.getElementById('btn-paint-toggle').addEventListener('click', () => setPaintMode(!paintMode));
document.getElementById('btn-cancel-paint').addEventListener('click', () => setPaintMode(false));

document.getElementById('btn-apply-paint').addEventListener('click', () => {
  if (!wasm) return;
  if (mode === '2x2') {
    const wasmPaintBuf = new Uint8Array(wasm.memory.buffer, wasm.cube_paint_buf(), 24);
    wasmPaintBuf.set(paintedFacelets.subarray(0, 24));
    const statusPtr = wasm.cube_status_ptr();
    const decodedRaw = wasm.cube_from_paint_buf(statusPtr);
    const status = new Uint8Array(wasm.memory.buffer, statusPtr, 1)[0];
    if (status !== 0) {
      const errors = {
        2: 'Impossible corner colors! Check each 3-sticker corner.',
        3: 'Duplicate corner piece! Check for a sticker typo.',
        4: 'Unsolvable corner twist! One corner is twisted in place.',
      };
      showToast(errors[status] || 'Invalid 2x2 configuration.', 'error');
      return;
    }
    raw2x2 = BigInt.asUintN(64, decodedRaw);
  } else {
    const wasmPaintBuf = new Uint8Array(wasm.memory.buffer, wasm.cube3_paint_buf(), 54);
    wasmPaintBuf.set(paintedFacelets.subarray(0, 54));
    const status = wasm.cube3_decode_paint_buf();
    if (status !== 0) {
      const errors = {
        1: 'Centers are fixed to WCA (U=W, D=Y, F=G, B=B, R=R, L=O).',
        2: 'Impossible corner or edge color combination!',
        3: 'Duplicate corner or edge piece! Check for a color typo.',
        4: 'Unsolvable corner twist or edge flip parity!',
        5: 'Unsolvable permutation parity (2 pieces swapped alone)!',
      };
      showToast(errors[status] || 'Invalid 3x3 configuration.', 'error');
      return;
    }
    raw3Corners = BigInt.asUintN(64, wasm.cube3_decoded_corners());
    raw3Edges   = BigInt.asUintN(64, wasm.cube3_decoded_edges());
  }
  setPaintMode(false);
  showToast(`Cube validated & loaded into Zig (${mode})!`, 'info');
});

const raycaster = new THREE.Raycaster();
const pointerDownPos = new THREE.Vector2();
renderer.domElement.addEventListener('pointerdown', e => pointerDownPos.set(e.clientX, e.clientY));
renderer.domElement.addEventListener('pointerup', e => {
  if (!paintMode) return;
  if (Math.hypot(e.clientX - pointerDownPos.x, e.clientY - pointerDownPos.y) > 5) return;

  const ndc = new THREE.Vector2(
    (e.clientX / window.innerWidth) * 2 - 1,
    -(e.clientY / window.innerHeight) * 2 + 1
  );
  raycaster.setFromCamera(ndc, camera);
  const hits = raycaster.intersectObjects(allClickableStickers, false);
  if (hits.length > 0) {
    const mesh = hits[0].object;
    if (mesh.userData.isCenter) {
      showToast('3x3 centers are fixed (U=W, F=G, R=R, B=B, L=O, D=Y).', 'info');
      return;
    }
    const idx = mesh.userData.faceletIdx;
    paintedFacelets[idx] = selectedPaintColor;
    mesh.material = stickerColorMaterials[selectedPaintColor];
    requestRender();
  }
});

window.addEventListener('keydown', e => {
  if (paintMode || e.ctrlKey || e.metaKey || e.altKey) return;
  if (e.code === 'Space') { e.preventDefault(); runZigSolver(); return; }
  const keyMap = { KeyU: 0, KeyD: 3, KeyR: 6, KeyL: 9, KeyF: 12, KeyB: 15 };
  if (e.code in keyMap) {
    clearSolutionUI();
    const base = keyMap[e.code];
    enqueueMove(e.shiftKey ? base + 1 : base);
  }
});

window.addEventListener('resize', () => {
  camera.aspect = window.innerWidth / window.innerHeight;
  camera.updateProjectionMatrix();
  renderer.setSize(window.innerWidth, window.innerHeight);
  requestRender();
});

async function bootWasm() {
  rebuildCubeGeometry();
  try {
    const resp = await fetch('/cube/cube.wasm');
    if (!resp.ok) throw new Error(`HTTP ${resp.status}`);

    let instance;
    if (WebAssembly.instantiateStreaming) {
      try {
        ({ instance } = await WebAssembly.instantiateStreaming(resp, {}));
      } catch (_) {
        const fallbackResp = await fetch('/cube/cube.wasm');
        const bytes = await fallbackResp.arrayBuffer();
        ({ instance } = await WebAssembly.instantiate(bytes, {}));
      }
    } else {
      const bytes = await resp.arrayBuffer();
      ({ instance } = await WebAssembly.instantiate(bytes, {}));
    }

    wasm = instance.exports;
    if (!wasm.cube_init()) throw new Error('cube_init() failed');
    raw2x2      = BigInt.asUintN(64, wasm.cube_solved());
    raw3Corners = BigInt.asUintN(64, wasm.cube3_solved_corners());
    raw3Edges   = BigInt.asUintN(64, wasm.cube3_solved_edges());
    syncVisualsFromZig();
  } catch (err) {
    console.error(err);
    showToast('Failed to load cube.wasm — serve over HTTP/HTTPS!', 'error');
  }
}

function renderFrame(now) {
  rafId = 0;
  const wasAnimating = Boolean(activeAnim) || animQueue.length > 0;
  updateAnimation(now);
  const stillAnimating = Boolean(activeAnim) || animQueue.length > 0;
  const cameraMoved = controls.update();

  renderer.render(scene, camera);

  if (stillAnimating || wasAnimating || cameraMoved || isOrbiting) {
    requestRender();
  }
}

bootWasm();
