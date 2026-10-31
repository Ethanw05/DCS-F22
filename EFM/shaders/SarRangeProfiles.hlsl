// GPL-3.0-or-later. Fixed 1024-bin, 256-frequency rectangular coherent profiles.
// CPU owner validates finite local positions, phase bounds and ordered tiles.
struct Scatterer { float4 position; float4 voltage; };
StructuredBuffer<Scatterer> scene : register(t0);
StructuredBuffer<float2> kernel : register(t1);
Texture2D<float2> partialGrid : register(t2);
StructuredBuffer<float> coefficients : register(t3);
StructuredBuffer<float2> twiddle : register(t4);
StructuredBuffer<float4> prepared : register(t5);
RWTexture2D<float2> outputProfile : register(u0);
RWStructuredBuffer<float4> preparedResponse : register(u1);
cbuffer Control : register(b0) {
    uint bins, frequencies, count, padding;
    double4 referenceRay;
    double4 waveform;
};
cbuffer Row : register(b1) { uint firstScatterer, pad1, pad2, pad3; };
struct Vertex {
    float4 position : SV_Position;
    nointerpolation float4 response : TEXCOORD0;
};
float2 multiply(float2 a, float2 b) {
    return float2(a.x * b.x - a.y * b.y, a.x * b.y + a.y * b.x);
}
float2 phasor(double cycles) {
    double remainder = cycles - (double)(int)cycles;
    int quadrant = (int)(4.0 * remainder + (remainder < 0 ? -0.5 : 0.5));
    float x = (float)(6.2831853071795864769 * (remainder - 0.25 * (double)quadrant));
    float x2 = x * x;
    float s = x * (1 + x2 * (-1.0/6 + x2 * (1.0/120 + x2 * (-1.0/5040 + x2/362880))));
    float c = 1 + x2 * (-0.5 + x2 * (1.0/24 + x2 * (-1.0/720 + x2 * (1.0/40320 - x2/3628800))));
    switch (quadrant & 3) {
        case 1: return float2(-s, c);
        case 2: return float2(-c, -s);
        case 3: return float2(s, -c);
        default: return float2(c, s);
    }
}
double rangeDifference(float3 localPosition) {
    double3 q = (double3)localPosition;
    double delta = 2 * (referenceRay.x * q.x + referenceRay.y * q.y + referenceRay.z * q.z)
        + q.x * q.x + q.y * q.y + q.z * q.z;
    double square = referenceRay.w * referenceRay.w + delta;
    double distance = (double)sqrt((float)square);
    distance = 0.5 * (distance + square / distance);
    return delta / (distance + referenceRay.w) + waveform.x;
}
[numthreads(64, 1, 1)]
void prepare(uint3 id : SV_DispatchThreadID) {
    if (id.x >= count) return;
    Scatterer s = scene[id.x];
    double range = rangeDifference(s.position.xyz);
    double centre = range * (2.0 * 1024.0 * waveform.z / waveform.w) + 512.0;
    float centreHi = (float)centre;
    double carrier = waveform.y + 128.0 * waveform.z;
    float2 voltage = multiply(s.voltage.xy, phasor(-2.0 * carrier * range / waveform.w));
    preparedResponse[id.x] = float4(centreHi, (float)(centre - (double)centreHi), voltage);
}
Vertex vs(uint vertex : SV_VertexID, uint instance : SV_InstanceID) {
    Vertex output;
    output.position = float4(2, 2, 0, 1);
    output.response = 0;
    if (firstScatterer + instance >= count) return output;
    const float2 corners[6] = {
        float2(0,0), float2(1,0), float2(1,1),
        float2(0,0), float2(1,1), float2(0,1)};
    float4 value = prepared[firstScatterer + instance];
    float left = floor(value.x) - 3;
    float right = floor(value.x) + 4;
    output.response = value;
    if (vertex >= 6) {
        float shift = value.x < 3 ? 1024 : value.x > 1021 ? -1024 : 0;
        if (shift == 0) return output;
        left += shift;
        right += shift;
        double shifted = (double)value.x + (double)value.y + (double)shift;
        output.response.x = (float)shifted;
        output.response.y = (float)(shifted - (double)output.response.x);
    }
    float2 corner = corners[vertex % 6];
    uint row = firstScatterer / 2048;
    output.position = float4(2 * lerp(left, right, corner.x) / 1024 - 1,
        1 - 2 * ((float)row + corner.y) / 128, 0, 1);
    return output;
}
float2 ps(Vertex input) : SV_Target {
    double delta = (double)(uint)input.position.x
        - ((double)input.response.x + (double)input.response.y);
    if (abs((float)delta) >= 3) discard;
    double coordinate = (delta + 3.0) * 2048.0;
    uint lower = min((uint)coordinate, 12288);
    float weight = lerp(kernel[lower].x, kernel[lower + 1].x, (float)(coordinate - (double)lower));
    return input.response.zw * weight;
}
#ifdef FORM_PROFILE
groupshared float2 values[1024];
void fft(uint thread, bool inverse) {
    [loop] for (uint length = 2; length <= 1024; length *= 2) {
        uint half = length / 2;
        [unroll] for (uint item = 0; item < 2; ++item) {
            uint butterfly = thread + item * 256;
            uint offset = butterfly % half;
            uint a = (butterfly / half) * length + offset;
            uint b = a + half;
            float2 phase = twiddle[offset * 1024 / length];
            if (inverse) phase.y = -phase.y;
            float2 low = values[a], high = multiply(values[b], phase);
            values[a] = low + high;
            values[b] = low - high;
        }
        GroupMemoryBarrierWithGroupSync();
    }
}
[numthreads(256, 1, 1)]
void form(uint thread : SV_GroupIndex) {
    [unroll] for (uint loadItem = 0; loadItem < 4; ++loadItem) {
        uint index = thread + loadItem * 256;
        float2 sum = 0;
        uint rows = (count + 2047) / 2048;
        [loop] for (uint row = 0; row < rows; ++row) sum += partialGrid.Load(int3(index, row, 0));
        values[reversebits(index) >> 22] = sum;
    }
    GroupMemoryBarrierWithGroupSync();
    fft(thread, false);
    float2 held[4];
    [unroll] for (uint heldItem = 0; heldItem < 4; ++heldItem) {
        uint index = thread + heldItem * 256;
        held[heldItem] = values[index] * coefficients[index];
    }
    GroupMemoryBarrierWithGroupSync();
    [unroll] for (uint reverseItem = 0; reverseItem < 4; ++reverseItem)
        values[reversebits(thread + reverseItem * 256) >> 22] = held[reverseItem];
    GroupMemoryBarrierWithGroupSync();
    fft(thread, true);
    [unroll] for (uint outputItem = 0; outputItem < 4; ++outputItem) {
        uint index = thread + outputItem * 256;
        outputProfile[uint2(index, 0)] = multiply(values[index], phasor(128.0 * (double)index / 1024.0));
    }
}
#endif
