/*
 * OtoGaraj — Automotive stage.
 * ---------------------------------------------------------------------------
 * A physically-lit showroom scene: a precision sedan built from authored
 * sub-assemblies. Every part carries its own explode vector, so one 0..1
 * progress value can tear the car apart and put it back together while the
 * camera orbits and dives into the engine bay.
 *
 * Exposed to Flutter through window.OtoCar:
 *   mount(element)   create the WebGL canvas inside a DOM node
 *   setProgress(p)   0..1 scroll progression
 *   setReduced(r)    disable idle motion (accessibility)
 *   ready            true once the first frame has been drawn
 */

import * as THREE from './three.module.js';
import { RoomEnvironment } from './RoomEnvironment.js';
import { RoundedBoxGeometry } from './RoundedBoxGeometry.js';

const clamp = (v, a, b) => Math.min(b, Math.max(a, v));
const lerp = (a, b, t) => a + (b - a) * t;
const smooth = (t) => t * t * (3 - 2 * t);
const easeInOut = (t) => (t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2);

/* ------------------------------------------------------------------ */
/* materials                                                          */
/* ------------------------------------------------------------------ */

function materials() {
  const paint = new THREE.MeshPhysicalMaterial({
    color: 0x7c828b,
    metalness: 0.85,
    roughness: 0.28,
    clearcoat: 1,
    clearcoatRoughness: 0.04,
    envMapIntensity: 1.05,
  });
  const paintDark = paint.clone();
  paintDark.color = new THREE.Color(0x0f1114);
  paintDark.metalness = 0.55;
  paintDark.roughness = 0.42;

  return {
    paint,
    paintDark,
    carbon: new THREE.MeshPhysicalMaterial({
      color: 0x141518,
      metalness: 0.45,
      roughness: 0.55,
      clearcoat: 0.4,
      clearcoatRoughness: 0.4,
      envMapIntensity: 1.1,
    }),
    // Tinted glazing: deliberately low metalness so it reads as dark glass
    // rather than mirroring the bright studio environment.
    glass: new THREE.MeshStandardMaterial({
      color: 0x070a10,
      metalness: 0.35,
      roughness: 0.16,
      envMapIntensity: 0.35,
      side: THREE.DoubleSide,
    }),
    chrome: new THREE.MeshPhysicalMaterial({
      color: 0xd9dde3,
      metalness: 1,
      roughness: 0.14,
      envMapIntensity: 1.8,
    }),
    rubber: new THREE.MeshStandardMaterial({
      color: 0x0a0a0b,
      metalness: 0.1,
      roughness: 0.92,
    }),
    copper: new THREE.MeshPhysicalMaterial({
      color: 0xd9a76a,
      metalness: 1,
      roughness: 0.26,
      envMapIntensity: 1.6,
    }),
    steel: new THREE.MeshStandardMaterial({
      color: 0x8b9098,
      metalness: 1,
      roughness: 0.34,
    }),
    emissive: new THREE.MeshStandardMaterial({
      color: 0xffffff,
      emissive: new THREE.Color(0xdbe8ff),
      emissiveIntensity: 3.4,
      roughness: 0.2,
    }),
    tail: new THREE.MeshStandardMaterial({
      color: 0x3a0708,
      emissive: new THREE.Color(0xff2d1f),
      emissiveIntensity: 3.0,
      roughness: 0.3,
      transparent: true,
      opacity: 0.96,
    }),
    seam: new THREE.MeshStandardMaterial({
      color: 0x05060a,
      metalness: 0.2,
      roughness: 0.9,
    }),
  };
}

/* ------------------------------------------------------------------ */
/* geometry helpers                                                   */
/* ------------------------------------------------------------------ */

const V = (x, y, z) => new THREE.Vector3(x, y, z);

/** Build a flat quad (two triangles) from four CCW points. */
function quad(a, b, c, d, mat) {
  const g = new THREE.BufferGeometry();
  g.setAttribute(
    'position',
    new THREE.Float32BufferAttribute(
      [a.x, a.y, a.z, b.x, b.y, b.z, c.x, c.y, c.z, a.x, a.y, a.z, c.x, c.y, c.z, d.x, d.y, d.z],
      3,
    ),
  );
  g.computeVertexNormals();
  return new THREE.Mesh(g, mat);
}

/** Fan-triangulated n-gon — used for window panes with more than 4 corners. */
function polygon(points, mat) {
  const g = new THREE.BufferGeometry();
  const arr = [];
  for (let i = 1; i < points.length - 1; i++) {
    for (const v of [points[0], points[i], points[i + 1]]) arr.push(v.x, v.y, v.z);
  }
  g.setAttribute('position', new THREE.Float32BufferAttribute(arr, 3));
  g.computeVertexNormals();
  return new THREE.Mesh(g, mat);
}

function rounded(w, h, d, r, mat, s = 3) {
  return new THREE.Mesh(new RoundedBoxGeometry(w, h, d, s, r), mat);
}

/* ------------------------------------------------------------------ */
/* the car                                                            */
/* ------------------------------------------------------------------ */

const A = { front: -1.45, rear: 1.42, wheelY: 0.33, halfTrack: 0.775, wheelR: 0.34 };

