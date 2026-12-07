// ============================================================================
// objectsironcurtain.fx - 铁幕无敌特效（独立非 PBR、纯自发光、双 Pass 实体+外扩线框）
// ============================================================================

#define FORBID_FACTION_COLOR
#include "VFX_OBJECTS_COMMON.FXH"

// ----------------------------------------------------------------------------
// 顶点与像素结构（均不输出法线至 PS；VS_Wire 仅在 VS 内部用法线做外扩）
// ----------------------------------------------------------------------------
struct VS_Iron_output
{
    float4 Position  : POSITION;
    float3 WorldPE   : TEXCOORD0;
    float2 MainTexUV : TEXCOORD1;
    float2 FogUV     : TEXCOORD2;
};

struct PS_Iron_input
{
    float3 WorldPE   : TEXCOORD0;
    float2 MainTexUV : TEXCOORD1;
    float2 FogUV     : TEXCOORD2;
};

VS_Iron_output VS_Solid(VS_VFX_input i, uniform int BonePerVertex)
{
    VS_Iron_output o;
    float3 worldP;
    float  vAlpha;
    TransformVFXPosition(i, BonePerVertex, worldP, vAlpha);

    o.Position  = mul(float4(worldP, 1.0), getVPmatrix());
    o.WorldPE   = worldP - getEYEpos();
    o.MainTexUV = i.texcoord.xy;
    o.FogUV     = getWarfogUV(float4(worldP, 1.0));
    return o;
}

VS_Iron_output VS_Wire(VS_VFX_input i, uniform int BonePerVertex)
{
    VS_Iron_output o;
    float3 worldP;
    float3 worldN;
    float  vAlpha;
    TransformVFXPosNormal(i, BonePerVertex, worldP, worldN, vAlpha);

    // 沿世界法线微外扩，使线框稳定覆盖于实体外表面
    worldP += worldN * 0.35;

    o.Position  = mul(float4(worldP, 1.0), getVPmatrix());
    o.WorldPE   = worldP - getEYEpos();
    o.MainTexUV = i.texcoord.xy;
    o.FogUV     = getWarfogUV(float4(worldP, 1.0));
    return o;
}

float4 PS_Solid(PS_Iron_input i) : COLOR
{
    float  fresnel = vfxFacetFresnelCheap(i.WorldPE);
    float3 worldP  = i.WorldPE + getEYEpos();

    float  w1    = abs(frac((i.MainTexUV.x + i.MainTexUV.y) * 2.5 + Time * 0.45) * 2.0 - 1.0);
    float  w2    = abs(frac((i.MainTexUV.x - i.MainTexUV.y) * 3.0 - Time * 0.35) * 2.0 - 1.0);
    float  noise = primeRandom(dot(worldP.xy, 0.17) + Time * 1.3);
    float  swirl = w1 * w2;
    swirl       *= swirl;

    float3 color = float3(0.05, 0.005, 0.005)
                 + float3(0.65, 0.025, 0.015) * saturate(swirl * 0.8 + noise * 0.35)
                 + float3(2.20, 0.080, 0.040) * (fresnel * fresnel);

#ifndef _3DSMAX_
    color *= tex2D(ShroudTextureSampler, i.FogUV).rgb;
#endif
    color *= TintColor;

#ifdef _3DSMAX_
    if (PV_SRGB) { color = sqrt(saturate(color)); }
#endif
    return float4(color, 1.0);
}

float4 PS_Wire(PS_Iron_input i) : COLOR
{
    float  fresnel = vfxFacetFresnelCheap(i.WorldPE);
    float  pulse   = 0.45 + 0.55 * vfxSecondPulse(1.4);
    float3 color   = float3(1.8, 0.08, 0.04) * pulse * (0.4 + 0.6 * fresnel);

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
        ZWriteEnable     = 1;
        CullMode         = D3DCULL_CW;
        AlphaBlendEnable = 0;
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
        ZWriteEnable     = 1;
        CullMode         = D3DCULL_CW;
        AlphaBlendEnable = 0;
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
        ZWriteEnable     = 1;
        CullMode         = D3DCULL_CW;
        AlphaBlendEnable = 0;
        AlphaTestEnable  = 0;
    }
}

technique _CreateShadowMap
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
