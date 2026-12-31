// Baku / Blender 5.3. Run once per empty scene; see README.md.
// Millimetres, looking along +Y. The compact export keeps the bevels parametric
// so the desk can turn the models without shipping a mesh loader or a turntable.
const { PI, cos, sin } = Math;
const rad = deg => deg * PI / 180;
const scene = C.scene;
const glow = params.model === 'glow';
// Label, framing centre, orthographic width and optional camera elevation.
const models = {
    key: ['Key Light MK.2', -39, 466],
    glow: ['Litra Glow', -22, 194],
    air: ['Key Light Air', -34, 396],
    mini: ['Key Light Mini', 0, 176],
    neo: ['Key Light Neo', -19, 284],
    ring: ['Ring Light', -44, 710],
    pro: ['Light Strip Pro', 0, 260, 34],
};
if (!Object.hasOwn(models, params.model)) throw Error(`Choose ${Object.keys(models).join(', ')}`);
const [name, center, span, elevation] = models[params.model];
const group = D.collections.new(name);
scene.collection.children.link(group);
const materials = {};
const lines = [];
const paints = {
    Graphite: [0.044, 0.049, 0.064], Rubber: [0.009, 0.011, 0.015],
    Metal: [0.15, 0.16, 0.18], Black: [0.020, 0.023, 0.030],
    Frost: [0.57, 0.60, 0.65], Diffuser: [0.68, 0.69, 0.71],
    Porcelain: [0.78, 0.79, 0.82],
};
for (const [key, color] of Object.entries(paints)) {
    const m = D.materials.new(key);
    m.diffuse_color = [...color, 1];
    m.use_nodes = true;
    const bs = m.node_tree.nodes.get('Principled BSDF');
    bs.inputs.get('Base Color').default_value = m.diffuse_color;
    bs.inputs.get('Metallic').default_value = key === 'Metal' ? 0.82 : 0.14;
    bs.inputs.get('Roughness').default_value = key === 'Metal' ? 0.29 : 0.45;
    if (key === 'Diffuser') {
        const cool = glow || params.model === 'neo' || params.model === 'air';
        bs.inputs.get('Emission Color').default_value = params.model === 'pro' ? [0.2, 0.45, 1, 1] :
            cool ? [0.9, 0.97, 1, 1] : [1, 0.68, 0.41, 1];
        bs.inputs.get('Emission Strength').default_value = params.model === 'pro' ? 4 : 1.1;
    }
    materials[key] = m;
}

// Round the corners of the XZ section independently of the lip along Y.
function part(label, paint, pos, size, radius, bevel, pitch = 0, yaw = 0, bore = 0) {
    const [w, d, h] = size;
    if (!(bevel > 0 && bevel <= radius && 2*bevel <= d && 2*radius <= Math.min(w,h)))
        throw Error(label);
    if (bore && (2*radius !== w || w !== h || bore + 2*bevel > radius)) throw Error(label);
    const v = [], faces = [], sides = bore ? 128 : 48;
    const layers = bore ? 24 : 12;
    for (let j = 0; j < layers; j++) {
        const k = j % 12, inner = j >= 12;
        const t = rad(k < 6 ? -90 + k*18 : (k-6)*18);
        const y = (inner ? -1 : 1) * ((k < 6 ? 1 : -1) * (d/2 - bevel) - bevel*sin(t));
        const r = inner ? bore + bevel*(1-cos(t)) : radius - bevel*(1-cos(t));
        for (let k = 0; k < sides; k++) {
            const a = bore ? 2*PI*k/sides : rad(90*(Math.floor(k/12) + (k%12)/11));
            const x = (k < 12 || k >= 36 ? 1 : -1) * (w/2 - radius);
            const z = (k < 24 ? 1 : -1) * (h/2 - radius);
            v.push([x+r*cos(a), y, z+r*sin(a)]);
            if (j || bore) {
                const i = j*sides+k, next = j*sides+(k+1)%sides;
                const prev = j ? -sides : (layers-1)*sides;
                faces.push([i+prev, next+prev, next, i]);
            }
        }
    }
    if (!bore) faces.push(Array.from({length:sides}, (_,i)=>sides-1-i),
               Array.from({length:sides}, (_,i)=>v.length-sides+i));
    const mesh = D.meshes.new(label);
    mesh.from_pydata(v, [], faces);
    mesh.update();
    mesh.materials.append(materials[paint]);
    mesh.shade_smooth();
    const o = D.objects.new(label, mesh);
    group.objects.link(o);
    o.location = pos;
    o.rotation_euler = [rad(pitch), 0, rad(yaw)];
    const number = x => Number.isInteger(x) ? x+'.0' : String(x);
    const tuple = a => '(' + a.map(number).join(', ') + ')';
    const hole = bore ? `, ${number(bore)}` : '';
    lines.push(`        part(.${paint}, ${tuple(pos)}, ${tuple(size)}, ${tuple([radius, bevel, pitch, yaw])}${hole}), // ${label}`);
}