function buildCar(m) {
  const car = new THREE.Group();
  const parts = [];

  /**
   * Register an exploded assembly.
   * dir  — unit-ish direction it travels
   * dist — travel at full explosion
   * spin — idle rotation while floating
   */
  function part(name, dir, dist, spin = V(0, 0, 0), label = null) {
    const g = new THREE.Group();
    g.name = name;
    car.add(g);
    const p = {
      group: g,
      base: new THREE.Vector3(),
      dir: dir.clone().normalize(),
      dist,
      spin: spin.clone(),
      label,
      labelBox: null,
      delay: 0,
      amount: 0,
    };
    parts.push(p);
    return p;
  }

  /* ---------------- lower body: one extruded side profile ---------------- */

  const bodyShape = new THREE.Shape();
  bodyShape.moveTo(-2.14, 0.19);
  bodyShape.quadraticCurveTo(-2.31, 0.2, -2.33, 0.4);
  bodyShape.lineTo(-2.31, 0.58);
  bodyShape.quadraticCurveTo(-2.29, 0.71, -2.13, 0.75);
  bodyShape.quadraticCurveTo(-1.62, 0.79, -0.96, 0.83);
  bodyShape.quadraticCurveTo(-0.74, 0.845, -0.52, 0.885);
  bodyShape.lineTo(-0.3, 0.9);
  bodyShape.lineTo(1.5, 0.925);
  bodyShape.quadraticCurveTo(1.92, 0.93, 2.13, 0.9);
  bodyShape.lineTo(2.29, 0.84);
  bodyShape.lineTo(2.31, 0.62);
  bodyShape.quadraticCurveTo(2.32, 0.36, 2.16, 0.22);
  bodyShape.lineTo(1.9, 0.19);
  bodyShape.absarc(A.rear, 0.19, 0.485, 0, Math.PI, false);
  bodyShape.lineTo(-0.965, 0.19);
  bodyShape.absarc(A.front, 0.19, 0.485, 0, Math.PI, false);
  bodyShape.lineTo(-2.14, 0.19);

  const bodyGeo = new THREE.ExtrudeGeometry(bodyShape, {
    depth: 1.69,
    bevelEnabled: true,
    bevelSize: 0.045,
    bevelThickness: 0.062,
    bevelSegments: 3,
    curveSegments: 28,
    steps: 1,
  });
  bodyGeo.translate(0, 0, -0.845);
  bodyGeo.computeVertexNormals();

  const shell = part('shell', V(0, -1, 0), 0.26);
  const bodyMesh = new THREE.Mesh(bodyGeo, m.paint);
  shell.group.add(bodyMesh);

  // Rocker shadow line — a thin dark strip at the very bottom of the body,
  // flush with the panel so it never reads as a running board.
  for (const s of [-1, 1]) {
    const sill = new THREE.Mesh(new THREE.BoxGeometry(2.55, 0.02, 0.008), m.seam);
    sill.position.set(0.0, 0.215, s * 0.905);
    shell.group.add(sill);
  }

  // Shut lines: vertical seams + belt line. Cheap, but they sell the panels.
  for (const s of [-1, 1]) {
    for (const x of [-0.52, 0.86]) {
      const seam = new THREE.Mesh(new THREE.BoxGeometry(0.008, 0.58, 0.012), m.seam);
      seam.position.set(x, 0.57, s * 0.918);
      shell.group.add(seam);
    }
    const belt = new THREE.Mesh(new THREE.BoxGeometry(2.32, 0.01, 0.012), m.seam);
    belt.position.set(0.08, 0.9, s * 0.918);
    shell.group.add(belt);
    // door handle
    const handle = rounded(0.17, 0.032, 0.02, 0.01, m.chrome);
    handle.position.set(0.04, 0.79, s * 0.925);
    shell.group.add(handle);
  }

  /* --------------------------- greenhouse -------------------------------- */

  const cabinShape = new THREE.Shape();
  cabinShape.moveTo(-0.62, 0.86);
  cabinShape.lineTo(-0.1, 1.235);
  cabinShape.quadraticCurveTo(0.04, 1.29, 0.4, 1.298);
  cabinShape.lineTo(0.9, 1.3);
  cabinShape.quadraticCurveTo(1.22, 1.283, 1.44, 1.2);
  cabinShape.quadraticCurveTo(1.74, 1.1, 1.88, 0.95);
  cabinShape.lineTo(1.9, 0.86);
  cabinShape.lineTo(-0.62, 0.86);

  const cabinGeo = new THREE.ExtrudeGeometry(cabinShape, {
    depth: 1.22,
    bevelEnabled: true,
    bevelSize: 0.055,
    bevelThickness: 0.058,
    bevelSegments: 3,
    curveSegments: 22,
    steps: 1,
  });
  cabinGeo.translate(0, 0, -0.61);
  cabinGeo.computeVertexNormals();

  const cabin = part('cabin', V(0, 1, 0), 0.8, V(0, 0.06, 0), {
    title: 'Greenhouse',
    sub: 'Acoustic laminated glass',
    at: V(0.62, 1.33, 0),
  });

  // Painted greenhouse volume, with glass fitted into it. Keeping the shell
  // solid (rather than a glass block with a roof plate on top) is what stops
  // the roof from reading as a separate object.
  cabin.group.add(new THREE.Mesh(cabinGeo, m.paint));

  const glassZ = 0.695;
  for (const s of [-1, 1]) {
    const z = s * glassZ;
    // Front door glass — follows A-pillar rake and the roof line.
    const front = quad(
      V(-0.42, 0.945, z),
      V(-0.055, 1.225, z),
      V(0.56, 1.245, z),
      V(0.56, 0.945, z),
      m.glass,
    );
    // Rear door glass — shorter, tapering into the C-pillar.
    const rear = polygon(
      [
        V(0.625, 0.945, z),
        V(0.625, 1.243, z),
        V(1.02, 1.238, z),
        V(1.34, 1.06, z),
        V(1.5, 0.945, z),
      ],
      m.glass,
    );
    cabin.group.add(front);
    cabin.group.add(rear);

    // B-pillar between the two panes.
    const bPillar = rounded(0.062, 0.31, 0.028, 0.012, m.paintDark);
    bPillar.position.set(0.593, 1.095, s * 0.702);
    cabin.group.add(bPillar);

    // Chrome daylight surround.
    const trim = new THREE.Mesh(new THREE.BoxGeometry(1.92, 0.012, 0.012), m.chrome);
    trim.position.set(0.55, 0.938, s * 0.7);
    cabin.group.add(trim);
  }

  // Windscreen, anchored to the A-pillar plane and pushed 14mm proud.
  const screen = quad(
    V(-0.6, 0.875, -0.53),
    V(-0.6, 0.875, 0.53),
    V(-0.115, 1.228, 0.53),
    V(-0.115, 1.228, -0.53),
    m.glass,
  );
  screen.position.x = -0.014;
  cabin.group.add(screen);

  // Backlight on the fastback slope.
  const backlight = quad(
    V(1.4, 1.215, -0.48),
    V(1.4, 1.215, 0.48),
    V(1.86, 0.945, 0.46),
    V(1.86, 0.945, -0.46),
    m.glass,
  );
  backlight.position.z = 0.001;
  cabin.group.add(backlight);

  /* ----------------------------- hood ------------------------------------ */

  const hood = part('hood', V(-0.9, 0.6, 0), 0.95, V(0.02, 0, 0), {
    title: 'Bonnet',
    sub: 'Aluminium, 4.1 kg',
    at: V(-1.1, 0.9, 0),
  });
  {
    // A thin slab, not a bare quad: a zero-thickness surface seen at a
    // shallow angle during the explosion reads as a floating grey sheet.
    const panel = rounded(1.58, 0.03, 1.58, 0.012, m.paint);
    panel.position.set(-1.35, 0.824, 0);
    panel.rotation.z = 0.1;
    hood.group.add(panel);
    // Shut lines down each flank of the bonnet.
    for (const s of [-1, 1]) {
      const shut = new THREE.Mesh(new THREE.BoxGeometry(1.58, 0.006, 0.008), m.seam);
      shut.position.set(-1.35, 0.83, s * 0.79);
      shut.rotation.z = -0.055;
      hood.group.add(shut);
    }
  }

  /* ---------------------------- boot lid --------------------------------- */

  const boot = part('boot', V(0.9, 0.55, 0), 0.9, V(-0.02, 0, 0), {
    title: 'Tailgate',
    sub: 'Carbon composite',
    at: V(1.8, 0.98, 0),
  });
  {
    const panel = rounded(0.6, 0.03, 1.5, 0.012, m.paint);
    panel.position.set(1.85, 0.908, 0);
    panel.rotation.z = -0.078;
    boot.group.add(panel);
    // ducktail lip
    const lip = rounded(0.09, 0.04, 1.34, 0.018, m.paintDark);
    lip.position.set(2.1, 0.93, 0);
    boot.group.add(lip);
  }

  /* --------------------------- bumpers ----------------------------------- */

  const frontBumper = part('frontBumper', V(-1, 0.18, 0), 0.66, V(0, 0.05, 0), {
    title: 'Front fascia',
    sub: 'Single-piece grille',
    at: V(-2.3, 0.5, 0),
  });
  {
    const b = rounded(0.19, 0.28, 1.72, 0.05, m.paint);
    b.position.set(-2.23, 0.6, 0);
    frontBumper.group.add(b);

    // Single-frame grille: a dark recess with two horizontal blades.
    const grille = rounded(0.05, 0.19, 1.04, 0.03, m.carbon);
    grille.position.set(-2.33, 0.6, 0);
    frontBumper.group.add(grille);
    for (const y of [0.545, 0.66]) {
      const blade = rounded(0.03, 0.015, 1.0, 0.008, m.chrome);
      blade.position.set(-2.345, y, 0);
      frontBumper.group.add(blade);
    }

    // Lower intake + splitter keep the nose from looking tall.
    const intake = rounded(0.06, 0.09, 1.34, 0.03, m.carbon);
    intake.position.set(-2.29, 0.4, 0);
    frontBumper.group.add(intake);
    const splitter = rounded(0.36, 0.028, 1.62, 0.012, m.carbon);
    splitter.position.set(-2.18, 0.29, 0);
    frontBumper.group.add(splitter);
  }

  const rearBumper = part('rearBumper', V(1, 0.18, 0), 0.66, V(0, -0.05, 0), {
    title: 'Rear diffuser',
    sub: 'Dual-stage extractor',
    at: V(2.32, 0.5, 0),
  });
  {
    const b = rounded(0.22, 0.42, 1.68, 0.08, m.paint);
    b.position.set(2.24, 0.5, 0);
    rearBumper.group.add(b);
    const diff = rounded(0.3, 0.05, 1.5, 0.02, m.carbon);
    diff.position.set(2.2, 0.3, 0);
    rearBumper.group.add(diff);
    for (const s of [-1, 1]) {
      const pipe = new THREE.Mesh(new THREE.CylinderGeometry(0.055, 0.06, 0.16, 20, 1, true), m.chrome);
      pipe.rotation.z = Math.PI / 2;
      pipe.position.set(2.26, 0.34, s * 0.55);
      rearBumper.group.add(pipe);
    }
  }

  /* ----------------------------- lights ---------------------------------- */

  const lightsF = part('lightsF', V(-1, 0.32, 0), 0.74, V(0, 0, 0), {
    title: 'Matrix LED',
    sub: '32-segment adaptive',
    at: V(-2.2, 0.78, 0.6),
  });
  {
    for (const s of [-1, 1]) {
      // Slim L-shaped daytime signature.
      const bar = rounded(0.06, 0.026, 0.46, 0.012, m.emissive);
      bar.position.set(-2.295, 0.705, s * 0.54);
      bar.rotation.y = s * 0.14;
      lightsF.group.add(bar);

      const drop = rounded(0.05, 0.085, 0.05, 0.02, m.emissive);
      drop.position.set(-2.295, 0.668, s * 0.765);
      lightsF.group.add(drop);

      const housing = rounded(0.085, 0.075, 0.54, 0.022, m.glass);
      housing.position.set(-2.275, 0.703, s * 0.54);
      housing.rotation.y = s * 0.1;
      lightsF.group.add(housing);
    }
  }

  const lightsR = part('lightsR', V(1, 0.32, 0), 0.72, V(0, 0, 0), {
    title: 'OLED signature',
    sub: 'Full-width light bar',
    at: V(2.3, 0.86, 0),
  });
  {
    const bar = rounded(0.04, 0.032, 1.5, 0.014, m.tail);
    bar.position.set(2.315, 0.8, 0);
    lightsR.group.add(bar);
    for (const s of [-1, 1]) {
      const block = rounded(0.05, 0.075, 0.36, 0.02, m.tail);
      block.position.set(2.305, 0.77, s * 0.6);
      lightsR.group.add(block);
    }
  }

  /* ----------------------------- wheels ---------------------------------- */

  const wheels = [];
  const wheelSpecs = [
    { x: A.front, z: -1, label: 'Front left' },
    { x: A.front, z: 1, label: 'Front right' },
    { x: A.rear, z: -1, label: 'Rear left' },
    { x: A.rear, z: 1, label: 'Rear right' },
  ];

  wheelSpecs.forEach((spec, i) => {
    const s = spec.z;
    const p = part(
      'wheel' + i,
      V(spec.x < 0 ? -0.16 : 0.16, 0.02, s),
      0.68,
      // Spin about the axle (z), not about x: an x rotation tips the wheel like
      // a coin and the tyre reads as a black wedge instead of a circle.
      V(0, 0, 0.55 * s),
      i === 0
        ? { title: 'Forged wheel', sub: '275/35 R20 · carbon ceramic', at: V(spec.x, 0.34, s * 0.95) }
        : null,
    );
    p.group.position.set(spec.x, A.wheelY, s * A.halfTrack);

    // Tyre as a torus: gives a real sidewall profile and lets the rim show.
    const tyre = new THREE.Mesh(new THREE.TorusGeometry(0.272, 0.068, 22, 64), m.rubber);
    p.group.add(tyre);

    // Tread band
    const tread = new THREE.Mesh(new THREE.CylinderGeometry(0.338, 0.338, 0.18, 64, 1, true), m.rubber);
    tread.rotation.x = Math.PI / 2;
    p.group.add(tread);

    // Dark backing so gaps between spokes read as depth, not a hole.
    const back = new THREE.Mesh(new THREE.CircleGeometry(0.215, 36), m.carbon);
    back.position.z = s * -0.055;
    back.rotation.y = s > 0 ? 0 : Math.PI;
    p.group.add(back);

    // Polished rim lip.
    const lip = new THREE.Mesh(new THREE.TorusGeometry(0.238, 0.016, 12, 60), m.chrome);
    lip.position.z = s * 0.082;
    p.group.add(lip);

    // Brake disc + copper caliper, visible through the spokes.
    const disc = new THREE.Mesh(new THREE.CylinderGeometry(0.185, 0.185, 0.022, 40), m.steel);
    disc.rotation.x = Math.PI / 2;
    disc.position.z = s * -0.02;
    p.group.add(disc);
    const caliper = rounded(0.075, 0.15, 0.055, 0.02, m.copper);
    caliper.position.set(-0.14, 0.02, s * 0.01);
    p.group.add(caliper);

    // Ten spokes (five twin pairs) sweeping from the cap to the lip.
    for (let k = 0; k < 5; k++) {
      for (const offset of [-0.055, 0.055]) {
        const spoke = rounded(0.036, 0.2, 0.026, 0.012, m.chrome);
        spoke.position.set(offset, 0.105, s * 0.075);
        spoke.rotation.z = offset * 2.2;
        const holder = new THREE.Group();
        holder.rotation.z = (k / 5) * Math.PI * 2;
        holder.add(spoke);
        p.group.add(holder);
      }
    }

    const cap = new THREE.Mesh(new THREE.CylinderGeometry(0.045, 0.045, 0.03, 24), m.copper);
    cap.rotation.x = Math.PI / 2;
    cap.position.z = s * 0.085;
    p.group.add(cap);

    // Inner wheel well belongs to the body, not the wheel: attached to the
    // wheel it flew out with the tyre and sat on the panelwork as a black
    // half-disc mid-explosion.
    const well = new THREE.Mesh(new THREE.CircleGeometry(0.47, 32), m.carbon);
    well.position.set(spec.x, A.wheelY, s * 0.42);
    well.rotation.y = s > 0 ? 0 : Math.PI;
    shell.group.add(well);

    wheels.push(p);
  });

  /* ----------------------------- engine ---------------------------------- */

  const engine = part('engine', V(-0.05, 1, 0), 0.6, V(0, 0.12, 0), {
    title: '2.0 TFSI · 265 hp',
    sub: 'Four-cylinder, turbocharged',
    at: V(-1.3, 0.62, 0),
  });
  {
    const block = rounded(0.62, 0.34, 0.52, 0.05, m.carbon);
    block.position.set(-1.32, 0.46, 0);
    engine.group.add(block);

    const head = rounded(0.56, 0.11, 0.46, 0.03, m.steel);
    head.position.set(-1.32, 0.66, 0);
    engine.group.add(head);

    const cover = rounded(0.5, 0.045, 0.4, 0.02, m.copper);
    cover.position.set(-1.32, 0.73, 0);
    engine.group.add(cover);

    // intake runners
    for (let i = 0; i < 4; i++) {
      const runner = new THREE.Mesh(new THREE.CylinderGeometry(0.028, 0.028, 0.18, 12), m.chrome);
      runner.position.set(-1.56 + i * 0.13, 0.7, 0.28);
      runner.rotation.z = 0.5;
      engine.group.add(runner);
    }

    const manifold = rounded(0.5, 0.1, 0.12, 0.04, m.steel);
    manifold.position.set(-1.32, 0.66, 0.36);
    engine.group.add(manifold);

    const turbo = new THREE.Mesh(new THREE.TorusGeometry(0.09, 0.05, 12, 26), m.steel);
    turbo.position.set(-1.6, 0.55, -0.32);
    engine.group.add(turbo);
    const snail = new THREE.Mesh(new THREE.CylinderGeometry(0.1, 0.08, 0.1, 22), m.steel);
    snail.position.set(-1.6, 0.55, -0.42);
    snail.rotation.x = Math.PI / 2;
    engine.group.add(snail);

    const belt = new THREE.Mesh(new THREE.TorusGeometry(0.11, 0.014, 6, 30), m.rubber);
    belt.position.set(-1.55, 0.5, 0.3);
    belt.rotation.y = Math.PI / 2;
    engine.group.add(belt);

    // acoustic cover detail
    const badge = rounded(0.16, 0.012, 0.09, 0.005, m.chrome);
    badge.position.set(-1.32, 0.758, 0);
    engine.group.add(badge);
  }

  /* --------------------------- underbody --------------------------------- */

  const chassis = part('chassis', V(0, -1, 0), 0.22, V(0, 0, 0), {
    title: 'Chassis',
    sub: 'Aluminium + carbon core',
    at: V(0.2, 0.16, 0),
  });
  {
    const floor = rounded(3.6, 0.1, 1.56, 0.04, m.carbon);
    floor.position.set(0.05, 0.17, 0);
    chassis.group.add(floor);

    for (const s of [-1, 1]) {
      const rail = rounded(3.4, 0.1, 0.1, 0.03, m.steel);
      rail.position.set(0.05, 0.27, s * 0.62);
      chassis.group.add(rail);
    }
    const tunnel = rounded(2.2, 0.12, 0.34, 0.04, m.carbon);
    tunnel.position.set(0.1, 0.26, 0);
    chassis.group.add(tunnel);

    // axle + coilovers
    for (const spec of wheelSpecs) {
      const axle = new THREE.Mesh(new THREE.CylinderGeometry(0.035, 0.035, 0.5, 12), m.steel);
      axle.position.set(spec.x, 0.32, spec.z * 0.5);
      axle.rotation.x = Math.PI / 2;
      chassis.group.add(axle);

      const coil = new THREE.Mesh(new THREE.TorusGeometry(0.055, 0.015, 8, 40, Math.PI * 6), m.copper);
      coil.position.set(spec.x, 0.5, spec.z * 0.58);
      coil.rotation.y = Math.PI / 2;
      chassis.group.add(coil);
      const damper = new THREE.Mesh(new THREE.CylinderGeometry(0.02, 0.02, 0.36, 10), m.chrome);
      damper.position.set(spec.x, 0.5, spec.z * 0.58);
      chassis.group.add(damper);
    }

    // fuel cell + battery
    const tank = rounded(0.7, 0.24, 1.0, 0.08, m.carbon);
    tank.position.set(1.05, 0.3, 0);
    chassis.group.add(tank);
    const battery = rounded(0.4, 0.18, 0.5, 0.04, m.emissive);
    battery.position.set(-1.95, 0.34, 0);
    chassis.group.add(battery);
  }

  /* ---------------------------- interior --------------------------------- */

  const interior = part('interior', V(0, 1, 0), 0.36, V(0, 0.04, 0), {
    title: 'Cabin',
    sub: 'Nappa · 14-way',
    at: V(0.55, 1.15, -0.3),
  });
  {
    for (const s of [-1, 1]) {
      const seat = rounded(0.44, 0.12, 0.44, 0.04, m.paintDark);
      seat.position.set(0.06, 0.62, s * 0.34);
      interior.group.add(seat);
      const back = rounded(0.13, 0.5, 0.42, 0.05, m.paintDark);
      back.position.set(0.34, 0.86, s * 0.34);
      back.rotation.z = 0.18;
      interior.group.add(back);
      const headrest = rounded(0.11, 0.16, 0.24, 0.04, m.paintDark);
      headrest.position.set(0.42, 1.1, s * 0.34);
      headrest.rotation.z = 0.18;
      interior.group.add(headrest);
    }
    const bench = rounded(0.5, 0.12, 1.1, 0.05, m.paintDark);
    bench.position.set(1.1, 0.62, 0);
    interior.group.add(bench);
    const benchBack = rounded(0.13, 0.46, 1.08, 0.05, m.paintDark);
    benchBack.position.set(1.36, 0.84, 0);
    benchBack.rotation.z = 0.2;
    interior.group.add(benchBack);

    const dash = rounded(0.34, 0.18, 1.28, 0.06, m.carbon);
    dash.position.set(-0.42, 0.84, 0);
    interior.group.add(dash);

    const screen = rounded(0.015, 0.13, 0.42, 0.008, m.emissive);
    screen.position.set(-0.24, 0.88, 0.14);
    interior.group.add(screen);

    const wheelRim = new THREE.Mesh(new THREE.TorusGeometry(0.145, 0.022, 10, 34), m.carbon);
    wheelRim.position.set(-0.3, 0.86, -0.34);
    wheelRim.rotation.y = Math.PI / 2;
    wheelRim.rotation.z = 0.25;
    interior.group.add(wheelRim);
    const column = new THREE.Mesh(new THREE.CylinderGeometry(0.025, 0.03, 0.24, 10), m.steel);
    column.position.set(-0.38, 0.84, -0.34);
    column.rotation.z = Math.PI / 2;
    interior.group.add(column);
  }

  /* ---------------------------- mirrors ---------------------------------- */

  const mirrors = part('mirrors', V(0, 0.15, 0), 0.5, V(0, 0, 0), {
    title: 'Camera mirrors',
    sub: 'Digital, heated',
    at: V(-0.48, 1.0, 0.92),
  });
  for (const s of [-1, 1]) {
    const stalk = rounded(0.09, 0.03, 0.11, 0.012, m.carbon);
    stalk.position.set(-0.46, 0.9, s * 0.9);
    mirrors.group.add(stalk);
    const cap = rounded(0.15, 0.062, 0.075, 0.025, m.paint);
    cap.position.set(-0.47, 0.915, s * 0.965);
    mirrors.group.add(cap);
    const face = new THREE.Mesh(new THREE.PlaneGeometry(0.12, 0.05), m.chrome);
    face.position.set(-0.39, 0.915, s * 0.965);
    face.rotation.y = s > 0 ? -0.12 : Math.PI + 0.12;
    mirrors.group.add(face);
  }

  /* -------------------------- fender flares ------------------------------ */
  // A raised arch lip is the single strongest cue that a car is modern: it
  // breaks the slab side into shoulder / haunch / sill. Kept thin so it reads
  // as pressed bodywork rather than bolt-on trim.
  for (const spec of wheelSpecs) {
    for (const s of [-1, 1]) {
      const flare = new THREE.Mesh(
        new THREE.TorusGeometry(0.5, 0.02, 8, 40, Math.PI),
        m.paint,
      );
      flare.position.set(spec.x, 0.195, s * 0.898);
      shell.group.add(flare);
    }
  }    // capture rest transforms now that every child is placed
  for (const p of parts) p.base.copy(p.group.position);

  // A short stagger keeps the tear-down legible without turning it into a
  // spread-out cascade: every assembly is off the car within ~0.18 of the
  // 0..1 explode range.
  parts.forEach((p, i) => {
    p.delay = clamp(i / parts.length, 0, 0.5) * 0.16;
  });

  return { car, parts };
}

