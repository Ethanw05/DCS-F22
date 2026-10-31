// GPL-3.0-or-later. Standalone range-profile synthesis experiment.
// Input is complex scatterer voltage, not an already-rendered radar image.
struct Scatterer { float4 position; float4 amplitude; };
StructuredBuffer<Scatterer> scene : register(t0);
StructuredBuffer<float2> responseKernel : register(t1);
Texture2D<float2> griddedProfile : register(t2);
StructuredBuffer<float> deconvolution : register(t3);
StructuredBuffer<float2> twiddle : register(t4);
StructuredBuffer<float4> prepared : register(t5);
RWTexture2D<float2> formedProfile : register(u0);
RWStructuredBuffer<float4> preparedResponse : register(u1);
cbuffer Control : register(b0) {
    uint bins, frequencies, count, support;
    double4 referenceRay; // reference - physical phase centre; length in w
    double4 waveform; // referenceRay.w - reference_range, first Hz, step Hz, c
    uint taper, firstScatterer, lookup, padding1;
};
struct Vertex {
    float4 position : SV_Position;
    nointerpolation float4 response : TEXCOORD0; // bin centre hi/lo, complex voltage
};
float2 multiply(float2 a, float2 b) {
    return float2(a.x*b.x-a.y*b.y, a.x*b.y+a.y*b.x);
}
float2 phasor(double cycles) {
    // Reduce in FP64 before float trigonometry. Input is a LOCAL range
    // difference, so the bounded integer conversion cannot overflow.
    double remainder = cycles - (double)(int)cycles;
    int quadrant = (int)(4.0*remainder + (remainder < 0 ? -0.5 : 0.5));
    float x = (float)(6.2831853071795864769*(remainder-0.25*(double)quadrant));
    float x2 = x*x;
    // Native sincos on this adapter rounds very small phases to zero. That
    // produces 0/0 at nearly integral profile bins. Quadrant reduction plus
    // bounded polynomials preserves small values and bounds x to pi/4.
    float s = x*(1+x2*(-1.0/6+x2*(1.0/120+x2*(-1.0/5040+x2/362880))));
    float c = 1+x2*(-0.5+x2*(1.0/24+x2*(-1.0/720+x2*(1.0/40320-x2/3628800))));
    switch (quadrant & 3) {
        case 1: return float2(-s,c);
        case 2: return float2(-c,-s);
        case 3: return float2(s,-c);
        default: return float2(c,s);
    }
}
double rangeDifference(float3 localPosition) {
    double3 q = (double3)localPosition;
    double delta = 2*(referenceRay.x*q.x+referenceRay.y*q.y+referenceRay.z*q.z)
        + q.x*q.x+q.y*q.y+q.z*q.z;
    double square = referenceRay.w*referenceRay.w+delta;
    // Shader Model 5 double arithmetic supports division but not double sqrt.
    // One Newton correction of float sqrt restores the needed local precision.
    double distance = (double)sqrt((float)square);
    distance = 0.5*(distance+square/distance);
    return delta/(distance+referenceRay.w)+waveform.x;
}
float4 pointResponse(uint index) {
    Scatterer s = scene[index];
    double range = rangeDifference(s.position.xyz);
    double centre = range*(2.0*(double)bins*waveform.z/waveform.w)+(double)bins/2.0;
    float centreHi = (float)centre;
    float centreLo = (float)(centre-(double)centreHi);
    double carrier = waveform.y + (lookup == 2 ? (double)(frequencies/2)*waveform.z : 0.0);
    float2 voltage = multiply(s.amplitude.xy, phasor(-2.0*carrier*range/waveform.w));
    return float4(centreHi,centreLo,voltage);
}
[numthreads(64,1,1)]
void prepare(uint3 id : SV_DispatchThreadID) {
    if (id.x < count) preparedResponse[id.x] = pointResponse(id.x);
}
Vertex vs(uint vertex : SV_VertexID, uint instance : SV_InstanceID) {
    const float2 corners[6] = {
        float2(0,0),float2(1,0),float2(1,1),
        float2(0,0),float2(1,1),float2(0,1)};
    float4 value = lookup == 2 ? prepared[firstScatterer+instance] : pointResponse(firstScatterer+instance);
    float centreHi = value.x;
    float left = support == 0 ? 0 : floor(centreHi)-(float)support;
    float right = support == 0 ? (float)bins : floor(centreHi)+(float)support+1;
    Vertex output;
    output.response = value;
    if (vertex >= 6) {
        float shift = centreHi < 3 ? (float)bins : centreHi > (float)bins-3 ? -(float)bins : 0;
        if (shift == 0) { output.position=float4(2,2,0,1); return output; }
        left += shift; right += shift;
        double shifted=(double)value.x+(double)value.y+(double)shift;
        output.response.x=(float)shifted;
        output.response.y=(float)(shifted-(double)output.response.x);
    }
    float2 corner = corners[vertex%6];
    output.position = float4(2*lerp(left,right,corner.x)/(float)bins-1,1-2*corner.y,0,1);
    if (lookup == 2) {
        // Independent partial rows reduce ordered blend contention. Each row
        // owns exactly one bounded 2,048-scatterer batch.
        uint row=(firstScatterer+instance)/2048;
        output.position.y=1-2*((float)row+corner.y)/128;
    }
    return output;
}
float2 dirichlet(double delta) {
    // The finite-frequency inverse DFT is periodic. Keep its sine arguments
    // small and handle its removable singularity explicitly.
    if (delta > (double)bins/2.0) delta -= (double)bins;
    if (delta < -(double)bins/2.0) delta += (double)bins;
    if (abs((float)delta) < 1e-6) return float2(1,0);
    double cycles = delta/(2.0*(double)bins);
    float denominator = (float)frequencies*phasor(cycles).y;
    float amplitude = phasor((double)frequencies*cycles).y/denominator;
    return amplitude*phasor((double)(frequencies-1)*cycles);
}
float2 ps(Vertex input) : SV_Target {
    double delta = (double)(uint)input.position.x
        - ((double)input.response.x+(double)input.response.y);
    if (lookup == 2) {
        if (abs((float)delta) >= 3) discard;
        double coordinate = (delta+3.0)*2048.0;
        uint lower = min((uint)coordinate,12288);
        float fraction = (float)(coordinate-(double)lower);
        float weight = lerp(responseKernel[lower].x,responseKernel[lower+1].x,fraction);
        return input.response.zw*weight;
    }
    if (lookup != 0) {
        if (delta > (double)bins/2.0) delta -= (double)bins;
        if (delta < -(double)bins/2.0) delta += (double)bins;
        float index = (float)((delta+(double)bins/2.0)*128.0);
        uint lower = min((uint)index, bins*128);
        float2 kernel = lerp(responseKernel[lower],responseKernel[lower+1],frac(index));
        return multiply(input.response.zw,kernel);
    }
    float2 kernel = dirichlet(delta);
    if (taper != 0) {
        double shift = (double)bins/(double)(frequencies-1);
        kernel = ((float)frequencies/(float)(frequencies-1))
            *(kernel-0.5*dirichlet(delta+shift)-0.5*dirichlet(delta-shift));
    }
    return multiply(input.response.zw,kernel);
}

