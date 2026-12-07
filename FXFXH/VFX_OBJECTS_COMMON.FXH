// ============================================================================
// VFX_OBJECTS_COMMON.FXH
// 独立非 PBR 特效物体公共库（纯自发光、不受顶点法线与常规光照影响）：
//   - 引用 COMMON.FXH（自动继承 SPECIAL_SAS_HEADER、FORBID_FACTION_COLOR、骨骼常量、迷雾/相机/时间等全局接口）
//   - 提供两套三分支（0/1/2 骨骼 + _3DSMAX_）顶点世界变换：
//       * TransformVFXPosition : 纯位置、无法线变换（供主实体 Pass 使用）
//       * TransformVFXPosNormal: 位置 + 内部世界法线变换（仅在 VS 内供外扩/线框描边偏移，不向 PS 输出法线）
//   - 提供简易伪随机、无法线面片菲涅尔、3D 能量网格、脉冲波等特效辅助函数
//   - 提供通用阴影/深度生成 VS & PS（供各特效文件在 _CreateShadowMap / _CreateDepthMap 中直接调用）
// ============================================================================

#include "COMMON.FXH"

// ----------------------------------------------------------------------------
// 统一特效顶点输入（输入法线可供 VS 内部外扩/描边使用；不要求向 PS 输出法线）
// ----------------------------------------------------------------------------
#ifdef _3DSMAX_

struct VS_VFX_input
{
    float4 position0 : POSITION0;
    float4 normal0   : NORMAL0;
    float4 texcoord  : TEXCOORD0;
    float4 color     : COLOR;
};

#else // _3DSMAX_

struct VS_VFX_input
{
    float4 position0    : POSITION0;
    float4 position1    : POSITION1;
    float4 normal0      : NORMAL0;
    float4 normal1      : NORMAL1;
    float4 blendindices : BLENDINDICES;
    float4 blendweight  : BLENDWEIGHT;
    float4 texcoord     : TEXCOORD0;
    float4 color        : COLOR;
};

#endif // _3DSMAX_

// ----------------------------------------------------------------------------
// 三分支顶点世界变换：纯位置（无法线输出与计算，最省指令）
// ----------------------------------------------------------------------------
void TransformVFXPosition(
    VS_VFX_input i, uniform int BonePerVertex,
    out float3 worldP, out float vAlpha)
{
    worldP = i.position0.xyz;
    vAlpha = i.color.w;

#ifdef _3DSMAX_
    if (BonePerVertex == -1)
    {
        worldP = mul(float4(i.position0.xyz, 1.0), MAXworld).xyz;
        vAlpha = PV_boneALPHA;
    }
#else // _3DSMAX_
    if (BonePerVertex == 0)
    {
        worldP = mul(float4(i.position0.xyz, 1.0), World);
    }
    else if (BonePerVertex == 1)
    {
        int    boneIndex = floor(i.blendindices.x * 2.0);
        float4 q0        = WorldBones[boneIndex];
        float4 off0      = WorldBones[boneIndex + 1];

        worldP = QuaternionRotate(q0, i.position0.xyz) + off0.xyz;
        vAlpha *= off0.w;
    }
    else if (BonePerVertex == 2)
    {
        int2   boneIndex = floor(i.blendindices.xy * 2.0);
        float4 q0        = WorldBones[boneIndex.x];
        float4 q1        = WorldBones[boneIndex.y];
        float4 off0      = WorldBones[boneIndex.x + 1];
        float4 off1      = WorldBones[boneIndex.y + 1];

        float3 wp0 = QuaternionRotate(q0, i.position0.xyz) + off0.xyz;
        float3 wp1 = QuaternionRotate(q1, i.position1.xyz) + off1.xyz;

        worldP  = lerp(wp1, wp0, i.blendweight.x);
        vAlpha *= lerp(off1.w, off0.w, i.blendweight.x);
    }
#endif // _3DSMAX_
}

