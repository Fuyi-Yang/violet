#include <metal_stdlib>
using namespace metal;
constant float tau = 6.283185307;
constexpr sampler sampleMask(coord::normalized,address::clamp_to_edge,filter::linear);
typedef texture2d_array<float> Masks;
float mask(Masks m, int i, float2 p) {return m.sample(sampleMask,p/float2(1600,900),i).r;}
float hash(float2 x) {
    float3 p = fract(float3(x.xyx)*float3(0.1031,0.11369,0.13787));
    p += dot(p,p.yzx+19.19);
    return fract((p.x+p.y)*p.z);
}
float noise(float2 p) {
    float2 x=floor(p), d=fract(p);
    d = d*d*(3.-2.*d);
    return mix(mix(hash(x),hash(x+float2(1,0)),d.x),
               mix(hash(x+float2(0,1)),hash(x+float2(1,1)),d.x),d.y);
}
float fbm(float2 p) {
    float res = 0., a=.51;
    for(int i=0;i<6;i++) {
        res += a*noise(p);
        p = float2(1.63*p.x+1.22*p.y,-1.22*p.x+1.63*p.y)+7.3;
        a *= .5;
    }
    return res;
}
float3 rgb(uint c) { return float3((c>>16)&255,(c>>8)&255,c&255)/255.; }
float bell(float x) { return exp(-x*x); }
float g(float2 p,float2 s) { p/=s;return exp(-dot(p,p)); }
float disk(float2 p, float r) { return 1.-smoothstep(r-.55,r+.55,length(p)); }
float3 grade(float3 c, float2 p, float film) {
    float2 q=(p-float2(800,450))/float2(900,570);
    c*=1.04-.145*dot(q,q);
    return c+film*(hash(floor(p*1.6))-.5);
}
// Every time-dependent term is periodic on [0, 2*pi).
float2 turn(float t) {return float2(cos(t),sin(t));}
float sparkle(float2 p, float t) {
    float2 grid=floor(p);
    float2 center=.18+.64*float2(hash(grid+.45),hash(grid+928.4));
    float r=hash(grid);
    float intensity=.4+.6*pow(.5+.5*cos(3*t+57*r),3.);
    return step(.55,r)*bell(length(fract(p)-center)*72.)*intensity;
}
float3 clouds(float3 sky,float2 p,float t,float dist) {
    float2 q=p+float2(7,2)*turn(t+1.3);
    float envelope = .17*g(p-float2(130,265),float2(425,118)) +
                     .19*g(p-float2(1560,220),float2(320,130)) +
                     .10*g(p-float2(750,415),float2(400,30));
    float n=fbm(q/float2(540,176)+7.93);
    float w=fbm(q/float2(108,23)+turn(t)*.032);
    float h=n+.15*w+envelope;
    float vertical=smoothstep(15.,160.,p.y)*(1.-smoothstep(435.,495.,p.y));
    float3 tint=mix(rgb(0x633B70),rgb(0xF56B68),smoothstep(110.,375.,p.y));
    float3 blaze=mix(rgb(0xFFAD86),rgb(0xFFE7A0),dist);
    float3 shade=mix(blaze,tint,smoothstep(.69,.83,h));
    sky=mix(sky,shade,vertical*smoothstep(.65,.735,h)*.78);
    float stream=fbm((p+float2(15,1)*turn(t))/float2(225,9)+n);
    return mix(sky,blaze,.49*vertical*smoothstep(.61,.82,stream));
}
float3 water(float2 p,float t) {
    float2 q=p-float2(1035,521);
    float d=saturate(q.y/379.);
    float u=pow(d,.64);
    float3 sky=mix(rgb(0xFA7772),rgb(0x362F63),u);
    sky=mix(sky,mix(rgb(0xFFCA76),rgb(0xDB5E70),u),bell(q.x/490.));
    float swell=noise(p/float2(127,18)+.22*turn(t));
    float2 z=float2(q.x/(20.+d*45.),q.y/(1.+d*1.8));
    float a=noise(z+turn(t)*float2(.17,.3)+swell);
    float b=noise(1.57*z+turn(2*t+1.4)*float2(.27,.31));
    float c=noise(z*float2(.46,.55)+.24*turn(t+.3));
    float waves=.45*a+.24*b+.31*c;
    float wavelet=smoothstep(.54,.67,waves);
    float light=smoothstep(.60,.71,waves);
    float3 sea=sky*(.71+.45*waves) + rgb(0xBD5169)*(.16*wavelet+.16*light);
    float center=abs(q.x+(swell-.5)*(45.+d*118.));
    float flare=bell(center/(83.+d*165.));
    sea=mix(sea,rgb(0xFF763D),.52*flare);
    float power = (waves-.5)*3.5+flare*1.1+.32*(b-.4)-d*.31;
    float glint = smoothstep(.96,1.24,power)*smoothstep(.06,.48,flare);
    float3 copper=mix(rgb(0xFFAE46),rgb(0xFFFAC0),smoothstep(1.15,1.54,power));
    sea=mix(sea,copper,glint);
    sea+=rgb(0xFD7A22)*(.23*flare*wavelet+.23*bell(center/66.));
    sea+=rgb(0xFFD454)*g(p-float2(306,638),float2(28,96))*light*.75;
    return sea;
}
kernel void coast(texture2d<float,access::write> output [[texture(0)]],Masks m [[texture(1)]],
                   constant float &phase [[buffer(0)]],uint2 xy [[thread_position_in_grid]]) {
    float t=phase*tau;
    float2 p=(float2(xy)+.5)/1.6;
    float2 sun=p-float2(1035,414);
    float aura=g(sun,float2(410,283));
    float3 sky=mix(rgb(0x44336C),rgb(0xF16A77),smoothstep(-60.,340.,p.y));
    sky=mix(sky,rgb(0xFFAD67),smoothstep(228.,510.,p.y));
    sky+=rgb(0xFF8850)*.38*g(p-float2(915,292),float2(840,267));
    sky=mix(sky,rgb(0xFFCC67),aura*.94);
    sky=clouds(sky,p,t,aura);
    sky+=sparkle(p/42.,t)*.77*(1.-smoothstep(85.,290.,p.y));
    sky+=rgb(0xFFBA4D)*(.31*bell(length(sun)/146.)+.26*bell(length(sun)/82.));
    sky=mix(sky,rgb(0xFFFBD5),disk(sun,67.));
    sky+=rgb(0xFFC465)*.28*g(sun-float2(0,44),float2(520,3));
    float3 col=p.y>=521.?water(p,t):sky;
    float shore=smoothstep(280.,520.,p.y);
    float3 islands[4]={rgb(0xDA6276),rgb(0xAE516C),rgb(0x57365C),rgb(0x282342)};
    for(int i=0;i<4;i++) {
        float level=float4(521.,536.,571.,618.)[i];
        if (p.y>level) {
            float2 q=float2(p.x,2*level-p.y);
            float d=p.y-level;
            q.x+=(noise(p/float2(35,1.5)+.3*turn(t))-.5)*(42.+d);
            col=mix(col,islands[i],.68*mask(m,i,q)*exp(-d/(20.+i*31.)));
        }
        float3 shade=islands[i]+rgb(0xFF815D)*aura*.46+rgb(0xFF725D)*.11*shore;
        if(i==3) shade+=rgb(0xF03B67)*.065*fbm(p/float2(25.,82.));
        col=mix(col,shade,mask(m,i,p));
    }
    col=mix(col,rgb(0x71304D),mask(m,4,p+float2(15,4)*turn(t)));
    float2 lamp=p-float2(306,314);
    float pulse=.5+.5*cos(t*2);
    col+=rgb(0xFF932F)*(.49+.47*pulse)*bell(length(lamp)/15.);
    col+=rgb(0xFFF1A6)*(1.+pulse)*g(lamp,float2(6.3,3.5));
    col+=rgb(0xFFB662)*.44*g(lamp,float2(79,1.3))*pulse;
    col=mix(col,rgb(0x15132E)+rgb(0x381232)*.27*smoothstep(630.,920.,p.y),mask(m,5,p));
    output.write(float4(grade(col,p,.006),1),xy);
}
float3 fireflies(float2 p,float t,float frequency,float size,float seed) {
    float2 q=p/frequency;
    float2 cell=floor(q);
    float rnd=hash(cell+seed), phase=tau*rnd;
    float2 loc=.32+.36*float2(hash(cell+seed+35.22),hash(cell+seed+17.48));
    loc+=.14*turn(t+phase)+.042*turn(2*t+phase*2.);
    float2 d=(fract(q)-loc)*frequency/size;
    float strength=pow(.5+.5*cos(2*t+phase*7.),2.)*.74+.14;
    float3 light=rgb(0x99FF85)*(.16*bell(length(d)/9.)+.69*bell(length(d)/3.1));
    light+=rgb(0xFFFF9F)*1.52*disk(d,1.48);
    return light*strength*step(.28,rnd)*smoothstep(348.,785.,p.y);
}
kernel void jade(texture2d<float,access::write> output [[texture(0)]],Masks m [[texture(1)]],
                 constant float &phase [[buffer(0)]],uint2 xy [[thread_position_in_grid]]) {
    float t=phase*tau;
    float2 p=(float2(xy)+.5)/1.6;
    float2 moon=p-float2(558,228);
    float3 sky=mix(rgb(0x071633),rgb(0x65C6B2),smoothstep(-120.,451.,p.y));
    float light=bell(length(moon)/235.);
    sky+=rgb(0x9CD5BD)*light*.40;
    float mist=fbm((p+float2(24,7)*turn(t))/float2(481,67)+.23);
    sky=mix(sky,rgb(0xB0E5DD),smoothstep(.56,.95,mist)*.34);
    sky+=sparkle(p/32.,t)*.87*(1.-smoothstep(123.,347.,p.y));
    float glow=bell(length(moon)/87.);
    sky+=rgb(0x8FFFE0)*.18*glow;
    float lunar=fbm((p+18.)/27.);
    sky=mix(sky,rgb(0xF9FFE3)+.12*(lunar-.5),disk(moon,45.));
    float wisps=fbm((p+float2(18,1)*turn(t+.8))/float2(220,13)+6.);
    sky=mix(sky,rgb(0xB6EADA),smoothstep(.58,.80,wisps)*.42*glow);
    float3 col=sky;
    float3 hues[6]={rgb(0x429999),rgb(0x257882),rgb(0x125567),rgb(0x0B414E),rgb(0x052D38),rgb(0x041621)};
    float2 coord=p/float2(270.,62.);
    float fog=fbm(coord+float2(.13,.09)*turn(t));
    float rays=fbm(float2((p.x-.46*p.y)/140.,p.y/823.)+.15*turn(t));
    float shaft=smoothstep(.41,.75,rays)*g(p-float2(689,513),float2(430,291));
    for(int i=0;i<6;i++) {
        float depth=float(i)/5.;
        float y=410.+74.*i+129.*bell((p.x-718.)/413.);
        float a=mask(m,i,p);
        float cloud=noise(coord*.73+float2(.18,.24)*turn(t+float(i))+float(i)*7.82);
        float gradient=smoothstep(y-125.,y+112.,p.y+ (fog-.5)*145.+(cloud-.42)*104.);
        float haze=gradient*(.95-depth*.63);
        float3 surface=mix(hues[i],rgb(0x7CD7C7),haze);
        surface+=rgb(0x87EDCA)*shaft*(.29-.27*depth);
        surface+=rgb(0x99FFDD)*.26*light;
        col=mix(col,surface,a);
        if(i<5) {
            float low=bell((p.y-y+53.)/86.);
            col=mix(col,rgb(0x9CE2CB),low*(.5-.36*depth)*smoothstep(.27,.8,fog+.16*cloud));
        }
    }
    col+=fireflies(p,t,123.,1.2,17.)+fireflies(p,t,74.,.58,63.);
    output.write(float4(grade(col,p,.006),1.),xy);
}
