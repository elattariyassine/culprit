// The 3D scene behind "Seven ways to be slow": your Mac, your router and the internet, joined by one stream of light.
import {
  ACESFilmicToneMapping, AdditiveBlending, BufferGeometry, CanvasTexture, Color, CylinderGeometry, DirectionalLight, DynamicDrawUsage, ExtrudeGeometry, Float32BufferAttribute, Group,
  InstancedMesh, Mesh, MeshBasicMaterial, MeshStandardMaterial, Object3D, PerspectiveCamera, PlaneGeometry, PMREMGenerator, PointLight, Points, PointsMaterial,
  Scene, Shape, SphereGeometry, SRGBColorSpace, TorusGeometry, Vector3, WebGLRenderer,
} from './three.js'

const GOLD = new Color('#ffd08a'), GREEN = new Color('#6dffb8'), RED = new Color('#ff3b26'), WHITE = new Color('#fffaf0'), FONT = '-apple-system, system-ui, sans-serif'
const clamp = (v, a = 0, b = 1) => Math.min(b, Math.max(a, v)), mix = (a, b, t) => a + (b - a) * t
const smooth = (a, b, v) => { const t = clamp((v - a) / (b - a)); return t * t * (3 - 2 * t) }
const near = (v, to, rate, dt) => mix(v, to, 1 - Math.exp(-rate * dt))

/** Where the camera stands and looks: x, y, z, then the point it looks at. */
const SHOTS = {
  app: [-3.1, 1.9, 6.6, -2.5, 0.95, 0], wifi: [-1.7, 2.1, 8.6, -2.5, 0.95, 0], router: [0.9, 1.5, 5.6, -0.7, 0.85, 0], signin: [2.6, 1.7, 6.4, 1.3, 0.95, 0],
  provider: [2.5, 1.5, 6.4, 1.5, 0.8, 0], dns: [4.2, 2.0, 7.2, 2.7, 1.35, 0], site: [4.6, 2.2, 8.6, 3.5, 1.55, 0],
}
const SITES = [['apple.com', 2.55, 2.55], ['github.com', 4.75, 3.05], ['google.com', 6.5, 1.95]]

const drawings = [], threaded = typeof document === 'undefined'
function drawing(w, h, paint) {
  const c = threaded ? new OffscreenCanvas(w, h) : Object.assign(document.createElement('canvas'), { width: w, height: h })
  const g = c.getContext('2d'), map = new CanvasTexture(c); map.colorSpace = SRGBColorSpace; map.anisotropy = 8
  drawings.push(map); const draw = (...a) => { g.clearRect(0, 0, w, h); paint(g, w, h, ...a); map.needsUpdate = true }
  return { map, draw }
}
const box = (g, x, y, w, h, r, fill) => { g.fillStyle = fill; g.beginPath(); g.roundRect(x, y, w, h, r); g.fill() }
const text = (g, s, x, y, size, fill, weight = 600, align = 'left') => { g.font = `${weight} ${size}px ${FONT}`; g.fillStyle = fill; g.textAlign = align; g.fillText(s, x, y) }
const glowMap = () => { const d = drawing(128, 128, g => { const r = g.createRadialGradient(64, 64, 0, 64, 64, 64); r.addColorStop(0, '#fff'); r.addColorStop(.18, '#ffffff88'); r.addColorStop(.5, '#ffffff1c'); r.addColorStop(1, '#fff0'); g.fillStyle = r; g.fillRect(0, 0, 128, 128) }); d.draw(); return d.map }

/** A flat slab with rounded corners, lying down, top face at y = 0. */
function slab(w, d, h, r, bevel = .012) {
  const s = new Shape(), x = w / 2 - bevel, y = d / 2 - bevel, q = Math.PI / 2
  s.moveTo(-x + r, -y); s.lineTo(x - r, -y); s.absarc(x - r, -y + r, r, -q, 0); s.lineTo(x, y - r); s.absarc(x - r, y - r, r, 0, q)
  s.lineTo(-x + r, y); s.absarc(-x + r, y - r, r, q, 2 * q); s.lineTo(-x, -y + r); s.absarc(-x + r, -y + r, r, 2 * q, 3 * q)
  return new ExtrudeGeometry(s, { depth: h - bevel * 2, bevelEnabled: true, bevelSize: bevel, bevelThickness: bevel, bevelSegments: 3, curveSegments: 10 }).rotateX(-q).translate(0, -h + bevel, 0)
}