// ----------------------------------------------------------------------------
// 三分支顶点世界变换：位置 + 法线（仅在 VS 内部供外扩描边/线框壳使用，不传给 PS）
// ----------------------------------------------------------------------------
void TransformVFXPosNormal(
    VS_VFX_input i, uniform int BonePerVertex,
    out float3 worldP, out float3 worldN, out float vAlpha)
{
    worldP = i.position0.xyz;
    worldN = i.normal0.xyz;
    vAlpha = i.color.w;

#ifdef _3DSMAX_
    if (BonePerVertex == -1)
    {
        worldP = mul(float4(i.position0.xyz, 1.0), MAXworld).xyz;
        worldN = mul(i.normal0.xyz, (float3x3)MAXworld);
        vAlpha = PV_boneALPHA;
    }
#else // _3DSMAX_
    if (BonePerVertex == 0)
    {
        worldP = mul(float4(i.position0.xyz, 1.0), World);
        worldN = mul(i.normal0.xyz, (float3x3)World);
    }
    else if (BonePerVertex == 1)
    {
        int    boneIndex = floor(i.blendindices.x * 2.0);
        float4 q0        = WorldBones[boneIndex];
        float4 off0      = WorldBones[boneIndex + 1];

        worldP  = QuaternionRotate(q0, i.position0.xyz) + off0.xyz;
        worldN  = QuaternionRotate(q0, i.normal0.xyz);
        vAlpha *= off0.w;
    }
    else if (BonePerVertex == 2)
    {
        int2   boneIndex = floor(i.blendindices.xy * 2.0);
        float4 q0        = WorldBones[boneIndex.x];
        float4 q1        = WorldBones[boneIndex.y];
        float4 off0      = WorldBones[boneIndex.x + 1];
        float4 off1      = WorldBones[boneIndex.y + 1];

        float3 wp0 = QuaternionRotate(q0, i.position0.xyz) + off0.xyz;
        float3 wp1 = QuaternionRotate(q1, i.position1.xyz) + off1.xyz;
        float3 wn0 = QuaternionRotate(q0, i.normal0.xyz);
        float3 wn1 = QuaternionRotate(q1, i.normal1.xyz);

        worldP  = lerp(wp1, wp0, i.blendweight.x);
        worldN  = lerp(wn1, wn0, i.blendweight.x);
        vAlpha *= lerp(off1.w, off0.w, i.blendweight.x);
    }
#endif // _3DSMAX_

    worldN = normalize(worldN);
}

// ----------------------------------------------------------------------------
// 无法线特效通用辅助函数（伪随机、脉冲波、ddx/ddy 菲涅尔、3D 能量网格）
// ----------------------------------------------------------------------------

// 质数三角波简易伪随机数生成器（返回 0..1）
float primeRandom(float seed)
{
    float4 trim = frac(seed.xxxx / float4(2.0, 3.0, 5.0, 7.0));
    trim        = abs(trim * 2.0 - 1.0);
    return dot(trim, 0.25);
}

// 对称脉冲波（0 -> 1 -> 0 循环）
float vfxSecondPulse(float speed)
{
    return abs(frac(Time * speed) * 2.0 - 1.0);
}

// 无需法线的屏幕梯度面片菲涅尔（由 worldPE = WorldP - EyePos 推算 cos^2 / 边缘权重）
float vfxFacetFresnelCheap(float3 worldPE)
{
    float  vDistSq     = max(dot(worldPE, worldPE), 1e-4);
    float3 ddxP        = ddx(worldPE);
    float3 ddyP        = ddy(worldPE);
    float  pixelSizeSq = max(dot(ddxP, ddxP) + dot(ddyP, ddyP), 1e-6);
    float2 gradV2      = float2(ddx(vDistSq), ddy(vDistSq));
    return saturate(dot(gradV2, gradV2) / (4.0 * vDistSq * pixelSizeSq));
}

// 世界空间三维能量网格（返回 0..1，线条边界处接近 1，格心接近 0）
float vfxGrid3D(float3 worldP, float cellSize)
{
    float3 g = frac(worldP / cellSize) * 2.0 - 1.0;
    g       *= g;
    return max(g.z, max(g.x, g.y));
}

// ----------------------------------------------------------------------------
// 通用深度 / 阴影生成 VS & PS（供各独立特效 .fx 在 _CreateShadowMap / _CreateDepthMap 使用）
// ----------------------------------------------------------------------------
#ifndef _3DSMAX_

struct VS_VFX_Depth_output
{
    float4 Position  : POSITION;
    float4 ClipSpace : TEXCOORD0;
};

VS_VFX_Depth_output VS_VFX_Depth(VS_VFX_input i, uniform int BonePerVertex)
{
    VS_VFX_Depth_output o;
    float3 worldP;
    float  vAlpha;
    TransformVFXPosition(i, BonePerVertex, worldP, vAlpha);

    o.Position  = mul(float4(worldP, 1.0), getVPmatrix());
    o.ClipSpace = o.Position;
    return o;
}

float4 PS_VFX_Depth(VS_VFX_Depth_output i) : COLOR
{
    return (i.ClipSpace.z / i.ClipSpace.w);
}

int VFX_DepthVSChooser()
{
    return clamp(NumJointsPerVertex, 0, 2);
}

VertexShader VS_VFX_Depth_Array[3] = {
    compile vs_2_0 VS_VFX_Depth(0),
    compile vs_2_0 VS_VFX_Depth(1),
    compile vs_2_0 VS_VFX_Depth(2),
};

#endif // _3DSMAX_