function stand(z) {
    part('Locking wheel', 'Graphite', [0,0,z-4], [30,9,30], 15, 2, 90);
    part('Stem', 'Metal', [0,0,z-14], [11,14,11], 5.5, 1, 90);
    part('Ball', 'Metal', [0,0,z-26], [23,23,23], 11.5, 11, 90);
    part('Ball socket', 'Graphite', [0,0,z-40], [34,30,34], 17, 4, 90);
    part('Tension screw', 'Metal', [19,0,z-38], [10,11,10], 5, 1, 0, 90);
    part('Tension knob', 'Black', [30,0,z-38], [26,15,26], 13, 4, 0, 90);
    part('Collar', 'Rubber', [0,0,z-56], [30,6,30], 15, 1.5, 90);
    part('Stand', 'Graphite', [0,0,z-69], [23,24,23], 11.5, 2, 90);
}

if (glow) {
    part('Soft back', 'Graphite', [0,2,0], [89,21,89], 17, 9);
    part('Reveal', 'Rubber', [0,-7.8,0], [89,2,89], 17, 0.7);
    part('Opal edge', 'Frost', [0,-10.8,0], [90,5.5,90], 17, 1.8);
    part('Front', 'Diffuser', [0,-13,0], [86,2,86], 15, 0.9);
    for (const x of [-23, 23]) {
        part('Rocker well', 'Rubber', [x,12,15], [18,2,37], 9, 0.8);
        part('Rocker', 'Graphite', [x,13,15], [16,2.8,35], 8, 1.3);
        part('Plus', 'Metal', [x,14.5,24], [6,0.6,1], 0.5, 0.25);
        part('Cross', 'Metal', [x,14.5,24], [1,0.6,6], 0.5, 0.25);
        part('Minus', 'Metal', [x,14.5,6], [6,0.6,1], 0.5, 0.25);
    }
    part('Power well', 'Rubber', [0,12,24], [18,2,18], 9, 0.7);
    part('Power key', 'Graphite', [0,13,24], [16,3,16], 8, 1.4);
    part('Power mark', 'Metal', [0,14.6,26], [1.2,0.6,5], 0.6, 0.25);
    part('Socket', 'Black', [0,10,-36], [18,10,17], 5, 3);
    part('USB surround', 'Metal', [0,15,-34], [11,1,4.5], 2, 0.45);
    part('USB-C', 'Rubber', [0,15.5,-34], [9,1,3.2], 1.6, 0.4);
    part('Tilt joint', 'Black', [0,2,-47], [14,14,14], 5, 2);
    part('Hinge axle', 'Metal', [0,1,-48], [7,15,7], 3.5, 0.7, 0, 90);
    part('Neck', 'Graphite', [0,-7,-56], [22,8,20], 4, 2, -35);
    part('Monitor saddle', 'Black', [0,-8,-65], [47,16,7], 3, 2);
    part('Clip hinge', 'Graphite', [0,-11,-67], [9,51,9], 4.5, 1, 0, 90);
    part('Rear grip', 'Black', [0,0,-78], [48,6,26], 4, 2, 12);
    part('Pad', 'Rubber', [0,-3,-88], [46,8,6], 2, 1.6);
    part('Front clip', 'Graphite', [0,-15,-79], [51,9,24], 3, 2);
    part('Latch', 'Rubber', [0,-19,-70], [30,2,6], 2, 0.85);
} else if (params.model === 'key') {
    part('Rear plate', 'Graphite', [0,2,0], [348,19,248], 50, 8);
    part('Perimeter seam', 'Rubber', [0,3,0], [349,3,249], 51, 1);
    part('Front bezel', 'Black', [0,-4,0], [350,14,250], 51, 5);
    part('Lip', 'Graphite', [0,-10,0], [325,4,225], 39, 1.8);
    part('Gasket', 'Rubber', [0,-12,0], [321,3,221], 37, 1);
    part('Edge-lit panel', 'Diffuser', [0,-13,0], [316,3,216], 35, 1.4);
    part('Rear housing', 'Black', [0,14,0], [122,15,108], 22, 6);
    part('Cover', 'Graphite', [0,21,0], [113,3,98], 18, 1.4);
    for (let x=-40; x<=40; x+=8)
        part('Vent', 'Rubber', [x,22.5,30], [4,2,16], 2, 0.8);
    part('Switch plate', 'Rubber', [-31,22,-24], [28,5,22], 4, 2);
    part('Rocker', 'Graphite', [-31,25,-24], [21,6,15], 2, 1.4, 10);
    part('DC jack', 'Metal', [32,22,-24], [14,6,14], 7, 1.5);
    part('Socket', 'Rubber', [32,25,-24], [10,3,10], 5, 1.2);
    for (const x of [-175,175]) {
        part('Threaded insert', 'Metal', [x,-3,0], [12,2,12], 6, 0.8, 0, 90);
        part('Thread', 'Rubber', [x*1.006,-3,0], [7,2,7], 3.5, 0.8, 0, 90);
    }
    stand(-125);
} else if (params.model === 'air') {
    part('Rear shell', 'Graphite', [0,1,0], [204,22,204], 34, 10);
    part('Seam', 'Rubber', [0,-4,0], [204.5,3,204.5], 34, 1);
    part('Square bezel', 'Black', [0,-8,0], [205,9,205], 34, 4);
    part('Reveal', 'Rubber', [0,-12,0], [184,3,184], 25, 1);
    part('Opal panel', 'Diffuser', [0,-13,0], [178,3,178], 23, 1.4);
    part('Control pod', 'Black', [0,13,4], [88,15,120], 18, 6);
    for (let x=-28; x<=28; x+=7)
        part('Vent', 'Rubber', [x,20,42], [3,2,16], 1.5, 0.9);
    part('Rocker well', 'Rubber', [-22,20,12], [23,3,18], 4, 1);
    part('Rocker', 'Graphite', [-22,22,12], [17,5,13], 2, 1, 10);
    part('DC jack', 'Metal', [22,20,12], [13,4,13], 6.5, 1);
    part('Socket', 'Rubber', [22,22,12], [9,2,9], 4.5, 0.8);
    part('Pivot', 'Metal', [0,24,-28], [28,26,28], 14, 12);
    part('Tilt collar', 'Black', [0,37,-28], [40,18,40], 20, 5);
    part('Sliding arm', 'Graphite', [0,38,-69], [25,22,87], 10, 6);
    part('Post ferrule', 'Black', [0,38,-110], [29,26,29], 14.5, 3, 90);
    part('Telescoping post', 'Graphite', [0,38,-143], [19,45,19], 9.5, 1, 90);
    part('Cable channel', 'Rubber', [0,47,-143], [5,2,44], 2, 0.8);
} else if (params.model === 'mini') {
    part('Aluminium chassis', 'Graphite', [0,0,0], [147,16,100], 10, 3);
    part('Face bevel', 'Black', [0,-6,0], [146,5,99], 10, 2);
    part('Gasket', 'Rubber', [0,-8,0], [137,2,90], 7, 0.8);
    part('Pocket diffuser', 'Diffuser', [0,-8,0], [131,2.5,84], 5, 1);
    part('Magnetic back', 'Black', [0,8,0], [137,1.6,90], 8, 0.7);
    for (const x of [-54,54]) {
        part('Non-slip rail', 'Rubber', [x,9,0], [10,1.5,70], 5, 0.7);
    }
    part('Jog well', 'Rubber', [73,1,24], [7,2,23], 3, 0.7, 0, 90);
    part('Jog wheel', 'Black', [74,1,24], [5,4,16], 2, 1.8, 0, 90);
    for (let z=19; z<=29; z+=2)
        part('Knurl', 'Metal', [76,1,z], [3,0.6,0.6], 0.3, 0.25, 0, 90);
    part('Power', 'Rubber', [74,1,3], [6,3,6], 3, 1, 0, 90);
    for (let z=-4; z>=-16; z-=4)
        part('Gauge', 'Metal', [73.5,1,z], [2,1,2], 1, 0.4, 0, 90);
    part('USB surround', 'Metal', [73.5,1,-30], [5,1.2,12], 2.5, 0.5, 0, 90);
    part('USB-C', 'Rubber', [74,1,-30], [3,1,9], 1.5, 0.4, 0, 90);
    part('Threaded insert', 'Metal', [0,0,-50], [10,2,10], 5, 0.9, 90);
    part('Thread', 'Rubber', [0,0,-51], [6,1,6], 3, 0.4, 90);
} else if (params.model === 'neo') {
    part('White shell', 'Porcelain', [0,1,0], [150,25,150], 21, 10);
    part('Split line', 'Metal', [0,-5,0], [150,1,150], 21, 0.4);
    part('Face plate', 'Porcelain', [0,-9,0], [150,8,150], 21, 3.6);
    part('Raised rim', 'Porcelain', [0,-14,0], [140,9,140], 70, 3);
    part('Inner lip', 'Metal', [0,-18,0], [134,2,134], 67, 0.9);
    part('Round diffuser', 'Diffuser', [0,-19,0], [132,4,132], 66, 1.9);
    for (const x of [-57,57]) for (const z of [-57,57]) {
        const dial = x > 0 && z < 0;
        part('Button base', 'Porcelain', [x,-14,z], [21,9,21], 10.5, 3);
        part('Control ring', 'Metal', [x,-18,z], [16,2,16], 8, 0.8);
        part(dial ? 'Brightness dial' : 'Keycap', 'Porcelain', [x,dial ? -23 : -19,z],
            [14,dial ? 10 : 2,14], 7, 0.8);
        if (x < 0) for (const dx of z > 0 ? [0] : [-1.5,1.5])
            part('Preset', 'Metal', [x+dx,-20,z], [1,0.6,6], 0.5, 0.25);
        if (dial) part('Dial marker', 'Metal', [x,-28,z+4], [1,0.6,4], 0.5, 0.25);
        if (x > 0 && z > 0) part('Power', 'Metal', [x,-20,z], [6,0.6,6], 3, 0.25, 0, 0, 2);
    }
    part('USB-C', 'Rubber', [0,13,-53], [11,2,4], 2, 0.8);
    for (let i=-5; i<=5; i++)
        part('Vent', 'Metal', [i*7,13,42], [2.5,1.6,19], 1.25, 0.7);
    part('Pivot', 'Porcelain', [0,0,-76], [27,19,10], 4, 3);
    part('Monitor shelf', 'Porcelain', [0,-1,-84], [70,48,11], 5, 3);
    part('Front hinge', 'Porcelain', [0,-22,-84], [10,71,10], 5, 1, 0, 90);
    part('Grip', 'Metal', [0,-22,-91], [69,6,10], 4, 2);
    part('Rear jaw', 'Porcelain', [0,13,-101], [66,8,37], 6, 3, -23);
    part('Grip pad', 'Metal', [0,4,-113], [60,7,10], 4, 2, -23);
} else if (params.model === 'ring') {
    part('Annular shell', 'Graphite', [0,0,0], [432,31,432], 216, 6, 0, 0, 155);
    part('Bezel', 'Black', [0,-14,0], [430,9,430], 215, 3, 0, 0, 156);
    part('Gasket', 'Rubber', [0,-18,0], [420,3,420], 210, 1, 0, 0, 164);
    part('Light ring', 'Diffuser', [0,-19,0], [417,5,417], 208.5, 2, 0, 0, 166);
    part('Camera bridge', 'Graphite', [0,0,-147], [185,32,68], 30, 6);
    part('Lower housing', 'Black', [0,1,-208], [120,38,34], 15, 6);
    part('Camera pivot', 'Black', [0,0,-113], [32,18,32], 16, 4, 90);
    part('Camera plate', 'Graphite', [0,0,-102], [44,8,44], 22, 2, 90);
    part('Stud', 'Metal', [0,0,-95], [7,8,7], 3.5, 1, 90);
    for (const x of [-72,72]) {
        part('Control', 'Black', [x,0,-115], [20,22,10], 4, 3);
        part('Control pad', 'Rubber', [x,0,-110], [16,18,4], 2, 1.5);
    }
    part('Rear cover', 'Graphite', [0,16,-167], [118,8,84], 17, 3);
    part('Switch', 'Rubber', [-31,21,-175], [25,5,18], 3, 1.5);
    part('DC jack', 'Metal', [31,21,-175], [14,5,14], 7, 1.5, 0, 0, 4);
    stand(-225);
} else if (params.model === 'pro') {
    // A loose coil, stepped up to expose the inner rows. The dies are
    // enlarged slightly so their individual points survive downsampling.
    for (let i=0; i<5; i++) {
        const r = 66-5*i, z = -11+5*i, n = 31-2*i;
        part('Tape', 'Black', [-15,16,z], [2*r,12,2*r], r, 0.5, 90, 0, r-1.6);
        for (let j=0; j<n; j++) {
            const yaw = Math.round(360*j/n*100)/100;
            const x = Math.round(100*((r+0.6)*sin(rad(yaw))-15))/100;
            const y = Math.round(100*(16-(r+0.6)*cos(rad(yaw))))/100;
            part('LED', 'Diffuser', [x,y,z], [7,2,7], 1, 0.6, 0, yaw);
        }
    }
    part('Tail', 'Black', [27,-51,-11], [84,1.6,12], 0.8, 0.5);
    for (let i=0; i<6; i++)
        part('LED', 'Diffuser', [-8+i*13,-52,-11], [7,2,7], 1, 0.6);
    part('Connector', 'Graphite', [72,-51,-11], [15,7,14], 2, 1.5);
    part('Lead', 'Rubber', [81,-51,-11], [10,4,5], 2, 1);
    part('Lead bend', 'Rubber', [85,-39,-11], [4,28,5], 2, 1.8);
    part('Controller', 'Black', [85,18,-8], [39,88,19], 8, 5);
    part('Control face', 'Graphite', [85,18,1], [36,3,84], 9, 1.4, 90);
    part('Button', 'Rubber', [85,-8,3], [12,3,12], 6, 1.3, 90);
    part('Power jack', 'Metal', [85,62,-8], [10,2,10], 5, 0.6, 0, 0, 3);
}