export function createWorld(canvas, calm, sharpness) {
  const renderer = new WebGLRenderer({ canvas, antialias: true, powerPreference: 'low-power' })
  renderer.autoClear = false; renderer.toneMapping = ACESFilmicToneMapping; renderer.toneMappingExposure = 1.05
  const scene = new Scene(), world = new Group(), camera = new PerspectiveCamera(32, 1, .1, 90); scene.add(world)
  const add = (parent, geometry, material, x = 0, y = 0, z = 0) => { const m = new Mesh(geometry, material); m.position.set(x, y, z); parent.add(m); return m }
  const flat = (map, more) => new MeshBasicMaterial({ map, transparent: true, toneMapped: false, ...more })
  const solid = (color, roughness, metalness) => new MeshStandardMaterial({ color, roughness, metalness })
  const glow = glowMap()

  // Studio lights, baked into what the metal reflects
  const studio = new Scene()
  for (const [c, k, x, y, z, w, h] of [['#ffb27a', 7, 3, 2, -7, 14, 3], ['#ff7a5c', 3, 8, 3, 2, 3, 7], ['#d9c2ff', 2.6, -7, 5, 4, 4, 6], ['#fff0dc', 5, 0, 8, 2, 8, 3], ['#7a4a86', 1.2, 0, 1, 9, 14, 6]]) {
    const p = add(studio, new PlaneGeometry(w, h), new MeshBasicMaterial({ color: new Color(c).multiplyScalar(k), side: 2 }), x, y, z); p.lookAt(0, 0, 0)
  }
  const pm = new PMREMGenerator(renderer); scene.environment = pm.fromScene(studio, .03).texture; pm.dispose()
  const sun = new DirectionalLight('#ffb79a', 1.9); sun.position.set(5, 3.4, -5); const fill = new DirectionalLight('#e6d2ff', .9); fill.position.set(-4, 5, 7); scene.add(sun, fill)

  // Sunset, hills and far lights
  const sky = drawing(2048, 1024, (g, w, h) => {
    const a = g.createLinearGradient(0, 0, 0, h * .76); [[0, '#120820'], [.68, '#1f0f30'], [.79, '#4d2050'], [.87, '#a03a57'], [.93, '#e96a50'], [.975, '#ffae72'], [1, '#ffdca6']].forEach(([p, c]) => a.addColorStop(p, c)); g.fillStyle = a; g.fillRect(0, 0, w, h)
    const r = g.createRadialGradient(w * .6, h * .69, 0, w * .6, h * .69, 420); r.addColorStop(0, '#fff3cf'); r.addColorStop(.12, '#ffe9b8'); r.addColorStop(.135, '#ff9a6a70'); r.addColorStop(.5, '#ff6f5a24'); r.addColorStop(1, '#ff6f5a00'); g.fillStyle = r; g.fillRect(0, 0, w, h)
    const ridge = (base, amp, f, s, c) => { g.fillStyle = c; g.beginPath(); g.moveTo(0, h); for (let x = 0; x <= w; x += 8) g.lineTo(x, h * base - amp * (Math.sin(x * f + s) + .6 * Math.sin(x * f * 2.3 + s * 2) + .25 * Math.sin(x * f * 5.7 + s))); g.lineTo(w, h); g.fill() }
    ridge(.725, 26, .0046, 1, '#c4504f'); ridge(.742, 16, .0071, 3, '#7b2c4b'); ridge(.757, 9, .012, 5, '#38173a')
  }); sky.draw(); sky.map.repeat.y = .76; sky.map.offset.y = .24
  add(world, new PlaneGeometry(92, 35), new MeshBasicMaterial({ map: sky.map, toneMapped: false, depthWrite: false }), 6, 17.5, -30).renderOrder = -3
  const spots = [], tints = []; let seed = 7; const rnd = () => (seed = seed * 16807 % 2147483647) / 2147483647
  for (let i = 0; i < 90; i++) { spots.push((rnd() - .5) * 60 + 4, .12 + rnd() ** 2 * .8, -26 + rnd() * 4); const c = new Color(rnd() < .7 ? '#ffcf8a' : '#ff9a72').multiplyScalar(.4 + rnd() * .7); tints.push(c.r, c.g, c.b) }
  const town = new BufferGeometry(); town.setAttribute('position', new Float32BufferAttribute(spots, 3)); town.setAttribute('color', new Float32BufferAttribute(tints, 3))
  const lights = new Points(town, new PointsMaterial({ size: .85, map: glow, vertexColors: true, transparent: true, depthWrite: false, blending: AdditiveBlending, toneMapped: false })); lights.renderOrder = -2; world.add(lights)
  // Polished floor: the world is drawn upside down first, then the floor over it
  const floor = add(scene, new PlaneGeometry(120, 60).rotateX(-Math.PI / 2), new MeshBasicMaterial({ color: '#2a0f2c', transparent: true, opacity: .68, depthWrite: false, toneMapped: false }), 0, 0, 0); floor.renderOrder = -1

  // Your Mac
  const mac = new Group(), alu = solid('#b9b3c4', .36, .9), black = solid('#120a16', .5, .3); world.add(mac); mac.rotation.y = .42
  add(mac, slab(2.3, 1.55, .085, .11), alu, 0, .1, 0)
  const keys = drawing(920, 380, g => { box(g, 0, 0, 920, 380, 18, '#1a1220'); for (let r = 0; r < 5; r++) for (let c = 0; c < 14; c++) if (!(r === 4 && c > 3 && c < 9)) box(g, 10 + c * 64.6, 10 + r * 73, 58, 66, 9, '#33283b'); box(g, 268, 302, 318, 66, 9, '#33283b') }); keys.draw()
  add(mac, new PlaneGeometry(1.96, .8).rotateX(-Math.PI / 2), flat(keys.map), 0, .1025, -.23)
  add(mac, slab(.8, .46, .004, .04, .001), solid('#bdb3c2', .22, .9), 0, .1035, .47)
  const lid = new Group(); lid.position.set(0, .09, -.76); lid.rotation.x = Math.PI / 2 - .28; mac.add(lid)
  add(lid, slab(2.3, 1.52, .05, .11), alu, 0, 0, -.76); add(lid, slab(2.26, 1.48, .006, .1, .002), black, 0, .005, -.76)
  const screen = drawing(1100, 700, (g, w, h, title, note, good) => {
    const a = g.createLinearGradient(0, 0, w, h); a.addColorStop(0, '#ffc58e'); a.addColorStop(.55, '#e2615a'); a.addColorStop(1, '#4a1f4b'); box(g, 0, 0, w, h, 26, a); box(g, 0, 0, w, 44, 0, '#ffffff30')
    box(g, 120, 84, 860, 540, 40, '#fffaf3'); box(g, 176, 136, 92, 92, 46, good ? '#2f8f63' : '#e2483b')
    g.strokeStyle = '#fff'; g.lineWidth = 11; g.lineCap = g.lineJoin = 'round'; g.beginPath(); if (good) { g.moveTo(202, 184); g.lineTo(217, 200); g.lineTo(243, 167) } else { g.moveTo(222, 160); g.lineTo(222, 186); g.moveTo(222, 206); g.lineTo(222, 206) } g.stroke()
    text(g, 'Culprit', 300, 197, 46, '#6d5a68', 600)
    const words = title.split(' '), rows = ['']; g.font = `700 68px ${FONT}`; for (const x of words) { const t = `${rows.at(-1)} ${x}`.trim(); g.measureText(t).width > 760 ? rows.push(x) : rows[rows.length - 1] = t }
    rows.forEach((r, i) => text(g, r, 176, 320 + i * 78, 68, '#2a1a2e', 700)); g.font = `500 36px ${FONT}`; const small = ['']; for (const x of note.split(' ')) { const t = `${small.at(-1)} ${x}`.trim(); g.measureText(t).width > 760 ? small.push(x) : small[small.length - 1] = t }
    small.forEach((r, i) => text(g, r, 176, 308 + rows.length * 78 + i * 46, 36, '#6d5a68', 500))
  })
  add(lid, new PlaneGeometry(2.16, 1.375).rotateX(-Math.PI / 2), flat(screen.map), 0, .0075, -.76)
  const shine = new PointLight('#ff9a78', 1.6, 3.4, 1.8); shine.position.set(0, .8, .3); mac.add(shine)

  // Your router
  const router = new Group(), shell = solid('#2b1a33', .28, .55); world.add(router); router.rotation.y = -.2
  add(router, slab(1.15, .74, .2, .16, .03), shell, 0, .26, 0); add(router, slab(1.0, .6, .06, .14), black, 0, .07, 0)
  for (const s of [-1, 1]) { const a = add(router, new CylinderGeometry(.026, .034, .78, 14).translate(0, .39, 0), shell, s * .42, .2, -.27); a.rotation.z = -s * .16 }
  const leds = [-.2, 0, .2].map(x => [add(router, new SphereGeometry(.024, 12, 10), new MeshBasicMaterial({ toneMapped: false }), x, .16, .372), add(router, new PlaneGeometry(.36, .36), flat(glow, { blending: AdditiveBlending, depthWrite: false }), x, .16, .385)])
  const arcs = [.62, .98, 1.34, 1.7].map(r => { const m = add(world, new TorusGeometry(r, .017, 8, 40, 1.05), new MeshBasicMaterial({ color: GOLD, transparent: true, depthWrite: false, toneMapped: false }), -.05, .62, -.1); m.rotation.z = 2.06; return m })

  // The internet
  const globe = new Group(); globe.position.set(4.5, 1.45, -.5); world.add(globe)
  add(globe, new SphereGeometry(1.02, 48, 32), solid('#6b2f63', .42, .35)); const dots = []
  for (let i = 0; i < 1500; i++) { const y = 1 - 2 * (i + .5) / 1500, r = Math.sqrt(1 - y * y), a = i * 2.399963; if (Math.sin(a * 3 + y * 4) + Math.sin(y * 7 + 1) * .6 > -.6) dots.push(Math.cos(a) * r * 1.045, y * 1.045, Math.sin(a) * r * 1.045) }
  const spin = new Group(), dg = new BufferGeometry(); dg.setAttribute('position', new Float32BufferAttribute(dots, 3)); globe.add(spin)
  spin.add(new Points(dg, new PointsMaterial({ size: .13, color: '#ffb27a', map: glow, transparent: true, depthWrite: false, blending: AdditiveBlending, toneMapped: false })))
  spin.add(new Points(dg, new PointsMaterial({ size: .034, color: '#ffe6c2', toneMapped: false })))
  for (const [a, b, c] of [[.4, .2, 0], [1.3, 1.1, .4], [2.2, .5, 2]]) { const m = add(spin, new TorusGeometry(1.13, .006, 6, 80), new MeshBasicMaterial({ color: '#ff9a72', transparent: true, opacity: .55, toneMapped: false })); m.rotation.set(a, b, c) }
  const halo = add(globe, new PlaneGeometry(4.6, 4.6), flat(glow, { color: '#ff8f66', opacity: .75, blending: AdditiveBlending, depthWrite: false }), 0, 0, -.6)

  // The cable, in two halves so it can break
  const from = new Vector3(), c1 = new Vector3(1.7, .02, 1.0), c2 = new Vector3(2.2, -.1, .5), start = new Vector3(.5, .14, .1), end = new Vector3(3.62, 1.05, .0)
  let gap = 0
  function cable(u, out) {
    const v = 1 - u; out.set(0, 0, 0).addScaledVector(start, v * v * v).addScaledVector(c1, 3 * v * v * u).addScaledVector(c2, 3 * v * u * u).addScaledVector(end, u * u * u); out.y = Math.max(.05, out.y)
    if (gap > .001) { if (u < .5) { const s = smooth(.12, .5, u) * gap; out.x -= .3 * s; out.y += .42 * s * s } else { const s = smooth(.92, .5, u) * gap; out.x += .3 * s; out.y += .62 * s * s } }
    return out
  }
  const SEG = 44, RING = 8, wire = new MeshStandardMaterial({ color: '#4b2b50', roughness: .4, metalness: .3, emissive: GOLD, emissiveIntensity: .25 })
  const halves = [0, 1].map(() => { const g = new BufferGeometry(), idx = []; g.setAttribute('position', new Float32BufferAttribute(new Float32Array((SEG + 1) * RING * 3), 3)); g.setAttribute('normal', new Float32BufferAttribute(new Float32Array((SEG + 1) * RING * 3), 3)); for (let i = 0; i < SEG; i++) for (let j = 0; j < RING; j++) { const a = i * RING + j, b = i * RING + (j + 1) % RING; idx.push(a, b, a + RING, b, b + RING, a + RING) } g.setIndex(idx); const m = add(world, g, wire); m.frustumCulled = false; wire.side = 2; return g })
  const p = new Vector3(), q = new Vector3(), n1 = new Vector3(), n2 = new Vector3(), up = new Vector3(0, 0, 1)
  function layCable() {
    halves.forEach((g, k) => { const pos = g.attributes.position, nor = g.attributes.normal
      for (let i = 0; i <= SEG; i++) { const u = k * .5 + (i / SEG) * .4999; cable(u, p); cable(Math.min(k * .5 + .4999, u + .004), q).sub(p); if (q.lengthSq() < 1e-9) { cable(u - .004, q).sub(p).negate() } q.normalize(); n1.crossVectors(q, up).normalize(); n2.crossVectors(q, n1)
        for (let j = 0; j < RING; j++) { const a = j / RING * Math.PI * 2, c = Math.cos(a), s = Math.sin(a), x = n1.x * c + n2.x * s, y = n1.y * c + n2.y * s, z = n1.z * c + n2.z * s; pos.setXYZ(i * RING + j, p.x + x * .021, p.y + y * .021, p.z + z * .021); nor.setXYZ(i * RING + j, x, y, z) } }
      pos.needsUpdate = nor.needsUpdate = true })
  }
  layCable()

  // Props, one per cause, that grow in when needed
  const prop = (x, y, z) => { const g = new Group(); g.position.set(x, y, z); g.userData.s = 0; world.add(g); return g }
  const sheet = (w, h, map) => { const g = new Group(); add(g, slab(w, h, .07, .09, .02).rotateX(Math.PI / 2), solid('#dccbbd', .4, .1)); add(g, new PlaneGeometry(w - .03, h - .03), flat(map), 0, 0, .006); return g }
  const loginArt = drawing(720, 560, (g, w, h, ok) => { box(g, 0, 0, w, h, 52, '#fffaf3'); text(g, ok ? 'You’re online' : 'Welcome', w / 2, 138, 68, '#2a1a2e', 700, 'center'); if (ok) { g.strokeStyle = '#2f8f63'; g.lineWidth = 30; g.lineCap = g.lineJoin = 'round'; g.beginPath(); g.moveTo(270, 340); g.lineTo(335, 405); g.lineTo(460, 270); g.stroke() } else { text(g, 'Sign in to use this Wi-Fi', w / 2, 204, 38, '#6d5a68', 500, 'center'); box(g, 80, 256, 560, 92, 22, '#f1e4d3'); box(g, 80, 378, 560, 100, 50, '#e2483b'); text(g, 'Sign in', w / 2, 443, 44, '#fff', 650, 'center') } })
  const login = prop(1.98, 0, .55), door = sheet(1.5, 1.17, loginArt.map); door.position.set(.75, .66, 0); const hinge = new Group(); hinge.position.set(-.7, 0, .1); hinge.add(door); login.add(hinge)
  const nameArt = drawing(860, 330, (g, w, h, ok) => { box(g, 0, 0, w, h, 60, '#fffaf3'); text(g, 'github.com', 60, 140, 74, '#2a1a2e', 700); text(g, ok ? 'Found' : 'Looking up the name…', 60, 238, 48, ok ? '#2f8f63' : '#b5301f', 600); if (ok) { g.strokeStyle = '#2f8f63'; g.lineWidth = 24; g.lineCap = g.lineJoin = 'round'; g.beginPath(); g.moveTo(680, 170); g.lineTo(720, 210); g.lineTo(790, 125); g.stroke() } })
  const nameTag = prop(3.0, 2.1, .75), tag = sheet(1.75, .672, nameArt.map); nameTag.add(tag); const ring = add(tag, new TorusGeometry(.11, .02, 8, 40, 4.4), new MeshBasicMaterial({ color: '#e2483b', toneMapped: false }), .62, .02, .02)
  const siteArt = SITES.map(([name]) => drawing(620, 210, (g, w, h, ok) => { box(g, 0, 0, w, h, 56, ok ? '#fffaf3' : '#3b1626'); box(g, 44, 82, 46, 46, 23, ok ? '#2f8f63' : '#ff4a36'); text(g, name, 120, 126, 62, ok ? '#2a1a2e' : '#ffb3a4', 700) }))
  const sites = SITES.map(([, x, y], i) => { const g = prop(x, y, .55); g.add(sheet(1.35, .457, siteArt[i].map)); return g })
  // Real envelopes: thin paper, a lighter flap, fine folds
  const mailArt = drawing(420, 290, g => {
    box(g, 0, 0, 420, 290, 34, '#3f80f2'); g.save(); g.clip(); g.lineJoin = g.lineCap = 'round'
    g.strokeStyle = '#ffffff59'; g.lineWidth = 6; g.beginPath(); g.moveTo(10, 284); g.lineTo(156, 146); g.moveTo(410, 284); g.lineTo(264, 146); g.stroke()
    g.fillStyle = '#6ea4ff'; g.strokeStyle = '#fff'; g.lineWidth = 11; g.beginPath(); g.moveTo(-8, -4); g.lineTo(188, 172); g.quadraticCurveTo(210, 190, 232, 172); g.lineTo(428, -4); g.fill(); g.stroke(); g.restore()
  }); mailArt.draw()
  const MAILS = 8, mailBody = slab(.44, .304, .022, .036, .006).rotateX(Math.PI / 2).translate(0, 0, .011), mailSkin = solid('#8fb8ff', .5, 0), mails = Array.from({ length: MAILS }, () => { const g = new Group(); add(g, mailBody, mailSkin); add(g, new PlaneGeometry(.438, .302), flat(mailArt.map), 0, 0, .0125); world.add(g); return g })
  const spark = add(world, new PlaneGeometry(1, 1), flat(glow, { color: '#ffd98a', blending: AdditiveBlending, depthWrite: false })), spark2 = add(world, spark.geometry, spark.material.clone())

  // The stream
  const MAX = 90, core = new InstancedMesh(new SphereGeometry(.05, 14, 10), new MeshBasicMaterial({ toneMapped: false }), MAX), aura = new InstancedMesh(new PlaneGeometry(.46, .46), flat(glow, { blending: AdditiveBlending, depthWrite: false }), MAX)
  for (const m of [core, aura]) { m.instanceMatrix.setUsage(DynamicDrawUsage); m.frustumCulled = false; for (let i = 0; i < MAX; i++) m.setColorAt(i, GOLD); world.add(m) } aura.renderOrder = 3
  const dummy = new Object3D(), tint = new Color(), top = new Vector3()
  let beads = [], beat = 0, made = 0, cause = 'app', fixed = false, heal = 0, time = 0, macX = -3.6, look = { x: 0, y: 0 }, lean = { x: 0, y: 0 }, cam = [...SHOTS.app], fly = null, hold = 0, aspect = 1, kick = 0
  /** 0 to .5 through the air to the router, .5 to 1 along the cable. */
  function along(t, out) {
    if (t < .5) { const u = t * 2, v = 1 - u; top.set((macX + 0) / 2, 2.35, .1); return out.set(0, 0, 0).addScaledVector(from.set(macX + .15, 1.3, .1), v * v).addScaledVector(top, 2 * v * u).addScaledVector(q.set(-.05, .34, .02), u * u) }
    return cable((t - .5) * 2, out)
  }
  const lose = (b, vx, vy, vz, g = 1) => { b.lost = true; b.vx = vx; b.vy = vy; b.vz = vz; b.g = g; b.life = 1.7 }
  function stream(dt) {
    const ok = heal > .55, jam = cause === 'app' && !ok; beat -= dt
    const queued = beads.filter(b => !b.lost).length, limit = ok ? 40 : { app: 10, signin: 16, dns: 20 }[cause] ?? 40
    if (beat <= 0 && queued < limit) { beads.push({ t: 0, n: made++, x: macX, y: 1, z: .1, o: 0 }); beat = jam ? .22 : .2 }
    let ahead = 9; hold -= dt
    for (const b of beads) {
      if (b.lost) { b.vy -= 5.4 * b.g * dt; b.x += b.vx * dt; b.y += b.vy * dt; b.z += b.vz * dt; if (b.y < .045 && b.vy < 0) { b.y = .045; b.vy *= -.48; b.vx *= .7; b.vz *= .7 } b.life -= dt; b.o = clamp(b.life); continue }
      if (jam) { const a = b.n * 2.4 + time * .5, r = .32 + (b.n % 4) * .13; b.x = near(b.x, macX - .1 + Math.cos(a) * r, 3, dt); b.y = near(b.y, 1.72 + Math.sin(a * 1.3) * .2, 3, dt); b.z = near(b.z, .35 + Math.sin(a) * r * .5, 3, dt); b.o = near(b.o, 1, 3, dt); b.free = 0; continue }
      let stop = 9
      if (!ok) { if (cause === 'signin') stop = .715; if (cause === 'dns' && !b.pass) stop = .955 }
      stop = Math.min(stop, ahead - (ok ? 0 : .021)); b.t = Math.max(b.t, Math.min(stop, b.t + (b.t < .5 ? .2 : .19) * dt)); if (!b.pass) ahead = b.t
      if (b.t <= 1) { along(b.t, p); b.free = clamp((b.free ?? 1) + dt * 2); b.x = mix(b.x, p.x, b.free); b.y = mix(b.y, p.y, b.free); b.z = mix(b.z, p.z, b.free) }
      b.o = near(b.o, 1, 6, dt); const r = b.n * 7.3 % 1
      if (!ok && cause === 'wifi' && b.n % 5 < 3 && b.t > .2 + r * .16) lose(b, .25, .1, (r - .5) * .6, .32)
      else if (!ok && cause === 'router' && b.t > .488 && b.n % 4) { lose(b, -.9 - r * 1.1, 1.9 + r, .5 + r * .8); kick = 1 }
      else if (!ok && cause === 'provider' && b.t > .748) lose(b, .7 + r * .5, .9 + r * .5, (r - .3) * 1.2)
      else if (cause === 'dns' && !ok && b.t >= .954 && hold <= 0) { b.pass = true; hold = 1.9 }
      if (b.t >= 1 && !b.lost) {
        if (cause !== 'site') { b.o = 0; b.gone = true } else {
          const i = b.n % 3; b.u = Math.min(1, (b.u ?? 0) + dt * 1.1); const s = sites[i].position, w = b.u; b.x = mix(end.x, s.x, w); b.y = mix(end.y, s.y - .1, w) + Math.sin(w * Math.PI) * .25; b.z = mix(.1, .62, w) + Math.sin(w * Math.PI) * .5
          if (w >= 1) { if (i === 1 && !ok) lose(b, -.7 - r, 1.2, 1.2) ; else b.gone = true } }
      }
    }
    beads = beads.filter(b => !b.gone && !(b.lost && b.life <= 0)).slice(-MAX)
  }
  function paintBeads() {
    for (let i = 0; i < MAX; i++) { const b = beads[i]; dummy.quaternion.copy(camera.quaternion)
      if (!b) dummy.scale.setScalar(0); else { dummy.position.set(b.x, b.y, b.z); dummy.scale.setScalar(Math.max(.001, b.o)); tint.copy(b.lost ? RED : GOLD); if (!b.lost) tint.lerp(GREEN, heal); aura.setColorAt(i, tint); core.setColorAt(i, tint.lerp(WHITE, b.lost ? .15 : .55)) }
      dummy.updateMatrix(); core.setMatrixAt(i, dummy.matrix); aura.setMatrixAt(i, dummy.matrix) }
    for (const m of [core, aura]) { m.instanceMatrix.needsUpdate = true; m.instanceColor.needsUpdate = true }
  }
  function pose(dt) {
    const h = heal, wobble = calm ? 0 : 1
    macX = near(macX, cause === 'wifi' && !fixed ? (aspect < 1.15 ? -4.5 : -5.3) : cause === 'wifi' ? -2.7 : -3.6, 2.2, dt); mac.position.set(macX, 0, 0)
    const g = near(gap, cause === 'provider' && !fixed ? 1 : 0, cause === 'provider' ? 4 : 9, dt); if (Math.abs(g - gap) > .0005) { gap = g; layCable() }
    wire.emissive.copy(GOLD).lerp(GREEN, h); wire.emissiveIntensity = cause === 'provider' ? .1 + h * .5 : .22 + h * .4
    const bad = cause === 'router' && !fixed, boot = cause === 'router' && fixed && h < .8
    leds.forEach(([dot, halo], i) => { const on = boot ? (h * 5 > i + 1 ? 1 : .08) : bad ? .55 + .45 * Math.sign(Math.sin(time * 9 + i * 2)) : .85 + .15 * Math.sin(time * 6 + i * 2); tint.copy(bad ? RED : GREEN).multiplyScalar(on); dot.material.color.copy(tint); halo.material.color.copy(tint) })
    kick = near(kick, 0, 9, dt); router.position.x = kick * .03 * Math.sin(time * 70) * wobble; router.rotation.z = kick * .02 * Math.sin(time * 55) * wobble
    arcs.forEach((a, i) => { const weak = cause === 'wifi' ? mix(i < 1 ? .5 : .08, 1, h) : 1; a.material.opacity = weak * (.16 + .62 * Math.max(0, Math.sin(time * 3.2 - i * .75)) ** 2); a.material.color.copy(GOLD).lerp(GREEN, h) })
    spin.rotation.y = time * .16; globe.position.y = 1.45 + Math.sin(time * .8) * .035 * wobble; halo.quaternion.copy(camera.quaternion)
    const grow = (g, on, rate = 6) => { const s = g.userData.s = near(g.userData.s, on ? 1 : 0, rate, dt); g.visible = s > .01; g.scale.setScalar(Math.max(.001, s)) }
    grow(login, cause === 'signin'); hinge.rotation.y = -.3 + Math.sin(time * .9) * .03 * wobble + smooth(.55, 1, h) * 1.35 * (cause === 'signin' ? 1 : 0)
    grow(nameTag, cause === 'dns'); tag.position.y = Math.sin(time * 1.1) * .04 * wobble; tag.rotation.set(0, -.12 + (fixed && h < .98 ? (1 - h) * Math.PI * 2 : 0), 0); ring.rotation.z = -time * 4; ring.visible = !(fixed && cause === 'dns')
    sites.forEach((s, i) => { grow(s, cause === 'site', 5 - i); s.position.y = SITES[i][2] + Math.sin(time * .9 + i * 2) * .04 * wobble; s.rotation.y = -.1; if (i === 1 && cause === 'site' && !fixed) s.rotation.z = Math.sin(time * 26) * .012 * wobble; else s.rotation.z = 0 })
    const away = cause === 'app' ? 1 - smooth(.1, .8, h) : 0
    // Each one leaves the screen small, leans into its flight, sways like paper and slips into the router
    mails.forEach((m, i) => {
      const u = (i / MAILS + time * .075) % 1, t = u * .5; along(Math.min(.499, t + .008), p); top.copy(p); along(t, p); const lean = Math.atan2(top.y - p.y, top.x - p.x), sway = Math.sin(time * 1.5 + i * 2.4)
      m.position.copy(p); m.position.y += sway * .022; m.position.z += Math.sin(i * 2.4) * .14 * Math.sin(u * Math.PI)
      m.userData.s = near(m.userData.s ?? 0, away, 7, dt); const s = m.userData.s * mix(.35, 1, smooth(0, .16, u)) * smooth(0, .05, u) * smooth(1, .9, u); m.visible = s > .01; m.scale.setScalar(Math.max(.001, s))
      m.rotation.set(sway * .1 - .08, .3 + Math.cos(time * 1.5 + i * 2.4) * .22, lean * .6)
    })
    mailSkin.color.set('#8fb8ff').lerp(tint.set('#8d8496'), smooth(0, .35, cause === 'app' ? h : 0))
    const flash = gap * (calm ? .7 : Math.max(0, Math.sin(time * 31) * Math.sin(time * 7.3))); cable(.499, p); spark.position.copy(p); cable(.501, p); spark2.position.copy(p); for (const s of [spark, spark2]) { s.quaternion.copy(camera.quaternion); s.scale.setScalar(.25 + flash * 1.5); s.visible = gap > .05 }
  }
  function shoot(dt) {
    const to = SHOTS[cause]
    if (fly) { fly.t = Math.min(1, fly.t + dt / 1.7); const e = fly.t < .5 ? 4 * fly.t ** 3 : 1 - (2 - 2 * fly.t) ** 3 / 2, far = Math.min(1, Math.abs(to[3] - fly.from[3]) / 3), back = Math.sin(Math.PI * e) * 2.2 * far; cam = to.map((v, i) => mix(fly.from[i], v, e) + (i === 2 ? back : i === 1 ? back * .16 : 0)); if (fly.t === 1) fly = null }
    lean.x = near(lean.x, look.x, 3, dt); lean.y = near(lean.y, look.y, 3, dt)
    const tall = aspect < 1.15, reach = tall ? mix(1.55, 1, clamp(aspect - .5, 0, .65) / .65) : clamp(1.75 / aspect, .92, 1.25), [x, y, z, tx, ty] = cam, cx = tall ? to[3] + { app: .3, wifi: .35, router: .5, signin: .85, provider: .75, dns: .85, site: 1.05 }[cause] : tx
    if (tall) shift = near(shift, cx, fly ? 4 : 6, dt)
    const aim = tall ? shift : tx, push = tall ? { app: 1.32, wifi: 1.5, site: 1.35 }[cause] ?? 1.12 : 1; zoom = dt > 1 ? push : near(zoom, push, 3, dt)
    camera.position.set(aim + (x - tx) * (tall ? .4 : 1) + lean.x * .55, y + (tall ? .5 : 0) - lean.y * .3, z * reach * zoom); camera.lookAt(aim, ty + (tall ? .1 : .22), 0)
  }
  let shift = SHOTS.app[3] + .5, zoom = 1
  function render() { renderer.clear(); floor.visible = false; world.scale.y = -1; renderer.render(scene, camera); renderer.clearDepth(); world.scale.y = 1; floor.visible = true; renderer.render(scene, camera) }
  function step(dt) { time += dt; heal = near(heal, fixed ? 1 : 0, fixed ? 2.1 : 8, dt); if (heal > .995) heal = 1; shoot(dt); pose(dt); stream(dt); paintBeads(); render() }
  /** No motion wanted: run the scene ahead unseen, then draw one still picture. */
  function still() { fly = null; cam = [...SHOTS[cause]]; for (let i = 0; i < 170; i++) { time += .03; heal = fixed ? 1 : 0; shoot(.03); pose(.03); stream(.03) } shoot(9); pose(9); paintBeads(); render() }
  return {
    // Prepare the graphics in the background: Safari freezes for seconds when it has to do this while drawing
    // Pictures then go to the graphics chip one at a time, so no single frame waits for all of them
    async ready() { await renderer.compileAsync(scene, camera); for (const m of drawings) if (m.version) { await new Promise(f => setTimeout(f)); renderer.initTexture(m) } },
    step, still,
    show(k, title, note) { fly = { from: [...cam], t: 0 }; cause = k; fixed = false; heal = 0; beads = beads.filter(b => b.lost); beat = .3; hold = 0; loginArt.draw(false); nameArt.draw(false); siteArt.forEach((a, i) => a.draw(i !== 1)); screen.draw(title, note, false) },
    fix(note) { fixed = true; loginArt.draw(true); nameArt.draw(true); siteArt.forEach(a => a.draw(true)); screen.draw(cause === 'provider' ? 'Report sent' : 'All good', note, true) },
    point(x, y) { look = { x, y } },
    size(w, h) { aspect = w / h; renderer.setPixelRatio(Math.min(sharpness, 2)); renderer.setSize(w, h, false); camera.aspect = aspect; camera.setViewOffset(w, h, 0, h * (aspect < 1.15 ? .06 : .075), w, h); shoot(0) },
  }
}

// On its own thread, so preparing and drawing never hold up the page. The page sends [method, ...arguments].
if (threaded) {
  let world, due = 0, waiting = false
  const draw = () => { waiting = false; const dt = Math.min(due, .05); due = 0; world.step(dt) }
  onmessage = async ({ data: [method, ...rest] }) => {
    if (method === 'start') { try { world = createWorld(...rest); await world.ready(); postMessage('ready') } catch (e) { postMessage(String(e.message)) } }
    // Late frames are merged into one, never queued
    else if (method === 'step' && rest[0]) { due += rest[0]; if (!waiting) { waiting = true; requestAnimationFrame(draw) } }
    else world[method](...rest)
  }
  postMessage('loaded')
}
