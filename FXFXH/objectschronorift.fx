// ============================================================================
// objectschronorift.fx - 超时空裂缝/相位态特效（独立非 PBR、加法半透明、双 Pass 实体+线框）
// ============================================================================

#define FORBID_FACTION_COLOR
#include "VFX_OBJECTS_COMMON.FXH"

// ----------------------------------------------------------------------------
// 顶点与像素结构（均不输出法线至 PS；VS_Wire 仅在 VS 内部用法线做外扩）
// ----------------------------------------------------------------------------
struct VS_Chrono_output
{
    float4 Position : POSITION;
    float3 WorldPE  : TEXCOORD0;
    float2 FogUV    : TEXCOORD1;
};

struct PS_Chrono_input
{
    float3 WorldPE  : TEXCOORD0;
    float2 FogUV    : TEXCOORD1;
};

VS_Chrono_output VS_Solid(VS_VFX_input i, uniform int BonePerVertex)
{
    VS_Chrono_output o;
    float3 worldP;
    float  vAlpha;
    TransformVFXPosition(i, BonePerVertex, worldP, vAlpha);

    o.Position = mul(float4(worldP, 1.0), getVPmatrix());
    o.WorldPE  = worldP - getEYEpos();
    o.FogUV    = getWarfogUV(float4(worldP, 1.0));
    return o;
}

VS_Chrono_output VS_Wire(VS_VFX_input i, uniform int BonePerVertex)
{
    VS_Chrono_output o;
    float3 worldP;
    float3 worldN;
    float  vAlpha;
    TransformVFXPosNormal(i, BonePerVertex, worldP, worldN, vAlpha);

    worldP += worldN * 0.45;

    o.Position = mul(float4(worldP, 1.0), getVPmatrix());
    o.WorldPE  = worldP - getEYEpos();
    o.FogUV    = getWarfogUV(float4(worldP, 1.0));
    return o;
}

float4 PS_Solid(PS_Chrono_input i) : COLOR
{
    float  fresnel = vfxFacetFresnelCheap(i.WorldPE);
    float3 worldP  = i.WorldPE + getEYEpos();
    float  grid    = vfxGrid3D(worldP + float3(0.0, 0.0, Time * 6.0), 6.0);
    float  flicker = 0.65 + 0.35 * primeRandom(Time * 4.0 + worldP.z * 0.05);

    float3 color = (float3(0.10, 0.30, 0.85) * (grid * 0.6 + 0.2) + float3(0.35, 0.75, 2.00) * fresnel) * flicker;
    color        = min(color, 2.0);

#ifndef _3DSMAX_
    color *= tex2D(ShroudTextureSampler, i.FogUV).rgb;
#endif
    color *= TintColor;

#ifdef _3DSMAX_
    if (PV_SRGB) { color = sqrt(saturate(color)); }
#endif
    return float4(color, 1.0);
}

float4 PS_Wire(PS_Chrono_input i) : COLOR
{
    float  fresnel = vfxFacetFresnelCheap(i.WorldPE);
    float  pulse   = 0.50 + 0.50 * vfxSecondPulse(2.0);
    float3 color   = float3(0.40, 0.85, 2.20) * pulse * (0.35 + 0.65 * fresnel);

#ifndef _3DSMAX_
    color *= tex2D(ShroudTextureSampler, i.FogUV).rgb;
#endif
    color *= TintColor;

#ifdef _3DSMAX_
    if (PV_SRGB) { color = sqrt(saturate(color)); }
#endif
    return float4(color, 1.0);
}

// ----------------------------------------------------------------------------
// Techniques
// ----------------------------------------------------------------------------
#ifdef _3DSMAX_

technique MAXPREV
{
    pass p0
    {
        FillMode         = SOLID;
        VertexShader     = compile vs_3_0 VS_Solid(-1);
        PixelShader      = compile ps_3_0 PS_Solid();
        ZEnable          = 1;
        ZFunc            = D3DCMP_LESSEQUAL;
        ZWriteEnable     = 0;
        CullMode         = D3DCULL_CW;
        AlphaBlendEnable = 1;
        SrcBlend         = D3DBLEND_ONE;
        DestBlend        = D3DBLEND_ONE;
        AlphaTestEnable  = 0;
    }
    pass p1
    {
        FillMode         = WIREFRAME;
        VertexShader     = compile vs_3_0 VS_Wire(-1);
        PixelShader      = compile ps_3_0 PS_Wire();
        ZEnable          = 1;
        ZFunc            = D3DCMP_LESSEQUAL;
        ZWriteEnable     = 0;
        CullMode         = D3DCULL_CW;
        AlphaBlendEnable = 1;
        SrcBlend         = D3DBLEND_ONE;
        DestBlend        = D3DBLEND_ONE;
        AlphaTestEnable  = 0;
    }
}

#else // _3DSMAX_

int VSchooserExpr()
{
    return clamp(NumJointsPerVertex, 0, 2);
}

VertexShader VS_Solid_Array[3] = {
    compile vs_3_0 VS_Solid(0),
    compile vs_3_0 VS_Solid(1),
    compile vs_3_0 VS_Solid(2),
};

VertexShader VS_Wire_Array[3] = {
    compile vs_3_0 VS_Wire(0),
    compile vs_3_0 VS_Wire(1),
    compile vs_3_0 VS_Wire(2),
};

technique Default
{
    pass p0
    {
        FillMode         = SOLID;
        VertexShader     = VS_Solid_Array[ VSchooserExpr() ];
        PixelShader      = compile ps_3_0 PS_Solid();
        ZEnable          = 1;
        ZFunc            = D3DCMP_LESSEQUAL;
        ZWriteEnable     = 0;
        CullMode         = D3DCULL_CW;
        AlphaBlendEnable = 1;
        SrcBlend         = D3DBLEND_ONE;
        DestBlend        = D3DBLEND_ONE;
        AlphaTestEnable  = 0;
    }
    pass p1
    {
        FillMode         = WIREFRAME;
        VertexShader     = VS_Wire_Array[ VSchooserExpr() ];
        PixelShader      = compile ps_3_0 PS_Wire();
        ZEnable          = 1;
        ZFunc            = D3DCMP_LESSEQUAL;
        ZWriteEnable     = 0;
        CullMode         = D3DCULL_CW;
        AlphaBlendEnable = 1;
        SrcBlend         = D3DBLEND_ONE;
        DestBlend        = D3DBLEND_ONE;
        AlphaTestEnable  = 0;
    }
}

technique Default_M
{
    pass p0
    {
        FillMode         = SOLID;
        VertexShader     = VS_Solid_Array[ VSchooserExpr() ];
        PixelShader      = compile ps_3_0 PS_Solid();
        ZEnable          = 1;
        ZFunc            = D3DCMP_LESSEQUAL;
        ZWriteEnable     = 0;
        CullMode         = D3DCULL_CW;
        AlphaBlendEnable = 1;
        SrcBlend         = D3DBLEND_ONE;
        DestBlend        = D3DBLEND_ONE;
        AlphaTestEnable  = 0;
    }
}

technique _CreateDepthMap
{
    pass p0
    {
        VertexShader     = VS_VFX_Depth_Array[ VFX_DepthVSChooser() ];
        PixelShader      = compile ps_2_0 PS_VFX_Depth();
        ZEnable          = 1;
        ZFunc            = D3DCMP_LESSEQUAL;
        ZWriteEnable     = 1;
        CullMode         = D3DCULL_CW;
        AlphaBlendEnable = 0;
        AlphaTestEnable  = 0;
    }
}

#endif // _3DSMAX_
