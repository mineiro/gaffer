// Gaffer 03  /  The Studio Spotlight  •  Blender 5.3 / Baku Psychoscript
// Build in an empty session:
// ba --session gaffer-icon-v3 script assets/icon/build_icon.js --params '{"save":"/absolute/path/gaffer_icon.blend"}'
// Enable one Fixture_* at a time (hide_render + hide_viewport). Leave Studio
// and Cameras enabled. Hide MacTile and select Cam_Hero for the cutout.
const scene = C.scene;
const {PI, sin, cos, atan2, hypot, abs, exp, max, min} = Math;
const rad = a => a * PI / 180;
const seq = (n, f) => Array.from({length:n}, (_,i) => f(i));
const zero = [0,0,0];
const linear = byte => byte <= 10 ? byte/3294.6 : ((byte/255+.055)/1.055)**2.4;
const rgb = hex => seq(3,i => linear(parseInt(hex.slice(i*2,i*2+2),16)));
const rgba = color => [...(typeof color === 'string' ? rgb(color) : color),1];
const scale = (color,k) => color.map(v=>v*k);
const mix = (a,b,t) => a.map((v,i)=>v+(b[i]-v)*t);
function ease(lo,hi,x) {
    const t=min(1,max(0,(x-lo)/(hi-lo)));
    return t*t*(3-2*t);
}
const bell = x => exp(-x*x);
const tilt=39.5, yaw=56, origin=[-.04,0,.08], frame=6.24;
const tileRadius=frame*419/1024;

function collection(name) {
    const group=D.collections.new(name);
    scene.collection.children.link(group);
    return group;
}
function object(name,data,group,parent=null,xyz=zero,angles=zero) {
    const ob=D.objects.new(name,data);
    group.objects.link(ob);
    if(parent) ob.parent=parent;
    ob.location=xyz;
    ob.rotation_euler=angles.map(rad);
    if(!data) ob.empty_display_size=.1;
    return ob;
}
const full=collection('Fixture_Full'), small=collection('Fixture_32'), mini=collection('Fixture_16');
const tile=collection('MacTile'), studio=collection('Studio'), cameras=collection('Cameras');
const diagonal=object('Aim  /  diagonal',null,studio,null,origin,[0,tilt,0]);
const instrument=object('Aim  /  three-quarter',null,studio,diagonal,zero,[0,0,yaw]);

// Sections run from the back to the front along local -Y. Each profile point
// sets the radius, axial position, and material for the span that follows.
function mesh(name,verts,faces,mats,indices,light=null) {
    const me=D.meshes.new(name);
    me.from_pydata(verts,[],faces);
    me.update();
    for(const m of mats) me.materials.append(m);
    if(indices) me.polygons.foreach_set('material_index',new Int32Array(indices));
    if(light) {
        const attr=me.color_attributes.new({name:'Radiance',type:'FLOAT_COLOR',domain:'POINT'});
        attr.data.foreach_set('color',new Float32Array(light));
    }
    me.shade_smooth();
    return me;
}
function sweep(group,parent,name,section,profile,mats,closed=false,xyz=zero,angles=zero) {
    const points=[], faces=[], indices=[];
    for(const [r,d] of profile)
        for(const [x,z] of section(r)) points.push([x,-d,z]);
    const count=profile.length, n=points.length/count;
    for(let j=0;j<(closed?count:count-1);j++) {
        const a=j*n, b=(j+1)%count*n;
        for(let i=0;i<n;i++) {
            const k=(i+1)%n;
            faces.push([a+i,a+k,b+k,b+i]);
            indices.push(profile[j][2]||0);
        }
    }
    if(!closed) {
        faces.push(seq(n,i=>n-1-i),seq(n,i=>n*(count-1)+i));
        indices.push(profile[0][2]||0,profile[count-1][2]||0);
    }
    return object(name,mesh(name,points,faces,mats,indices),group,parent,xyz,angles);
}
function circle(n=256,flutes=0) {
    const angles=seq(n,i=>i*2*PI/n);
    return radius=>angles.map((a,i)=>{
        const r=radius-(flutes ? flutes*(.5-.5*cos(PI*i/4)) : 0);
        return [cos(a)*r,sin(a)*r];
    });
}
function roundedPolygon(vertices,r) {
    const lines=vertices.map(([x,z],i)=>{
        const [px,pz]=vertices[(i+vertices.length-1)%vertices.length];
        const [nx,nz]=vertices[(i+1)%vertices.length];
        const start=atan2(px-x,z-pz);
        let arc=atan2(x-nx,nz-z)-start;
        if(arc<0) arc+=2*PI;
        const d=r/cos(arc/2);
        return [x-d*cos(start+arc/2), z-d*sin(start+arc/2), start, arc];
    });
    return inset=>lines.flatMap(([x,z,a,b])=>seq(13,i=>[
        x+(r-inset)*cos(a+b*i/12), z+(r-inset)*sin(a+b*i/12)
    ]));
}
function bevel(b,back,front,edge=0) {
    const arc=(a,d)=>[b*(1-cos(a)),d+b*sin(a),edge];
    return [[b+.001,back], ...seq(8,i=>arc((i/7-1)*PI/2,back+b)),
            ...seq(8,i=>arc(i/7*PI/2,front-b)), [b+.001,front]];
}
const cylinder=(r,b,start,end)=>bevel(b,start,end).map(([v,d])=>[r-v,d]);

