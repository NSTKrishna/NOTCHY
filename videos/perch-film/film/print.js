// The print shop: one PixiJS shader that lays down a sheet of coloured paper with a halftone screen on it.
// It runs twice: `bg` lies under everything, `sheet` is a second piece of paper with a torn edge that
// covers a scene, or half of one. Every value is a plain number on the object, for GSAP to tween.
(() => {
  const hex = (h) => [1, 3, 5].map((i) => parseInt(h.slice(i, i + 2), 16) / 255);
  const VERT = `in vec2 aPosition; out vec2 vUV; uniform vec4 uOutputFrame; uniform vec4 uOutputTexture;
    void main(){ vUV=aPosition; vec2 p=aPosition*uOutputFrame.zw+uOutputFrame.xy; p.x=p.x*(2./uOutputTexture.x)-1.; p.y=p.y*(2.*uOutputTexture.z/uOutputTexture.y)-uOutputTexture.z; gl_Position=vec4(p,0.,1.); }`;
  const FRAG = `precision highp float; in vec2 vUV; out vec4 finalColor;
    uniform vec3 uPaper; uniform vec3 uInk; uniform vec4 uGrad; uniform vec4 uGlow; uniform vec4 uRing; uniform vec4 uRays; uniform vec4 uScreen; uniform vec4 uMask; uniform vec4 uMask2;
    float h(vec2 p){ p=fract(p*vec2(123.34,456.21)); p+=dot(p,p+45.32); return fract(p.x*p.y); }
    float n(vec2 p){ vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f); return mix(mix(h(i),h(i+vec2(1,0)),f.x),mix(h(i+vec2(0,1)),h(i+vec2(1,1)),f.x),f.y); }
    float tone(vec2 p){
      float t=0.;
      vec2 g=(p-vec2(960.,540.))/1100.;
      t+=uGrad.w*smoothstep(-1.,1.,dot(g,uGrad.xy)*1.6+uGrad.z);
      t+=uGlow.w*(1.-smoothstep(uGlow.z*.12,uGlow.z,length(p-uGlow.xy)));
      float d=length(p-uRing.xy);
      t+=uRing.w*pow(.5+.5*sin(d/46.-uRing.z),3.)*smoothstep(2300.,150.,d);
      vec2 q=p-uRays.xy; t+=uRays.w*smoothstep(-.12,.12,sin(atan(q.y,q.x)*12.+uRays.z))*smoothstep(60.,700.,length(q));
      return clamp(t+(n(p/170.+uScreen.z*.13)-.5)*.07*uScreen.w,0.,1.);
    }
    void main(){
      vec2 p=vUV*vec2(1920.,1080.); float cell=uScreen.x,a=uScreen.y; mat2 r=mat2(cos(a),-sin(a),sin(a),cos(a));
      vec2 q=r*p/cell,id=floor(q)+.5; vec2 c=(id*cell)*r;
      float t=tone(c),rad=sqrt(t)*.76; float aa=1.1/cell;
      float dotc=(1.-smoothstep(rad-aa,rad+aa,length(q-id)))*step(.002,t);
      dotc*=.9+.1*n(p/2.3+uScreen.z);                       // ink that didn't quite take
      vec3 col=mix(uPaper,uInk,dotc);
      float al=1.;
      if(uMask.x>.5){
        float s=uMask.x<1.5?dot(p-vec2(960.,540.),vec2(cos(uMask.z),sin(uMask.z)))-uMask.y:length(p-uMask2.xy)-uMask.y;
        float e=s+((n(p/120.+uMask2.z)-.5)*1.+(n(p/31.+uMask2.z)-.5)*.42+(n(p/7.)-.5)*.13)*uMask.w;
        float rim=uMask2.w*(.55+.9*n(p/23.+9.));
        al=e<0.?1.:(.34*exp(-e/16.));                         // the sheet, then its shadow on what lies below
        if(e>=0.) col=vec3(.05,.03,.02); else if(e>-rim) col=vec3(.985,.965,.925)*(.93+.07*n(p/3.));
        al*=step(.5,uMask.y+4000.);
      }
      finalColor=vec4(col*al,al);
    }`;
  class Print {
    constructor() {
      Object.assign(this, { pr: 0, pg: 0, pb: 0, ir: 0, ig: 0, ib: 0, gx: 0, gy: 1, go: 0, gs: 0, lx: 960, ly: 540, lr: 600, ls: 0, wx: 960, wy: 540, wp: 0, ws: 0, rx: 960, ry: 540, rp: 0, rs: 0, cell: 13, ang: 0.5, wob: 1, mode: 0, edge: 0, dir: 0, rough: 60, cx: 960, cy: 540, seed: 0, rim: 16, on: 1 });
    }
    colors(paper, ink) { [this.pr, this.pg, this.pb] = hex(paper); [this.ir, this.ig, this.ib] = hex(ink); return this; }
    async start(canvas) {
      this.canvas = canvas; this.app = new PIXI.Application();
      await this.app.init({ canvas, width: 1920, height: 1080, preference: "webgl", autoStart: false, sharedTicker: false, backgroundAlpha: 0, antialias: false, resolution: 1, preserveDrawingBuffer: true });
      const v4 = () => ({ value: new Float32Array(4), type: "vec4<f32>" }), v3 = () => ({ value: new Float32Array(3), type: "vec3<f32>" });
      this.f = new PIXI.Filter({ glProgram: PIXI.GlProgram.from({ vertex: VERT, fragment: FRAG }), resources: { u: { uPaper: v3(), uInk: v3(), uGrad: v4(), uGlow: v4(), uRing: v4(), uRays: v4(), uScreen: v4(), uMask: v4(), uMask2: v4() } } });
      const s = new PIXI.Sprite(PIXI.Texture.WHITE); s.width = 1920; s.height = 1080; s.filters = [this.f]; this.app.stage.addChild(s);
    }
    draw(t) {
      this.canvas.style.opacity = this.on ? 1 : 0; if (!this.on) return;
      const u = this.f.resources.u.uniforms, set = (k, ...v) => u[k].set(v);
      set("uPaper", this.pr, this.pg, this.pb); set("uInk", this.ir, this.ig, this.ib);
      set("uGrad", this.gx, this.gy, this.go, this.gs); set("uGlow", this.lx, this.ly, this.lr, this.ls);
      set("uRing", this.wx, this.wy, this.wp, this.ws); set("uRays", this.rx, this.ry, this.rp, this.rs);
      set("uScreen", this.cell, this.ang, Math.floor(t * 12) * 0.37, this.wob);
      set("uMask", this.mode, this.edge, this.dir, this.rough); set("uMask2", this.cx, this.cy, this.seed, this.rim);
      this.f.resources.u.update(); this.app.render();
    }
  }
  window.Print = Print; window.hexRGB = hex;
})();
