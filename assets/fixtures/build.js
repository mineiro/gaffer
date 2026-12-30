// Baku / Blender 5.3. Run once per empty scene; see README.md.
// Millimetres, looking along +Y. The compact export keeps the bevels parametric
// so the desk can turn the models without shipping a mesh loader or a turntable.
const { PI, cos, sin } = Math;
const rad = deg => deg * PI / 180;
const scene = C.scene;
const glow = params.model === 'glow';
if (!glow && params.model !== 'key') throw Error('Choose glow or key');
const name = glow ? 'Litra Glow' : 'Key Light MK.2';
const group = D.collections.new(name);
scene.collection.children.link(group);
const materials = {};
const lines = [];
const paints = {
    Graphite: [0.044, 0.049, 0.064], Rubber: [0.009, 0.011, 0.015],
    Metal: [0.15, 0.16, 0.18], Black: [0.020, 0.023, 0.030],
    Frost: [0.57, 0.60, 0.65], Diffuser: [0.68, 0.69, 0.71],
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
        bs.inputs.get('Emission Color').default_value = glow ? [0.9, 0.97, 1, 1] : [1, 0.68, 0.41, 1];
        bs.inputs.get('Emission Strength').default_value = 1.1;
    }
    materials[key] = m;
}

// Round the corners of the XZ section independently of the lip along Y.
function part(label, paint, pos, size, radius, bevel, pitch = 0, yaw = 0) {
    const [w, d, h] = size;
    if (!(bevel > 0 && bevel <= radius && 2*bevel <= d && 2*radius <= Math.min(w,h)))
        throw Error(label);
    const v = [], faces = [], sides = 48;
    for (let j = 0; j < 12; j++) {
        const t = rad(j < 6 ? -90 + j*18 : (j-6)*18);
        const y = (j < 6 ? 1 : -1) * (d/2 - bevel) - bevel*sin(t);
        const r = radius - bevel*(1-cos(t));
        for (let k = 0; k < sides; k++) {
            const a = rad(90*(Math.floor(k/12) + (k%12)/11));
            const x = (k < 12 || k >= 36 ? 1 : -1) * (w/2 - radius);
            const z = (k < 24 ? 1 : -1) * (h/2 - radius);
            v.push([x+r*cos(a), y, z+r*sin(a)]);
            if (j) {
                const i = j*sides+k, next = j*sides+(k+1)%sides;
                faces.push([i-sides, next-sides, next, i]);
            }
        }
    }
    faces.push(Array.from({length:sides}, (_,i)=>sides-1-i),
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
    const tuple = a => '(' + a.map(x=>Number.isInteger(x) ? x+'.0' : String(x)).join(', ') + ')';
    lines.push(`        part(.${paint}, ${tuple(pos)}, ${tuple(size)}, ${tuple([radius, bevel, pitch, yaw])}), // ${label}`);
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
} else {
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
    part('Locking wheel', 'Graphite', [0,0,-129], [30,9,30], 15, 2, 90);
    part('Stem', 'Metal', [0,0,-139], [11,14,11], 5.5, 1, 90);
    part('Ball', 'Metal', [0,0,-151], [23,23,23], 11.5, 11, 90);
    part('Ball socket', 'Graphite', [0,0,-165], [34,30,34], 17, 4, 90);
    part('Tension screw', 'Metal', [19,0,-163], [10,11,10], 5, 1, 0, 90);
    part('Tension knob', 'Black', [30,0,-163], [26,15,26], 13, 4, 0, 90);
    part('Collar', 'Rubber', [0,0,-181], [30,6,30], 15, 1.5, 90);
    part('Stand', 'Graphite', [0,0,-194], [23,24,23], 11.5, 2, 90);
}

const center = glow ? -22 : -39;
const span = glow ? 194 : 466;
const camera = D.cameras.new('Portrait');
camera.type = 'ORTHO';
camera.ortho_scale = span;
camera.clip_end = 5000;
scene.camera = D.objects.new('Portrait',camera);
scene.collection.objects.link(scene.camera);
scene.camera.location = [700,-1550,center+290];
scene.camera.rotation_euler = Vector([-700,1550,-290]).to_track_quat('-Z','Y').to_euler();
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
        `fn ${params.model}_model() -> FixtureModel {\n    FixtureModel { center: ${center}.0, span: ${span}.0, parts: [\n`+
        lines.join('\n') + '\n    ] }\n}\n');
}
return {name, parts: lines.length};