function node(t,type,label,x,y) {
    const n=t.nodes.new('ShaderNode'+type);
    n.location=[x,y]; n.label=label;
    return n;
}
function material(name,color,metal,rough,coat=0) {
    const m=D.materials.new(name);
    m.use_nodes=true;
    m.diffuse_color=rgba(color);
    const t=m.node_tree, bs=t.nodes.get('Principled BSDF');
    bs.location=[100,300];
    t.nodes.get('Material Output').location=[440,300];
    bs.inputs.get('Base Color').default_value=rgba(color);
    bs.inputs.get('Metallic').default_value=metal;
    bs.inputs.get('Roughness').default_value=rough;
    bs.inputs.get('Coat Weight').default_value=coat;
    bs.inputs.get('Coat Roughness').default_value=.22;
    return m;
}
function texture(m,scale,strength,depth=.0011) {
    const t=m.node_tree, bs=t.nodes.get('Principled BSDF');
    const uv=node(t,'TexCoord','Local finish',-980,70);
    const noise=node(t,'TexNoise','Powder coat',-710,70);
    noise.inputs.get('Scale').default_value=scale;
    noise.inputs.get('Detail').default_value=2;
    const bump=node(t,'Bump','Satin stipple',-310,70);
    bump.inputs.get('Strength').default_value=strength;
    bump.inputs.get('Distance').default_value=depth;
    t.links.new(uv.outputs.get('Object'),noise.inputs[0]);
    t.links.new(noise.outputs[0],bump.inputs.get('Height'));
    t.links.new(bump.outputs[0],bs.inputs.get('Normal'));
    return m;
}
function ramp(t,input,stops,x,y,label) {
    const n=node(t,'ValToRGB',label,x,y);
    n.width=270;
    n.color_ramp.interpolation='LINEAR';
    const el=n.color_ramp.elements;
    el.remove(el[1]);
    stops.forEach(([p,c],i)=>{
        const e=i?el.new(p):el[0];
        e.position=p; e.color=rgba(c);
    });
    t.links.new(input,n.inputs[0]);
    return n.outputs[0];
}
function glow(m,color,power) {
    const bs=m.node_tree.nodes.get('Principled BSDF');
    bs.inputs.get('Emission Color').default_value=rgba(color);
    bs.inputs.get('Emission Strength').default_value=power;
    return m;
}
const body=texture(material('Housing  /  midnight anodised','283347',.74,.29,.16),95,.29,.0019);
const rib=texture(material('Heatsink  /  gunmetal','37445A',.74,.32,.1),106,.25);
const collar=material('Bezel  /  blue steel','222A37',.79,.235,.22);
const lip=material('Lip  /  turned nickel','ACBED4',.86,.22,.18);
const gasket=material('Recesses  /  carbon','07090E',.1,.55);
const black=material('Optical sizes  /  silhouette','0A0D15',.08,.58);
black.node_tree.nodes.get('Principled BSDF').inputs.get('Specular IOR Level').default_value=.055;
const enamel=texture(material('Yoke  /  enamel','222835',.53,.29,.18),96,.34,.002);
const flag=texture(material('Shutters  /  stove enamel','131924',.31,.39),101,.42,.002);
flag.node_tree.nodes.get('Principled BSDF').inputs.get('Specular IOR Level').default_value=.19;
const rolled=material('Shutters  /  rolled hem','627088',.65,.25,.12);
const edge=material('Shutters  /  small hem','29313C',.42,.36);
const brass=texture(material('Focus  /  turned brass','F6B452',.83,.27,.15),183,.18);
const patina=material('Focus  /  antique brass','BF7224',.86,.32);
const glint=glow(material('Focus  /  small brass','FFAF43',.77,.29),[1,.36,.028],.58);