#ifdef FORM_PROFILE
groupshared float2 values[1024];
void fft(uint thread, bool inverse) {
    [loop] for (uint length=2; length<=1024; length*=2) {
        uint half=length/2;
        [unroll] for (uint item=0; item<2; ++item) {
            uint butterfly=thread+item*256;
            uint offset=butterfly%half;
            uint a=(butterfly/half)*length+offset;
            uint b=a+half;
            float2 phase=twiddle[offset*1024/length];
            if (inverse) phase.y=-phase.y;
            float2 low=values[a], high=multiply(values[b],phase);
            values[a]=low+high;
            values[b]=low-high;
        }
        GroupMemoryBarrierWithGroupSync();
    }
}
[numthreads(256,1,1)]
void form(uint thread : SV_GroupIndex) {
    [unroll] for (uint loadItem=0; loadItem<4; ++loadItem) {
        uint index=thread+loadItem*256;
        float2 sum=0;
        uint rows=(count+2047)/2048;
        [loop] for(uint row=0;row<rows;++row) sum+=griddedProfile.Load(int3(index,row,0));
        values[reversebits(index)>>22]=sum;
    }
    GroupMemoryBarrierWithGroupSync();
    fft(thread,false);
    float2 held[4];
    [unroll] for (uint heldItem=0; heldItem<4; ++heldItem) {
        uint index=thread+heldItem*256;
        held[heldItem]=values[index]*deconvolution[index];
    }
    GroupMemoryBarrierWithGroupSync();
    [unroll] for (uint reverseItem=0; reverseItem<4; ++reverseItem)
        values[reversebits(thread+reverseItem*256)>>22]=held[reverseItem];
    GroupMemoryBarrierWithGroupSync();
    fft(thread,true);
    [unroll] for (uint outputItem=0; outputItem<4; ++outputItem) {
        uint index=thread+outputItem*256;
        float2 restore=phasor((double)(frequencies/2)*(double)index/(double)bins);
        formedProfile[uint2(index,0)]=multiply(values[index],restore);
    }
}
#endif