const camera = D.cameras.new('Portrait');
camera.type = 'ORTHO';
camera.ortho_scale = span;
camera.clip_end = 5000;
scene.camera = D.objects.new('Portrait',camera);
scene.collection.objects.link(scene.camera);
const rise = elevation ? Math.hypot(700,1550)*Math.tan(rad(elevation)) : 290;
scene.camera.location = [700,-1550,center+rise];
scene.camera.rotation_euler = Vector([-700,1550,-rise]).to_track_quat('-Z','Y').to_euler();
scene.unit_settings.system = 'METRIC';
scene.unit_settings.scale_length = 0.001;
scene.render.film_transparent = true;
scene.render.resolution_x = 800;
scene.render.resolution_y = 640;
scene.render.resolution_percentage = 100;
scene.render.engine = 'CYCLES';
scene.cycles.samples = 12;
for (const [label,x,y,z,power] of [['Key',-1,-1,2,32],['Rim',1,1,1,48],['Fill',1,-1,0,8]]) {
    const area = D.lights.new(label, 'AREA');
    area.energy = power*span*span;
    area.shape = 'DISK';
    area.size = span;
    const light = D.objects.new(label,area);
    scene.collection.objects.link(light);
    light.location = [x*span,y*span,z*span+center];
    light.rotation_euler = Vector([-x,-y,-z]).to_track_quat('-Z','Y').to_euler();
}
if (params.export) {
    fs.write(`packages/gui/model_${params.model}.blood`,
        `// Generated by assets/fixtures/build.js. Dimensions in mm.\nnamespace gaffer.gui\n\n`+
        `fn ${params.model}_model() -> FixtureModel {\n    FixtureModel { center: ${center}.0, span: ${span}.0, `+
        (elevation ? `elevation: ${elevation}.0, ` : '') + `parts: [\n`+
        lines.join('\n') + '\n    ] }\n}\n');
}
return {name, parts: lines.length};