// Light the optic from behind. Its stepped front and flat back are one closed
// borosilicate casting; each step has a narrow, amber-tinted return.
function glass(name,color,rough) {
    const m=material(name,color,0,rough);
    const t=m.node_tree;
    t.nodes.remove(t.nodes.get('Principled BSDF'));
    const bs=node(t,'BsdfGlass','Borosilicate  /  1.51',60,290);
    bs.inputs.get('Color').default_value=rgba(color);
    bs.inputs.get('Roughness').default_value=rough;
    bs.inputs.get('IOR').default_value=1.51;
    t.links.new(bs.outputs[0],t.nodes.get('Material Output').inputs.get('Surface'));
    return m;
}
const crown=glass('Optic  /  clear crown','FFFDED',.105);
const returns=glass('Optic  /  amber returns','E69947',.115);
const toe=glass('Optic  /  polished toe','FFE9A6',.09);
function tungsten(name,stops,gain) {
    const m=material(name,'B66A2A',.8,.28);
    const t=m.node_tree, bs=t.nodes.get('Principled BSDF');
    const uv=node(t,'TexCoord','Optical axis',-1150,120);
    const v=node(t,'VectorMath','Project onto XZ',-920,120);
    v.operation='MULTIPLY';
    v.inputs[1].default_value=[1,0,1];
    t.links.new(uv.outputs.get('Object'),v.inputs[0]);
    const len=node(t,'VectorMath','Radius',-710,120);
    len.operation='LENGTH';
    t.links.new(v.outputs[0],len.inputs[0]);
    const hot=ramp(t,len.outputs.get('Value'),stops,-390,120,'3200 K  /  centre to edge');
    t.links.new(hot,bs.inputs.get('Emission Color'));
    bs.inputs.get('Emission Strength').default_value=gain;
    return m;
}
const lamp=tungsten('Reflector  /  tungsten 3200 K',[
    [0,[2.5,2.31,1.97]],[.25,[1.89,1.63,1.04]],[.54,[.87,.53,.157]],
    [.76,[.38,.152,.014]],[.92,[.21,.072,0]],[1,[.14,.034,0]]
],25);
const opal=tungsten('Optical sizes  /  hot glass',[
    [0,[1,.94,.72]],[.48,[1,.74,.37]],[.81,[.73,.25,.004]],[1,[.23,.052,0]]
],18);
function optics(turn,mode) {
    if(mode) {
        turn('Opal diffuser',cylinder(.99,.025,-.115,.048),[opal]);
        return;
    }
    const bowl=[[.96,-.414],[1.006,-.414],[1.015,-.4],[1.015,-.15],[1.01,-.144]];
    for(let i=64;i>0;i--) {
        const r=i/64;
        bowl.push([r,-.365+.221*r*r]);
    }
    turn('Parabolic reflector',bowl,[lamp]);
    const n=6, center=.275, pitch=(1.012-center)/n;
    const surface=[];
    for(let i=1;i<=24;i++) surface.push([center*i/24,.011+.036*(1-(i/24)**2)]);
    for(let i=0;i<n;i++) {
        const a=center+i*pitch, h=.062*(.46+.54*(i+1)/n), t=pitch*.052;
        surface.push([a+t*.5,.010,1],[a+t,.0115,1],[a+t*1.97,.003+h,1],
                     [a+t*2.15,.008+h,2],[a+t*2.52,.011+h,2],[a+t*3.2,.012+h]);
        for(let j=1;j<=16;j++) {
            const s=j/16;
            surface.push([a+t*3.2+(pitch-t*3.2)*s,.012+h*(1-.19*s-.81*s*s)-.001*s,
                          j===16 ? 1 : j>14 ? 2 : 0]);
        }
    }
    const profile=[[.975,-.073],[1.003,-.073],[1.014,-.07],[1.017,-.06],[1.017,.005]];
    for(let i=surface.length-1;i>=0;i--) {
        const [r,d]=surface[i];
        profile.push([r,d,i?surface[i-1][2]:0]);
    }
    turn('Fresnel  /  six prisms',profile,[crown,returns,toe],false,432);
}