/* ------------------------------------------------------------------ */
/* label overlay                                                      */
/* ------------------------------------------------------------------ */

const LABEL_FONTS = [
  // Absolute URLs resolved against the document base so the files load the same
  // way from any baseHref. The families exist only for the DOM label overlay —
  // Flutter's own faces live inside CanvasKit and cannot be used by DOM text.
  { family: 'OtoSans', file: 'assets/assets/fonts/Sora-SemiBold.ttf', weight: '600' },
  { family: 'OtoMono', file: 'assets/assets/fonts/JetBrainsMono-Medium.ttf', weight: '500' },
];

/**
 * Register the label faces through the FontFace API rather than a CSS
 * `@font-face` rule.
 *
 * The CSS route fails inside the Flutter document: CanvasKit has already
 * fetched the same TTF through `fetch`, and the stylesheet's font request ends
 * up rejected — which surfaces as an unhandled `NetworkError` in the console
 * while the labels silently fall back to a system font. Building the FontFace
 * by hand both avoids that path and gives us a promise we can handle.
 */
function loadLabelFonts() {
  if (typeof FontFace === 'undefined' || !document.fonts) return;
  for (const spec of LABEL_FONTS) {
    let present = false;
    document.fonts.forEach((f) => {
      if (f.family.replace(/["']/g, '') === spec.family) present = true;
    });
    if (present) continue;
    try {
      const href = new URL(spec.file, document.baseURI).href;
      const face = new FontFace(spec.family, `url("${href}")`, { weight: spec.weight, display: 'swap' });
      face.load().then((loaded) => document.fonts.add(loaded)).catch(() => {
        // Non-fatal: the label CSS declares a system fallback stack.
      });
    } catch (e) {
      /* older engines without the FontFace constructor — fallbacks apply */
    }
  }
}

/**
 * The captions that are worth printing, in the order they get to claim space.
 *
 * Every assembly in the car carries a label, but an exploded view with twelve
 * of them is a diagram nobody can read — the callouts end up stacked over each
 * other and over the body. Six carries the story and leaves the geometry room
 * to breathe.
 */
const LABEL_PRIORITY = [
  '2.0 TFSI · 265 hp',
  'Chassis',
  'Greenhouse',
  'Forged wheel',
  'Matrix LED',
  'Rear diffuser',
];

function buildLabels(container, parts) {
  const labelled = parts.filter((p) => p.label);
  const chosen = LABEL_PRIORITY
    .map((title) => labelled.find((p) => p.label.title === title))
    .filter(Boolean);
  const list = chosen.length >= 4 ? chosen : labelled.slice(0, 6);
  const style = document.createElement('style');
  style.textContent = `
    .oto-lbl{position:absolute;left:0;top:0;transform:translate(0,-50%);display:flex;align-items:flex-start;gap:9px;
      pointer-events:none;opacity:0;will-change:transform,opacity;transition:none;white-space:nowrap;}
    .oto-lbl .dot{width:5px;height:5px;margin-top:5px;border-radius:50%;background:#d9a76a;
      box-shadow:0 0 12px 2px rgba(217,167,106,.7);flex:none}
    .oto-lbl .bar{position:absolute;left:-26px;top:5px;width:22px;height:1px;
      background:linear-gradient(90deg,rgba(217,167,106,0),rgba(217,167,106,.75))}
    .oto-lbl .t{font-family:'OtoSans',system-ui,sans-serif;font-size:11px;letter-spacing:.14em;
      text-transform:uppercase;color:#f3efe7;line-height:1.1;
      text-shadow:0 0 10px rgba(0,0,0,.95),0 1px 2px rgba(0,0,0,.9)}
    .oto-lbl .s{font-family:'OtoMono',ui-monospace,monospace;font-size:9px;letter-spacing:.08em;
      color:rgba(255,255,255,.46);margin-top:4px;
      text-shadow:0 0 10px rgba(0,0,0,.95),0 1px 2px rgba(0,0,0,.9)}
    .oto-lbl--left{flex-direction:row-reverse;text-align:right}
    .oto-lbl--left .bar{left:auto;right:-26px;
      background:linear-gradient(270deg,rgba(217,167,106,0),rgba(217,167,106,.75))}
  `;
  document.head.appendChild(style);
  loadLabelFonts();

  return list.map((p) => {
    const el = document.createElement('div');
    el.className = 'oto-lbl';
    el.innerHTML = `<div class="bar"></div><div class="dot"></div><div><div class="t">${p.label.title}</div><div class="s">${p.label.sub}</div></div>`;
    container.appendChild(el);
    return { part: p, el };
  });
}

/* ------------------------------------------------------------------ */
/* scene                                                              */
/* ------------------------------------------------------------------ */

const state = {
  mounted: false,
  progress: 0,
  target: { e: 1, orbit: 2.2, radius: 8.9, height: 1.78, dive: 0, aimY: 0.66 },
  cur: { e: 1, orbit: 2.2, radius: 8.9, height: 1.78, dive: 0, aimY: 0.66 },
  reduced: false,
  floor: null,
  stageEl: null,
  // Pull-back factor derived from the viewport aspect ratio: a narrow stage
  // (the auth column) needs a longer lens distance or the car gets cropped.
  fit: 1,
};

const OtoCar = {
  ready: false,
  mount(container) {
    if (state.mounted || !container) return;
    state.mounted = true;

    const m = materials();
    const renderer = new THREE.WebGLRenderer({
      antialias: true,
      alpha: true,
      powerPreference: 'high-performance',
    });
    renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 1.85));
    renderer.setClearColor(0x000000, 0);
    renderer.outputColorSpace = THREE.SRGBColorSpace;
    renderer.toneMapping = THREE.ACESFilmicToneMapping;
    renderer.toneMappingExposure = 1.0;
    renderer.domElement.style.width = '100%';
    renderer.domElement.style.height = '100%';
    renderer.domElement.style.display = 'block';
    renderer.domElement.style.pointerEvents = 'none';

    // An inner, clipping wrapper: the DOM labels are absolutely positioned and
    // would otherwise anchor to whatever the nearest positioned ancestor is
    // (usually the page), which is how a label ends up floating over the nav.
    const stage = document.createElement('div');
    stage.style.cssText = 'position:absolute;inset:0;overflow:hidden;';
    container.appendChild(stage);
    stage.appendChild(renderer.domElement);
    state.stageEl = stage;

    const scene = new THREE.Scene();
    const camera = new THREE.PerspectiveCamera(31, 1, 0.1, 100);

    // Image-based lighting from a procedural studio room.
    const pmrem = new THREE.PMREMGenerator(renderer);
    pmrem.compileEquirectangularShader();
    // 0.03 rad of blur is the widest sigma that stays inside three's 20-sample
    // PMREM kernel; 0.05 overflowed it and logged a Skia clip warning.
    const env = pmrem.fromScene(new RoomEnvironment(), 0.03).texture;
    scene.environment = env;

    // Key + rim lights accent the paint edges.
    const key = new THREE.DirectionalLight(0xffffff, 2.1);
    key.position.set(-4, 7, 5);
    scene.add(key);
    const rim = new THREE.DirectionalLight(0x9ec6ff, 2.4);
    rim.position.set(6, 3.5, -5);
    scene.add(rim);
    const fill = new THREE.DirectionalLight(0xffd0a0, 0.8);
    fill.position.set(-2, 1.5, -6);
    scene.add(fill);
    scene.add(new THREE.HemisphereLight(0x9fb4d8, 0x0a0a0c, 0.35));

    const { car, parts } = buildCar(m);
    scene.add(car);

    /* floor: gradient pool + soft contact shadow ---------------------- */
    const floorGeo = new THREE.PlaneGeometry(26, 26);
    const c = document.createElement('canvas');
    c.width = c.height = 512;
    const ctx = c.getContext('2d');
    const grd = ctx.createRadialGradient(256, 256, 10, 256, 256, 256);
    grd.addColorStop(0, 'rgba(30,34,42,0.95)');
    grd.addColorStop(0.45, 'rgba(12,14,18,0.72)');
    grd.addColorStop(1, 'rgba(0,0,0,0)');
    ctx.fillStyle = grd;
    ctx.fillRect(0, 0, 512, 512);
    const floorTex = new THREE.CanvasTexture(c);
    floorTex.colorSpace = THREE.SRGBColorSpace;
    // Deliberately unlit: a metal floor material picks up the studio
    // environment and turns the plane's far half into a bright grey sheet
    // once the camera lifts during the explosion. A basic material keeps it
    // as the soft light pool it is meant to be.
    const floor = new THREE.Mesh(
      floorGeo,
      new THREE.MeshBasicMaterial({
        map: floorTex,
        transparent: true,
        opacity: 0.85,
        depthWrite: false,
      }),
    );
    floor.rotation.x = -Math.PI / 2;
    floor.position.y = 0;
    scene.add(floor);
    state.floor = floor;

    // contact shadow
    const sc = document.createElement('canvas');
    sc.width = 512;
    sc.height = 256;
    const sx = sc.getContext('2d');
    const sg = sx.createRadialGradient(256, 128, 8, 256, 128, 250);
    sg.addColorStop(0, 'rgba(0,0,0,0.92)');
    sg.addColorStop(0.5, 'rgba(0,0,0,0.42)');
    sg.addColorStop(1, 'rgba(0,0,0,0)');
    sx.fillStyle = sg;
    sx.fillRect(0, 0, 512, 256);
    const shadowTex = new THREE.CanvasTexture(sc);
    const shadow = new THREE.Mesh(
      new THREE.PlaneGeometry(6.6, 3.4),
      new THREE.MeshBasicMaterial({ map: shadowTex, transparent: true, opacity: 0.9, depthWrite: false }),
    );
    shadow.rotation.x = -Math.PI / 2;
    shadow.position.y = 0.004;
    scene.add(shadow);

    // technical ring on the floor
    const ringMat = new THREE.MeshBasicMaterial({
      color: 0xd9a76a,
      transparent: true,
      opacity: 0.22,
      side: THREE.DoubleSide,
    });
    const ring = new THREE.Mesh(new THREE.RingGeometry(2.55, 2.57, 128), ringMat);
    ring.rotation.x = -Math.PI / 2;
    ring.position.y = 0.006;
    scene.add(ring);
    const ticks = new THREE.Group();
    for (let i = 0; i < 64; i++) {
      const tick = new THREE.Mesh(new THREE.PlaneGeometry(0.012, i % 8 === 0 ? 0.16 : 0.07), ringMat.clone());
      tick.material.opacity = i % 8 === 0 ? 0.4 : 0.14;
      tick.rotation.x = -Math.PI / 2;
      const a = (i / 64) * Math.PI * 2;
      tick.position.set(Math.cos(a) * 2.72, 0.006, Math.sin(a) * 2.72);
      tick.rotation.z = -a;
      ticks.add(tick);
    }
    scene.add(ticks);

    /* dust motes ----------------------------------------------------- */
    const dustCount = 220;
    const dustPos = new Float32Array(dustCount * 3);
    for (let i = 0; i < dustCount; i++) {
      dustPos[i * 3] = (Math.random() - 0.5) * 9;
      dustPos[i * 3 + 1] = Math.random() * 3.4;
      dustPos[i * 3 + 2] = (Math.random() - 0.5) * 7;
    }
    const dustGeo = new THREE.BufferGeometry();
    dustGeo.setAttribute('position', new THREE.BufferAttribute(dustPos, 3));
    const dust = new THREE.Points(
      dustGeo,
      new THREE.PointsMaterial({
        size: 0.022,
        color: 0xcfd8e6,
        transparent: true,
        opacity: 0.5,
        depthWrite: false,
        blending: THREE.AdditiveBlending,
      }),
    );
    scene.add(dust);

    const labels = buildLabels(stage, parts);
    // Caption widths are measured once the overlay fonts have settled; until
    // then the fallback face gives a slightly different width and the greedy
    // placer would work from stale boxes.
    if (document.fonts && document.fonts.ready) {
      document.fonts.ready.then(() => {
        for (const l of labels) l.part.labelBox = null;
      }).catch(() => {});
    }

    /* resize --------------------------------------------------------- */
    const resize = () => {
      const w = stage.clientWidth || container.clientWidth || 1;
      const h = stage.clientHeight || container.clientHeight || 1;
      renderer.setSize(w, h, false);
      camera.aspect = w / h;
      camera.updateProjectionMatrix();
      state.fit = clamp(1.32 / (w / h), 1, 1.9);
    };
    resize();
    if (window.ResizeObserver) new ResizeObserver(resize).observe(container);
    window.addEventListener('resize', resize);

    /* loop ----------------------------------------------------------- */
    const clock = new THREE.Clock();
    const target = new THREE.Vector3(0, 0.66, 0);
    const tmp = new THREE.Vector3();
    // Recycled per frame — allocating vectors inside the render loop is the
    // fastest way to hand the GC a reason to stutter.
    const diveTarget = new THREE.Vector3(-1.3, 0.62, 0);
    const aim = new THREE.Vector3();
    let t = 0;
    let visibilityTick = 0;
    let onScreen = true;

    const frame = () => {
      const dt = Math.min(clock.getDelta(), 0.05);
      t += dt;

      // Culling.
      //
      // Scrolling past the story slides the whole stage out of the viewport and
      // fades it to nothing, but Flutter keeps the platform view alive — so
      // without this the page spends the entire marketing section paying for a
      // full-rate render of a car nobody can see. Re-checked a few times a
      // second: a per-frame getBoundingClientRect() would itself cost layout.
      if (--visibilityTick <= 0) {
        visibilityTick = 10;
        const box = container.getBoundingClientRect();
        // Flutter collapses the platform-view host to zero size once the view
        // leaves the viewport, so a degenerate box means "off screen" just as
        // reliably as a box outside the window.
        const attached = box.width > 2 && box.height > 2;
        onScreen = !document.hidden && attached && box.bottom > -120 && box.top < window.innerHeight + 120;
      }
      if (onScreen) {

      // critically damped smoothing — scroll input can arrive at any rate
      const k = 1 - Math.exp(-7.5 * dt);
      state.cur.e = lerp(state.cur.e, state.target.e, k);
      state.cur.orbit = lerp(state.cur.orbit, state.target.orbit, k);
      state.cur.radius = lerp(state.cur.radius, state.target.radius, k * 0.75);
      state.cur.height = lerp(state.cur.height, state.target.height, k * 0.75);
      state.cur.dive = lerp(state.cur.dive, state.target.dive, k * 0.6);
      state.cur.aimY = lerp(state.cur.aimY, state.target.aimY, k * 0.75);

      // individual parts, staggered
      const e = state.cur.e;
      for (const p of parts) {
        const local = clamp((e - p.delay) / (1 - p.delay || 1), 0, 1);
        const eased = easeInOut(local);
        p.amount = eased;
        p.group.position.copy(p.base).addScaledVector(p.dir, p.dist * eased);
        p.group.rotation.x = p.spin.x * eased + Math.sin(t * 0.6 + p.dist * 7) * 0.012 * eased;
        p.group.rotation.y = p.spin.y * eased;
        p.group.rotation.z = p.spin.z * eased;
      }

      // camera: orbit + dive into the engine bay
      const orbit = state.cur.orbit + (state.reduced ? 0 : Math.sin(t * 0.13) * 0.09);
      const r = state.cur.radius * state.fit * (1 - state.cur.dive * 0.55);
      const camX = Math.cos(orbit) * r;
      const camZ = Math.sin(orbit) * r;
      const camY = state.cur.height * (1 - state.cur.dive * 0.42) + state.cur.dive * 0.1;
      camera.position.set(camX, camY, camZ);
      aim.set(target.x, state.cur.aimY, target.z);
      if (state.cur.dive > 0.001) aim.lerp(diveTarget, state.cur.dive);
      camera.lookAt(aim);

      // The floor fades as the car comes apart so dropped sub-assemblies don't
      // intersect a lit surface and read as clipping.
      if (state.floor) state.floor.material.opacity = 0.85 * (1 - e * 0.7);

      // ambient motion
      ring.rotation.z += dt * 0.06;
      ticks.rotation.y += dt * 0.12;
      dust.rotation.y += dt * 0.02;
      dust.position.y = Math.sin(t * 0.3) * 0.06;

      // label projection
      //
      // Placement is greedy rather than naive: every caption tries its natural
      // side of the anchor, then walks outwards in small vertical steps until
      // it finds a slot that no already-placed caption occupies. Projecting a
      // fully exploded assembly puts five or six anchors within ~40px of each
      // other, and un-placed captions print straight over their neighbours —
      // the overlay reads as mush at exactly the moment it is meant to explain
      // the car.
      const w = stage.clientWidth;
      const h = stage.clientHeight;
      const placed = [];
      for (const { part: p, el } of labels) {
        const show = p.amount > 0.28 ? clamp((p.amount - 0.28) / 0.3, 0, 1) : 0;
        if (show <= 0) {
          el.style.opacity = '0';
          continue;
        }
        tmp.copy(p.label.at);
        p.group.localToWorld(tmp);
        tmp.project(camera);
        // Behind the camera or past the stage edge: fade instead of parking a
        // label on the frame border.
        if (!(tmp.z < 1 && Math.abs(tmp.x) < 1.02 && Math.abs(tmp.y) < 1.05)) {
          el.style.opacity = '0';
          continue;
        }
        // Measured once and cached: reading offsetWidth per frame would force a
        // layout pass inside the render loop.
        if (!p.labelBox) p.labelBox = { w: el.offsetWidth || 120, h: el.offsetHeight || 26 };
        const bw = p.labelBox.w;
        const bh = p.labelBox.h;

        const ax = (tmp.x * 0.5 + 0.5) * w;
        const ay = (-tmp.y * 0.5 + 0.5) * h;
        // Parts on the right of the car annotate rightwards and vice versa, so
        // captions fan out instead of converging on the middle of the body.
        const sides = ax > w * 0.52 ? ['left', 'right'] : ['right', 'left'];
        const gap = 18;

        let pick = null;
        for (const side of sides) {
          const x = side === 'left'
            ? clamp(ax - gap - bw, 8, Math.max(8, w - bw - 8))
            : clamp(ax + gap, 8, Math.max(8, w - bw - 8));
          for (let k = 0; k < 11 && !pick; k++) {
            const dy = k === 0 ? 0 : (k % 2 ? 1 : -1) * Math.ceil(k / 2) * 23;
            const y = clamp(ay + dy, bh / 2 + 10, h - bh / 2 - 10);
            const rect = { x, y: y - bh / 2, w: bw, h: bh };
            const clear = !placed.some((r) =>
              rect.x < r.x + r.w + 6 && rect.x + rect.w + 6 > r.x &&
              rect.y < r.y + r.h + 4 && rect.y + rect.h + 4 > r.y);
            if (clear) pick = { side, x, y, rect };
          }
          if (pick) break;
        }
        if (!pick) {
          // Eight captions around one car is the practical limit. Anything that
          // still cannot find room fades out rather than printing over itself.
          el.style.opacity = '0';
          continue;
        }
        placed.push(pick.rect);
        el.classList.toggle('oto-lbl--left', pick.side === 'left');
        el.style.opacity = String(show * 0.95);
        el.style.transform = `translate(${pick.x}px, ${pick.y}px) translateY(-50%)`;
      }

      renderer.render(scene, camera);
      if (!OtoCar.ready) OtoCar.ready = true;
      }
      state.raf = requestAnimationFrame(frame);
    };
    state.renderer = renderer;
    state.container = container;
    state.raf = requestAnimationFrame(frame);
  },

  /**
   * Progress mapping (scroll-driven):
   *   0.00–0.16  hero orbit, car assembled
   *   0.16–0.55  explosion
   *   0.55–0.70  exploded hold, slow orbit
   *   0.70–0.88  camera dives into the engine
   *   0.88–1.00  reassembly, camera pulls back
   */
  setProgress(p) {
    const v = clamp(p, 0, 1);
    state.progress = v;
    const explodeIn = clamp((v - 0.14) / 0.4, 0, 1);
    const away = clamp((v - 0.86) / 0.14, 0, 1);
    const e = smooth(explodeIn) * (1 - smooth(away));

    state.target.e = e;
    state.target.orbit = 1.95 + v * 0.95;
    // Exploded parts travel outwards, so the camera pulls back as they fan out
    // — otherwise the bumpers and wheels leave the frame. `aimY` rises with the
    // explosion so the floating greenhouse stays in the top third rather than
    // being cropped by the stage frame.
    const spread = smooth(explodeIn);
    state.target.radius = lerp(8.9, 12.3, spread) * (1 - away * 0.06);
    state.target.height = lerp(1.78, 2.42, spread) * (1 - away * 0.2);
    state.target.aimY = lerp(0.66, 1.02, spread);
    state.target.dive = clamp((v - 0.68) / 0.2, 0, 1) * (1 - clamp((v - 0.9) / 0.1, 0, 1));
  },

  setReduced(v) {
    state.reduced = !!v;
  },

  /**
   * Tear the scene down when Flutter destroys the platform view. Without this
   * the render loop keeps running (and keeps a WebGL context alive) after the
   * user leaves the page, which is exactly what makes the rest of the app 
   * feel heavy.
   */
  unmount() {
    if (!state.mounted) return;
    state.mounted = false;
    if (state.raf) cancelAnimationFrame(state.raf);
    state.raf = 0;
    const renderer = state.renderer;
    if (renderer) {
      const canvas = renderer.domElement;
      renderer.dispose();
      if (canvas && canvas.parentNode) canvas.parentNode.removeChild(canvas);
    }
    const container = state.container;
    if (container) {
      while (container.firstChild) container.removeChild(container.firstChild);
    }
    state.renderer = null;
    state.container = null;
    OtoCar.ready = false;
  },
};

window.OtoCar = OtoCar;
window.dispatchEvent(new Event('oto-car-script'));