// Sweep a continuous strap around two rounded bends. Use the same folded
// steel profile on the hanging yoke and the smaller carry handle above it.
function strap(group,parent,name,mat,w,t,R,width,drop,start,xyz,angles) {
    const pts=[], faces=[], track=[];
    const section=roundedPolygon([[-t,-w],[t,-w],[t,w],[-t,w]],.034)(0);
    track.push([-width,start,0]);
    for(const s of [-1,1]) for(let i=0;i<=24;i++) {
        const a=PI/2*(i/24+(s===1?1:0));
        track.push([s*(width-R)-R*cos(a),-drop+R-R*sin(a),a]);
    }
    track.push([width,start,PI]);
    const n=section.length;
    for(const [x,z,a] of track) for(const [b,d] of section)
        pts.push([x-b*cos(a),d,z-b*sin(a)]);
    for(let j=1;j<track.length;j++) for(let i=0;i<n;i++) {
        const a=n*(j-1)+i, b=n*(j-1)+(i+1)%n;
        faces.push([a,b,b+n,a+n]);
    }
    faces.push(seq(n,i=>n-1-i),seq(n,i=>pts.length-n+i));
    object(name,mesh(name,pts,faces,[mat]),group,parent,xyz,angles);
}
function mount(group,root,prefix,mode) {
    const frame=object(prefix+'Yoke  /  tilt',null,group,root,[0,1.14,0],[-15,0,0]);
    const w=mode ? .23 : .18, t=mode ? .086 : .068;
    const width=1.215, drop=1.54;
    strap(group,frame,prefix+'Bent steel strap',mode?black:enamel,w,t,.305,width,drop,.08,zero,zero);
    if(mode!==16) {
        strap(group,root,prefix+'Carry handle',mode?black:enamel,.133,mode ? .088 : .066,
              .162,.54,1.515,-1.102,[0,1.308,0],[180,0,90]);
    }
    const part=(name,profile,mats,angles,flutes=0)=>sweep(group,frame,prefix+name,
        circle(flutes?flutes*8:144,flutes ? .014 : 0),profile,mats,false,zero,angles);
    const side=(name,r,b,start,end,mat,s=-1)=>part(name,cylinder(r,b,start,end),[mat],[0,0,90*s]);
    for(const s of [-1,1]) {
        side(s<0?'Near trunnion':'Far trunnion',.286,.012,1.104,width-t-.002,collar,s);
        side(s<0?'Focus  /  escutcheon':'Far cap',.348,.027,width+t+.002,1.393,body,s);
    }
    if(mode) {
        side('Focus  /  brass wheel',mode===16 ? .311 : .266,.025,1.398,1.55,glint);
    } else {
        side('Focus  /  bushing',.294,.009,1.395,1.429,patina);
        part('Focus  /  knurl',cylinder(.268,.016,1.431,1.594),[brass],[0,0,-90],48);
        part('Focus  /  crown',[[.206,1.596],[.23,1.596],[.247,1.606],[.25,1.617],
             [.243,1.632],[.233,1.638],[.206,1.638],[.198,1.636,1],[.19,1.629,1],
             [.187,1.622],[.173,1.621],[.154,1.621],[.142,1.621,1],[.137,1.617,1],
             [.132,1.617],[.126,1.621],[.119,1.621],[.101,1.621]],[brass,patina],[0,0,-90]);
    }
    const socket=(name,profile,mats)=>part(name,profile,mats,[90,0,0]);
    socket('Yoke  /  clamp',[[.167,drop+t+.002],[.19,drop+t+.002],[.197,drop+t+.015],
        [.197,1.73],[.192,1.75],[.167,1.766],[.157,1.79],[.157,1.987],[.152,2.016],
        [.135,2.026],[.116,2.026]],[mode?black:body]);
    if(!mode) {
        socket('Yoke  /  brass ferrule',cylinder(.156,.009,2.028,2.084),[patina]);
        socket('Yoke  /  spigot',cylinder(.122,.009,2.086,2.215),[collar]);
    }
}
function fixture(group,mode) {
    const prefix=(mode||'Full')+'  /  ';
    const root=object(prefix+'Lamp',null,group,instrument);
    const turn=(name,profile,mats,closed=false,n=256)=>
        sweep(group,root,prefix+name,circle(n),profile,mats,closed);
    const shell=[[.76,-2.38],[.88,-2.38],[.951,-2.363],[1.01,-2.326],[1.048,-2.269],
        [1.06,-2.212],[1.06,-2.09],[1.055,-2.069],[1.035,-2.052],[1.015,-2.047,2],
        [.957,-2.047,2],[.951,-2.04,2]];
    const count=mode===16?2:mode===32?4:7;
    const pitch=1.52/count;
    for(let i=0;i<count;i++) {
        const d=-2.003+i*pitch, e=d+pitch*(mode ? .65 : .58);
        shell.push([.951,d-.01,2],[.958,d,2],[1.062,d,1],[1.082,d+.006,1],[1.095,d+.019,1],
            [1.099,d+.034,1],[1.099,e-.034,1],[1.095,e-.019,1],[1.082,e-.006,1],
            [1.062,e],[.958,e,2],[.951,e+.01,2]);
    }
    shell.push([.951,-.452,2],[.958,-.443,2],[1.071,-.443],[1.103,-.431],[1.119,-.405],
        [1.122,-.382],[1.122,-.31],[1.117,-.293],[1.103,-.283,2],[1.103,-.249,2],
        [1.119,-.241],[1.132,-.229],[1.132,-.207],[1.126,-.195],[1.088,-.195],
        [1.044,-.195],[1.036,-.201],[1.036,-.423],[1.03,-.43],[.92,-.432]);
    turn('Vented lamp house',shell,[body,mode===16?body:rib,gasket]);
    const radius=1.023;
    turn('Accessory bezel',[
        [1.11,-.19],[1.14,-.19],[1.155,-.187],[1.171,-.179],[1.18,-.167],
        [1.187,-.15],[1.19,-.128],[1.19,.054],[1.187,.072,1],[1.18,.088,1],
        [1.166,.102,1],[1.148,.109],[1.125,.11],[1.103,.11],[1.092,.107,2],
        [1.086,.1,2],[1.083,.094],[radius+.034,.094],[radius+.024,.092,1],
        [radius+.009,.079,1],[radius+.003,.07,3],[radius,.061,3],
        [radius,-.183,3],[radius+.006,-.19]
    ],mode?[black,black,black,black]:[body,collar,lip,gasket],true);
    optics(turn,mode);
    mount(group,root,prefix,mode);

    // Only two hinged shutters. The crown is a longer throw than the apron.
    for(const [side,y,reach,depth] of [['Brow',0,1.85,1.33],['Apron',180,1.8,1.28]]) {
        const name=prefix+side;
        const plate=object(name+'  /  mount',null,group,root,zero,[0,y,0]);
        const hinge=object(name+'  /  hinge',null,group,plate,[0,-.208,1.153],
            [atan2(depth-.208,reach-1.153)*180/PI,0,0]);
        const length=hypot(depth-.208,reach-1.153);
        const w=mode ? .78 : .68, u=mode ? 1.025 : .941, b=.085;
        const outline=roundedPolygon([[-w,b],[w,b],[u,length],[-u,length]],mode ? .135 : .095);
        const thick=mode===16 ? .084 : mode===32 ? .051 : .029;
        sweep(group,hinge,name+'  /  leaf',outline,bevel(.91*thick,-thick,thick,1),
            mode?[black,edge]:[flag,rolled]);
        const bearing=roundedPolygon([[-.287,1.07],[.287,1.07],[.287,1.136],[-.287,1.136]],.018);
        sweep(group,plate,name+'  /  saddle',bearing,bevel(.009,.111,.144),[body]);
        const pin=(part,r,start,end,mat)=>sweep(group,plate,name+'  /  '+part,circle(80),
            cylinder(r,.009,start,end),[mat],false,[0,-.208,1.153],[0,0,90]);
        pin('Pivot',.065,-.291,.291,collar);
        for(const s of [-1,1]) {
            const a=.294*s, b=(w-.018)*s;
            pin(s<0?'Left journal':'Right journal',.08,min(a,b),max(a,b),body);
            if(!mode) pin(s<0?'Left rivet':'Right rivet',.051,min(b+s*.002,b+s*.029),max(b+s*.002,b+s*.029),lip);
        }
    }
    atmosphere(group,prefix,mode);
}

// Orthographic integration of the light shaft. The rear layer lights the
// satin tile; the front layer is translucent haze, also visible on Cam_Hero.
// Store scene-linear radiance on the meshes so the file needs no bitmaps.
function lightField(name,haze) {
    const m=material(name,haze?'FFB836':'385486',0,.65);
    const t=m.node_tree;
    t.nodes.remove(t.nodes.get('Principled BSDF'));
    const colors=node(t,'VertexColor','Integrated light',-550,300);
    colors.layer_name='Radiance';
    const emit=node(t,'Emission','CTO / CTB',-275,345);
    t.links.new(colors.outputs.get('Color'),emit.inputs[0]);
    let result;
    if(haze) {
        const transparent=node(t,'BsdfTransparent','Clear air',-260,130);
        result=node(t,'MixShader','Density',74,300);
        t.links.new(colors.outputs.get('Alpha'),result.inputs[0]);
        t.links.new(transparent.outputs[0],result.inputs[1]);
        t.links.new(emit.outputs[0],result.inputs[2]);
    } else {
        const paint=node(t,'BsdfDiffuse','Shadow receiver',-260,130);
        t.links.new(colors.outputs.get('Color'),paint.inputs[0]);
        result=node(t,'AddShader','Satin finish',74,300);
        t.links.new(paint.outputs[0],result.inputs[0]);
        t.links.new(emit.outputs[0],result.inputs[1]);
    }
    t.links.new(result.outputs[0],t.nodes.get('Material Output').inputs.get('Surface'));
    return m;
}
const air=lightField('Beam  /  forward scatter',true);
const backdrop=lightField('Mac  /  twilight and tungsten',false);
function cameraOnly(ob) {
    ob.visible_shadow=ob.visible_diffuse=ob.visible_glossy=false;
    ob.visible_transmission=ob.visible_volume_scatter=false;
}
const spread = u => .856+max(0,u)*.457;
function shaft(u,v,mode=0) {
    const width=spread(u), r=abs(v)/width;
    const penumbra=(mode ? .025 : .039)+.017*max(0,u);
    const cone=1-ease(1-penumbra,1+penumbra,r);
    const feather=bell(r*.99);
    const s=v/width;
    const streak=mode?1:1+.055*sin(32*s)+.028*sin(53*s+.7)+.017*sin(87*s);
    const source=bell(u/.917)*bell(r*1.47);
    const color=mix([1.68,.303,0],[3.97,1.235,.007],1-ease(1.63,3.54,u));
    const core=mix(color,[29,23,9.2],source);
    const rays=streak*(.41+.67*feather)+.19*bell((r-.92)/.04);
    return {light:scale(core,rays),cone,feather};
}
function atmosphere(group,prefix,mode) {
    const verts=[], faces=[], field=[];
    const rows=192, cols=216;
    for(let j=0;j<=rows;j++) {
        const a=PI*(j/rows-.5), x=cos(a), z=sin(a);
        for(let i=0;i<=cols;i++) {
            const r=.001+2.419*i/cols, u=r*x, v=r*z;
            verts.push([u,0,v]);
            const {light,cone,feather}=shaft(u,v,mode);
            // The bezel occludes the start of the beam. The other end
            // tapers to clear air before it reaches the tile's outline.
            const enter=ease(.02,.5,u);
            const leave=1-ease(1.01,2.41,r);
            const density=(mode===16 ? .8 : mode===32 ? .63 : .49)*enter*leave*cone;
            field.push(...light,density*(.58+.42*feather));
            if(i&&j) {
                const k=verts.length-1;
                faces.push([k-cols-2,k-cols-1,k,k-1]);
            }
        }
    }
    const data=mesh(prefix+'Beam',verts,faces,[air],null,field);
    const beam=object(data.name,data,group,diagonal,[0,2.55,0]);
    beam.display_type='BOUNDS';
    cameraOnly(beam);
}
function twilight(x,z,k) {
    const c=cos(rad(tilt)), s=sin(rad(tilt));
    const u=(x-origin[0])*c-(z-origin[2])*s, v=(x-origin[0])*s+(z-origin[2])*c;
    const sky=mix([.043,.114,.337],[.056,.254,.788],ease(-2.65,2.85,z));
    const sheen=1.03*bell((u+1.8)/1.52)+.43*bell((z-2.65)/.31);
    const shadow=.54*bell((u+1)/1.46)*bell((v+.18)/1.46);
    const blue=scale(sky,1+sheen-shadow);
    const {light,cone}=shaft(u,v);
    const falloff=abs(v)-spread(u);
    const spill=bell(max(0,falloff)/.553)*ease(-.36,1.75,u);
    const wash=mix(blue,[.81,.203,.054],spill*.87);
    let color=mix(wash,light,cone*ease(-.24,.49,u));
    // Catch the skylight across the upper bevel and roll off toward the foot.
    const edge=ease(.982,1,k);
    color=scale(color,1-.42*edge+.32*edge*z/tileRadius);
    const highlight=bell((k-.992)/.0047)*(.53+.32*z/tileRadius-.14*x/tileRadius);
    return [...color.map((v,i)=>(v+highlight*[.31,.49,.79][i])*.67),1];
}
function macTile() {
    // Four continuous-curvature corners. Subdivide the straight runs too so
    // the shaft and sky interpolate smoothly all the way through the bevel.
    const arc=[[0,1.5287],[0,1.0885],[0,.8684],[.0655,.6699],
               [.1006,.5636],[.1757,.4101],[.2929,.2929]];
    arc.push(...arc.slice(0,6).reverse().map(([x,z])=>[z,x]));
    const corner=[];
    for(let i=0;i<arc.length-1;i+=3) for(let j=0;j<32;j++) {
        const t=j/32, s=1-t;
        corner.push(seq(2,k=>1-.45*(arc[i][k]*s**3+3*arc[i+1][k]*s*s*t+
            3*arc[i+2][k]*s*t*t+arc[i+3][k]*t**3)));
    }
    const end=1-.45*arc[0][1];
    for(let j=0;j<64;j++) corner.push([end*(1-j/32),1]);
    const contour=seq(4,q=>corner.map(([x,z])=>{
        const a=q*PI/2;
        return [x*cos(a)-z*sin(a),x*sin(a)+z*cos(a)];
    })).flat();
    const verts=[], faces=[], field=[], n=contour.length;
    const rings=[[.999,.092],...seq(15,i=>{
        const a=i*PI/28;
        return [1-.019*(1-cos(a)),.019*tileRadius*(1-sin(a))];
    }),...seq(225,i=>[.981*(1-(i+1)/226),0])];
    for(let j=0;j<rings.length;j++) {
        const [k,y]=rings[j];
        for(let i=0;i<n;i++) {
            const [a,b]=contour[i], x=a*k*tileRadius, z=b*k*tileRadius;
            verts.push([x,y,z]);
            field.push(...twilight(x,z,k));
            if(j) {
                const p=j*n+i,q=j*n+(i+1)%n;
                faces.push([p-n,q-n,q,p]);
            }
        }
    }
    faces.push(seq(n,i=>n-1-i),seq(n,i=>verts.length-n+i));
    const me=mesh('Mac  /  satin twilight',verts,faces,[backdrop],null,field);
    cameraOnly(object(me.name,me,tile,null,[0,3,0]));
}
macTile();
fixture(full,0);
fixture(small,32);
fixture(mini,16);
small.hide_render=small.hide_viewport=mini.hide_render=mini.hide_viewport=true;

function camera(name,size,x,z) {
    const data=D.cameras.new(name);
    data.type='ORTHO'; data.ortho_scale=size;
    data.clip_start=.1; data.clip_end=120;
    return object(name,data,cameras,null,[x,-18,z],[90,0,0]);
}
scene.camera=camera('Cam_MacIcon',frame,0,0);
camera('Cam_Hero',5.24,0,0);
const world=D.worlds.new('Soundstage');
scene.world=world;
world.use_nodes=true;
const sky=world.node_tree.nodes.get('Background');
sky.inputs[0].default_value=rgba('C7D5EA');
sky.inputs[1].default_value=.28;
const receivers=D.collections.new('Studio  /  instrument receivers');
for(const g of [full,small,mini]) receivers.children.link(g);
function softbox(name,xyz,target,power,w,h,hex,parent=null,receiver=receivers) {
    const l=D.lights.new(name,'AREA');
    l.shape='RECTANGLE'; l.size=w; l.size_y=h;
    l.energy=power; l.color=rgb(hex);
    const box=object(name,l,studio,parent,xyz);
    box.rotation_euler=Vector(target).sub(box.location).to_track_quat('-Z','Y').to_euler();
    box.light_linking.receiver_collection=receiver;
    return box;
}
softbox('Book light',[-2,-3.9,5.8],zero,530,4.8,2.2,'FFFAEE');
softbox('Silk',[-.6,-6,1.75],zero,225,4,3,'F1F7FF');
softbox('Edge  /  left',[-4.4,-1.5,1.4],zero,375,.8,4.2,'C4DCFF');
softbox('Edge  /  CTB',[3.75,-.4,1.36],[1,0,0],565,.81,4.1,'7EC0FF');
softbox('Strip  /  upper rim',[-.24,.56,3.86],zero,410,3.2,.58,'CAEAFF');
softbox('Strip  /  hairline',[-3.6,2.27,3.8],[-1,0,1],340,3.24,.68,'84C7FF');
softbox('Strip  /  kick',[.1,-1.6,-4.5],zero,132,3.6,.95,'E7EBF4');
softbox('Strip  /  brass',[-4.1,-3.4,-2.3],[-1,0,1],165,1.25,2,'FFEDCD');
softbox('Bounce  /  CTO',[2.68,-2.1,-2.2],zero,140,1.82,2.4,'FFAA4A');
softbox('Mac  /  shadow',[.88,-20,1.56],zero,2580,2.66,2.66,'FFFFFF',null,tile).data.shape='DISK';
for(const s of [-1,1])
    softbox('Spill  /  '+(s>0?'brow':'apron'),[0,-.67,s*.52],[0,-.89,s*1.6],
        21,1.59,.51,'FFA644',instrument);

const render=scene.render, cycles=scene.cycles;
render.engine='CYCLES';
render.resolution_x=render.resolution_y=2048;
render.resolution_percentage=100;
render.film_transparent=true;
render.image_settings.file_format='PNG';
render.image_settings.color_mode='RGBA';
render.image_settings.color_depth='16';
render.filepath='//gaffer_';
cycles.device='GPU';
cycles.samples=512;
cycles.use_adaptive_sampling=true;
cycles.adaptive_threshold=.003;
cycles.adaptive_min_samples=48;
cycles.use_denoising=true;
cycles.denoiser='OPENIMAGEDENOISE';
cycles.max_bounces=12;
cycles.diffuse_bounces=4;
cycles.glossy_bounces=6;
cycles.transmission_bounces=10;
scene.view_settings.view_transform='AgX';
scene.view_settings.look='AgX - Punchy';
scene.view_settings.exposure=0;
// Amber printer light. Pull blue out of the hottest reds before AgX's
// highlight compression. Pass alpha through unchanged for both cameras.
const comp=D.node_groups.new('Tungsten  /  amber timing','CompositorNodeTree');
scene.compositing_node_group=comp;
comp.interface.new_socket({name:'Image',in_out:'OUTPUT',socket_type:'NodeSocketColor'});
const layers=comp.nodes.new('CompositorNodeRLayers');
const sep=comp.nodes.new('CompositorNodeSeparateColor');
const gel=comp.nodes.new('ShaderNodeMath');
const join=comp.nodes.new('CompositorNodeCombineColor');
const out=comp.nodes.new('NodeGroupOutput');
layers.location=[-780,300]; sep.location=[-440,300]; gel.location=[-195,60];
join.location=[92,300]; out.location=[328,300];
gel.label='Amber gel';
gel.operation='MULTIPLY_ADD';
gel.inputs[1].default_value=-.113;
comp.links.new(layers.outputs.get('Image'),sep.inputs[0]);
comp.links.new(sep.outputs[2],gel.inputs[2]);
comp.links.new(sep.outputs[0],gel.inputs[0]);
for(let i=0;i<4;i++) comp.links.new(i===2?gel.outputs[0]:sep.outputs[i],join.inputs[i]);
comp.links.new(join.outputs[0],out.inputs.get('Image'));
C.view_layer.update();
if(params.save) {
    bpy.ops.file.pack_all();
    await ba.session.save({path:params.save,compress:true});
}
return {objects:D.objects.length,materials:D.materials.length,camera:scene.camera.name,
        look:scene.view_settings.look,save:params.save};
